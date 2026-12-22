#pragma once
#include "fileidentity.h"
#include <QCoreApplication>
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
        return QCoreApplication::translate(
            "FileOps", "Enter a file name without a path or a leading dot.");
      destination = original.dir().filePath(name);
    } else if (action == "copy" || action == "move") {
      if (!folder.isLocalFile() || !QFileInfo(folder.toLocalFile()).isDir())
        return QCoreApplication::translate(
            "FileOps", "Choose an accessible local folder.");
      destination = QDir(folder.toLocalFile()).filePath(original.fileName());
      if (destination == path)
        return QCoreApplication::translate(
            "FileOps", "The destination is the source folder.");
    } else if (action != "trash") {
      return QCoreApplication::translate("FileOps", "Unknown operation.");
    }

    if (!destination.isEmpty() && destination != path) {
      QFileInfo target(destination);
      if (target.exists() || target.isSymLink())
        return QCoreApplication::translate("FileOps",
                                           "That name is already in use. "
                                           "Choose another name or folder.\n") +
               destination;
    }
    if (!unchanged())
      return QCoreApplication::translate(
          "FileOps",
          "The file changed or is no longer available. Select it again.");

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
        return QCoreApplication::translate(
            "FileOps", "Could not open the trash data folder.");
      if (!source.moveToTrash())
        return QCoreApplication::translate(
                   "FileOps", "Could not move the file to the trash.\n") +
               source.errorString();
    } else if (action == "copy") {
      if (!source.copy(destination))
        return QCoreApplication::translate("FileOps",
                                           "Could not copy the file.\n") +
               source.errorString();
    } else if (!source.rename(destination)) {
      return QCoreApplication::translate(
                 "FileOps", "Could not rename or move the file.\n") +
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
        result.error =
            QCoreApplication::translate(
                "FileOps", "Multiple files would have the same name.\n") +
            dest;
      if (!result.error.isEmpty()) {
        if (items.size() > 1)
          result.error = QCoreApplication::translate(
                             "FileOps", "No files were changed. ") +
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
          result.error = QCoreApplication::translate(
                             "FileOps", "Completed %1 of %2. Stopped at %3\n")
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
