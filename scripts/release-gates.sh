#!/bin/bash
# 发版闸门回执（v0.9.20 H7；2026-12-13 按用户决定收窄并去掉人工依赖）。
#
# 两条原则（用户 2026-12-13 明确）：
#   ① 发版只测"这一版改过的东西"。未修改的功能不每版重跑——功能项落地时跑一次
#      自己的定向检查（tests/run-targeted.sh <区> / agent-eval --only E..）并把结果
#      记进规划稿，即算数。
#   ② 自动化路径里不许有需要人点授权、或守在窗口前的步骤；做不到的不进自动路径。
#
# 所以默认只跑两项**发布产物**闸门（每个新二进制都要重新证明，且全自动）：
#   releaseBuild   Release 增量构建（警告只记录，不阻塞——2026-12-15 用户决定）
#   smoke          Release 产物冒烟（后台封闭实例，tests/release-smoke.py）
# 其余闸门不进默认路径，需要时用 --only 点名：
#   harness        release.sh 自己会跑（tests/run.sh），这里不重复
#   190 / agentEval 全量套件——只在改动落到共享路径（会话循环/审批/WebView 容器/启动）时追加
#   perf           perf-probe（默认后台启动，不占前台；v0.9.21 起）——按需点名，不算发版前提
# 本脚本写 tests/.release-gates-<版本>.json 并提交；scripts/release.sh 通过
# scripts/check-gate-receipt.py 校验回执（必过项只有 releaseBuild + smoke），
# 缺失/过期即拒绝调度。
#
# 用法：
#   scripts/release-gates.sh 0.9.20                       # 默认：releaseBuild + smoke
#   scripts/release-gates.sh 0.9.20 --only 190,agentEval  # 按需追加（再 --resume 并入回执）
#   scripts/release-gates.sh 0.9.20 --resume              # 继承上次回执里已绿的闸门
#   scripts/release-gates.sh 0.9.20 --only perf --allow-not-run perf --reason "…"
#   scripts/release-gates.sh 0.9.20 --no-commit           # 自测
#
# 说明：
#   • `--resume`：继承上次回执里 status=passed 的闸门。上次回执之后只允许文档/
#     CHANGELOG/website/AGENTS.md/回执文件有变更（与 check-gate-receipt 同口径）；代码/
#     测试/工具/脚本变了即拒绝——变了的东西必须重测。已经绿过的格不为"确认"重跑。
#   • `--allow-not-run x,y`：这些闸门仍会尝试；失败时记 `not_run` + `--reason`。
#   • Debug（harness/190/agentEval 用）增量重编 + adhoc 重签；Release 构建不 clean
#     （clean 会清掉同 DerivedData 里的 Debug 产物）。
#   • 日志在 $TMPDIR/desire-release-gates-<版本>-<时间>/；回执每格完成即落盘。
#   • 提取成绩行的 grep 一律 `|| true`：`set -euo pipefail` 下 grep 无匹配返回 1，
#     赋值语句会让整个脚本**静默退出**（2026-12-13 实踩：190 已经 191/191，脚本在
#     提取成绩那一行自己退出，被误判成"被外部杀掉"而整链重跑三轮）。
#   • 中止：先结束当前子进程（xcodebuild / 测试脚本），再 `kill -TERM <脚本 pid>`。
#     bash 的信号 trap 要等当前前台命令结束才执行；xcodebuild 会吞掉 INT 并自行退出，
#     bash 据此认为"子进程处理过了"而**继续跑下一格**——所以 Ctrl-C 只会打断构建，
#     停不下脚本（2026-12-13 实测）。被中断的 Release 产物不完整，必须重跑。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

V="${1:-}"; shift || true
[ -n "$V" ] || { sed -n '2,/^set -euo pipefail/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 1; }
case "$V" in v*) V="${V#v}" ;; esac
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号格式应为 X.Y.Z：${V}" >&2; exit 2; }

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

DEFAULT_GATES="releaseBuild smoke"
ALL_GATES="harness 190 agentEval releaseBuild smoke perf"

COMMIT_SHA="$(git rev-parse HEAD)"
RUN_ID="$(date '+%Y%m%d-%H%M%S')"
LOGDIR="${TMPDIR:-/tmp}/desire-release-gates-${V}-${RUN_ID}"
mkdir -p "$LOGDIR"
RECEIPT="tests/.release-gates-${V}.json"
DEV_LOG="$LOGDIR/dev-build.log"
REL_LOG="$LOGDIR/release-build.log"

log() { printf '\n\033[1;36m── %s ──\033[0m\n' "$*"; }
note() { printf '%s\n' "$*" >> "$LOGDIR/notes.txt"; }

