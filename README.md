# Kadrilux

**Kadrilux is a free, open-source alternative to XnView for browsing and organizing local images.** Open a folder, scan thumbnails, check EXIF data and inspect pixels at 100%. Your files stay on your computer. Kadrilux is an independent project licensed under GPL-3.0-or-later.

[**Download 0.5.1 Preview**](https://github.com/sundagy/Kadrilux/releases/tag/v0.5.1-preview.1) · [Руководство на русском](docs/ru.md)

| Platform | Download | Getting started |
| --- | --- | --- |
| Windows x64 | [ZIP](https://github.com/sundagy/Kadrilux/releases/download/v0.5.1-preview.1/Kadrilux-0.5.1-Windows-x64.zip) | Extract all files and run `kadrilux.exe`. This preview is unsigned. |
| macOS 13+ · Apple Silicon and Intel | [Universal ZIP](https://github.com/sundagy/Kadrilux/releases/download/v0.5.1-preview.1/Kadrilux-0.5.1-macOS-Universal.zip) | Move `Kadrilux.app` to Applications. This preview has no Apple notarization. |
| Linux x86-64 · GNOME and KDE | [Flatpak](https://github.com/sundagy/Kadrilux/releases/download/v0.5.1-preview.1/Kadrilux-0.5.1-x86_64.flatpak) | Follow the [Flatpak instructions](https://github.com/sundagy/Kadrilux/releases/tag/v0.5.1-preview.1). Supports Wayland and X11. |
| CachyOS x86-64 | [tar.xz](https://github.com/sundagy/Kadrilux/releases/download/v0.5.1-preview.1/Kadrilux-0.5.1-Linux-x86_64-Qt6.12.tar.xz) | Run `bin/kadrilux` with system Qt 6.12 and Exiv2 0.28. |

**English and Russian** are built in. Kadrilux follows the system language by default and falls back to English. Choose **View → Language → English** or **Русский** to switch immediately. The choice is saved across launches. Press Esc to get back to the folder if you opened a single image.

![Thumbnail grid and right-hand preview](docs/gallery.png)

Choose a grid for visual browsing or a sortable table for large folders. Both keep the current selection and show the selected image on the right. Table mode skips thumbnails and neighbor preloading. The table still reads file properties and image dimensions.

- Browse files with the wheel, pan with the mouse, and zoom around the pointer with Ctrl + wheel. Manual zoom uses sharp pixels. Small images keep their original size by default.
- Inspect EXIF, play animated GIF and WebP files, or run a slideshow.
- Filter by format and sort by name, type, resolution, size or modification time.
- Select ranges, rename groups, copy, move or send files to the system trash. Try file operations on copies before using a development build with original photos.
- Image support depends on installed Qt image plugins. Rust handles common thumbnail formats. See the [extension list](desktop/formats.txt).

![Sortable detail view](docs/details.png)

## Build

The desktop UI uses Qt Quick and C++. A Rust worker generates thumbnails. The Windows and macOS builds are experimental.

Use a recent stable Rust compiler with Cargo, CMake 3.24+, a C++20 compiler, Qt 6.8+ with Quick, Quick Controls, QML, dialogs, SVG, image plugins and Linguist Tools, and Exiv2 0.28+. Use a single native architecture across all tools. QML files are embedded in the executable. Keep the worker next to it.

### Linux

On Arch Linux install the build dependencies with the package manager.

```sh
sudo pacman -S --needed base-devel cmake ninja rust qt6-base qt6-declarative qt6-tools qt6-svg qt6-imageformats exiv2
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel 4
./build/kadrilux ~/Pictures
```

The same executable supports X11 and Wayland. A standard desktop entry handles file manager launches. Installation does not change default associations. For a local install use `cmake --install build --prefix "$HOME/.local"` with `~/.local/bin` on your desktop session's PATH.

### Windows x64

Use Visual Studio 2022 or newer with the C++ desktop tools, Qt for MSVC x64, Rust MSVC and vcpkg. Run PowerShell with the Qt tools on PATH and CMAKE_PREFIX_PATH pointing to that Qt installation.

```powershell
vcpkg install exiv2:x64-windows
cmake -S . -B build -A x64 "-DCMAKE_TOOLCHAIN_FILE=$env:VCPKG_INSTALLATION_ROOT/scripts/buildsystems/vcpkg.cmake"
cmake --build build --config Release
windeployqt --release --qmldir ui build/Release/kadrilux.exe
python tests/smoke.py build/Release/kadrilux.exe
```

Keep the Qt plugins, QML modules and Exiv2 dependencies beside the two executables. The [build workflow](.github/workflows/build.yml) describes development packaging for each target.

### macOS

Install the Xcode command line tools and Rust, then use Homebrew.

```sh
brew install cmake qt exiv2
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="$(brew --prefix qt)"
cmake --build build --parallel 4
"$(brew --prefix qt)/bin/macdeployqt" build/Kadrilux.app -qmldir="$PWD/ui"
codesign --force --deep --sign - build/Kadrilux.app
python3 tests/smoke.py build/Kadrilux.app/Contents/MacOS/Kadrilux
```

The universal preview includes arm64 and x86_64. It is ad hoc signed for testing and has no Apple notarization. See the [universal build script](packaging/macos-universal.sh) for the release packaging steps.

## Translations

English is the source language. Use Qt Linguist to edit [the Russian catalog](i18n/kadrilux_ru.ts). After changing interface text, run the following command and translate new entries before building. CMake compiles the catalog and embeds it in the application.

```sh
lupdate ui -locations none -source-language en -target-language ru -ts i18n/kadrilux_ru.ts
```

## Tests

```sh
cargo test --release --locked
python3 tests/smoke.py build/kadrilux
bash tests/run-x11.sh build/kadrilux
```

The Linux UI suite uses Xvfb, xdotool, dbus-run-session, Noto Sans and Python with Pillow. It creates a new temporary profile for each test. Pixel checks assume 100% scaling. The language test switches between Russian and English, checks the table and properties panel, and restarts the viewer in a temporary profile. The smoke test opens a generated PNG in a directory with a Unicode name. Set `-DKADRILUX_PORTABLE_WATCH=ON` to exercise the Qt folder watcher on Linux.

## Local data

Thumbnails are cached locally with a soft limit of 512 MiB. Cached previews can outlive originals. The cache is under `$XDG_CACHE_HOME/kadrilux/thumbs-v1` (normally `~/.cache` as the base), `%LOCALAPPDATA%/kadrilux/thumbs-v1` or `~/Library/Caches/kadrilux/thumbs-v1`. Window settings, language and favorites are stored in the Kadrilux directory under Qt's generic state location. If external changes are missed, use F5. Linux uses inotify. Other platforms use Qt directory notifications and may miss in-place file changes.

## Distribution

[Flatpak and submission notes](packaging/README.md) · [License](LICENSE) · [Third-party components](THIRD_PARTY.md)

The project uses GPL-3.0-or-later. AppStream metadata is CC0-1.0.
