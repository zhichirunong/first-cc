#!/usr/bin/env bash
# 编译、打包并启动小萱睡眠记录。
# 用法：Scripts/run.sh [debug|release]（默认 release）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/Scripts/build_app.sh" "${1:-release}"
open "$ROOT/build/XiaoXuanSleep.app"