# 互斥：两个闸门实例互抢 8799/构建目录会互相打断。
LOCK="/tmp/desire-release-gates.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  echo "另一个闸门正在运行（锁：${LOCK}）——等它结束或 rmdir 后再试" >&2
  exit 1
fi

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

# bash 的 EXIT trap 只有一个：收尾（记退出码、退实例、清隔离偏好域、删锁）合并成一个
# 函数，并且必须在装 trap **之前**定义——trap 里调用未定义的函数会让收尾半途中断、
# 留下死锁。Ctrl-C / TERM 只转成正常退出，让同一个收尾函数跑。
cleanup() {
  local rc=$?
  note "EXIT rc=${rc} at $(date +%H:%M:%S)"
  quit_instance 2>/dev/null || true
  defaults delete me.siwi.Desire.automation 2>/dev/null || true
  rmdir "$LOCK" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# 不装 ERR trap：`set -E` 下它对 if/&& 里的非零状态也会触发，notes 里全是噪音；
# 真正有用的是 cleanup 记的 EXIT rc，配合各格自己的日志定位。

# 回执每格完成即落盘（未到的格不在文件里）。
update_state() { # update_state <gate> <status> <detail>
  python3 - "$V" "$COMMIT_SHA" "$RECEIPT" "$LOGDIR" "$1" "$2" "$3" <<'PY'
import json, os, sys, time
v, commit, path, logdir, gate, status, detail = sys.argv[1:8]
receipt = {"version": v, "commit": commit, "gates": {}}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as fh:
            saved = json.load(fh)
        if saved.get("commit") == commit:   # 别的提交留下的半截回执不并入
            receipt = saved
    except (OSError, ValueError):
        pass
receipt["version"], receipt["commit"], receipt["logDir"] = v, commit, logdir
receipt.setdefault("gates", {})[gate] = {"status": status, "detail": detail}
receipt["generatedAt"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(receipt, fh, ensure_ascii=False, indent=2, sort_keys=True)
    fh.write("\n")
os.replace(tmp, path)
PY
}

inh() { # inh <gate>：0 = 该闸门已有继承的 passed
  eval "[ -n \"\${RH_$1:-}\" ]"
}
selected() { # selected <gate>：默认闸门，或 --only 点了名
  if [ -z "$ONLY" ]; then
    case " ${DEFAULT_GATES} " in *" $1 "*) return 0 ;; esac
    return 1
  fi
  case ",${ONLY}," in *",$1,"*) return 0 ;; esac
  return 1
}
runs() { selected "$1" && ! inh "$1"; }
allowed_not_run() {
  case ",${ALLOW_NOT_RUN}," in *",$1,"*) return 0 ;; esac
  return 1
}

# 函数一律先定义、后使用（含 --resume 分支与 trap）。
# 工作区必须干净——--resume 只豁免回执文件本身（带失败格的回执不提交，天生是脏的）。
[ -z "$(git status --porcelain | grep -v "tests/.release-gates-${V}.json")" ] \
  || { echo "工作区必须干净（回执要提交；--resume 只豁免回执文件本身）" >&2; exit 2; }

# ── --resume：继承上次回执里已绿的闸门 ──────────────────────────
if [ "$RESUME" = 1 ]; then
  [ -f "$RECEIPT" ] || { echo "--resume：找不到上一次回执 ${RECEIPT}" >&2; exit 2; }
  eval "$(python3 - "$RECEIPT" <<'PY'
import json, shlex, subprocess, sys
path = sys.argv[1]
def refuse(message):
    print("echo " + shlex.quote("--resume：" + message) + " >&2; exit 2", flush=True)
    raise SystemExit(0)
try:
    with open(path, encoding="utf-8") as fh:
        saved = json.load(fh)
except (OSError, ValueError) as exc:
    refuse(f"上一次回执读不出来（{exc}）")
old = saved.get("commit") or ""
if not old:
    refuse("上一次回执没有记录 commit")
changed = subprocess.run(["git", "diff", "--name-only", old, "HEAD"],
                         capture_output=True, text=True)
if changed.returncode != 0:
    refuse("读不到上次回执的提交（不是 HEAD 的祖先）——全部重跑")
stale = [p for p in changed.stdout.splitlines() if p
         and not p.startswith("tests/.release-gates-")
         and not p.startswith(("CHANGELOG.md", "docs/", "website/", ".gitignore", "AGENTS.md"))]
if stale:
    refuse("上次回执之后代码/测试/工具/脚本有变更，必须重跑全部闸门：\n  " + "\n  ".join(stale))
