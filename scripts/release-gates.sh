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
#   scripts/release-gates.sh 0.9.20 --resume        # 继承上次回执里已绿的闸门，只重跑其余
#
# 说明：
#   • 闸门：harness / 190 / agentEval / releaseBuild / smoke / perf。
#   • `--resume`：从 tests/.release-gates-<版本>.json 继承 status=passed 的闸门
#     （commit 不一致即拒绝——代码变了必须重跑）；其余闸门照常执行。
#     全绿仍会写出并提交一份完整回执。允许工作区只有这一个回执文件是脏的
#     （失败回执不提交，--resume 天生带着它跑）。
#   • `--allow-not-run x,y`：这些闸门仍会尝试；失败/跳过时记 `not_run` + `--reason`
#     （除 harness/190/agentEval/smoke 外的闸门可 not_run；perf 需要前台，常见 not_run）。
#   • Debug 一律重编（增量）+ adhoc 重签（合并 Desire.entitlements 与
#     disable-library-validation），与日常 E2E 口径一致；Release 构建不 clean
#     （clean 会清掉同 DerivedData 里的 Debug 产物）。
#   • 结束时退出实例、清隔离偏好域；日志在 $TMPDIR/desire-release-gates-<版本>/。
set -euo pipefail

ROOT="${DESIRE_GATES_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT"

V="${1:-}"; shift || true
[ -n "$V" ] || { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
case "$V" in v*) V="${V#v}" ;; esac
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号格式应为 X.Y.Z：$V" >&2; exit 2; }

ALLOW_NOT_RUN=""
REASON=""
ONLY=""
RESUME=0
COMMIT=1
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-not-run) ALLOW_NOT_RUN="$2"; shift 2 ;;
    --reason) REASON="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --resume) RESUME=1; shift ;;
    --no-commit) COMMIT=0; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

# 互斥（v0.9.20 闸门首跑教训）：两个闸门实例互抢 8799/构建目录会互相打断。
# bash 的 EXIT trap 只有一个——第二个 trap 会**替换**第一个（首轮实踩：正常
# 跑完也留下死锁），所以收尾合并成一个函数。
LOCK="/tmp/desire-release-gates.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  echo "另一个闸门正在运行（锁：$LOCK）——等它结束或 rmdir 后再试" >&2
  exit 1
fi
cleanup() {
  local rc=$?
  note "EXIT rc=$rc at $(date +%H:%M:%S)"
  quit_instance 2>/dev/null || true
  defaults delete me.siwi.Desire.automation 2>/dev/null || true
  rmdir "$LOCK" 2>/dev/null || true
}
trap cleanup EXIT
# 2026-12-13 三次实踩的黑匣子：前两轮 190 收尾瞬间整链被放倒（EXIT trap 跑了，
# notes 无 TERM → 第三轮换成 INT 或 set-e 假说）。INT 也只记不退；ERR 记出错行。
trap 'note "TERM received & ignored at $(date +%H:%M:%S)"' TERM
trap 'note "HUP received & ignored at $(date +%H:%M:%S)"' HUP
trap 'note "INT received & ignored at $(date +%H:%M:%S)"' INT
set -E
trap 'note "ERR at line $LINENO: $BASH_COMMAND"' ERR

