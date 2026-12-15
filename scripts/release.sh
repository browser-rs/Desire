#!/bin/bash
# Desire 发版（2026-12-16 起默认本地构建上传；--cloud 走原 GitHub Actions 轨道）
#
#   scripts/release.sh 0.9.28              # 从 main 建 release/v0.9.28 → 冻结/推送 → 本地双架构构建+上传+验证
#   scripts/release.sh 0.9.28 --cloud      # 云端轨道（release.yml，固定 xcode-27 / Xcode 27.1）
#   scripts/release.sh 0.9.28 --cloud --build-only # 云端只构建自检（publish=false，不建 tag）
#   scripts/release.sh --status            # 看最近几次 Release 工作流
#
# 保证与不阻塞（2026-12-15 重设计；2026-12-16 本地默认）：
#   • 发版在独立 release/v<版本> 分支上冻结与打 tag；main 不冻结，可继续下一版开发。
#     失败时修复 cherry-pick 回 release 分支重跑（版本号/CHANGELOG 幂等）。
#   • 默认本地构建上传：scripts/release-local.sh 双架构 Release 构建 → 签名 → 打包 →
#     gh release create --target 已验证 SHA → 逐资产上传/校验。hosted xcode-27 runner
#     容量不足（2026-12-15 v0.9.27 实测排队 15 分钟被取消）时不受影响；`--cloud` 保留
#     云端轨道（preflight 快速失败 + 双架构 clean 构建；编译警告只报告不阻塞）。
#   • 本地/云端都只在构建全部通过后创建 tag（gh release create --target 已验证 SHA）；
#     构建失败则 tag/Release 都不存在。publish 幂等：重复上传只补缺失/不同 digest 资产。
#   • 本地构建失败/上传失败可直接重跑 scripts/release-local.sh <版本> --from package|publish|verify。
#
# 触发前本地验证（发版构建同编译器，但仍建议）：
#   • bash tests/run.sh（脚本自带）
#   • 动了浏览器/Agent 运行路径 → python3 tests/execution-e2e.py（约 15 分钟，全绿）
#   • 结构/视觉改动 → 按 AGENTS.md 的桥/快照手法走查

set -euo pipefail

log() { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
die() { printf '\n\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

REPO_ROOT="$(git rev-parse --show-toplevel)" || die "不在 git 仓库里"
cd "$REPO_ROOT"
ORIGIN_URL=$(git remote get-url origin)
GH_REPO=$(printf '%s' "$ORIGIN_URL" | sed -E 's#^git@[^:]+:##; s#^https?://[^/]+/##; s#\.git$##')
command -v gh >/dev/null || die "需要 gh CLI"
gh auth status >/dev/null 2>&1 || die "gh 未登录"

if [ "${1:-}" = "--status" ]; then
  gh run list --repo "$GH_REPO" --workflow release.yml --limit 8
  echo ""
  gh release list --repo "$GH_REPO" --limit 3
  exit 0
fi

V=""
BUILD_ONLY=0
CLOUD=0
for arg in "$@"; do
  case "$arg" in
    --cloud) CLOUD=1 ;;
    --build-only) BUILD_ONLY=1 ;;
    -*) die "未知参数：$arg" ;;
    *) if [ -z "$V" ]; then V="$arg"; else die "多余参数：$arg"; fi ;;
  esac
done
if [ "$BUILD_ONLY" = 1 ] && [ "$CLOUD" = 0 ]; then CLOUD=1; fi
[ -n "$V" ] || { sed -n '2,23p' "$0" | sed 's/^# \?//'; exit 1; }
case "$V" in v*) die "版本号不要带 v 前缀：scripts/release.sh ${V#v}" ;; esac
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "版本号格式应为 X.Y.Z：$V"
TAG="v$V"

[ -z "$(git status --porcelain)" ] || die "工作区必须干净——先提交或暂存当前变更"

# ── 发版分支隔离（2026-12-15 用户要求）─────────────────────
# 发版在独立的 release/v<version> 分支上冻结/打 tag；main 保持可继续推进下一版。
# 失败重试：修复提交 cherry-pick 回该分支，再在本分支重跑 release-gates + release.sh。
REL_BRANCH="release/v$V"
CURRENT_BRANCH="$(git branch --show-current)"
if git show-ref --verify --quiet "refs/heads/$REL_BRANCH"; then
  [ "$CURRENT_BRANCH" = "$REL_BRANCH" ] \
    || die "发版分支 $REL_BRANCH 已存在；重试/修复请切到 $REL_BRANCH 后运行（main 继续下一版开发）"
  echo "续跑已有发版分支 $REL_BRANCH"