for gate in ("harness", "190", "agentEval", "releaseBuild", "smoke", "perf"):
    row = (saved.get("gates") or {}).get(gate) or {}
    if row.get("status") == "passed":
        print(f"RH_{gate}=passed")
        print("RD_" + gate + "=" + shlex.quote(row.get("detail") or ""))
PY
)" || exit 2
  INHERITED=""
  for gate in $ALL_GATES; do
    if inh "$gate"; then INHERITED="${INHERITED} ${gate}"; fi
  done
  echo "↺ --resume 继承已绿闸门：${INHERITED:-（无——全部重跑）}"
fi

# 新回执从当前提交重新起算：先把继承来的已绿格落盘。
rm -f "$RECEIPT" "${RECEIPT}.tmp"
for gate in $ALL_GATES; do
  if inh "$gate"; then
    rd="RD_${gate}"
    update_state "$gate" passed "${!rd}"
  fi
done
PLAN=""
for gate in $ALL_GATES; do
  if runs "$gate"; then PLAN="${PLAN} ${gate}"; fi
done
echo "本次执行：${PLAN:-（无——全部继承）}    默认闸门：${DEFAULT_GATES}    提交：${COMMIT_SHA:0:8}"

# ── Debug 构建 + 重签（只服务 harness / 190 / agentEval）──────
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DD="$HOME/Library/Developer/Xcode/DerivedData/Desire-hbuosbcslivcaccbwvsoztxghzj"
if runs harness || runs 190 || runs agentEval; then
  log "Debug 构建（增量；警告只记录不阻塞）+ adhoc 重签"
  xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug \
    -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO > "$DEV_LOG" 2>&1 \
    || { echo "Debug 构建失败，见 ${DEV_LOG}" >&2; exit 1; }
  grep -q "BUILD SUCCEEDED" "$DEV_LOG" || { echo "Debug 构建未成功，见 ${DEV_LOG}" >&2; exit 1; }
  # appintentsmetadataprocessor 的 "Metadata extraction skipped" 不是代码警告（AGENTS 豁免）。
  # 2026-12-15：警告只记录不阻塞（warning 不是 error；用户决定放宽 zero-warnings 硬门）。
  DEV_WARN=$(grep "warning:" "$DEV_LOG" | grep -v "appintentsmetadataprocessor" | wc -l | tr -d ' ' || true)
  if [ "${DEV_WARN:-0}" -gt 0 ]; then
    echo "Debug 构建有 ${DEV_WARN} 条警告（非阻塞，见 ${DEV_LOG}）" >&2
    grep "warning:" "$DEV_LOG" | grep -v "appintentsmetadataprocessor" | head -5 >&2 || true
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
    > "$LOGDIR/codesign.log" 2>&1 || { echo "adhoc 重签失败，见 ${LOGDIR}/codesign.log" >&2; exit 1; }
  rm -f "$ENT"
  echo "Debug 产物：${SIGNED_APP}"
fi

fail_or_not_run() { # fail_or_not_run <gate>：stdout 只输出状态词（调用方用 $( ) 接）
  local gate="$1"
  if allowed_not_run "$gate"; then
    echo "  ⚠ ${gate} 未通过（按 --allow-not-run 记 not_run）" >&2
    note "${gate} not_run（--allow-not-run）"
    echo "not_run"
  else
    echo "  ✗ ${gate} 未通过（日志见 ${LOGDIR}）" >&2
    echo "failed"
  fi
}

