#pragma once
#include "gridorder.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QFileInfo>
#include <QImageReader>
#include <QLocale>
#include <QVariant>
#include <exiv2/exiv2.hpp>

namespace Metadata {
inline QString timestamp(const QDateTime &dt, const QLocale &locale) {
  return dt.toString(locale.language() == QLocale::Russian
                         ? "dd.MM.yyyy  HH:mm:ss"
                         : "yyyy-MM-dd  HH:mm:ss");
}

inline QVariantMap tableRow(const QString &path, const QLocale &locale) {
  const QFileInfo file(path);
  QVariantMap result{{"format", GridOrder::format(encodePath(path))}};
  if (file.isSymLink() || !file.isFile())
    return result;
  result.insert("bytes",
                locale.formattedDataSize(file.size(), 1,
                                         QLocale::DataSizeTraditionalFormat));
  result.insert("exact", QCoreApplication::translate("Metadata", "%1 B")
                             .arg(locale.toString(file.size())));
  result.insert("modified", timestamp(file.lastModified(), locale));
  const auto size = QImageReader(path).size();
  if (!size.isEmpty())
    result.insert("pixels",
                  QString("%1 × %2").arg(size.width()).arg(size.height()));
  return result;
}

inline QVariantList read(const QString &path, QImageReader &reader, int frames,
                         const QLocale &locale) {
  QVariantList rows;
  auto add = [&](const QString &title, const QString &value) {
    rows.append(QVariantMap{{"label", title}, {"value", value}});
  };
  const QFileInfo file(path);
  add(QCoreApplication::translate("Metadata", "File name"), file.fileName());
  const auto format = QString::fromLatin1(reader.format()).toUpper();
  if (!format.isEmpty())
    add(QCoreApplication::translate("Metadata", "Format"), format);
  const auto size = reader.size();
  if (size.isValid())
    add(QCoreApplication::translate("Metadata", "Dimensions"),
        QCoreApplication::translate("Metadata", "%1 × %2 px")
            .arg(size.width())
            .arg(size.height()));
  if (frames > 1)
    add(QCoreApplication::translate("Metadata", "Frames"),
        QString::number(frames));
  add(QCoreApplication::translate("Metadata", "File size"),
      locale.formattedDataSize(file.size(), 1,
                               QLocale::DataSizeTraditionalFormat));
  add(QCoreApplication::translate("Metadata", "Modified"),
      timestamp(file.lastModified(), locale));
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
          value = QCoreApplication::translate("Metadata", "%1 mm")
                      .arg(value.chopped(3));
        if (value.endsWith(" s"))
          value = QCoreApplication::translate("Metadata", "%1 s")
                      .arg(value.chopped(2));
        if (!value.isEmpty())
          add(label, value);
      };
      const auto when = tag("Exif.Photo.DateTimeOriginal");
      if (!when.isEmpty()) {
        const auto dt = QDateTime::fromString(when, "yyyy:MM:dd HH:mm:ss");
        add(QCoreApplication::translate("Metadata", "Date taken"),
            dt.isValid() ? timestamp(dt, locale) : when);
      }
      auto make = tag("Exif.Image.Make");
      auto model = tag("Exif.Image.Model");
      if (!make.isEmpty() && !model.startsWith(make, Qt::CaseInsensitive))
        model = (make + " " + model).trimmed();
      if (!model.isEmpty())
        add(QCoreApplication::translate("Metadata", "Camera"), model);
      field(QCoreApplication::translate("Metadata", "Lens"),
            "Exif.Photo.LensModel");
      field(QCoreApplication::translate("Metadata", "Focal length"),
            "Exif.Photo.FocalLength");
      field(QCoreApplication::translate("Metadata", "Aperture"),
            "Exif.Photo.FNumber");
      field(QCoreApplication::translate("Metadata", "Shutter speed"),
            "Exif.Photo.ExposureTime");
      field("ISO", "Exif.Photo.ISOSpeedRatings");
      field(QCoreApplication::translate("Metadata", "Exposure compensation"),
            "Exif.Photo.ExposureBiasValue");
      field(QCoreApplication::translate("Metadata", "Artist"),
            "Exif.Image.Artist");
      field(QCoreApplication::translate("Metadata", "Software"),
            "Exif.Image.Software");
    }
  } catch (const std::exception &) {
    // The metadata library covers only a subset of Qt's image formats.
  }
  if (rows.size() == start)
    add("", QCoreApplication::translate("Metadata", "No EXIF data available"));
  return rows;
}
} // namespace Metadata
