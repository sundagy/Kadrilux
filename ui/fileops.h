#pragma once
#include "fileidentity.h"
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QSet>
#include <QStandardPaths>
#include <QUrl>
#include <functional>

// Pin the file the user saw when opening the menu or confirmation.
// A row number can refer to a different file after an inotify update.
struct FileTarget {
  QString path;
  std::optional<FileIdentity> stamp;

  bool capture(const QByteArray &raw) {
    path = decodePath(raw);
    if (!raw.isEmpty() && encodePath(path) == raw &&
        (stamp = FileIdentity::at(raw)))
      return true;
    path.clear();
    return false;
  }

  bool unchanged() const {
    return stamp && FileIdentity::at(encodePath(path)) == stamp;
  }

  QString check(const QString &action, const QUrl &folder, const QString &name,
                QString &destination) const {
    const QFileInfo original(path);
    if (action == "rename") {
      if (name.trimmed().isEmpty() || name.startsWith('.') ||
          name.contains('/') || name.contains(QChar::Null)
#ifdef Q_OS_WIN
          || name.contains('\\') || name.contains(':') || name.endsWith(' ') ||
          name.endsWith('.')
#endif
      )
        return "Укажите имя файла без пути и без точки в начале.";
      destination = original.dir().filePath(name);
    } else if (action == "copy" || action == "move") {
      if (!folder.isLocalFile() || !QFileInfo(folder.toLocalFile()).isDir())
        return "Выберите доступную локальную папку.";
      destination = QDir(folder.toLocalFile()).filePath(original.fileName());
      if (destination == path)
        return "Выбрана исходная папка.";
    } else if (action != "trash") {
      return "Неизвестная операция.";
    }

    if (!destination.isEmpty() && destination != path) {
      QFileInfo target(destination);
      if (target.exists() || target.isSymLink())
        return "Такое имя уже занято. Выберите другое имя или папку.\n" +
               destination;
    }
    if (!unchanged())
      return "Файл изменился или больше недоступен. Выберите его заново.";

    return {};
  }

  QString run(const QString &action, const QUrl &folder, const QString &name,
              QString &destination) const {
    const auto error = check(action, folder, name, destination);
    if (!error.isEmpty())
      return error;
    if (destination == path)
      return {};
    QFile source(path);
    // QFile refuses to replace an existing destination. Never fall back to
    // permanent deletion if the system trash is unavailable.
    if (action == "trash") {
      // Qt needs XDG_DATA_HOME to exist on a fresh profile.
      const auto data =
          QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
      if (data.isEmpty() || !QDir().mkpath(data))
        return "Не удалось открыть папку данных для корзины.";
      if (!source.moveToTrash())
        return "Не удалось переместить файл в корзину.\n" +
               source.errorString();
    } else if (action == "copy") {
      if (!source.copy(destination))
        return "Не удалось скопировать файл.\n" + source.errorString();
    } else if (!source.rename(destination)) {
      return "Не удалось переименовать или переместить файл.\n" +
             source.errorString();
    }
    return {};
  }
};

struct FileBatch {
  QList<FileTarget> items;

  QStringList capture(const QList<QByteArray> &paths) {
    items.clear();
    QStringList names;
    for (const auto &path : paths) {
      FileTarget target;
      if (!target.capture(path)) {
        items.clear();
        return {};
      }
      names.append(QFileInfo(target.path).fileName());
      items.append(target);
    }
    return names;
  }

  QString nextName(const QString &prefix, int i) const {
    if (items.size() == 1)
      return prefix;
    const auto suffix = QFileInfo(items.at(i).path).suffix();
    return prefix + "_" +
           QString::number(i + 1).rightJustified(
               std::max<qsizetype>(3, QString::number(items.size()).size()),
               '0') +
           "." + suffix;
  }

  struct Result {
    QList<QPair<QString, QString>> completed;
    QString error;
  };
  Result run(const QString &action, const QUrl &folder, const QString &name,
             const std::function<void(int)> &progress) const {
    Result result;
    // Check the whole plan before changing anything. Recheck each target
    // inside run() too, as other programs can change the folder mid-batch.
    QSet<QString> planned;
    for (int i = 0; i < items.size(); ++i) {
      const auto &item = items.at(i);
      QString dest;
      result.error =
          item.check(action, folder,
                     action == "rename" ? nextName(name, i) : QString(), dest);
      if (result.error.isEmpty() && !dest.isEmpty() && planned.contains(dest))
        result.error = "Одинаковое имя у нескольких файлов.\n" + dest;
      if (!result.error.isEmpty()) {
        if (items.size() > 1)
          result.error = "Файлы не изменены. " +
                         QFileInfo(item.path).fileName() + "\n" + result.error;
        return result;
      }
      if (!dest.isEmpty())
        planned.insert(dest);
    }
    QElapsedTimer timer;
    timer.start();
    for (int i = 0; i < items.size(); ++i) {
      const auto &item = items.at(i);
      QString dest;
      result.error =
          item.run(action, folder,
                   action == "rename" ? nextName(name, i) : QString(), dest);
      if (!result.error.isEmpty()) {
        if (items.size() > 1)
          result.error = QString("Выполнено %1 из %2. Остановка на файле %3\n")
                             .arg(i)
                             .arg(items.size())
                             .arg(QFileInfo(item.path).fileName()) +
                         result.error;
        break;
      }
      result.completed.append({item.path, dest});
      if (timer.elapsed() > 120) {
        progress(i + 1);
        timer.restart();
      }
    }
    return result;
  }
};
