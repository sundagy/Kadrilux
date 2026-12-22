#!/bin/bash
# Run from the release checkout on macOS with a universal Qt 6.11.3 SDK.
set -euo pipefail
export MACOSX_DEPLOYMENT_TARGET=13.0
export CMAKE_BUILD_PARALLEL_LEVEL=3
arches='x86_64;arm64'
rustup target add aarch64-apple-darwin x86_64-apple-darwin
curl -fsSL --retry 3 https://github.com/Exiv2/exiv2/archive/refs/tags/v0.28.9.tar.gz -o exiv2.tar.gz
echo '700b76b97695b2fab4ef8c79619c68ae57d09e0c130724791cafbd39e0eb4aef  exiv2.tar.gz' | shasum -a 256 -c -
tar xf exiv2.tar.gz
cmake -S exiv2-0.28.9 -B exiv-build -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="$arches" -DCMAKE_INSTALL_PREFIX="$PWD/deps" \
  -DBUILD_SHARED_LIBS=ON -DEXIV2_BUILD_SAMPLES=OFF -DEXIV2_BUILD_EXIV2_COMMAND=OFF \
  -DEXIV2_ENABLE_NLS=OFF -DEXIV2_ENABLE_INIH=OFF -DEXIV2_ENABLE_BROTLI=OFF \
  -DEXIV2_ENABLE_XMP=OFF -DEXIV2_ENABLE_WEBREADY=OFF
cmake --build exiv-build
cmake --install exiv-build
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$arches" \
  -DCMAKE_PREFIX_PATH="$QT_ROOT_DIR;$PWD/deps" -Dexiv2_DIR="$PWD/deps/lib/cmake/exiv2"
cmake --build build
app=build/Kadrilux.app
bin="$app/Contents/MacOS"
resources="$app/Contents/Resources"
mkdir -p "$resources/exiv2" "$app/Contents/Frameworks"
cp LICENSE THIRD_PARTY.md RUST-NOTICES.txt "$resources/"
cp exiv2-0.28.9/{COPYING,LICENSE.txt} "$resources/exiv2/"
if [[ $(uname -m) == arm64 ]]; then other=x86_64; else other=aarch64; fi
cargo build --locked --release -p kadrilux-worker --target "$other-apple-darwin"
lipo -create build/cargo/release/kadrilux-worker \
  "target/$other-apple-darwin/release/kadrilux-worker" -output "$bin/kadrilux-worker"
"$QT_ROOT_DIR/bin/macdeployqt" "$app" -qmldir="$PWD/ui" -libpath="$PWD/deps/lib" -no-strip -no-codesign
# Qt Quick pulls in QtSql. Its optional drivers require external database clients.
if [[ -d "$app/Contents/PlugIns/sqldrivers" ]]; then
  mv "$app/Contents/PlugIns/sqldrivers" build/unused-sqldrivers
fi
frameworks="$app/Contents/Frameworks"
old=$(otool -L "$bin/Kadrilux" | awk '/libexiv2.*dylib/ {print $1; exit}')
test -n "$old"
lib=$(basename "$old")
if [[ ! -f "$frameworks/$lib" ]]; then
  cp -L "deps/lib/$lib" "$frameworks/$lib"
fi
dest="@executable_path/../Frameworks/$lib"
install_name_tool -id "$dest" "$frameworks/$lib"
if [[ "$old" != "$dest" ]]; then
  install_name_tool -change "$old" "$dest" "$bin/Kadrilux"
fi
otool -L "$bin/Kadrilux" "$bin/kadrilux-worker" "$frameworks/$lib"
# Skip QML, fonts, translations and other resources without starting a tool per file.
python3 - "$app/Contents" <<'PYTHON'
from pathlib import Path
import subprocess
import sys

count = 0
for path in Path(sys.argv[1]).rglob("*"):
    if path.is_symlink() or not path.is_file():
        continue
    with path.open("rb") as f:
        if f.read(4).hex() not in ("cafebabe", "cafebabf", "cffaedfe", "cefaedfe"):
            continue
    archs = subprocess.check_output(["lipo", "-archs", path], text=True).split()
    if not {"x86_64", "arm64"}.issubset(archs):
        sys.exit(f"Missing architecture in {path}: {archs}")
    for line in subprocess.check_output(["otool", "-arch", "all", "-L", path], text=True).splitlines():
        if line.startswith("\t/") and not line.startswith(("\t/System/", "\t/usr/lib/")):
            sys.exit(f"External dependency in {path}: {line}")
    count += 1
print(f"Verified both architectures in {count} binaries")
if count < 3:
    sys.exit("Incomplete application bundle")
PYTHON
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
unset QT_PLUGIN_PATH QML2_IMPORT_PATH DYLD_LIBRARY_PATH DYLD_FRAMEWORK_PATH
python3 tests/smoke.py "$bin/Kadrilux"
ditto -c -k --keepParent "$app" Kadrilux-macOS-Universal.zip