elif git ls-remote --exit-code --heads origin "$REL_BRANCH" >/dev/null 2>&1; then
  git fetch -q origin "$REL_BRANCH:$REL_BRANCH" || die "无法取回远端发版分支 $REL_BRANCH"
  git checkout -q "$REL_BRANCH" || die "无法切到发版分支 $REL_BRANCH"
  echo "已切到远端发版分支 ${REL_BRANCH}（续跑）"
else
  [ "$CURRENT_BRANCH" = "main" ] || die "新发版必须从 main 创建 ${REL_BRANCH}（当前在 ${CURRENT_BRANCH}）"
  git checkout -q -b "$REL_BRANCH" || die "无法创建发版分支 $REL_BRANCH"
  echo "已从 main 创建发版分支 ${REL_BRANCH}（main 不随发版冻结，可继续推进下一版）"
fi

if [ "$BUILD_ONLY" = 0 ]; then
  if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then die "本地已有 tag $TAG"; fi
  if gh release view "$TAG" --repo "$GH_REPO" >/dev/null 2>&1; then die "远端已有 release $TAG"; fi
fi

# ── 1. CHANGELOG ────────────────────────────────────────────
log "CHANGELOG"
python3 - <<'PYCLEAN'
import re
p = "CHANGELOG.md"
s = open(p).read()
m = re.match(r"## \[Unreleased\]\s*\n+(?=## \[)", s)
if m:
    open(p, "w").write(s[m.end():])
    print("已移除空的 [Unreleased] 空壳")
PYCLEAN
python3 scripts/changelog.py verify || die "CHANGELOG 结构问题"

if grep -qF "## [$TAG]" CHANGELOG.md; then
  echo "已有 $TAG 段（续跑场景），跳过冻结"
else
  python3 - "$TAG" "$(date +%F)" <<'PYF' || die "自动冻结失败——[Unreleased] 里没有条目"
import re, sys
tag, today = sys.argv[1], sys.argv[2]
p = "CHANGELOG.md"
s = open(p).read()
m = re.search(r"(?m)^## \[Unreleased\]\s*$", s)
if not m:
    sys.exit(1)
head = m.end()
nxt = re.search(r"(?m)^## \[", s[head:])
end = head + nxt.start() if nxt else len(s)
if not re.search(r"(?m)^- ", s[head:end]):
    sys.exit(2)
s = s[:m.start()] + f"## [{tag}] - {today}" + s[head:]
open(p, "w").write(s)
print(f"已冻结 {tag}")
PYF
fi

# ── 2. 版本号（幂等：续跑不重复加构建号）──────────────────
log "版本号 → $V"
PBX="apps/macos/Desire.xcodeproj/project.pbxproj"
CURRENT_VERSION=$(grep -m1 "MARKETING_VERSION = " "$PBX" | grep -o '[0-9.]\+')
CURRENT_BUILD=$(grep -m1 "CURRENT_PROJECT_VERSION = " "$PBX" | grep -o '[0-9]\+')
[ -n "$CURRENT_BUILD" ] || die "读不到 CURRENT_PROJECT_VERSION"
if [ "$CURRENT_VERSION" = "$V" ]; then
  NEXT_BUILD="$CURRENT_BUILD"
  echo "构建号保持 ${NEXT_BUILD}（续跑）"
else
  NEXT_BUILD=$((CURRENT_BUILD + 1))
  sed -i '' "s/MARKETING_VERSION = [0-9.]*;/MARKETING_VERSION = $V;/g" "$PBX"
  sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = ${NEXT_BUILD};/g" "$PBX"
  echo "构建号 → ${NEXT_BUILD}"
fi
grep -q "MARKETING_VERSION = $V;" "$PBX" || die "pbxproj 版本号替换失败"

# What's New 闸门（v0.8.98 结构化后立）：本次发布必须有亮点记录（≥3 条）。
python3 tests/check-whatsnew.py --require "$V" || die "What's New 未更新——先补当版亮点（tests/check-whatsnew.py）"

