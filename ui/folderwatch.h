#pragma once
#include <QByteArray>
#include <QHash>
#include <QSet>
#include <QSocketNotifier>
#include <QTimer>
#if defined(Q_OS_LINUX) && !defined(KADRILUX_PORTABLE_WATCH)
#include <sys/inotify.h>
#include <unistd.h>

// One Linux watch covers the entire directory, including writes that leave
// both the file size and modification time unchanged.
class FolderWatch {
  int fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
  int watch = -1;
  QSocketNotifier events{QSocketNotifier::Read};
  QHash<uint, QByteArray> moves;
  QByteArray prefix;
  void readEvents() {
    alignas(inotify_event) char buffer[16384];
    ssize_t bytes;
    while ((bytes = ::read(fd, buffer, sizeof buffer)) > 0) {
      for (ssize_t pos = 0; pos < bytes;) {
        const auto *event =
            reinterpret_cast<const inotify_event *>(buffer + pos);
        pos += sizeof(inotify_event) + event->len;
        if (event->mask & IN_Q_OVERFLOW)
          overflow = true;
        if (event->wd != watch || event->mask & (IN_ISDIR | IN_IGNORED))
          continue;
        if (!event->len) {
          overflow = true;
          continue;
        }
        const auto path = prefix + event->name;
        if (event->mask & IN_MOVED_FROM)
          moves.insert(event->cookie, path);
        if (event->mask & IN_MOVED_TO) {
          const auto old = moves.take(event->cookie);
          if (!old.isEmpty())
            renamed.insert(old, path);
        }
        dirty.insert(path);
      }
    }
    if (!dirty.isEmpty() || overflow) {
      if (!timer.isActive())
        deadline.start();
      timer.start();
    }
  }

public:
  QSet<QByteArray> dirty;
  QHash<QByteArray, QByteArray> renamed;
  QTimer timer, deadline;
  bool overflow = false;
  FolderWatch() {
    timer.setSingleShot(true);
    timer.setInterval(140);
    deadline.setSingleShot(true);
    deadline.setInterval(700);
    if (fd >= 0) {
      events.setSocket(fd);
      QObject::connect(&events, &QSocketNotifier::activated,
                       [this] { readEvents(); });
      events.setEnabled(true);
    }
  }
  ~FolderWatch() {
    events.setEnabled(false);
    if (fd >= 0)
      ::close(fd);
  }
  void clear() {
    deadline.stop();
    timer.stop();
    dirty.clear();
    renamed.clear();
    moves.clear();
    overflow = false;
  }
  bool open(const QByteArray &dir) {
    clear();
    if (watch >= 0)
      inotify_rm_watch(fd, watch);
    prefix = dir.endsWith('/') ? dir : dir + '/';
    watch = inotify_add_watch(fd, dir.constData(),
                              IN_CREATE | IN_CLOSE_WRITE | IN_DELETE |
                                  IN_MOVED_FROM | IN_MOVED_TO | IN_DELETE_SELF |
                                  IN_MOVE_SELF);
    return watch >= 0;
  }
};
#else
#include "fileidentity.h"
#include <QFileSystemWatcher>

// Qt reports changed directories without a list of individual edits.
// Debounce events, then rebuild the listing and restore the selection by path.
class FolderWatch {
  QFileSystemWatcher watcher;

public:
  QSet<QByteArray> dirty;
  QHash<QByteArray, QByteArray> renamed;
  QTimer timer, deadline;
  bool overflow = false;
  FolderWatch() {
    timer.setSingleShot(true);
    timer.setInterval(140);
    deadline.setSingleShot(true);
    deadline.setInterval(700);
    QObject::connect(&watcher, &QFileSystemWatcher::directoryChanged, &timer,
                     [this] {
                       overflow = true;
                       if (!timer.isActive())
                         deadline.start();
                       timer.start();
                     });
  }
  void clear() {
    timer.stop();
    deadline.stop();
    dirty.clear();
    renamed.clear();
    overflow = false;
  }
  bool open(const QByteArray &dir) {
    clear();
    const auto paths = watcher.directories();
    if (paths.contains(decodePath(dir)))
      return true;
    if (!paths.isEmpty())
      watcher.removePaths(paths);
    return watcher.addPath(decodePath(dir));
  }
};
#endif
