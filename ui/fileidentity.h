#pragma once
#include <QFile>
#include <optional>
#ifdef Q_OS_WIN
#include <io.h>
#include <qt_windows.h>
#else
#include <sys/stat.h>
#endif

// The worker protocol uses UTF-8 rather than the Windows ANSI code page.
// QFile converts between composed and decomposed names on macOS.
inline QByteArray encodePath(const QString &path) {
#ifdef Q_OS_WIN
  return path.toUtf8();
#else
  return QFile::encodeName(path);
#endif
}
inline QString decodePath(const QByteArray &path) {
#ifdef Q_OS_WIN
  return QString::fromUtf8(path);
#else
  return QFile::decodeName(path);
#endif
}

struct FileIdentity {
  quint64 volume, index;
  qint64 size, modified, changed;
  bool operator==(const FileIdentity &) const = default;
#ifdef Q_OS_WIN
  static std::optional<FileIdentity> inspect(HANDLE handle) {
    BY_HANDLE_FILE_INFORMATION info{};
    FILE_BASIC_INFO basic{};
    if (!GetFileInformationByHandle(handle, &info) ||
        (info.dwFileAttributes &
         (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
        !GetFileInformationByHandleEx(handle, FileBasicInfo, &basic,
                                      sizeof basic))
      return {};
    return FileIdentity{
        info.dwVolumeSerialNumber,
        (quint64(info.nFileIndexHigh) << 32) | info.nFileIndexLow,
        qint64((quint64(info.nFileSizeHigh) << 32) | info.nFileSizeLow),
        basic.LastWriteTime.QuadPart, basic.ChangeTime.QuadPart};
  }
  static std::optional<FileIdentity> at(const QByteArray &raw) {
    const auto path = decodePath(raw);
    const auto handle = CreateFileW(
        reinterpret_cast<LPCWSTR>(path.utf16()), FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (handle == INVALID_HANDLE_VALUE)
      return {};
    auto result = inspect(handle);
    CloseHandle(handle);
    return result;
  }
  static std::optional<FileIdentity> opened(QFile &file) {
    return inspect(reinterpret_cast<HANDLE>(_get_osfhandle(file.handle())));
  }
#else
  static std::optional<FileIdentity> inspect(const struct stat &s) {
    if (!S_ISREG(s.st_mode))
      return {};
    auto nanos = [](const timespec &t) {
      return qint64(t.tv_sec) * 1000000000LL + t.tv_nsec;
    };
#ifdef Q_OS_MACOS
    const auto modified = nanos(s.st_mtimespec),
               changed = nanos(s.st_ctimespec);
#else
    const auto modified = nanos(s.st_mtim), changed = nanos(s.st_ctim);
#endif
    return FileIdentity{quint64(s.st_dev), quint64(s.st_ino), s.st_size,
                        modified, changed};
  }
  static std::optional<FileIdentity> at(const QByteArray &raw) {
    struct stat s{};
    if (::lstat(raw.constData(), &s))
      return {};
    return inspect(s);
  }
  static std::optional<FileIdentity> opened(QFile &file) {
    struct stat s{};
    if (::fstat(file.handle(), &s))
      return {};
    return inspect(s);
  }
#endif
};