# 增量回执：每格闸门完成即写入（部分格=skipped）。中途任何死法，下一条
# --resume 都能继承已绿格，只重跑其余——不再整链从头来。
update_state() { # update_state <gate> <status> <detail>
  python3 - "$V" "$COMMIT_SHA" "$RECEIPT" "$1" "$2" "$3" <<'PY'
import json, sys, time, os
v, commit, path, gate, status, detail = sys.argv[1:7]
receipt = {"version": v, "commit": commit, "gates": {}}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as fh:
            receipt = json.load(fh)
    except Exception:
        pass
receipt.setdefault("gates", {})
receipt["gates"][gate] = {"status": status, "detail": detail}
receipt["generatedAt"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
receipt.setdefault("logDir", os.environ.get("DESIRE_GATES_LOGDIR", ""))
receipt.setdefault("signing", "Debug: CODE_SIGNING_ALLOWED=NO + adhoc (calendars, apple-events, disable-library-validation); Release: unsigned link")
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(receipt, fh, ensure_ascii=False, indent=2, sort_keys=True)
    fh.write("\n")
os.replace(tmp, path)
PY
}

# 工作区必须干净——--resume 模式只豁免回执文件本身（失败回执不提交，天生是脏的）。
[ -z "$(git status --porcelain | grep -v "tests/.release-gates-$V.json")" ] \
  || { echo "工作区必须干净（回执要提交）" >&2; exit 2; }
COMMIT_SHA="$(git rev-parse HEAD)"
RUN_ID="$(date '+%Y%m%d-%H%M%S')"
LOGDIR="${TMPDIR:-/tmp}/desire-release-gates-$V-$RUN_ID"
mkdir -p "$LOGDIR"
RECEIPT="tests/.release-gates-$V.json"
SIGNED_APP=""
DEV_LOG="$LOGDIR/dev-build.log"
REL_LOG="$LOGDIR/release-build.log"

# ── --resume：读上一次回执，继承 status=passed 的闸门 ──────────
# commit 不一致即拒绝：代码变了，已绿的闸门也不可信。只继承 passed；
# failed/not_run/skipped 一律重跑。继承的 detail 原样带进新回执。
RH_harness=""; RD_harness=""; RH_190=""; RD_190=""
RH_agentEval=""; RD_agentEval=""; RH_releaseBuild=""; RD_releaseBuild=""
RH_smoke=""; RD_smoke=""; RH_perf=""; RD_perf=""
if [ "$RESUME" = 1 ]; then
  [ -f "$RECEIPT" ] || { echo "--resume：找不到上一次回执 $RECEIPT" >&2; exit 2; }
  eval "$(python3 - "$V" "$COMMIT_SHA" "$RECEIPT" <<'PY'
import json, shlex, sys
v, head, path = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, encoding="utf-8") as fh:
    r = json.load(fh)
if r.get("version") != v:
    print(f'echo "--resume：回执版本 {r.get("version")} ≠ {v}" >&2; exit 2', flush=True)
    raise SystemExit
if r.get("commit") != head:
    print('echo "--resume：回执 commit 与 HEAD 不一致——代码变了必须重跑全部闸门" >&2; exit 2', flush=True)
    raise SystemExit
for gate in ("harness", "190", "agentEval", "releaseBuild", "smoke", "perf"):
    g = (r.get("gates") or {}).get(gate) or {}
    if g.get("status") == "passed":
        print(f"RH_{gate}={shlex.quote('passed')}")
        print(f"RD_{gate}={shlex.quote(g.get('detail') or '')}")
PY
)" || exit 2
  echo "↺ --resume 继承已绿闸门：$(for g in harness 190 agentEval releaseBuild smoke perf; do eval "[ -n \"\$RH_$g\" ]" && printf '%s ' "$g"; done)"
  [ -n "$(for g in harness 190 agentEval releaseBuild smoke perf; do eval "echo \"\$RH_$g\""; done)" ] \
    || echo "（上次回执里没有已绿闸门——全部重跑）"
fi
inh() { # inh <gate>：0 = 该闸门已有继承的 passed
  eval "[ -n \"\${RH_$1:-}\" ]"
}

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

# ── Debug 构建 + 重签 ─────────────────────────────────────
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DD="$HOME/Library/Developer/Xcode/DerivedData/Desire-hbuosbcslivcaccbwvsoztxghzj"
need_debug() { # Debug 构建/重签只服务 harness/190/agentEval；全部继承时跳过
  selected harness && ! inh harness && return 0
  selected 190 && ! inh 190 && return 0
  selected agentEval && ! inh agentEval && return 0
  return 1
}
if need_debug; then
  log "Debug 构建（增量，零警告口径）"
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

