#!/bin/bash
# 封闭启动开发实例（v0.8.76）：文件存储与系统偏好一起隔离，不碰用户的任何数据。
#
# 用法：tools/launch-hermetic.sh [dataDir|--fresh] [--activate] [--release] [--app PATH]
#       默认 /tmp/desire-e2e/data
#
#   --fresh      每次新建唯一 data-dir（/tmp/desire-e2e-XXXXXX）并把路径打出来；
#                连续跑套件时用它能避免上一次的缩放/标签/阅读进度污染基线。
#                同时清空隔离偏好域（固定域会跨实例继承，例如下载时段窗口）。
#   --release    跑 Release 产物（perf-probe 的阈值是 Release 口径）；默认 Debug。
#                Release 产物与安装版同 bundle id——寻址一律按这份 bundle 路径。
#   --app PATH   跑指定的 app 包（发布包冒烟：把 Release 资产解到临时目录后指过去），
#                必须是绝对路径；拒绝 /Applications 下的包（那是用户的安装版）。
#                结束旧实例按这份路径匹配，不碰别的 Desire。
#   --arg X      追加一个应用启动参数（可重复），例如 --arg --no-ffmpeg 模拟没装 ffmpeg。
#   --lang X     钉应用语言（经 -AppleLanguages 启动参数；评估用 en，让模型可见的
#                工具回执不随系统语言漂移，v0.9.20 H0）。不影响用户偏好。
#   --activate   启动后立即激活并等 /state.isActive=true（给确实需要 key 窗口的检查）。
#                默认后台启动（open -g）：导航/新标签/读状态/首窗计时都不需要前台
#                （2026-12-13 实测后台首窗 338ms；旧结论"后台首窗会记成 ~20s"已不成立）。
#                后台启动的实例**不借用就拿不住前台**（应用侧守卫，v0.9.21）：被激活会
#                立刻还回去；要前台就 --activate，或借一次（POST /app/focus borrow）。
#
#   --data-dir   重定向 Desire 主目录（会话/记忆/档案/技能/工作区）。
#                应用内的全部偏好读写经 AppPrefs 走独立的命名域
#                （~/Library/Preferences/me.siwi.Desire.automation.plist），
#                不进用户自己的偏好；全部密钥读写经 KeychainService 走
#                <dataDir>/keychain/ 文件库，不碰系统钥匙串（连读都不读）。
#                应用在封闭模式下会自检这两点，不成立即拒绝启动
#                （HermeticLaunchGuard）。
#
# 后台启动（open -g），不抢前台。需要浏览器的用例由调用方自行激活；用户正在用
# 机器时不要激活。
#
# 隔离后偏好是全新的一份：依赖既有设置的套件（访问等级、通知策略等）要经桥在
# 实例内设置。启动后用 /state 的 startup 四项断言封闭性：dataDir、
# prefs == "isolated"、secrets == "file"、windowFrames == "blocked"（窗口位置自动
# 保存走 UserDefaults.standard，由 HermeticWindowAutosave 掐断）。
# 清理隔离域：defaults delete me.siwi.Desire.automation
set -euo pipefail

DATA=""
ACTIVATE=0
FRESH=0
CONFIG=Debug
EXPECT_DATA=0
EXPECT_ARG=0
EXPECT_LANG=0
EXPECT_APP=0
APP_OVERRIDE=""
EXTRA_ARGS=()
for arg in "$@"; do
  if [ "$EXPECT_DATA" = "1" ]; then
    DATA="$arg"
    EXPECT_DATA=0
    continue
  fi
  if [ "$EXPECT_APP" = "1" ]; then
    APP_OVERRIDE="$arg"
    EXPECT_APP=0
    continue
  fi
  if [ "$EXPECT_ARG" = "1" ]; then
    EXTRA_ARGS+=("$arg")
    EXPECT_ARG=0
    continue
  fi
  if [ "$EXPECT_LANG" = "1" ]; then
    EXTRA_ARGS+=("-AppleLanguages" "($arg)")
    EXPECT_LANG=0
    continue
  fi
  case "$arg" in
    --activate) ACTIVATE=1 ;;
    --release) CONFIG=Release ;;
    --app) EXPECT_APP=1 ;;
    --fresh) DATA="$(mktemp -d /tmp/desire-e2e-XXXXXX)"; FRESH=1 ;;
    --data-dir) EXPECT_DATA=1 ;;
    --arg) EXPECT_ARG=1 ;;
    --lang) EXPECT_LANG=1 ;;
    -h|--help)
      sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*) echo "unknown option: $arg" >&2; exit 2 ;;
    *) [ -z "$DATA" ] && DATA="$arg" ;;
  esac
