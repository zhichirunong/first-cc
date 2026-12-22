#!/usr/bin/env bash
# 编译并启动番茄时钟。
# 用法：Scripts/run.sh [debug|release]（默认 release）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/Scripts/build_app.sh" "${1:-release}"
open "$ROOT/build/Pomodoro.app"
