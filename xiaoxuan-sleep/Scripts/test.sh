#!/usr/bin/env bash
# 运行 SleepCore 单元测试（独立运行器，无需 Xcode / XCTest）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
swift run SleepCoreTests