done
DATA="${DATA:-/tmp/desire-e2e/data}"
case "$DATA" in /*) ;; *) DATA="$PWD/$DATA" ;; esac

if [ -n "$APP_OVERRIDE" ]; then
  # 指定包（发布包冒烟）：只认绝对路径，且绝不指向 /Applications——那里的同名包是
  # 用户日常开着的正式版，--app 的包要按路径被结束，指错了就是事故。
  case "$APP_OVERRIDE" in
    /*) ;;
    *) echo "--app 需要绝对路径：$APP_OVERRIDE" >&2; exit 2 ;;
  esac
  case "$APP_OVERRIDE" in
    /Applications/*|/System/*)
      echo "拒绝：--app 不能指向 /Applications 或 /System 下的包（那是安装版，不是测试实例）" >&2
      exit 2 ;;
  esac
  APP="$APP_OVERRIDE"
  if [ ! -d "$APP" ]; then
    echo "找不到 app 包：$APP" >&2
    exit 1
  fi
  CONFIG="custom"
  # pkill/pgrep -f 用的是正则：把路径里的特殊字符转义掉，按字面匹配。
  KILL_PATTERN="$(printf '%s' "$APP" | sed 's/[][\.*^$]/\\&/g')"
else
  # 按**可执行文件** mtime 选最新构建：增量构建不会更新 .app 目录自身的 mtime，
  # 而本机可能同时存在 release-local 的 x86_64 DerivedData（无 Rosetta 时打不开，
  # LaunchServices 报 -10669）——按 .app 目录 mtime 会误选旧架构产物。
  APP_BIN="$(ls -td "$HOME"/Library/Developer/Xcode/DerivedData/Desire-*/Build/Products/$CONFIG/Desire.app/Contents/MacOS/Desire 2>/dev/null | head -1 || true)"
  if [ -n "$APP_BIN" ]; then
    APP="$(dirname "$(dirname "$(dirname "$APP_BIN")")")"
  else
    APP=""
  fi
  if [ -z "$APP" ] || [ ! -d "$APP" ]; then
    echo "找不到 $CONFIG 构建产物；先执行 xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration $CONFIG build" >&2
    exit 1
  fi
  KILL_PATTERN="DerivedData/Desire-.*/Build/Products/"
fi

mkdir -p "$DATA"

# 只结束测试实例（默认按 DerivedData 路径匹配，Debug 与 Release 产物都算；--app 时按
# 那份包的路径）——桥端口只有一个；/Applications 的安装版不受影响。
# 先 SIGTERM（应用会走 NSApp.terminate → 会话 flush）；强杀会跳过退出路径，
# 下一次启动可能没有主窗（2026-10-20 实测）。等不到再 -9 兜底。
pkill -TERM -f "$KILL_PATTERN" 2>/dev/null || true
for _ in $(seq 1 20); do
  pgrep -f "$KILL_PATTERN" >/dev/null 2>&1 || break
  sleep 0.25
done
pkill -9 -f "$KILL_PATTERN" 2>/dev/null || true
sleep 0.5

# --fresh 也清掉隔离偏好域：固定域会跨实例继承（观察到的真实事故：上一个
# 测试设的下载时段窗口把 190 的下载测试卡在窗口外）。旧实例已结束，清安全。
if [ "$FRESH" = "1" ]; then
  defaults delete me.siwi.Desire.automation 2>/dev/null || true
fi

# --activate 的实例本来就是给要前台的检查用的：带上 --foreground-allowed，应用侧的
# 前台守卫不装（不带这个参数的实例没借用就留不住前台）。
if [ "$ACTIVATE" = "1" ]; then
  EXTRA_ARGS+=("--foreground-allowed")
fi

# -n：Release 产物与安装版同 bundle id，安装版开着时也要起新实例而不是激活它。
# bash 3.2 + set -u：空数组不能直接展开
open -g -n "$APP" --args --automation "--data-dir=$DATA" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

if [ "$ACTIVATE" = "1" ]; then
  for _ in $(seq 1 20); do
    # 按路径激活：正式版与开发构建同名，按应用名字激活会点到用户开着的正式版。
    open -a "$APP" >/dev/null 2>&1 || true
    if curl -s --max-time 1 http://127.0.0.1:8799/state 2>/dev/null | grep -q '"isActive":true'; then
      break
    fi
    sleep 0.4
  done
fi

echo "dataDir:       $DATA"
echo "prefs domain:  me.siwi.Desire.automation"
echo "app:           $APP"
echo "config:       $CONFIG"
echo "activated:     $ACTIVATE"
