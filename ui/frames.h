#pragma once
#include "fileidentity.h"
#include <QCache>
#include <QFile>
#include <QImageReader>
#include <QMutex>
#include <QQuickImageProvider>
#include <QThread>
#include <QThreadPool>
#include <atomic>

// All requests from the single preview pane share one generation. Check it
// between reads as well as before entering/after leaving a system decoder.
class FrameFile final : public QFile {
  const std::atomic<quint64> &latest;
  quint64 generation;

public:
  FrameFile(const QString &path, const std::atomic<quint64> &latest,
            quint64 generation)
      : QFile(path), latest(latest), generation(generation) {}
  bool stale() const { return latest.load() != generation; }

protected:
  qint64 readData(char *data, qint64 length) override {
    if (stale())
      return -1;
    return QFile::readData(data, length);
  }
};

class FrameProvider final : public QQuickImageProvider {
  std::atomic<quint64> latest{0};
  std::atomic<int> skipped{0}, warmed{0}, reused{0};
  QMutex lock;
  QCache<QByteArray, QImage> cache{32 << 20};
  QThreadPool pool;

  static QByteArray keyFor(QFile &file, int width) {
    const auto id = FileIdentity::opened(file);
    if (!id)
      return {};
    QByteArray key = QByteArray::number(width) + ':' +
                     QByteArray::number(id->volume) + ':' +
                     QByteArray::number(id->index);
    for (auto v : {id->size, id->changed, id->modified})
      key += ':' + QByteArray::number(v);
    return key;
  }

  QImage decode(const QString &path, int limit, quint64 generation, bool warm) {
    FrameFile file(path, latest, generation);
    if (file.stale() || !file.open(QIODevice::ReadOnly))
      return {};
    const auto key = keyFor(file, limit);
    {
      QMutexLocker guard(&lock);
      if (const auto *cached = cache.object(key)) {
        if (!warm)
          ++reused;
        return *cached;
      }
    }
    QImageReader reader(&file);
    reader.setAutoTransform(true);
    if (limit > 0) {
      const auto original = reader.size();
      const bool rotated = reader.transformation().testFlag(
          QImageIOHandler::TransformationRotate90);
      const int width = rotated ? original.height() : original.width();
      if (warm && (!original.isValid() ||
                   qint64(original.width()) * original.height() > 32000000))
        return {};
      QSize output = original;
      if (original.isValid() && width > limit) {
        output = (original * (qreal(limit) / width)).expandedTo(QSize(1, 1));
        reader.setScaledSize(output);
      }
      if (warm && qint64(output.width()) * output.height() > 4000000)
        return {};
    }
    if (file.stale())
      return {};
    auto image = reader.read();
    if (file.stale()) {
      ++skipped;
      return {};
    }
    if (warm && !image.isNull() && image.sizeInBytes() <= (16 << 20) &&
        !key.isEmpty() && key == keyFor(file, limit)) {
      QMutexLocker guard(&lock);
      cache.insert(key, new QImage(image), image.sizeInBytes());
      ++warmed;
    }
    return image;
  }

public:
  FrameProvider() : QQuickImageProvider(QQuickImageProvider::Image) {
    pool.setMaxThreadCount(1);
    pool.setThreadPriority(QThread::LowPriority);
  }
  ~FrameProvider() override {
    invalidate();
    pool.waitForDone();
    if (qEnvironmentVariableIsSet("RV_STATS"))
      fprintf(stderr, "frames warmed=%d reused=%d interrupted=%d\n",
              warmed.load(), reused.load(), skipped.load());
  }
  quint64 invalidate() {
    auto id = ++latest;
    pool.clear();
    return id;
  }
  void preload(const QStringList &paths, int width) {
    if (width <= 0 || paths.isEmpty())
      return;
    const auto id = latest.load();
    pool.clear();
    pool.start([this, paths, width, id] {
      for (const auto &path : paths) {
        if (id != latest.load())
          return;
        decode(path, width, id, true);
      }
    });
  }
  QImage requestImage(const QString &id, QSize *size, const QSize &) override {
    const auto fields = id.split('/');
    if (fields.size() != 3)
      return {};
    auto image =
        decode(QString::fromUtf8(QByteArray::fromHex(fields[2].toLatin1())),
               fields[1].toInt(), fields[0].toULongLong(), false);
    if (size)
      *size = image.size();
    return image;
  }
};
