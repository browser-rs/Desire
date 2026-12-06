#!/bin/bash
# 190 全量的标准入口（v0.8.83；v0.8.96 件 10 起**默认后台**）。
#
# fresh data-dir 避免上一轮的缩放/标签/阅读进度污染基线。默认不激活：2026-12-06
# 后台实例实测 **191/191**（`activated: 0`）——真正依赖前台的只有 MUSCLE12
# （新窗口成为 key），它自己借用-归还；清单见 execution-e2e 的 FOREGROUND_MUSCLES。
# 需要整段前台时用 `DESIRE_190_ACTIVATE=1 bash tests/run-190.sh`。
set -euo pipefail
cd "$(dirname "$0")/.."

ACTIVATE=""
if [ "${DESIRE_190_ACTIVATE:-0}" = "1" ]; then ACTIVATE="--activate"; fi
tools/launch-hermetic.sh --fresh $ACTIVATE

# 等桥与首个标签页就绪（主窗可用）：firstWindowMs 落账即可，不再要求前台。
for _ in $(seq 1 40); do
  if curl -s --max-time 1 http://127.0.0.1:8799/state 2>/dev/null \
      | grep -q '"startup":{[^}]*"firstWindowMs":[0-9]'; then
    break
  fi
  sleep 0.5
done

exec python3 tests/execution-e2e.py "$@"
