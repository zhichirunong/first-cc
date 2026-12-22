#!/usr/bin/env bash
# 编译并打包成 build/XiaoXuanSleep.app。
# 用法：Scripts/build_app.sh [debug|release]（默认 release）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-release}"
APP_NAME="XiaoXuanSleep"
APP_DIR="$ROOT/build/$APP_NAME.app"

if [[ "$CONFIG" != "debug" && "$CONFIG" != "release" ]]; then
    echo "用法: $0 [debug|release]" >&2
    exit 1
fi

if [[ ! -f "$ROOT/Resources/AppIcon.icns" ]]; then
    "$ROOT/Scripts/generate_icon.sh"
fi

cd "$ROOT"
swift build -c "$CONFIG" --product XiaoXuanSleep
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/XiaoXuanSleep" "$APP_DIR/Contents/MacOS/XiaoXuanSleep"
cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

# 本机临时签名（ad-hoc），方便直接双击运行。
codesign --force --sign - --timestamp=none "$APP_DIR" >/dev/null

echo ""
echo "打包完成：$APP_DIR"
echo "运行方式：open \"$APP_DIR\""