if [ -f website/index.html ]; then
  sed -i '' "s/\"softwareVersion\": \"[0-9.]*\"/\"softwareVersion\": \"$V\"/; \
              s/下载 Desire <span class=\"ver\">v[0-9.]*<\/span>/下载 Desire <span class=\"ver\">v$V<\/span>/; \
              s/当前版本 <b>v[0-9.]*<\/b>/当前版本 <b>v$V<\/b>/; \
              s/Desire-v[0-9.]*-macos-arm64\.zip，双击解压即可。/Desire-v$V-macos-arm64.zip，双击解压即可。/" website/index.html
  # 英文页同源同步（2026-12-08：en 页曾停在 0.8.51，只有中文页被 release.sh 改）。
  if [ -f website/en/index.html ]; then
    sed -i '' "s/\"softwareVersion\": \"[0-9.]*\"/\"softwareVersion\": \"$V\"/; \
                s/Download for macOS <span>v[0-9.]*<\/span>/Download for macOS <span>v$V<\/span>/; \
                s/Latest version: v[0-9.]*/Latest version: v$V/" website/en/index.html
  fi
  echo "website 版本号已同步（zh + en）"
fi
if [ -f website/llms.txt ]; then
  sed -i '' "s/Current version: [0-9.]*[^)]*)/Current version: $V (${TODAY:-$(date '+%-d %B %Y')})/" website/llms.txt
fi
if [ -f website/sitemap.xml ]; then
  python3 - "website/sitemap.xml" "$(date +%F)" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
# 只刷新首页与 /en/ 的 lastmod，其余页面（dpp/gallery）各自维护。
text = re.sub(r"(<loc>https://desire\.mankong\.icu/(?:en/)?</loc>\s*<lastmod>)[^<]+(</lastmod>)",
              lambda m: m.group(1) + sys.argv[2] + m.group(2), text)
path.write_text(text)
PY
fi

# ── 2b. 版本同步断言（v0.9.19 F6）──────────────────────────
# sed 的模式匹配不上时是静默的：不校验就把旧版本发出去（历史上 en 页曾停在 0.8.51）。
log "版本同步断言"
grep -q "MARKETING_VERSION = $V;" "$PBX" || die "pbxproj MARKETING_VERSION 未同步到 $V"
grep -q "CURRENT_PROJECT_VERSION = ${NEXT_BUILD};" "$PBX" || die "pbxproj 构建号未同步到 ${NEXT_BUILD}"
grep -qF "\"softwareVersion\": \"$V\"" website/index.html || die "中文产品页 softwareVersion 未同步到 $V"
if [ -f website/en/index.html ]; then
  grep -qF "\"softwareVersion\": \"$V\"" website/en/index.html || die "英文产品页 softwareVersion 未同步到 $V"
fi
if [ -f website/llms.txt ]; then
  grep -qF "Current version: $V" website/llms.txt || die "llms.txt 版本行未同步到 $V"
fi
if [ -f website/sitemap.xml ]; then
  grep -qF "<lastmod>$(date +%F)</lastmod>" website/sitemap.xml || die "sitemap 首页 lastmod 未更新为 $(date +%F)"
fi
echo "版本同步断言通过（pbxproj 2 处 + 产品页 zh/en + llms.txt + sitemap）"

# ── 2c. 闸门回执（v0.9.20 H7）──────────────────────────────
log "发版闸门回执"
python3 scripts/check-gate-receipt.py "$V" \
  || die "闸门回执缺失/过期/有失败——先跑 scripts/release-gates.sh $V 并提交回执"

# ── 3. 纯逻辑单测（40 秒）──────────────────────────────────
log "纯逻辑单测"
bash tests/run.sh || die "单测未过——别把本地 40 秒能发现的问题带进发版"

# ── 3b. Rust 质量门（R1，v0.9.6）────────────────────────────
# v0.9.5 首轮发版红在 rustfmt：本地只跑 Swift 单测，云端 rust job 才发现。
# 这里复用 CI 的同一套门（fmt/clippy/test），失败即退出、不推 main。
log "Rust 质量门（fmt / clippy -D warnings / test）"
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
command -v cargo >/dev/null 2>&1 \
  || die "cargo 不可用——发版要求本地跑过与 CI 相同的 Rust 门"
bash scripts/check-rust.sh \
  || die "Rust 质量门未过（cargo fmt/clippy/test）——修完再发"

