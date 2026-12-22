#include "fileops.h"
#include "folders.h"
#include "folderwatch.h"
#include "frames.h"
#include "gridorder.h"
#include "metadata.h"
#include <QAbstractListModel>
#include <QDrag>
#include <QFileInfo>
#include <QFileOpenEvent>
#include <QGuiApplication>
#include <QIcon>
#include <QMimeData>
#include <QPainter>
#include <QPointer>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QSettings>
#include <QTranslator>
#include <QUrl>
#include <QWindow>
#include <atomic>
#include <memory>

class Languages final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString choice READ choice WRITE setChoice NOTIFY choiceChanged)
  QSettings settings{
      QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) +
          "/Kadrilux/language.ini",
      QSettings::IniFormat};
  QTranslator russian;
  QString selection;
  QLocale current{QLocale::English, QLocale::UnitedStates};

public:
  Languages() {
    if (!russian.load(":/i18n/kadrilux_ru.qm"))
      qWarning("Cannot load the Russian translation");
    setChoice(settings.value("language", "system").toString());
  }
  QString choice() const { return selection; }
  QLocale locale() const { return current; }

  void setChoice(QString code) {
    if (code != "ru" && code != "en")
      code = "system";
    if (selection == code)
      return;
    if (!selection.isEmpty()) {
      settings.setValue("language", code);
      settings.sync();
    }
    selection = code;
    const auto system = QLocale::system().uiLanguages().value(0);
    const bool useRussian =
        code == "ru" || (code == "system" && system.section('-', 0, 0) == "ru");
    if (useRussian != (current.language() == QLocale::Russian)) {
      if (useRussian) {
        current = QLocale(QLocale::Russian);
        QCoreApplication::installTranslator(&russian);
      } else {
        current = QLocale(QLocale::English, QLocale::UnitedStates);
        QCoreApplication::removeTranslator(&russian);
      }
    }
    emit choiceChanged();
  }

signals:
  void choiceChanged();
};

class Catalog final : public QAbstractListModel {
  Q_OBJECT
  Q_PROPERTY(int count READ rowCountValue NOTIFY changed)
  Q_PROPERTY(int selected READ selected NOTIFY changed)
  Q_PROPERTY(QVariantMap current READ current NOTIFY changed)
  Q_PROPERTY(QVariantList formats READ formats NOTIFY optionsChanged)
  Q_PROPERTY(QStringList filter READ filter NOTIFY optionsChanged)
  Q_PROPERTY(int totalCount READ totalCount NOTIFY optionsChanged)
  Q_PROPERTY(bool sorting MEMBER sorting NOTIFY sortingChanged)
  const Languages &languages;
  GridOrder order;
  QThreadPool sorter;
  std::atomic<int> sortGeneration{0};
  bool sorting = false, firstOnSort = false;
  Q_PROPERTY(QVariantMap navigation READ navigation NOTIFY navigationChanged)
  FolderHistory history;
  bool restoreVisit = false;
  Favorites favorites;
  QPointer<FolderTree> folderTree;
  QProcess process;
  QUrl pendingOpen;
  void processPendingOpen() {
    if (pendingOpen.isEmpty())
      return;
    const auto url = pendingOpen;
    pendingOpen.clear();
    QTimer::singleShot(0, this, [this, url] { openFromDesktop(url); });
  }
  QThreadPool inspector, fileWorker, tableReader;
  int rowRequest = 0;
  QHash<int, std::shared_ptr<std::atomic_bool>> pendingRows;
  Q_PROPERTY(int selectionCount READ selectionCount NOTIFY changed)
  Q_PROPERTY(bool dragging MEMBER dragging NOTIFY draggingChanged)
  FileBatch targets;
  QSet<QByteArray> marked;
  QByteArray anchor;
  QList<QByteArray> dropped;
  bool dragging = false, droppedFolder = false;
  bool fileBusy = false;
  int inspection = 0;
  FrameProvider &frames;
  FolderWatch changes;
  QByteArray pending, directory, keep, forcePath;
  QList<QByteArray> files, batch;
  QSet<QByteArray> extensions;
  int serial = 0, selectedRow = 0;
  int hits = 0, writes = 0, fallback = 0;
  bool scanning = false, firstBatch = true, reload = false, watching = false;
  enum Role { Name = Qt::UserRole + 1, Url };