# 每格一个函数：成功返回 0 并把成绩行放进 DETAIL；失败返回非 0。
do_harness() {
  bash tests/run.sh > "$LOGDIR/harness.log" 2>&1 || return 1
  DETAIL=$(grep -oE "纯逻辑单测：[0-9]+ 项，失败 0 项" "$LOGDIR/harness.log" | tail -1 || true)
}
do_190() {
  bash tests/run-190.sh > "$LOGDIR/190.log" 2>&1 || return 1
  DETAIL=$(grep -oE "ALL PASS（[0-9]+ 项）|FAILED [0-9]+/[0-9]+" "$LOGDIR/190.log" | tail -1 || true)
}
do_agentEval() {
  quit_instance
  tools/launch-hermetic.sh --fresh --lang en > "$LOGDIR/eval-launch.log" 2>&1 || true
  wait_bridge || return 1
  sleep 2
  python3 tests/agent-eval.py --cleanup > "$LOGDIR/agent-eval.log" 2>&1 || return 1
  DETAIL=$(grep -oE "评估结果：[0-9]+/[0-9]+ 通过" "$LOGDIR/agent-eval.log" | tail -1 || true)
}
do_releaseBuild() {
  xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Release \
      -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO > "$REL_LOG" 2>&1 || return 1
  grep -q "BUILD SUCCEEDED" "$REL_LOG" || return 1
  # 增量构建只重编改动的文件；警告只记录不阻塞发版（2026-12-15 用户决定放宽）。
  REL_WARN=$(grep "warning:" "$REL_LOG" | grep -v "appintentsmetadataprocessor" | wc -l | tr -d ' ' || true)
  if [ "${REL_WARN:-0}" -gt 0 ]; then
    echo "Release 构建有 ${REL_WARN} 条警告（非阻塞，见 ${REL_LOG}）"
    grep "warning:" "$REL_LOG" | grep -v "appintentsmetadataprocessor" | head -5 >&2 || true
    DETAIL="增量 Release 构建通过（警告 ${REL_WARN} 条，非阻塞）"
  else
    DETAIL="增量 Release 构建通过（零警告）"
  fi
}
do_smoke() {
  quit_instance
  tools/launch-hermetic.sh --fresh --release > "$LOGDIR/smoke-launch.log" 2>&1 || true
  wait_bridge || return 1
  sleep 2
  python3 tests/release-smoke.py > "$LOGDIR/smoke.log" 2>&1 || return 1
  DETAIL=$(grep -oE "发版冒烟：[0-9]+/[0-9]+ 通过" "$LOGDIR/smoke.log" | tail -1 || true)
}
do_perf() { # 后台封闭实例上跑（不占前台）；按需点名，不进默认路径
  python3 tests/perf-probe.py --config release > "$LOGDIR/perf.log" 2>&1 || return 1
  DETAIL=$(grep -oE "[0-9]+/[0-9]+" "$LOGDIR/perf.log" | tail -1 || true)
  quit_instance
}

ARGS=()
ANY_FAILED=0
for gate in $ALL_GATES; do
  if inh "$gate"; then
    rd="RD_${gate}"
    log "${gate}（--resume 继承）"
    echo "  ↺ ${!rd}"
    ARGS+=("$gate" "passed" "${!rd}")
    continue
  fi
  if ! selected "$gate"; then
    ARGS+=("$gate" "skipped" "")
    continue
  fi
  log "${gate}"
  DETAIL=""
  if "do_${gate}"; then
    STATUS="passed"
    echo "  ✓ ${DETAIL:-通过}"
  else
    STATUS=$(fail_or_not_run "${gate}")
  fi
  update_state "${gate}" "${STATUS}" "${DETAIL}"
  ARGS+=("$gate" "${STATUS}" "${DETAIL}")
  if [ "${STATUS}" = "failed" ]; then ANY_FAILED=1; fi
done

# ── 回执 ──────────────────────────────────────────────────
python3 - "$V" "$COMMIT_SHA" "$RECEIPT" "$REASON" "$LOGDIR" "${ARGS[@]}" <<'PY'
import json, sys, time
v, commit, path, reason, logdir, *rest = sys.argv[1:]
receipt = {
    "version": v,
    "commit": commit,
    "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
    "logDir": logdir,
    "scope": "默认闸门 = releaseBuild + smoke（全自动）；harness 由 release.sh 跑；"
             "190/agentEval/perf 按需 --only 点名",
    "signing": "Release: CODE_SIGNING_ALLOWED=NO（正式签名在云端）；Debug（按需闸门）: adhoc"
               "（calendars、apple-events、disable-library-validation）",
    "gates": {},
}
for gate, status, detail in zip(rest[0::3], rest[1::3], rest[2::3]):
    row = {"status": status, "detail": detail}
    if status == "not_run":
        row["reason"] = reason or "operator allowed not_run"
    receipt["gates"][gate] = row
with open(path, "w", encoding="utf-8") as fh:
    json.dump(receipt, fh, ensure_ascii=False, indent=2, sort_keys=True)
    fh.write("\n")
print("回执：{}".format(path))
PY

if [ "${ANY_FAILED}" = 1 ]; then
  echo "" >&2
  echo "✗ 有闸门失败——回执已写（含 failed 状态）。先看 ${LOGDIR} 里的日志修因，再 --resume 只补未过的格；未提交。" >&2
  exit 1
fi

if [ "$COMMIT" = 1 ]; then
  git add -- "$RECEIPT"
  git commit -q -m "chore(release): v${V} gate receipt" || echo "（回执无变化，跳过提交）"
  echo "✓ 回执已提交（$(git log -1 --format=%h)）"
fi
echo ""
python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print('✓ 闸门：'+'  '.join(f\"{g}={d['gates'][g]['status']}\" for g in sys.argv[2:]))" "$RECEIPT" $ALL_GATES
