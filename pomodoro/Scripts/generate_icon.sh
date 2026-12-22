#!/usr/bin/env bash
# 重新生成 Resources/AppIcon.icns（需要 macOS 自带的 swift、sips、iconutil）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swift "$ROOT/Scripts/generate_icon.swift" "$TMP/icon-1024.png"

ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"

make_size() {
    local pixels="$1" name="$2"
    sips -z "$pixels" "$pixels" "$TMP/icon-1024.png" --out "$ICONSET/$name" >/dev/null
}

make_size 16   icon_16x16.png
make_size 32   icon_16x16@2x.png
make_size 32   icon_32x32.png
make_size 64   icon_32x32@2x.png
make_size 128  icon_128x128.png
make_size 256  icon_128x128@2x.png
make_size 256  icon_256x256.png
make_size 512  icon_256x256@2x.png
make_size 512  icon_512x512.png
cp "$TMP/icon-1024.png" "$ICONSET/icon_512x512@2x.png"

mkdir -p "$ROOT/Resources"
iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
echo "已生成 Resources/AppIcon.icns"