  QByteArray selection() const { return files.value(selectedRow); }
  static QUrl local(const QByteArray &path) {
    return QUrl::fromLocalFile(decodePath(path));
  }
  static QString name(const QByteArray &path) {
    return decodePath(path.mid(path.lastIndexOf('/') + 1));
  }
  int find(const QByteArray &path) const {
    if (!order.rows.isEmpty())
      return order.rows.value(path, -1);
    return int(std::lower_bound(files.cbegin(), files.cend(), path) -
               files.cbegin());
  }
  void restore(const QByteArray &path) {
    const int row = find(path);
    if (!path.isEmpty() && files.value(row) == path)
      selectedRow = row;
    else
      selectedRow =
          std::clamp(selectedRow, 0, std::max(0, int(files.size()) - 1));
  }

  void ensureMarkedFocus() {
    if (marked.isEmpty() || marked.contains(selection()))
      return;
    // Keep focus near the removed item, independent of hash iteration order.
    for (int step = 1; step < files.size(); ++step) {
      for (int i : {selectedRow + step, selectedRow - step}) {
        if (i >= 0 && i < files.size() && marked.contains(files.at(i))) {
          selectedRow = i;
          return;
        }
      }
    }
  }

  void reconcileSelection() {
    const bool hadSelection = !marked.isEmpty();
    marked.removeIf(
        [this](const QByteArray &p) { return files.value(find(p)) != p; });
    if (marked.isEmpty() && hadSelection && !files.isEmpty())
      marked.insert(selection());
    ensureMarkedFocus();
    if (anchor.isEmpty() || files.value(find(anchor)) != anchor)
      anchor = selection();
  }

  void stopOrdering() {
    ++sortGeneration;
    sorter.clear();
    if (sorting) {
      sorting = false;
      emit sortingChanged();
    }
  }

  void applyView(const QByteArray &focus, bool startAtFirst = false) {
    auto next = order.visible();
    const bool reset = next != files;
    if (reset)
      beginResetModel();
    files.swap(next);
    order.index(files);
    if (startAtFirst) {
      selectedRow = 0;
      anchor = selection();
      marked.clear();
      if (!anchor.isEmpty())
        marked.insert(anchor);
    } else {
      restore(focus);
      if (focus.isEmpty() && !files.isEmpty())
        marked.insert(selection());
      reconcileSelection();
    }
    if (reset)
      endResetModel();
  }

  // Read only missing sort keys and discard stale results on folder or mode
  // changes.
  void readSortKeys(bool initial = false) {
    stopOrdering();
    if (!GridOrder::needsValues(order.key))
      return;
    QList<QByteArray> missing;
    for (const auto &path : std::as_const(files))
      if (!order.values.contains(path))
        missing.append(path);
    if (missing.isEmpty())
      return;
    sorting = true;
    firstOnSort = initial;
    emit sortingChanged();
    const int token = sortGeneration.load();
    sorter.start([this, missing, token, key = order.key] {
      GridOrder::Values result;
      result.reserve(missing.size());
      for (const auto &path : missing) {
        if (sortGeneration.load() != token)
          return;
        result.insert(path, GridOrder::read(path, key));
      }
      QMetaObject::invokeMethod(
          this,
          [this, result, token] {
            if (sortGeneration.load() != token)
              return;
            order.values.insert(result);
            sorting = false;
            applyView(selection(), firstOnSort);
            emit sortingChanged();
            emit changed();
            emit reposition();
          },
          Qt::QueuedConnection);
    });
  }
  void publish(bool done) {
    // Refreshes keep the old grid intact until the replacement is ready.
    if (reload && !done)
      return;
    if (firstBatch) {
      order.rows.clear();
      if (!reload)
        order.filter.clear();
      std::sort(batch.begin(), batch.end());
      beginResetModel();
      files.swap(batch);
      batch.clear();
      selectedRow = 0;
      restore(keep);
      if (!reload || marked.isEmpty()) {
        marked.clear();
        anchor = selection();
        if (!anchor.isEmpty())
          marked.insert(anchor);
      }
      endResetModel();
      firstBatch = false;
    } else if (!batch.isEmpty()) {
      beginInsertRows({}, files.size(), files.size() + batch.size() - 1);
      files.append(std::move(batch));
      batch.clear();
      endInsertRows();
    }
    if (done) {
      scanning = false;
      if (!std::is_sorted(files.cbegin(), files.cend())) {
        beginResetModel();
        std::sort(files.begin(), files.end());
        selectedRow = 0;
        restore(keep);
        if (!reload && keep.isEmpty() && !files.isEmpty()) {
          anchor = selection();
          marked = {anchor};
        }
        endResetModel();
      }
      // A history entry may refer to a file outside the first streamed batch.
      if (restoreVisit && !files.isEmpty()) {
        restore(keep);
        anchor = selection();
        marked = {anchor};
      }
      restoreVisit = false;
      if (!dropped.isEmpty()) {
        marked = QSet<QByteArray>(dropped.cbegin(), dropped.cend());
        anchor = dropped.first();
        restore(anchor);
      }
      reconcileSelection();
      order.reset(files);
      const bool initial = !reload && keep.isEmpty() && dropped.isEmpty();
      if (order.custom())
        applyView(selection(), initial);
      readSortKeys(initial);
      emit optionsChanged();
      if (qEnvironmentVariableIsSet("RV_STATS"))
        fprintf(stderr, "scan done=%lld\n",
                static_cast<long long>(files.size()));
    } else if (files.size() == 64 && qEnvironmentVariableIsSet("RV_STATS"))
      fprintf(stderr, "scan first=64\n");
    emit changed();
    emit listing(local(directory), done);
    if (done) {
      if (!dropped.isEmpty() || droppedFolder) {
        const bool single = dropped.size() == 1;
        dropped.clear();
        droppedFolder = false;
        emit dropOpened(single);
      }
      processPendingOpen();
      if (reload)
        emit refreshed();
      if (!watching)
        emit problem(tr(
            "Automatic folder updates are unavailable. Press F5 to refresh."));
      if (!changes.dirty.isEmpty() || changes.overflow)
        changes.timer.start();
    }
  }