# ── 4. 提交 + 推送 ─────────────────────────────────────────
log "提交并推送"
git add -- CHANGELOG.md website/index.html website/en/index.html website/llms.txt website/sitemap.xml "$PBX"
UNEXPECTED=$(git diff --cached --name-only | while IFS= read -r p; do
  if [[ "$p" != "CHANGELOG.md" && "$p" != "website/index.html" && "$p" != "website/en/index.html" && "$p" != "website/llms.txt" && "$p" != "website/sitemap.xml" && "$p" != "$PBX" ]]; then
    printf '%s\n' "$p"
  fi
done)
[ -z "$UNEXPECTED" ] || die "staging 出现未允许文件：$UNEXPECTED"
git diff --cached --quiet || git commit -m "release(v$V): v$V — freeze changelog and bump version (${NEXT_BUILD})"
git push -u origin "$REL_BRANCH"
HEAD_SHA=$(git rev-parse HEAD)

# ── 5. 发布：默认本地构建上传；--cloud 走原云端轨道 ──────────
if [ "$CLOUD" = 0 ]; then
  log "本地构建并上传 Release（scripts/release-local.sh）"
  GH_REPO="$GH_REPO" bash "$REPO_ROOT/scripts/release-local.sh" "$V" --from build \
    || die "本地构建/上传失败——修复后可重跑 scripts/release-local.sh $V --from package|publish|verify（${REL_BRANCH} 已推送）"
  echo "分支   : ${REL_BRANCH}（tag 指向 ${HEAD_SHA:0:8}；main 可继续下一版开发）"
  echo "成功后 : git checkout main && git merge $REL_BRANCH && git push origin main（把冻结的版本号/CHANGELOG 合回 main）"
  exit 0
fi

# ── 5b. 触发云端（备用轨道）────────────────────────────────
log "触发云端发版（构建全绿后才建 tag）"
gh workflow run release.yml --repo "$GH_REPO" --ref "$REL_BRANCH" \
  -f version="$V" -F publish="$([ "$BUILD_ONLY" = 1 ] && echo false || echo true)" \
  || die "无法触发 release.yml（workflow 文件是否已推到 ${REL_BRANCH}？）"

RUN_ID=""
RUN_URL=""
for _ in $(seq 1 30); do
  MATCH=$(gh run list --repo "$GH_REPO" --workflow release.yml --limit 20 \
    --json databaseId,headSha,event,url \
    --jq ".[] | select(.event == \"workflow_dispatch\" and .headSha == \"$HEAD_SHA\") | [.databaseId, .url] | @tsv" \
    | sort -nr | head -1)
  if [ -n "$MATCH" ]; then
    RUN_ID=$(printf '%s' "$MATCH" | cut -f1)
    RUN_URL=$(printf '%s' "$MATCH" | cut -f2)
    break
  fi
  sleep 2
done

if [ -z "$RUN_ID" ]; then
  for id in $(gh run list --repo "$GH_REPO" --workflow release.yml --limit 10 \
      --json databaseId,headSha,event \
      --jq ".[] | select(.event == \"workflow_dispatch\" and .headSha != \"$HEAD_SHA\") | .databaseId"); do
    gh run cancel "$id" --repo "$GH_REPO" >/dev/null 2>&1 || true
  done
  die "没有找到本次提交的云端运行（调度可能解析到了更新的 ${REL_BRANCH}）——已取消错位运行，请重跑本命令"
fi

log "已触发（本地可以继续开发）"
echo "run    : $RUN_URL"
if [ "$BUILD_ONLY" = 1 ]; then
  echo "模式   : 仅构建自检（publish=false，不会建 tag）"
else
  echo "模式   : preflight 单测 + 双架构构建全绿（警告不阻塞）→ 自动创建 tag $TAG 并发布；失败则无 tag"
fi
echo "进度   : gh run watch $RUN_ID"
echo "状态   : scripts/release.sh --status"
echo "分支   : ${REL_BRANCH}（tag 指向 ${HEAD_SHA:0:8}；main 可继续下一版开发）"
echo "成功后 : git checkout main && git merge $REL_BRANCH && git push origin main（把冻结的版本号/CHANGELOG 合回 main）"
echo "说明   : tag 由云端工作流在建 tag 后才存在于远端——本地 git fetch --tags 同步（本仓库已配 fetch.tagOpt=--tags，日常 fetch 自动带）"