# ── TCC 授权预检（提醒事项/日历） ──────────────────────────
# adhoc 重签 = 新 TCC 身份：授权窗每个身份都要人点一次。不做预检时 190 的
# MUSCLE4 会在套件中途卡两个用例（首轮实踩：2 项提醒检查全挂在无人点的弹窗）。
# 弹窗 30s 没点会由 EventKitBridge 超时，但状态仍停在 notDetermined——这里
# 直接前置触发并等点击，没人点就快速失败，不烧 20 分钟套件时间。
tcc_preflight() {
  log "TCC 预检（提醒事项/日历授权）"
  quit_instance
  tools/launch-hermetic.sh --fresh > "$LOGDIR/tcc-launch.log" 2>&1 || true
  if ! wait_bridge; then
    echo "  ⚠ TCC 预检：实例/桥未就绪，跳过预检（见 $LOGDIR/tcc-launch.log）" >&2
    return 0
  fi
  local status
  status=$(curl -s -m 5 http://127.0.0.1:8799/system/integrations)
  if ! printf '%s' "$status" | grep -q 'notDetermined'; then
    echo "  ✓ TCC 状态就绪：$status"
    quit_instance
    return 0
  fi
  echo "  ⏳ 新签名身份首次访问——两条系统授权弹窗即将出现，请在弹窗里点「允许」"
  curl -s -m 40 -X POST http://127.0.0.1:8799/system/integrations/request \
    -d '{"kind":"reminders"}' > "$LOGDIR/tcc-reminders.json" 2>&1 || true
  curl -s -m 40 -X POST http://127.0.0.1:8799/system/integrations/request \
    -d '{"kind":"calendar"}' > "$LOGDIR/tcc-calendar.json" 2>&1 || true
  for _ in $(seq 1 240); do
    status=$(curl -s -m 5 http://127.0.0.1:8799/system/integrations)
    printf '%s' "$status" | grep -q 'notDetermined' || break
    sleep 0.5
  done
  quit_instance
  if printf '%s' "$status" | grep -qv '"granted"'; then
    echo "  ✗ TCC 未就绪：$status——提醒/日历用例必挂；点掉弹窗（或 tccutil reset 后重试）再跑" >&2
    return 1
  fi
  echo "  ✓ TCC 授权完成：$status"
}
if { selected 190 && ! inh 190; } || { selected agentEval && ! inh agentEval; }; then
  tcc_preflight || exit 1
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
  # 只往 stdout 输出最终状态词——调用方是 `GATE_X=$(fail_or_not_run …)`，
  # 提示行混进 stdout 会把整段提示写进回执的 detail（首轮实踩）。
  local gate="$1" detail="$2" logf="$3"
  if allowed_not_run "$gate"; then
    echo "  ⚠ $gate 未通过（按 --allow-not-run 记 not_run）：$detail" >&2
    note "$gate not_run: ${detail}（${logf}）"
    echo "not_run"
  else
    echo "  ✗ $gate 未通过：${detail}（见 ${logf}）" >&2
    echo "failed"
  fi
}

# ── 1. harness ─────────────────────────────────────────────
if selected harness && ! inh harness; then
  log "1/6 harness"
  if bash tests/run.sh > "$LOGDIR/harness.log" 2>&1; then
    D_HARNESS=$(grep -oE "纯逻辑单测：[0-9]+ 项，失败 0 项" "$LOGDIR/harness.log" | tail -1)
    GATE_HARNESS="passed"
    update_state harness passed "$D_HARNESS"
    echo "  ✓ ${D_HARNESS:-harness 全过}"
  else
    GATE_HARNESS=$(fail_or_not_run harness "harness 失败" "$LOGDIR/harness.log")
  fi
elif selected harness; then
  log "1/6 harness（--resume 继承）"
  GATE_HARNESS="passed"
  D_HARNESS="$RD_harness"
  echo "  ↺ ${D_HARNESS:-继承上次已绿}"
fi

# ── 2. 190 全量 ────────────────────────────────────────────
if selected 190 && ! inh 190; then
  log "2/6 190 全量（默认后台实例）"
  if bash tests/run-190.sh > "$LOGDIR/190.log" 2>&1; then
    D_190=$(grep -oE "1[0-9]{2}/1[0-9]{2}|[0-9]+/[0-9]+ 通过" "$LOGDIR/190.log" | tail -1)
    GATE_190="passed"
    update_state 190 passed "$D_190"
    echo "  ✓ 190 全量 ${D_190:-通过}"
  else
    GATE_190=$(fail_or_not_run 190 "190 全量失败/环境失败（看日志区分）" "$LOGDIR/190.log")
  fi
elif selected 190; then
  log "2/6 190 全量（--resume 继承）"
  GATE_190="passed"
  D_190="$RD_190"
  echo "  ↺ ${D_190:-继承上次已绿}"
fi

# ── 3. agent-eval（钉英文） ─────────────────────────────────
if selected agentEval && ! inh agentEval; then
  log "3/6 agent-eval（封闭实例，--lang en）"
  quit_instance
  tools/launch-hermetic.sh --fresh --lang en > "$LOGDIR/eval-launch.log" 2>&1 || true
  if wait_bridge; then
    sleep 2
    if python3 tests/agent-eval.py --cleanup > "$LOGDIR/agent-eval.log" 2>&1; then
      D_EVAL=$(grep -oE "评估结果：[0-9]+/[0-9]+ 通过" "$LOGDIR/agent-eval.log" | tail -1)
      GATE_EVAL="passed"
      update_state agentEval passed "$D_EVAL"
      echo "  ✓ agent-eval ${D_EVAL:-通过}"
    else
      GATE_EVAL=$(fail_or_not_run agentEval "agent-eval 有失败（看 ✗ 行）" "$LOGDIR/agent-eval.log")
    fi
  else
    GATE_EVAL=$(fail_or_not_run agentEval "实例/桥未就绪" "$LOGDIR/eval-launch.log")
  fi
  quit_instance
elif selected agentEval; then
  log "3/6 agent-eval（--resume 继承）"
  GATE_EVAL="passed"
  D_EVAL="$RD_agentEval"
  echo "  ↺ ${D_EVAL:-继承上次已绿}"
fi

# ── 4. Release 构建 ───────────────────────────────────────
if selected releaseBuild && ! inh releaseBuild; then
  log "4/6 Release 构建（增量；clean 的零警告由云端双架构强制）"
  if xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Release \
      -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO > "$REL_LOG" 2>&1 \
     && grep -q "BUILD SUCCEEDED" "$REL_LOG"; then
    if grep "warning:" "$REL_LOG" | grep -v "appintentsmetadataprocessor" | head -1 > /dev/null; then
      GATE_RELBUILD=$(fail_or_not_run releaseBuild "Release 增量构建出现警告（见日志）" "$REL_LOG")
    else
      D_RELBUILD="增量 Release 构建零警告"
      GATE_RELBUILD="passed"
      update_state releaseBuild passed "$D_RELBUILD"
      echo "  ✓ Release 构建零警告（增量）"
    fi
  else
    GATE_RELBUILD=$(fail_or_not_run releaseBuild "Release 构建失败" "$REL_LOG")
  fi
elif selected releaseBuild; then
  log "4/6 Release 构建（--resume 继承）"
  GATE_RELBUILD="passed"
  D_RELBUILD="$RD_releaseBuild"
  echo "  ↺ ${D_RELBUILD:-继承上次已绿}"
fi

# ── 5. 发布包冒烟（Release 产物） ──────────────────────────
if selected smoke && ! inh smoke; then
  log "5/6 Release 冒烟"
  quit_instance
  tools/launch-hermetic.sh --fresh --release > "$LOGDIR/smoke-launch.log" 2>&1 || true
  if wait_bridge; then
    sleep 2
    if python3 tests/release-smoke.py > "$LOGDIR/smoke.log" 2>&1; then
      D_SMOKE=$(grep -oE "发版冒烟：[0-9]+/[0-9]+ 通过" "$LOGDIR/smoke.log" | tail -1)
      GATE_SMOKE="passed"
      update_state smoke passed "$D_SMOKE"
      echo "  ✓ 冒烟 ${D_SMOKE:-通过}"
    else
      GATE_SMOKE=$(fail_or_not_run smoke "冒烟有失败" "$LOGDIR/smoke.log")
    fi
  else
    GATE_SMOKE=$(fail_or_not_run smoke "Release 实例/桥未就绪" "$LOGDIR/smoke-launch.log")
  fi
  quit_instance
elif selected smoke; then
  log "5/6 Release 冒烟（--resume 继承）"
  GATE_SMOKE="passed"
  D_SMOKE="$RD_smoke"
  echo "  ↺ ${D_SMOKE:-继承上次已绿}"
fi

# ── 6. perf-probe（Release 口径；需要前台） ────────────────
if selected perf && ! inh perf; then
  log "6/6 perf-probe（Release 口径；需要前台/解锁）"
  if python3 tests/perf-probe.py --config release > "$LOGDIR/perf.log" 2>&1; then
    D_PERF=$(grep -oE "[0-9]+/[0-9]+" "$LOGDIR/perf.log" | tail -1)
    GATE_PERF="passed"
    update_state perf passed "$D_PERF"
    echo "  ✓ perf ${D_PERF:-通过}"
  else
    GATE_PERF=$(fail_or_not_run perf "perf 未通过或前台不可用（锁屏时是环境问题）" "$LOGDIR/perf.log")
  fi
  quit_instance
elif selected perf; then
  log "6/6 perf-probe（--resume 继承）"
  GATE_PERF="passed"
  D_PERF="$RD_perf"
  echo "  ↺ ${D_PERF:-继承上次已绿}"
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