  void updateFolder() {
    if (scanning)
      return;
    const auto old = selection();
    // Resolve rename chains for the active file, range anchor and marked paths.
    auto follow = [this](QByteArray path) {
      for (qsizetype i = 0; i < changes.renamed.size(); ++i) {
        const auto it = changes.renamed.constFind(path);
        if (it == changes.renamed.cend())
          break;
        path = it.value();
      }
      return path;
    };
    const auto keepPath = follow(old);
    anchor = follow(anchor);
    QList<QByteArray> moved;
    for (auto it = changes.renamed.cbegin(); it != changes.renamed.cend();
         ++it) {
      if (marked.remove(it.key()))
        moved.append(follow(it.key()));
    }
    for (const auto &path : moved)
      marked.insert(path);
    if (changes.overflow || changes.dirty.size() > 512) {
      changes.clear();
      scan(local(directory));
      keep = keepPath;
      return;
    }
    const bool updateSelected = changes.dirty.contains(old);
    QList<QByteArray> updated;
    for (const auto &path : std::as_const(changes.dirty)) {
      const auto leaf = path.mid(path.lastIndexOf('/') + 1);
      const bool known = order.source.contains(path);
      if (!known &&
          (leaf.startsWith('.') ||
           !extensions.contains(leaf.mid(leaf.lastIndexOf('.') + 1).toLower())))
        continue;
      const QFileInfo info(decodePath(path));
      const bool exists = info.isFile() && !info.isSymLink();
      if (exists && !known)
        order.add(path);
      else if (!exists && known) {
        order.remove(path);
        order.values.remove(path);
      } else if (exists)
        updated.append(path);
      if (order.custom())
        continue;
      const int pos = find(path);
      if (exists && !known) {
        beginInsertRows({}, pos, pos);
        files.insert(pos, path);
        endInsertRows();
      } else if (!exists && known) {
        beginRemoveRows({}, pos, pos);
        files.removeAt(pos);
        endRemoveRows();
      }
    }
    changes.clear();
    if (order.custom()) {
      // Keep modified files in place until the new keys have been read.
      applyView(keepPath);
      for (const auto &path : updated)
        order.values.remove(path);
      readSortKeys();
    } else {
      restore(keepPath);
      if (old.isEmpty() && !files.isEmpty())
        marked.insert(selection());
      reconcileSelection();
    }
    emit optionsChanged();
    emit changed();
    if (old != selection() || order.custom())
      emit reposition();
    for (const auto &path : updated) {
      const int row = find(path);
      if (files.value(row) == path)
        emit modified(row);
    }
    if (updateSelected && old == selection())
      emit refreshed();
  }

