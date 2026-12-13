#!/bin/bash
# 发版闸门回执（v0.9.20 H7）。
#
# 背景：`scripts/release.sh` 只跑 harness / Rust / What's New；VERSION-PLANNING §4.2 的
# 190 全量、agent-eval、发布包冒烟、perf-probe 是手动闸门——v0.9.19 调度前漏跑，事后才补。
# 本脚本一次跑完这六项，写 `tests/.release-gates-<版本>.json` 并提交；
# `scripts/release.sh` 通过 `scripts/check-gate-receipt.py` 校验回执，缺失/过期即拒绝调度。
#
# 用法：
#   scripts/release-gates.sh 0.9.20
#   scripts/release-gates.sh 0.9.20 --allow-not-run perf --reason "锁屏，前台不可用"
#   scripts/release-gates.sh 0.9.20 --only harness,agentEval --no-commit   # 冒烟自测
#
# 说明：
#   • 闸门：harness / 190 / agentEval / releaseBuild / smoke / perf。
#   • `--allow-not-run x,y`：这些闸门仍会尝试；失败/跳过时记 `not_run` + `--reason`
#     （除 harness/190/agentEval/smoke 外的闸门可 not_run；perf 需要前台，常见 not_run）。
#   • Debug 一律重编（增量）+ adhoc 重签（合并 Desire.entitlements 与
#     disable-library-validation），与日常 E2E 口径一致；Release 构建不 clean
#     （clean 会清掉同 DerivedData 里的 Debug 产物）。
#   • 结束时退出实例、清隔离偏好域；日志在 $TMPDIR/desire-release-gates-<版本>/。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

V="${1:-}"; shift || true
[ -n "$V" ] || { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
case "$V" in v*) V="${V#v}" ;; esac
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号格式应为 X.Y.Z：$V" >&2; exit 2; }

ALLOW_NOT_RUN=""
REASON=""
ONLY=""
COMMIT=1
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-not-run) ALLOW_NOT_RUN="$2"; shift 2 ;;
    --reason) REASON="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --no-commit) COMMIT=0; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

# 互斥（v0.9.20 闸门首跑教训）：两个闸门实例互抢 8799/构建目录会互相打断。
LOCK="/tmp/desire-release-gates.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  echo "另一个闸门正在运行（锁：$LOCK）——等它结束或 rmdir 后再试" >&2
  exit 1
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

[ -z "$(git status --porcelain)" ] || { echo "工作区必须干净（回执要提交）" >&2; exit 2; }
COMMIT_SHA="$(git rev-parse HEAD)"
RUN_ID="$(date '+%Y%m%d-%H%M%S')"
LOGDIR="${TMPDIR:-/tmp}/desire-release-gates-$V-$RUN_ID"
mkdir -p "$LOGDIR"
RECEIPT="tests/.release-gates-$V.json"
SIGNED_APP=""
DEV_LOG="$LOGDIR/dev-build.log"
REL_LOG="$LOGDIR/release-build.log"

log() { printf '\n\033[1;36m── %s ──\033[0m\n' "$*"; }
note() { printf '%s\n' "$*" >> "$LOGDIR/notes.txt"; }

selected() { # selected <gate>
  [ -z "$ONLY" ] && return 0
  case ",$ONLY," in *",$1,"*) return 0 ;; *) return 1 ;; esac
}
allowed_not_run() {
  case ",$ALLOW_NOT_RUN," in *",$1,"*) return 0 ;; *) return 1 ;; esac
}

# ── 实例辅助 ───────────────────────────────────────────────
quit_instance() {
  curl -s -m 5 -X POST http://127.0.0.1:8799/app/quit >/dev/null 2>&1 || true
  for _ in $(seq 1 20); do
    pgrep -f "DerivedData/Desire-.*/Build/Products/" >/dev/null 2>&1 || return 0
    sleep 0.25
  done
  pkill -TERM -f "DerivedData/Desire-.*/Build/Products/" 2>/dev/null || true
}
wait_bridge() {
  for _ in $(seq 1 80); do
    curl -s --max-time 1 http://127.0.0.1:8799/state 2>/dev/null \
      | grep -q '"firstWindowMs":[0-9]' && return 0
    sleep 0.5
  done
  return 1
}
cleanup() {
  quit_instance
  defaults delete me.siwi.Desire.automation 2>/dev/null || true
}
trap cleanup EXIT

