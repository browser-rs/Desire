#!/bin/bash
# 按改动定向（v0.8.92 件 8）：bash tests/run-targeted.sh <area…> [--reuse] [--keep]
# 只跑 tests/targeted.json 里点名的检查；默认起一个全新的封闭实例，跑完退出并清理。
# --list 看全部改动面。全量 190 是其中一个改动面（full），只在点名时跑。
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 tests/run-targeted.py "$@"