  void consume(const QByteArray &frame) {
    if (frame.isEmpty())
      return;
    const auto data = frame.mid(1);
    switch (frame[0]) {
    case 'X':
      for (const auto &line : data.split('\n')) {
        const auto fields = line.simplified().split(' ');
        for (int i = 1; i < fields.size(); i++)
          extensions.insert(fields[i]);
      }
      break;
    case 'E':
      history.pending = -1;
      dropped.clear();
      droppedFolder = false;
      scanning = false;
      processPendingOpen();
      emit problem(QString::fromUtf8(data));
      break;
    case 'B':
      restoreVisit = history.pending >= 0 && !keep.isEmpty();
      history.opened(data, selection());
      directory = data;
      emit navigationChanged();
      watching = changes.open(directory);
      batch.clear();
      firstBatch = true;
      break;
    case 'P':
      batch.append(data);
      break;
    case 'L':
      publish(false);
      break;
    case 'D':
      publish(true);
      break;
    default: {
      const auto tab = data.indexOf('\t');
      if (tab < 1)
        break;
      if (frame[0] == 'H')
        ++hits;
      else if (frame[0] == 'W')
        ++writes;
      else
        ++fallback;
      emit result(data.left(tab).toInt(), local(data.mid(tab + 1)),
                  frame[0] == 'F');
    }
    }
  }

public:
  Catalog(FrameProvider &provider, const Languages &translations)
      : languages(translations), frames(provider) {
    sorter.setMaxThreadCount(1);
    sorter.setThreadPriority(QThread::LowPriority);
    tableReader.setMaxThreadCount(1);
    tableReader.setThreadPriority(QThread::LowPriority);
    inspector.setMaxThreadCount(1);
    inspector.setThreadPriority(QThread::LowPriority);
    connect(&changes.timer, &QTimer::timeout, this, &Catalog::updateFolder);
    connect(&changes.deadline, &QTimer::timeout, this, &Catalog::updateFolder);
    process.setProcessChannelMode(QProcess::ForwardedErrorChannel);
    connect(&process, &QProcess::readyReadStandardOutput, this, [this] {
      pending += process.readAllStandardOutput();
      qsizetype start = 0, end;
      while ((end = pending.indexOf('\0', start)) != -1) {
        consume(pending.mid(start, end - start));
        start = end + 1;
      }
      pending.remove(0, start);
    });
    connect(&process, &QProcess::errorOccurred, this,
            [this] { emit problem(process.errorString()); });
    connect(&process, &QProcess::finished, this,
            [this] { emit problem(tr("The image worker stopped")); });
    auto executable =
        QCoreApplication::applicationDirPath() + "/kadrilux-worker";
#ifdef Q_OS_WIN
    executable += ".exe";
    process.setCreateProcessArgumentsModifier(
        [](QProcess::CreateProcessArguments *args) {
          args->flags |= CREATE_NO_WINDOW;
        });
#endif
    process.start(executable, {"--backend"});
  }
  ~Catalog() override {
    ++sortGeneration;
    sorter.clear();
    sorter.waitForDone();
    inspector.clear();
    inspector.waitForDone();
    tableReader.clear();
    tableReader.waitForDone();
    fileWorker.waitForDone();
    process.disconnect(this);
    process.closeWriteChannel();
    if (!process.waitForFinished(1500))
      process.kill();
    if (qEnvironmentVariableIsSet("RV_STATS"))
      fprintf(stderr, "cache hits=%d writes=%d fallback=%d\n", hits, writes,
              fallback);
  }
  QVariantList formats() const { return order.formats(); }
  QStringList filter() const { return order.filter; }
  int totalCount() const { return order.source.size(); }
  Q_INVOKABLE void setView(int key, bool descending,
                           const QStringList &filter) {
    if (scanning || key < 0 || key > GridOrder::Format)
      return;
    const bool deferSort = GridOrder::needsValues(key) && key != order.key &&
                           filter == order.filter && !files.isEmpty();
    if (key != order.key)
      order.values.clear();
    order.key = static_cast<GridOrder::Key>(key);
    order.descending = descending;
    order.filter = filter;
    const auto old = selection();
    if (!filter.isEmpty() && !filter.contains(GridOrder::format(old)))
      selectedRow = 0;
    if (!deferSort)
      applyView(old);
    readSortKeys();
    emit optionsChanged();
    emit changed();
    emit reposition();
  }
  int rowCountValue() const { return files.size(); }
  int rowCount(const QModelIndex &parent = {}) const override {
    return parent.isValid() ? 0 : files.size();
  }
  QHash<int, QByteArray> roleNames() const override {
    return {{Name, "fileName"}, {Url, "fileUrl"}};
  }
  QVariant data(const QModelIndex &idx, int role) const override {
    if (!idx.isValid() || idx.row() >= files.size())
      return {};
    const auto &path = files.at(idx.row());
    if (role == Name)
      return name(path);
    if (role == Url)
      return local(path);
    return {};
  }
  int selected() const { return selectedRow; }
  QVariantMap current() const {
    const auto path = selection();
    return {{"name", name(path)}, {"url", local(path)}};
  }
  int selectionCount() const { return marked.size(); }
  Q_INVOKABLE bool isMarked(int row) const {
    return marked.contains(files.value(row));
  }
  Q_INVOKABLE void select(int row, int modifiers = 0) {
    restoreVisit = false;
    firstOnSort = false;
    if (files.isEmpty())
      return;
    row = std::clamp(row, 0, int(files.size()) - 1);
    const auto &path = files.at(row);
    const bool ctrl = modifiers & Qt::ControlModifier;
    if (modifiers & Qt::ShiftModifier) {
      int start = scanning ? files.indexOf(anchor) : find(anchor);
      if (start < 0 || files.value(start) != anchor) {
        start = selectedRow;
        anchor = selection();
      }
      if (!ctrl)
        marked.clear();
      for (int i = std::min(start, row); i <= std::max(start, row); ++i)
        marked.insert(files.at(i));
    } else {
      anchor = path;
      if (!ctrl)
        marked.clear();
      if (!marked.remove(path))
        marked.insert(path);
    }
    selectedRow = row;
    ensureMarkedFocus();
    if (scanning)
      keep = selection();
    emit changed();
  }
  Q_INVOKABLE void selectAll() {
    firstOnSort = false;
    if (scanning || files.isEmpty())
      return;
    marked = QSet<QByteArray>(files.cbegin(), files.cend());
    anchor = selection();
    emit changed();
  }
  QList<QByteArray> selectedPaths() const {
    QList<QByteArray> paths;
    if (marked.size() == 1)
      return {*marked.cbegin()};
    for (const auto &path : files)
      if (marked.contains(path))
        paths.append(path);
    return paths;
  }
  Q_INVOKABLE void captureFiles() {
    if (fileBusy || scanning || marked.isEmpty()) {
      emit filesPrepared({});
      return;
    }
    fileBusy = true;
    // Preserve visible order for batch numbering, excluding hidden files.
    firstOnSort = false;
    fileWorker.start([this, snapshot = marked, paths = selectedPaths()] {
      FileBatch captured;
      const auto names = captured.capture(paths);
      QMetaObject::invokeMethod(
          this,
          [this, snapshot, captured, names] {
            fileBusy = false;
            if (scanning || marked != snapshot) {
              emit filesPrepared({});
              return;
            }
            targets = captured;
            emit filesPrepared(names);
          },
          Qt::QueuedConnection);
    });
  }
  Q_INVOKABLE QString renameSample(const QString &prefix) const {
    if (targets.items.size() < 2)
      return {};
    return targets.nextName(prefix, 0) + "  …  " +
           targets.nextName(prefix, targets.items.size() - 1);
  }
  Q_INVOKABLE void applyFileAction(const QString &action, const QUrl &folder,
                                   const QString &name) {
    if (fileBusy || targets.items.isEmpty())
      return;
    fileBusy = true;
    const auto batch = std::exchange(targets, {});
    fileWorker.start([this, batch, action, folder, name] {
      const auto outcome = batch.run(action, folder, name, [this](int count) {
        QMetaObject::invokeMethod(
            this, [this, count] { emit fileProgress(count); },
            Qt::QueuedConnection);
      });
      QMetaObject::invokeMethod(
          this,
          [this, action, outcome] {
            fileBusy = false;
            const auto dir = decodePath(directory);
            for (const auto &[from, to] : outcome.completed) {
              if (action != "copy" && QFileInfo(from).absolutePath() == dir) {
                changes.dirty.insert(encodePath(from));
                if (action == "rename" && from != to)
                  changes.renamed.insert(encodePath(from), encodePath(to));
              }
              if (!to.isEmpty() && QFileInfo(to).absolutePath() == dir)
                changes.dirty.insert(encodePath(to));
            }
            if (!changes.dirty.isEmpty())
              updateFolder();
            emit fileFinished(outcome.error);
          },
          Qt::QueuedConnection);
    });
  }
  Q_INVOKABLE void dragFiles(QWindow *window) {
    if (!window || scanning || fileBusy || marked.isEmpty() || dragging)
      return;
    QList<QUrl> urls;
    for (const auto &path : selectedPaths()) {
      if (encodePath(decodePath(path)) != path)
        return;
      urls.append(local(path));
    }
    auto *mime = new QMimeData;
    mime->setUrls(urls);
    auto *drag = new QDrag(window);
    drag->setMimeData(mime);
    QPixmap badge(110, 32);
    badge.fill(QColor("#444444"));
    QPainter painter(&badge);
    painter.setPen(Qt::white);
    painter.drawText(badge.rect(), Qt::AlignCenter,
                     tr("Files  %1").arg(urls.size()));
    painter.end();
    drag->setPixmap(badge);
    drag->setHotSpot({-12, -12});
    dragging = true;
    emit draggingChanged();
    drag->exec(Qt::CopyAction | Qt::MoveAction, Qt::CopyAction);
    dragging = false;
    emit draggingChanged();
  }
  Q_INVOKABLE QString acceptDrop(const QList<QUrl> &urls, bool copy) {
    if (dragging || scanning || fileBusy || urls.isEmpty())
      return tr("Wait for the current operation to finish.");
    QList<QByteArray> paths;
    QString dir;
    QSet<QByteArray> seen;
    for (const auto &url : urls) {
      if (!url.isLocalFile())
        return tr("Only local paths are supported.");
      const QFileInfo f(url.toLocalFile());
      if (!copy && urls.size() == 1 && f.isDir()) {
        droppedFolder = true;
        scan(url);
        return {};
      }
      if (!f.isFile() || f.isSymLink() || f.isHidden() ||
          !extensions.contains(f.suffix().toLower().toUtf8()))
        return tr("Choose supported images or open a single folder.");
      const auto parent = f.canonicalPath();
      if (!copy && !dir.isEmpty() && dir != parent)
        return tr("Choose files from the same folder to open them together.");
      dir = parent;
      const auto path = encodePath(f.canonicalFilePath());
      if (path.isEmpty())
        return tr("The file is no longer available.");
      if (!seen.contains(path))
        paths.append(path);
      seen.insert(path);
    }
    if (copy) {
      const auto names = targets.capture(paths);
      if (names.isEmpty())
        return tr("Could not read the files.");
      emit importReady(names);
    } else {
      scan(local(paths.first()));
      dropped = paths;
    }
    return {};
  }
  // Delegates request only the visible rows. Discard old results on scroll,
  // folder change or replacement of a file under the same name.
  Q_INVOKABLE void cancelRow(int id) {
    if (auto cancelled = pendingRows.take(id))
      cancelled->store(true);
  }
  Q_INVOKABLE int requestRow(const QUrl &file) {
    if (!file.isLocalFile())
      return 0;
    const int id = ++rowRequest;
    auto cancelled = std::make_shared<std::atomic_bool>(false);
    pendingRows.insert(id, cancelled);
    tableReader.start([this, id, cancelled, path = file.toLocalFile(),
                       locale = languages.locale()] {
      if (cancelled->load())
        return;
      const auto values = Metadata::tableRow(path, locale);
      QMetaObject::invokeMethod(
          this,
          [this, id, values] {
            if (pendingRows.remove(id))
              emit rowDetails(id, values);
          },
          Qt::QueuedConnection);
    });
    return id;
  }
  Q_INVOKABLE int inspect(const QUrl &file, bool details) {
    const int id = ++inspection;
    inspector.clear();
    if (!file.isLocalFile())
      return id;
    const auto path = file.toLocalFile();
    inspector.start([this, id, path, details, locale = languages.locale()] {
      QImageReader reader(path);
      const auto format = reader.format();
      const int count =
          (format == "gif" || format == "webp") && reader.supportsAnimation()
              ? reader.imageCount()
              : 0;
      const auto rows = details ? Metadata::read(path, reader, count, locale)
                                : QVariantList{};
      QMetaObject::invokeMethod(
          this,
          [this, id, count, rows] {
            if (id == inspection)
              emit inspected(id, count, rows);
          },
          Qt::QueuedConnection);
    });
    return id;
  }
  // Freeze paths in grid order so directory changes cannot reassign slide
  // numbers.
  Q_INVOKABLE QList<QUrl> slideFiles() const {
    auto paths = marked.size() > 1 ? selectedPaths() : files;
    const auto start = paths.indexOf(selection());
    if (start > 0)
      std::rotate(paths.begin(), paths.begin() + start, paths.end());
    QList<QUrl> urls;
    urls.reserve(paths.size());
    for (const auto &path : std::as_const(paths))
      urls.append(local(path));
    return urls;
  }
  Q_INVOKABLE QUrl displaySource(const QUrl &file, int width,
                                 bool slide = false) {
    const auto prefix =
        slide ? QStringLiteral("image://slide/0/")
              : "image://frame/" + QString::number(frames.invalidate()) + "/";
    return QUrl(prefix + QString::number(width) + "/" +
                QString::fromLatin1(file.toLocalFile().toUtf8().toHex()));
  }
  Q_INVOKABLE void preload(int width) {
    if (scanning || files.isEmpty())
      return;
    QStringList neighbors;
    for (int i : {selectedRow + 1, selectedRow - 1}) {
      if (i < 0 || i >= files.size())
        continue;
      const auto &path = files.at(i);
      const auto ext = path.mid(path.lastIndexOf('.') + 1).toLower();
      if (ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "webp")
        neighbors.append(decodePath(path));
    }
    frames.preload(neighbors, width);
  }
  QVariantMap navigation() const {
    const auto path = decodePath(directory);
    const auto pos = history.position();
    return {{"path", path},
            {"parentPath",
             path.isEmpty() ? QString() : QFileInfo(path).absolutePath()},
            {"home", QDir::homePath()},
            {"back", history.valid(pos - 1)},
            {"forward", history.valid(pos + 1)},
            {"visits", history.paths()},
            {"position", pos},
            {"favorites", favorites.paths()}};
  }
  Q_INVOKABLE QAbstractItemModel *createFolderTree(QObject *owner) {
    folderTree = new FolderTree(owner);
    return folderTree;
  }
  Q_INVOKABLE QModelIndex folderIndex(const QString &path) const {
    if (!folderTree || path.isEmpty())
      return {};
    const auto index = folderTree->index(path);
    // index(path) may create just the ancestors. TreeView then sees one child
    // and may not ask the model to enumerate the siblings of that child.
    for (auto node = index; node.isValid(); node = node.parent()) {
      if (folderTree->canFetchMore(node))
        folderTree->fetchMore(node);
    }
    return index;
  }
  Q_INVOKABLE void refreshFavorites() {
    if (favorites.refresh())
      emit navigationChanged();
  }
  Q_INVOKABLE void setFavorite(const QString &path, bool add) {
    if (!QDir::isAbsolutePath(path))
      return;
    if (!favorites.set(path, add))
      emit folderNotice(tr("Could not save favorites."));
    else
      emit folderNotice(add ? tr("Folder added to favorites")
                            : tr("Folder removed from favorites"));
    emit navigationChanged();
  }
  Q_INVOKABLE void openFolder(const QString &path) {
    if (scanning || !QDir::isAbsolutePath(path))
      return;
    if (!QFileInfo(path).isDir()) {
      emit folderNotice(tr("Folder unavailable — %1").arg(path));
      return;
    }
    scan(QUrl::fromLocalFile(QDir::cleanPath(path)));
  }
  Q_INVOKABLE void visit(int i) {
    if (scanning || !history.valid(i) || i == history.position())
      return;
    auto target = history.path(i);
    if (!QFileInfo(decodePath(target)).isDir()) {
      emit folderNotice(tr("Folder unavailable — %1").arg(decodePath(target)));
      return;
    }
    history.pending = i;
    scan(local(target));
    keep = history.focus(i);
  }
  Q_INVOKABLE void travel(int step) {
    if (scanning || (step != -1 && step != 1))
      return;
    for (int i = history.position() + step; history.valid(i); i += step) {
      const auto target = history.path(i);
      if (!QFileInfo(decodePath(target)).isDir())
        continue;
      visit(i);
      return;
    }
    emit folderNotice(tr("No accessible folders in this direction."));
  }
  void openFromDesktop(const QUrl &url) {
    if (!url.isLocalFile())
      return;
    if (scanning) {
      pendingOpen = url;
      return;
    }
    const QFileInfo target(url.toLocalFile());
    if (target.isFile())
      dropped = {encodePath(target.absoluteFilePath())};
    else if (target.isDir())
      droppedFolder = true;
    else
      return;
    scan(url);
  }
  Q_INVOKABLE void scan(const QUrl &url, bool force = false) {
    if (scanning || !url.isLocalFile())
      return;
    const auto path = encodePath(QDir::cleanPath(url.toLocalFile()));
    stopOrdering();
    reload = path == directory;
    keep = reload
               ? selection()
               : (QFileInfo(url.toLocalFile()).isFile() ? path : QByteArray());
    forcePath = force ? keep : QByteArray();
    scanning = true;
    emit scanStarted();
    process.write(QByteArray("S") + path + '\0');
  }
  Q_INVOKABLE int request(const QUrl &url, bool priority, bool force) {
    if (!url.isLocalFile())
      return 0;
    const auto path = encodePath(url.toLocalFile());
    if (forcePath == path) {
      force = true;
      forcePath.clear();
    }
    const int id = ++serial;
    process.write(QByteArray(force      ? "R"
                             : priority ? "A"
                                        : "T") +
                  QByteArray::number(id) + ' ' + path + '\0');
    return id;
  }
  Q_INVOKABLE void cancel(int id) {
    if (id > 0)
      process.write(QByteArray("C") + QByteArray::number(id) + '\0');
  }
signals:
  void navigationChanged();
  void folderNotice(QString message);
  void scanStarted();
  void sortingChanged();
  void optionsChanged();
  void draggingChanged();
  void dropOpened(bool single);
  void importReady(QStringList names);
  void filesPrepared(QStringList names);
  void fileProgress(int count);
  void fileFinished(QString error);
  void rowDetails(int id, QVariantMap values);
  void inspected(int id, int frames, QVariantList rows);
  void changed();
  void listing(QUrl folder, bool done);
  void modified(int row);
  void refreshed();
  void reposition();
  void result(int id, QUrl url, bool fallback);
  void problem(QString message);
};
class ViewerApplication final : public QGuiApplication {
public:
  using QGuiApplication::QGuiApplication;
  QPointer<Catalog> catalog;
  QUrl initialOpen;
  bool event(QEvent *event) override {
    if (event->type() == QEvent::FileOpen) {
      const auto url = static_cast<QFileOpenEvent *>(event)->url();
      if (catalog)
        catalog->openFromDesktop(url);
      else
        initialOpen = url;
      return true;
    }
    return QGuiApplication::event(event);
  }
};