# ── Debug 构建 + 重签 ─────────────────────────────────────
log "Debug 构建（增量，零警告口径）"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DD="$HOME/Library/Developer/Xcode/DerivedData/Desire-hbuosbcslivcaccbwvsoztxghzj"
if selected harness || selected 190 || selected agentEval; then
  xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug \
    -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO > "$DEV_LOG" 2>&1 \
    || { echo "Debug 构建失败，见 $DEV_LOG" >&2; exit 1; }
  grep -q "BUILD SUCCEEDED" "$DEV_LOG" || { echo "Debug 构建未成功，见 $DEV_LOG" >&2; exit 1; }
  # appintentsmetadataprocessor 的 "Metadata extraction skipped" 不是代码警告（AGENTS 豁免）。
  if grep "warning:" "$DEV_LOG" | grep -v "appintentsmetadataprocessor" | head -1 > /dev/null; then
    echo "Debug 构建有警告（见 ${DEV_LOG}）——零警告是硬口径" >&2
    grep "warning:" "$DEV_LOG" | grep -v "appintentsmetadataprocessor" | head -5 >&2
    exit 1
  fi
  SIGNED_APP="$DD/Build/Products/Debug/Desire.app"
  ENT="$(mktemp -t desire-gate-ent).plist"
  cat > "$ENT" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.personal-information.calendars</key>
	<true/>
	<key>com.apple.security.automation.apple-events</key>
	<true/>
	<key>com.apple.security.cs.disable-library-validation</key>
	<true/>
</dict>
</plist>
PLIST
  codesign --force --deep --sign - --options runtime --entitlements "$ENT" "$SIGNED_APP" \
    > "$LOGDIR/codesign.log" 2>&1 || { echo "adhoc 重签失败，见 $LOGDIR/codesign.log" >&2; exit 1; }
  rm -f "$ENT"
  echo "Debug 产物：$SIGNED_APP"
fi

if [ -n "$ONLY" ]; then
  echo "⚠ --only=${ONLY}：只跑部分闸门，写出的回执**不能**用于发版（check-gate-receipt 会拒绝）"
fi

GATE_HARNESS="skipped"
GATE_190="skipped"
GATE_EVAL="skipped"
GATE_RELBUILD="skipped"
GATE_SMOKE="skipped"
GATE_PERF="skipped"
D_HARNESS=""
D_190=""
D_EVAL=""
D_RELBUILD=""
D_SMOKE=""
D_PERF=""

fail_or_not_run() { # fail_or_not_run <gate> <detail> <log>
  local gate="$1" detail="$2" logf="$3"
  if allowed_not_run "$gate"; then
    echo "  ⚠ $gate 未通过（按 --allow-not-run 记 not_run）：$detail"
    note "$gate not_run: ${detail}（${logf}）"
    echo "not_run"
  else
    echo "  ✗ $gate 未通过：${detail}（见 ${logf}）" >&2
    echo "failed"
  fi
}

# ── 1. harness ─────────────────────────────────────────────
if selected harness; then
  log "1/6 harness"
  if bash tests/run.sh > "$LOGDIR/harness.log" 2>&1; then
    D_HARNESS=$(grep -oE "纯逻辑单测：[0-9]+ 项，失败 0 项" "$LOGDIR/harness.log" | tail -1)
    GATE_HARNESS="passed"
    echo "  ✓ ${D_HARNESS:-harness 全过}"
  else
    GATE_HARNESS=$(fail_or_not_run harness "harness 失败" "$LOGDIR/harness.log")
  fi
fi

# ── 2. 190 全量 ────────────────────────────────────────────
if selected 190; then
  log "2/6 190 全量（默认后台实例）"
  if bash tests/run-190.sh > "$LOGDIR/190.log" 2>&1; then
    D_190=$(grep -oE "1[0-9]{2}/1[0-9]{2}|[0-9]+/[0-9]+ 通过" "$LOGDIR/190.log" | tail -1)
    GATE_190="passed"
    echo "  ✓ 190 全量 ${D_190:-通过}"
  else
    GATE_190=$(fail_or_not_run 190 "190 全量失败/环境失败（看日志区分）" "$LOGDIR/190.log")
  fi
fi

# ── 3. agent-eval（钉英文） ─────────────────────────────────
if selected agentEval; then
  log "3/6 agent-eval（封闭实例，--lang en）"
  quit_instance
  tools/launch-hermetic.sh --fresh --lang en > "$LOGDIR/eval-launch.log" 2>&1 || true
  if wait_bridge; then
    sleep 2
    if python3 tests/agent-eval.py --cleanup > "$LOGDIR/agent-eval.log" 2>&1; then
      D_EVAL=$(grep -oE "评估结果：[0-9]+/[0-9]+ 通过" "$LOGDIR/agent-eval.log" | tail -1)
      GATE_EVAL="passed"
      echo "  ✓ agent-eval ${D_EVAL:-通过}"
    else
      GATE_EVAL=$(fail_or_not_run agentEval "agent-eval 有失败（看 ✗ 行）" "$LOGDIR/agent-eval.log")
    fi
  else
    GATE_EVAL=$(fail_or_not_run agentEval "实例/桥未就绪" "$LOGDIR/eval-launch.log")
  fi
  quit_instance
fi

