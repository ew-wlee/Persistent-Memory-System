#!/bin/bash
# Deploy only. The assistant obtains consent separately before connecting a client.
set -euo pipefail
[[ $(uname -sm) == "Darwin arm64" ]] || { echo "Apple Silicon required" >&2; exit 1; }
umask 077
base="$HOME/Library/Application Support/PMS/runtime"
dir="$base/1.0.0"
check_runtime() {
    [[ -x "$1/pms" && -x "$1/pms-mcp" && -x "$1/pms-connect" && -f "$1/index.html" &&
       -f "$1/model/model.onnx" && -f "$1/model/vocab.txt" ]]
    "$1/pms" --help | grep -qx 'pms connections'
}
if [[ ! -e "$dir" ]]; then
    mkdir -p "$base"
    tmp=$(mktemp -d "$base/stage.XXXXXX")
    if [[ $# == 1 ]]; then
        cp -R "$1" "$tmp/PMS"
    else
        asset=PMS-1.0.0-macos-arm64.tar.gz
        url="https://github.com/ew-wlee/Persistent-Memory-System/releases/download/v1.0.0/$asset"
        digest=$(curl -fsSL "$url.sha256" | awk 'NR==1{print $1}')
        [[ "$digest" =~ ^[a-f0-9]{64}$ ]] || { echo "Missing release digest" >&2; exit 1; }
        curl -fsSL "$url" -o "$tmp/$asset"
        printf '%s  %s\n' "$digest" "$tmp/$asset" | shasum -a 256 -c - >/dev/null
        tar xzf "$tmp/$asset" -C "$tmp"
        unlink "$tmp/$asset"
    fi
    check_runtime "$tmp/PMS"
    mv -n "$tmp/PMS" "$dir"
    rmdir "$tmp"
else
    check_runtime "$dir"
fi
printf '%s\n' "$dir/pms"
