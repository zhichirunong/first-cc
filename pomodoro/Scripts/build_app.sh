#!/usr/bin/env bash
# 编译并打包成 build/Pomodoro.app。
# 用法：Scripts/build_app.sh [debug|release]（默认 release）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-release}"
APP_NAME="Pomodoro"
APP_DIR="$ROOT/build/$APP_NAME.app"

if [[ "$CONFIG" != "debug" && "$CONFIG" != "release" ]]; then
    echo "用法: $0 [debug|release]" >&2
    exit 1
fi

if [[ ! -f "$ROOT/Resources/AppIcon.icns" ]]; then
    "$ROOT/Scripts/generate_icon.sh"
fi

cd "$ROOT"
swift build -c "$CONFIG" --product Pomodoro
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/Pomodoro" "$APP_DIR/Contents/MacOS/Pomodoro"
cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

# 使用本机临时签名（ad-hoc）。这样应用可以正常注册系统通知，也避免 Gatekeeper 直接拒绝运行。
codesign --force --sign - --timestamp=none "$APP_DIR" >/dev/null

echo ""
echo "打包完成：$APP_DIR"
echo "运行方式：open \"$APP_DIR\""
