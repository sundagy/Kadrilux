#pragma once
#include "gridorder.h"
#include <QDateTime>
#include <QFileInfo>
#include <QImageReader>
#include <QLocale>
#include <QVariant>
#include <exiv2/exiv2.hpp>

namespace Metadata {
inline QVariantMap tableRow(const QString &path) {
  const QFileInfo file(path);
  const QLocale locale(QLocale::Russian);
  QVariantMap result{{"format", GridOrder::format(encodePath(path))}};
  if (file.isSymLink() || !file.isFile())
    return result;
  result.insert("bytes",
                locale.formattedDataSize(file.size(), 1,
                                         QLocale::DataSizeTraditionalFormat));
  result.insert("exact", locale.toString(file.size()) + " Б");
  result.insert("modified",
                file.lastModified().toString("dd.MM.yyyy  HH:mm:ss"));
  const auto size = QImageReader(path).size();
  if (!size.isEmpty())
    result.insert("pixels",
                  QString("%1 × %2").arg(size.width()).arg(size.height()));
  return result;
}

inline QVariantList read(const QString &path, QImageReader &reader,
                         int frames) {
  QVariantList rows;
  auto add = [&](const QString &title, const QString &value) {
    rows.append(QVariantMap{{"label", title}, {"value", value}});
  };
  const QFileInfo file(path);
  const QLocale locale(QLocale::Russian);
  add("Имя файла", file.fileName());
  const auto format = QString::fromLatin1(reader.format()).toUpper();
  if (!format.isEmpty())
    add("Формат", format);
  const auto size = reader.size();
  if (size.isValid())
    add("Размеры",
        QString("%1 × %2 пикс.").arg(size.width()).arg(size.height()));
  if (frames > 1)
    add("Кадров", QString::number(frames));
  add("Размер файла", locale.formattedDataSize(
                          file.size(), 1, QLocale::DataSizeTraditionalFormat));
  add("Изменён", file.lastModified().toString("dd.MM.yyyy  HH:mm:ss"));
  add("EXIF", {});
  const auto start = rows.size();
  try {
    auto image = Exiv2::ImageFactory::open(encodePath(path).toStdString());
    if (image) {
      image->readMetadata();
      const auto &exif = image->exifData();
      auto tag = [&](const char *name) {
        try {
          const auto it = exif.findKey(Exiv2::ExifKey(name));
          if (it != exif.end() && it->size() <= 4096)
            return QString::fromStdString(it->print(&exif))
                .simplified()
                .left(512);
        } catch (const Exiv2::Error &) {
        }
        return QString();
      };
      auto field = [&](const QString &label, const char *name) {
        auto value = tag(name);
        if (value.endsWith(" mm"))
          value.replace(" mm", " мм");
        if (value.endsWith(" s"))
          value.replace(" s", " с");
        if (!value.isEmpty())
          add(label, value);
      };
      const auto when = tag("Exif.Photo.DateTimeOriginal");
      if (!when.isEmpty()) {
        const auto dt = QDateTime::fromString(when, "yyyy:MM:dd HH:mm:ss");
        add("Дата съёмки",
            dt.isValid() ? dt.toString("dd.MM.yyyy  HH:mm:ss") : when);
      }
      auto make = tag("Exif.Image.Make");
      auto model = tag("Exif.Image.Model");
      if (!make.isEmpty() && !model.startsWith(make, Qt::CaseInsensitive))
        model = (make + " " + model).trimmed();
      if (!model.isEmpty())
        add("Камера", model);
      field("Объектив", "Exif.Photo.LensModel");
      field("Фокусное расстояние", "Exif.Photo.FocalLength");
      field("Диафрагма", "Exif.Photo.FNumber");
      field("Выдержка", "Exif.Photo.ExposureTime");
      field("ISO", "Exif.Photo.ISOSpeedRatings");
      field("Экспокоррекция", "Exif.Photo.ExposureBiasValue");
      field("Автор", "Exif.Image.Artist");
      field("Программа", "Exif.Image.Software");
    }
  } catch (const std::exception &) {
    // The metadata library covers only a subset of Qt's image formats.
  }
  if (rows.size() == start)
    add("", "Нет доступных данных EXIF");
  return rows;
}
} // namespace Metadata