int main(int argc, char **argv) {
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
  // Custom delegates need a style that allows overriding control backgrounds.
  if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_STYLE"))
    qputenv("QT_QUICK_CONTROLS_STYLE", "Fusion");
#endif
  ViewerApplication app(argc, argv);
  app.setApplicationName("Kadrilux");
  app.setDesktopFileName("io.github.sundagy.Kadrilux");
  app.setApplicationVersion("0.5.1");
  app.setWindowIcon(QIcon(":/desktop/Kadrilux.svg"));
  const auto args = app.arguments();
  auto path = args.value(1);
  if (path.isEmpty()) {
    path = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (!QFileInfo(path).isDir())
      path = QDir::homePath();
  }
  if (app.initialOpen.isLocalFile())
    path = app.initialOpen.toLocalFile();
  const QFileInfo target(QFileInfo(path).canonicalFilePath());
  if (!target.isDir() && !target.isFile())
    return 2;
  auto *frames = new FrameProvider;
  Languages languages;
  Catalog catalog(*frames, languages);
  QQmlApplicationEngine engine;
  auto applyLanguage = [&] {
    engine.setUiLanguage(languages.locale().bcp47Name());
  };
  applyLanguage();
  QObject::connect(&languages, &Languages::choiceChanged, &engine,
                   applyLanguage);
  engine.addImageProvider("frame", frames);
  // Slide preloading must not invalidate an in-flight request from the viewer.
  engine.addImageProvider("slide", new FrameProvider);
  engine.setInitialProperties(
      {{"catalog", QVariant::fromValue(&catalog)},
       {"languages", QVariant::fromValue(&languages)},
       {"initialFile", target.isFile() ? target.fileName() : QString()}});
  engine.load(QUrl("qrc:/ui/Main.qml"));
  if (engine.rootObjects().isEmpty())
    return 3;
  app.catalog = &catalog;
  catalog.scan(QUrl::fromLocalFile(target.absoluteFilePath()));
  if (app.initialOpen.isLocalFile() && app.initialOpen.toLocalFile() != path)
    catalog.openFromDesktop(app.initialOpen);
  return app.exec();
}
#include "window.moc"
