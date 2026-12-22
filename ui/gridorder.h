#pragma once
#include "fileidentity.h"
#include <QFile>
#include <QImageReader>
#include <QMap>
#include <QSet>
#include <QStringList>
#include <QVariant>
#include <limits>

// The complete folder is independent of the visible selection and row order.
struct GridOrder {
  enum Key { Name, Modified, Bytes, Pixels, Format };
  static bool needsValues(int key) { return key != Name && key != Format; }
  using Values = QHash<QByteArray, qint64>;
  static constexpr qint64 unknown = std::numeric_limits<qint64>::min();
  Key key = Name;
  bool descending = false;
  QStringList filter;
  QSet<QByteArray> source;
  QMap<QString, int> counts;
  Values values;
  QHash<QByteArray, int> rows;

  static QString format(const QByteArray &path) {
    auto ext = path.mid(path.lastIndexOf('.') + 1).toUpper();
    if (ext == "JPG" || ext == "JPE")
      ext = "JPEG";
    if (ext == "TIF")
      ext = "TIFF";
    return QString::fromLatin1(ext);
  }
  void add(const QByteArray &path) {
    source.insert(path);
    ++counts[format(path)];
  }
  void remove(const QByteArray &path) {
    source.remove(path);
    const auto ext = format(path);
    if (--counts[ext] == 0)
      counts.remove(ext);
  }
  void reset(const QList<QByteArray> &paths) {
    values.clear();
    source.clear();
    source.reserve(paths.size());
    counts.clear();
    for (const auto &path : paths)
      add(path);
  }
  QVariantList formats() const {
    // Keep an active format visible even after its last file disappears.
    auto choices = counts;
    for (const auto &ext : filter)
      if (!choices.contains(ext))
        choices.insert(ext, 0);
    QVariantList result;
    for (auto it = choices.cbegin(); it != choices.cend(); ++it)
      result.append(QVariantMap{{"label", it.key()}, {"total", it.value()}});
    return result;
  }
  static qint64 read(const QByteArray &path, Key key) {
    const auto stamp = FileIdentity::at(path);
    if (!stamp)
      return unknown;
    if (key == Bytes)
      return stamp->size;
    if (key == Modified)
      return stamp->modified;
    QImageReader reader(decodePath(path));
    const auto size = reader.size();
    return size.isEmpty() ? unknown : qint64(size.width()) * size.height();
  }
  bool custom() const { return key != Name || descending || !filter.isEmpty(); }
  QList<QByteArray> visible() const {
    QList<QByteArray> paths;
    paths.reserve(source.size());
    for (const auto &path : source)
      if (filter.isEmpty() || filter.contains(format(path)))
        paths.append(path);
    std::sort(paths.begin(), paths.end(),
              [this](const QByteArray &a, const QByteArray &b) {
                if (key == Name)
                  return descending ? b < a : a < b;
                if (key == Format) {
                  const auto cmp = format(a).compare(format(b));
                  return cmp == 0 ? a < b : (descending ? cmp > 0 : cmp < 0);
                }
                const auto x = values.value(a, unknown),
                           y = values.value(b, unknown);
                if (x == y)
                  return a < b;
                if (x == unknown || y == unknown)
                  return y == unknown;
                return descending ? x > y : x < y;
              });
    return paths;
  }
  void index(const QList<QByteArray> &paths) {
    rows.clear();
    if (key == Name && !descending)
      return;
    rows.reserve(paths.size());
    for (int i = 0; i < paths.size(); ++i)
      rows.insert(paths.at(i), i);
  }
};