# ── 4. Release 构建 ───────────────────────────────────────
if selected releaseBuild; then
  log "4/6 Release 构建（增量；clean 的零警告由云端双架构强制）"
  if xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Release \
      -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO > "$REL_LOG" 2>&1 \
     && grep -q "BUILD SUCCEEDED" "$REL_LOG"; then
    if grep "warning:" "$REL_LOG" | grep -v "appintentsmetadataprocessor" | head -1 > /dev/null; then
      GATE_RELBUILD=$(fail_or_not_run releaseBuild "Release 增量构建出现警告（见日志）" "$REL_LOG")
    else
      D_RELBUILD="增量 Release 构建零警告"
      GATE_RELBUILD="passed"
      echo "  ✓ Release 构建零警告（增量）"
    fi
  else
    GATE_RELBUILD=$(fail_or_not_run releaseBuild "Release 构建失败" "$REL_LOG")
  fi
fi

# ── 5. 发布包冒烟（Release 产物） ──────────────────────────
if selected smoke; then
  log "5/6 Release 冒烟"
  quit_instance
  tools/launch-hermetic.sh --fresh --release > "$LOGDIR/smoke-launch.log" 2>&1 || true
  if wait_bridge; then
    sleep 2
    if python3 tests/release-smoke.py > "$LOGDIR/smoke.log" 2>&1; then
      D_SMOKE=$(grep -oE "发版冒烟：[0-9]+/[0-9]+ 通过" "$LOGDIR/smoke.log" | tail -1)
      GATE_SMOKE="passed"
      echo "  ✓ 冒烟 ${D_SMOKE:-通过}"
    else
      GATE_SMOKE=$(fail_or_not_run smoke "冒烟有失败" "$LOGDIR/smoke.log")
    fi
  else
    GATE_SMOKE=$(fail_or_not_run smoke "Release 实例/桥未就绪" "$LOGDIR/smoke-launch.log")
  fi
  quit_instance
fi

# ── 6. perf-probe（Release 口径；需要前台） ────────────────
if selected perf; then
  log "6/6 perf-probe（Release 口径；需要前台/解锁）"
  if python3 tests/perf-probe.py --config release > "$LOGDIR/perf.log" 2>&1; then
    D_PERF=$(grep -oE "[0-9]+/[0-9]+" "$LOGDIR/perf.log" | tail -1)
    GATE_PERF="passed"
    echo "  ✓ perf ${D_PERF:-通过}"
  else
    GATE_PERF=$(fail_or_not_run perf "perf 未通过或前台不可用（锁屏时是环境问题）" "$LOGDIR/perf.log")
  fi
  quit_instance
fi

# ── 回执 ──────────────────────────────────────────────────
STATUSES="$GATE_HARNESS $GATE_190 $GATE_EVAL $GATE_RELBUILD $GATE_SMOKE $GATE_PERF"
python3 - "$V" "$COMMIT_SHA" "$RECEIPT" "$REASON" "$LOGDIR" \
         "$GATE_HARNESS" "$D_HARNESS" "$GATE_190" "$D_190" \
         "$GATE_EVAL" "$D_EVAL" "$GATE_RELBUILD" "$D_RELBUILD" \
         "$GATE_SMOKE" "$D_SMOKE" "$GATE_PERF" "$D_PERF" <<'PY'
import json, sys, time
(v, commit, path, reason, logdir,
 g_harness, d_harness, g_190, d_190,
 g_eval, d_eval, g_rel, d_rel,
 g_smoke, d_smoke, g_perf, d_perf) = sys.argv[1:]
receipt = {
    "version": v,
    "commit": commit,
    "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
    "logDir": logdir,
    "signing": "Debug: CODE_SIGNING_ALLOWED=NO + adhoc (calendars, apple-events, disable-library-validation); Release: unsigned link",
    "gates": {
        "harness": {"status": g_harness, "detail": d_harness},
        "190": {"status": g_190, "detail": d_190},
        "agentEval": {"status": g_eval, "detail": d_eval},
        "releaseBuild": {"status": g_rel, "detail": d_rel},
        "smoke": {"status": g_smoke, "detail": d_smoke},
        "perf": {"status": g_perf, "detail": d_perf},
    },
}
for gate in receipt["gates"].values():
    if gate["status"] == "not_run":
        gate["reason"] = reason or "operator allowed not_run"
with open(path, "w", encoding="utf-8") as fh:
    json.dump(receipt, fh, ensure_ascii=False, indent=2, sort_keys=True)
    fh.write("\n")
print(f"回执：{path}")
PY

if printf '%s' "$STATUSES" | grep -qw "failed"; then
  echo ""
  echo "✗ 有闸门失败——回执已写（含 failed 状态），先修再重跑；未提交。" >&2
  exit 1
fi

if [ "$COMMIT" = "1" ]; then
  git add -- "$RECEIPT"
  git commit -q -m "chore(release): v$V gate receipt" || echo "（回执无变化，跳过提交）"
  echo "✓ 回执已提交（$(git log -1 --format=%h)）"
fi
echo ""
echo "✓ 闸门通过：$STATUSES"
