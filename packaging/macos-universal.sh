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
for arch in aarch64 x86_64; do
  cargo build --locked --release -p kadrilux-worker --target "$arch-apple-darwin"
done
lipo -create target/{aarch64,x86_64}-apple-darwin/release/kadrilux-worker -output "$bin/kadrilux-worker"
"$QT_ROOT_DIR/bin/macdeployqt" "$app" -qmldir="$PWD/ui" -libpath="$PWD/deps/lib" -always-overwrite
for exe in "$bin/Kadrilux" "$bin/kadrilux-worker"; do
  lipo -verify_arch x86_64 arm64 "$exe"
  otool -L "$exe"
done
find "$app/Contents/Frameworks" -iname '*exiv2*' | grep -q .
while IFS= read -r -d '' f; do
  if file -b "$f" | grep -q 'Mach-O'; then
    lipo -verify_arch x86_64 arm64 "$f"
    if otool -L "$f" | tail -n +2 | grep -E '^[[:space:]]+/(Users/|opt/|usr/local/|private/|Volumes/)'; then
      echo "External dependency in $f"
      exit 1
    fi
  fi
done < <(find "$app/Contents" -type f -print0)
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
unset QT_PLUGIN_PATH QML2_IMPORT_PATH DYLD_LIBRARY_PATH DYLD_FRAMEWORK_PATH
python3 tests/smoke.py "$bin/Kadrilux"
ditto -c -k --keepParent "$app" Kadrilux-macOS-Universal.zip
