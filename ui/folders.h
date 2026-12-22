#pragma once
#include "fileidentity.h"
#include <QFileSystemModel>
#include <QSettings>
#include <QStandardPaths>

// QFileSystemModel loads expanded directories asynchronously. Only show names.
class FolderTree final : public QFileSystemModel {
public:
  explicit FolderTree(QObject *owner) : QFileSystemModel(owner) {
    setReadOnly(true);
    setOption(DontUseCustomDirectoryIcons);
    setFilter(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
    setRootPath(QDir::rootPath());
    sort(0);
  }
  int columnCount(const QModelIndex & = {}) const override { return 1; }
};

class FolderHistory {
  struct Visit {
    QByteArray path, focus;
  };
  QList<Visit> visits;
  int current = -1;

public:
  int pending = -1;
  bool valid(int i) const { return i >= 0 && i < visits.size(); }
  int position() const { return current; }
  QStringList paths() const {
    QStringList result;
    for (const auto &visit : visits)
      result.append(decodePath(visit.path));
    return result;
  }
  QByteArray path(int i) const { return visits.at(i).path; }
  QByteArray focus(int i) const { return visits.at(i).focus; }

  // Commit only once the Rust backend has opened the folder successfully.
  void opened(const QByteArray &path, const QByteArray &previousFocus) {
    if (valid(current))
      visits[current].focus = previousFocus;
    if (valid(pending) && visits.at(pending).path == path)
      current = pending;
    else if (!valid(current) || visits.at(current).path != path) {
      visits.resize(current + 1);
      visits.append({path, {}});
      if (visits.size() > 100)
        visits.removeFirst();
      current = visits.size() - 1;
    }
    pending = -1;
  }
};

class Favorites {
  QSettings store{
      QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) +
          "/Kadrilux/folders.ini",
      QSettings::IniFormat};

public:
  QStringList paths() const { return store.value("favorites").toStringList(); }
  bool refresh() {
    const auto old = paths();
    store.sync();
    return old != paths();
  }
  bool set(const QString &path, bool add) {
    store.sync();
    auto list = paths();
    list.removeAll(path);
    if (add)
      list.append(path);
    store.setValue("favorites", list);
    store.sync();
    return store.status() == QSettings::NoError;
  }
};
