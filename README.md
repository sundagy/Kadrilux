# Kadrilux

A local image viewer with a Rust thumbnail worker and a Qt Quick desktop interface. The interface is currently in Russian. [Руководство на русском](docs/ru.md)

**[Download the Linux x86-64 preview](https://github.com/sundagy/Kadrilux/releases/tag/v0.5.0-preview.1)** · Standalone Flatpak, installation instructions and SHA-256 checksums. Windows and macOS builds are experimental.

![Thumbnail grid and right-hand preview](docs/gallery.png)

Choose a grid for visual browsing or a sortable table for large folders. Both keep the current selection and show the selected image on the right. Table mode skips thumbnails and neighbor preloading. The table still reads file properties and image dimensions.

- Browse files with the wheel, pan with the mouse, and zoom around the pointer with Ctrl + wheel. Manual zoom uses sharp pixels. Small images keep their original size by default.
- Inspect EXIF, play animated GIF and WebP files, or run a slideshow.
- Filter by format and sort by name, type, resolution, size or modification time.
- Select ranges, rename groups, copy, move or send files to the system trash. Try file operations on copies before using a development build with original photos.
- Image support depends on installed Qt image plugins. Rust handles common thumbnail formats. See the [extension list](desktop/formats.txt).

![Sortable detail view](docs/details.png)

## Build

Use a recent stable Rust compiler with Cargo, CMake 3.24+, a C++20 compiler, Qt 6.8+ with Quick, Quick Controls, QML, dialogs, SVG and image plugins, and Exiv2 0.28+. Use a single native architecture across all tools. QML files are embedded in the executable. Keep the worker next to it.

### Linux

On Arch Linux install the build dependencies with the package manager.

```sh
sudo pacman -S --needed base-devel cmake ninja rust qt6-base qt6-declarative qt6-svg qt6-imageformats exiv2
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

### macOS on Apple silicon

Install the Xcode command line tools and Rust, then use Homebrew.

```sh
brew install cmake qt exiv2
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="$(brew --prefix qt)"
cmake --build build --parallel 4
"$(brew --prefix qt)/bin/macdeployqt" build/Kadrilux.app -qmldir="$PWD/ui"
codesign --force --deep --sign - build/Kadrilux.app
python3 tests/smoke.py build/Kadrilux.app/Contents/MacOS/Kadrilux
```

The local signature is for development. Native macOS testing and distribution signing are pending.

## Tests

```sh
cargo test --release --locked
python3 tests/smoke.py build/kadrilux
bash tests/run-x11.sh build/kadrilux
```

The Linux UI suite uses Xvfb, xdotool, dbus-run-session, Noto Sans and Python with Pillow. It creates a new temporary profile for each test. Pixel checks assume 100% scaling. The smoke test opens a generated PNG in a directory with a Unicode name. Set `-DKADRILUX_PORTABLE_WATCH=ON` to exercise the Qt folder watcher on Linux.

## Local data

Thumbnails are cached locally with a soft limit of 512 MiB. Cached previews can outlive originals. The cache is under `$XDG_CACHE_HOME/kadrilux/thumbs-v1` (normally `~/.cache` as the base), `%LOCALAPPDATA%/kadrilux/thumbs-v1` or `~/Library/Caches/kadrilux/thumbs-v1`. Window settings and favorites are stored in the Kadrilux directory under Qt's generic state location. If external changes are missed, use F5. Linux uses inotify. Other platforms use Qt directory notifications and may miss in-place file changes.

## Distribution

[Flatpak and submission notes](packaging/README.md) · [License](LICENSE) · [Third-party components](THIRD_PARTY.md)

The project uses GPL-3.0-or-later. AppStream metadata is CC0-1.0.
