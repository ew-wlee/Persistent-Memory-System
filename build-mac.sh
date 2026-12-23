#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -sm) == "Darwin arm64" ]] || { echo "Apple Silicon required"; exit 1; }
mkdir -p .deps
while read -r hash name url; do
    case "$name" in cmake.zip|llvm.zip|ninja.zip|ort.zip) continue;; esac
    file=".deps/$name"
    if [[ ! -f "$file" ]]; then
        curl -fsSL --retry 2 "$url" -o "$file.part"
        mv "$file.part" "$file"
    fi
    printf '%s  %s\n' "$(echo "$hash" | tr A-F a-f)" "$file" | shasum -a 256 -c -
    case "$name" in
        *.zip) unzip -oq "$file" -d .deps ;;
        *.tgz) tar xzf "$file" -C .deps ;;
    esac
done < dependencies.lock
cmake -S . -B build-mac -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PWD/build-mac/PMS"
cmake --build build-mac --parallel 3
cmake --install build-mac
cd build-mac
# Make the runtime relocatable and restore ad hoc signatures after rewriting load commands.
cd PMS
lib=libonnxruntime.1.21.0.dylib
install_name_tool -id "@loader_path/$lib" "$lib"
codesign --force --sign - "$lib"
for exe in pms pms-mcp pms-connect; do
    old=$(otool -L "$exe" | awk '/libonnxruntime.*dylib/ {print $1}')
    install_name_tool -change "$old" "@loader_path/$lib" "$exe"
    codesign --force --sign - "$exe"
done
./pms --help
cd ..
tar -czf PMS-1.0.0-macos-arm64.tar.gz PMS
shasum -a 256 PMS-1.0.0-macos-arm64.tar.gz > PMS-1.0.0-macos-arm64.tar.gz.sha256
