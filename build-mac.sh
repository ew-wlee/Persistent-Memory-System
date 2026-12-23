#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin ]] || { echo "macOS required"; exit 1; }
host=$(uname -m)
mkdir -p .deps
while read -r hash name url; do
    case "$name" in cmake.zip|llvm.zip|ninja.zip|ort.zip) continue;; esac
    if [[ "$name" == ort-mac-intel.tgz && "$host" != x86_64 ]]; then continue; fi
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
# The distribution always targets Apple Silicon. Intel hosts also build
# the same sources natively for the local integration exercise only.
build_target() (
    arch=$1
    tree=$2
    cmake -S . -B "$tree/obj" -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PWD/$tree/PMS"
    cmake --build "$tree/obj" --parallel 3
    cmake --install "$tree/obj"
    cd "$tree/PMS"
    lib=libonnxruntime.1.21.0.dylib
    install_name_tool -id "@loader_path/$lib" "$lib"
    codesign --force --sign - "$lib"
    for exe in pms pms-mcp pms-connect; do
        old=$(otool -L "$exe" | awk '/libonnxruntime.*dylib/ {print $1}')
        install_name_tool -change "$old" "@loader_path/$lib" "$exe"
        codesign --force --sign - "$exe"
        otool -L "$exe" | grep -F "@loader_path/$lib"
    done
    for file in "$lib" pms pms-mcp pms-connect; do
        lipo "$file" -verify_arch "$arch"
        codesign --verify --strict "$file"
    done
    if [[ "$arch" == "$host" ]]; then ./pms --help; fi
)
build_target arm64 build-mac
if [[ "$host" == x86_64 ]]; then build_target x86_64 build-mac-native; fi
cd build-mac
tar -czf PMS-1.0.0-macos-arm64.tar.gz PMS
shasum -a 256 PMS-1.0.0-macos-arm64.tar.gz > PMS-1.0.0-macos-arm64.tar.gz.sha256
