#!/bin/bash
# release-local.sh — 本机编译双架构 Release 并上传 GitHub Release（不依赖云端构建 runner）。
#
# 用法：
#   scripts/release-local.sh <版本号>                    # 完整：build → package → publish → verify
#   scripts/release-local.sh <版本号> --from package     # 跳过构建，复用已编译 app
#   scripts/release-local.sh <版本号> --from publish     # 只重新建 tag/Release + 上传 + 验证
#   scripts/release-local.sh <版本号> --from verify      # 只验证远端资产
#   scripts/release-local.sh <版本号> --no-x86_64        # 只发 arm64
#
# 可选环境变量 / 参数：
#   --arm64-dd PATH / --x86-dd PATH   指定 DerivedData 目录（默认 $WORK/dd-arm64、$WORK/dd-x86）
#   --work DIR                        工作目录（默认 /private/tmp/desire-release-v<版本>）
#   --reuse-build                     已有产物版本/架构匹配时跳过 xcodebuild（仅 --from build）
#   --no-smoke                        跳过本地包解包检查（默认只做结构/签名/版本检查）
#   --allow-adhoc                     允许无稳定证书时 ad-hoc 签名（默认拒绝：会破坏应用内自动更新验签）
#
# 签名：优先用环境里的 MACOS_SIGNING_P12 / PASSWORD / KEYCHAIN_PASSWORD / IDENTITY；
# 若未设置且 ~/.config/desire-signing/env.sh 存在会自动加载（本地旧证书
# Desire Local Signing，自动更新必须用同一证书）。都没有时默认拒绝发布；
# 只有显式 --allow-adhoc 才 fallback ad-hoc（designated requirement=cdhash）。
# 上传资产与云端 release.yml publish 对齐：arm64 zip、x86_64 zip、SHASUMS256.txt、
# rollout.json；差量包是可选资产，本脚本默认不构建（客户端自动回退全量）。
set -euo pipefail

export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SIGNING_ENV="${DESIRE_SIGNING_ENV:-$HOME/.config/desire-signing/env.sh}"
if [ -z "${MACOS_SIGNING_P12:-}" ] && [ -f "$SIGNING_ENV" ]; then
  # shellcheck disable=SC1090
  . "$SIGNING_ENV"
  echo "已加载本地签名身份：${SIGNING_ENV}"
fi

VERSION=""
FROM="build"
WITH_X86=1
WITH_SMOKE=1
REUSE_BUILD=0
ALLOW_ADHOC=0
ARM64_DD=""
X86_DD=""
WORK=""

usage() {
  sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --from) FROM="${2:?--from 需要阶段}"; shift 2 ;;
    --no-x86_64) WITH_X86=0; shift ;;
    --arm64-dd) ARM64_DD="${2:?}"; shift 2 ;;
    --x86-dd) X86_DD="${2:?}"; shift 2 ;;
    --work) WORK="${2:?}"; shift 2 ;;
    --reuse-build) REUSE_BUILD=1; shift ;;
    --no-smoke) WITH_SMOKE=0; shift ;;
    --allow-adhoc) ALLOW_ADHOC=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "未知选项：$1" >&2; usage >&2; exit 2 ;;
    *)
      [ -z "$VERSION" ] || { echo "多余的参数：$1" >&2; exit 2; }
      VERSION="$1"; shift ;;
  esac
done

[ -n "$VERSION" ] || { usage >&2; exit 2; }
case "$FROM" in build|package|publish|verify) ;; *) echo "--from 只能是 build/package/publish/verify" >&2; exit 2 ;; esac
V="$VERSION"
TAG="v$V"
BRANCH="release/v$V"
REPO="${GH_REPO:-browser-rs/Desire}"
WORK="${WORK:-/private/tmp/desire-release-v$V}"
ARTDIR="$WORK/assets"
# DerivedData 默认放 home 下，不用 /tmp（/tmp 是 /private/tmp 符号链接，Xcode 的
# CoreMLModelCompile 沙盒会因路径改写报 weight.bin 权限 513）。
ARM64_DD="${ARM64_DD:-$HOME/Library/Developer/Xcode/DerivedData/Desire-release-arm64-v$V}"
X86_DD="${X86_DD:-$HOME/Library/Developer/Xcode/DerivedData/Desire-release-x86-v$V}"
ARM64_APP="$ARM64_DD/Build/Products/Release/Desire.app"
X86_APP="$X86_DD/Build/Products/Release/Desire.app"

die() { echo "✗ $*" >&2; exit 1; }
log() { echo ""; echo "── $* ──"; }
phase() { [ "$FROM" = "$1" ] && return 0; }
should_run() { # should_run <stage>
  case "$1" in
    build) [ "$FROM" = "build" ] ;;
    package) [ "$FROM" = "build" ] || [ "$FROM" = "package" ] ;;
    publish) [ "$FROM" = "build" ] || [ "$FROM" = "package" ] || [ "$FROM" = "publish" ] ;;
    verify) [ "$FROM" = "build" ] || [ "$FROM" = "package" ] || [ "$FROM" = "publish" ] || [ "$FROM" = "verify" ] ;;
  esac
}

log "预检（版本 $V / 分支 $BRANCH / 提交 $(git rev-parse --short HEAD)）"
[ -d apps/macos/Desire.xcodeproj ] || die "请在仓库根目录运行"
CUR_BRANCH=$(git rev-parse --abbrev-ref HEAD)
[ "$CUR_BRANCH" = "$BRANCH" ] || die "当前分支是 ${CUR_BRANCH}，本地发版必须在 ${BRANCH} 上运行（release 分支隔离）"
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "工作区有已修改的跟踪文件；先提交或恢复再发版"
HEAD_SHA=$(git rev-parse HEAD)
grep -qF "## [$TAG]" CHANGELOG.md || die "CHANGELOG.md 里没有 [$TAG] 段（release 分支应已冻结）"
PROJ_VER=$(grep -m1 "MARKETING_VERSION = " apps/macos/Desire.xcodeproj/project.pbxproj | sed -E 's/.*MARKETING_VERSION = ([^;]+);.*/\1/')
[ "$PROJ_VER" = "$V" ] || die "project.pbxproj MARKETING_VERSION 是 ${PROJ_VER}，不是 ${V}"
if [ -f scripts/check-gate-receipt.py ] && [ -f "tests/.release-gates-${V}.json" ]; then
  python3 scripts/check-gate-receipt.py "$V" >/dev/null || die "闸门回执校验失败：先跑 scripts/release-gates.sh ${V}（或确认回执覆盖当前源码）"
  echo "闸门回执 ✓"
else
  echo "（未发现闸门回执文件，跳过回执校验）"
fi
echo "提交 ${HEAD_SHA}；Xcode: $(xcodebuild -version | tr '\n' ' ')；derivedData: arm64=$ARM64_DD x86=$X86_DD"
mkdir -p "$WORK" "$ARTDIR"

verify_app() { # verify_app <arch> <app>
  local arch="$1" app="$2"
  [ -d "$app" ] || die "缺少构建产物：$app"
  local ver build_num
  ver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
  [ "$ver" = "$V" ] || die "$arch 产物版本是 ${ver}，不是 ${V}"
  build_num=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")
  local bin_archs side side_archs cli cli_archs
  bin_archs=$(lipo -archs "$app/Contents/MacOS/Desire")
  [[ "$bin_archs" == *"$arch"* ]] || die "$arch 主程序架构不符：${bin_archs}"
  side="$app/Contents/MacOS/desire-tools"
  [ -x "$side" ] || die "$arch 产物缺少 sidecar：$side"
  side_archs=$(lipo -archs "$side")
  [[ "$side_archs" == *"$arch"* ]] || die "$arch sidecar 架构不符：${side_archs}"
  cli="$app/Contents/Helpers/desire"
  [ -x "$cli" ] || die "$arch 产物缺少 CLI helper：$cli"
  cli_archs=$(lipo -archs "$cli")
  [[ "$cli_archs" == *"$arch"* ]] || die "$arch CLI helper 架构不符：${cli_archs}"
  echo "$arch ✓ 版本 ${ver}（构建 ${build_num}），主程序 ${bin_archs}，sidecar ${side_archs}，CLI ${cli_archs}"
}

build_one() { # build_one <arch> <dd> <app>
  local arch="$1" dd="$2" app="$3"
  local logfile="$WORK/build-$arch.log"
  if [ "$REUSE_BUILD" = "1" ] && [ -d "$app" ]; then
    local existing
    existing=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
    if [ "$existing" = "$V" ] && lipo -archs "$app/Contents/MacOS/Desire" 2>/dev/null | grep -qw "$arch"; then
      echo "复用已有 $arch Release 产物：$app"
      verify_app "$arch" "$app"
      return 0
    fi
  fi
  echo "编译 $arch Release（derivedData=${dd}，日志=${logfile}）…"
  local args=(
    -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Release
    -derivedDataPath "$dd" -destination 'platform=macOS'
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build
  )
  args+=(ARCHS="$arch" ONLY_ACTIVE_ARCH=NO)
  if ! xcodebuild "${args[@]}" > "$logfile" 2>&1; then
    tail -30 "$logfile" >&2 || true
    die "$arch Release 构建失败，见 $logfile"
  fi
  grep -q "BUILD SUCCEEDED" "$logfile" || { tail -30 "$logfile" >&2 || true; die "$arch 构建未成功，见 $logfile"; }
  local warn
  warn=$(grep "warning:" "$logfile" | grep -v appintentsmetadataprocessor | wc -l | tr -d ' ' || true)
  echo "$arch 构建完成（警告 ${warn:-0} 条，非阻塞）"
  verify_app "$arch" "$app"
}

if should_run build; then
  log "build：本机双架构 Release 构建"
  build_one arm64 "$ARM64_DD" "$ARM64_APP"
  if [ "$WITH_X86" = "1" ]; then
    build_one x86_64 "$X86_DD" "$X86_APP"
  fi
fi

sign_app() { # sign_app <arch> <app>
  local arch="$1" app="$2"
  if [ -n "${MACOS_SIGNING_P12:-}" ]; then
    echo "${arch}：用 MACOS_SIGNING_P12 的稳定 identity 签名"
    bash scripts/sign-app.sh "$app"
  elif [ "$ALLOW_ADHOC" = "1" ]; then
    echo "${arch}：无 MACOS_SIGNING_P12，按 --allow-adhoc 使用 ad-hoc 签名（自动更新验签会拒绝）"
    codesign --force --deep --options runtime --timestamp=none --sign - "$app"
  else
    die "${arch}：没有稳定签名身份（MACOS_SIGNING_P12 或 ${SIGNING_ENV}）；ad-hoc 包会让应用内自动更新验签失败。不要静默 ad-hoc，补齐证书或显式 --allow-adhoc"
  fi
  codesign --verify --deep --strict "$app" || die "$arch app 签名校验失败：$app"
  local side="$app/Contents/MacOS/desire-tools"
  codesign --verify --strict "$side" || die "$arch sidecar 签名校验失败：$side"
  local cli="$app/Contents/Helpers/desire"
  [ -x "$cli" ] || die "$arch 缺少 CLI helper：$cli"
  codesign --verify --strict "$cli" || die "$arch CLI 签名校验失败：$cli"
  if [ "$arch" = "x86_64" ] && ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    echo "⚠ 本机无 Rosetta，跳过 x86_64 sidecar/CLI 执行握手（架构 $(lipo -archs "$side")/$(lipo -archs "$cli") 与签名已校验）"
  else
    "$side" info | grep -q '"protocol":1' || die "$arch sidecar 握手失败"
    "$cli" version --json | grep -q '"appVersion":"'"$V"'"' || die "$arch CLI 握手失败"
  fi
  local sig
  sig=$(codesign -dv "$app" 2>&1 | grep '^Signature=' | head -1 || true)
  echo "$arch 签名 ✓ ${sig:-Signature=?}；sidecar $(lipo -archs "$side") sha256=$(shasum -a 256 "$side" | cut -d' ' -f1)；CLI $(lipo -archs "$cli") sha256=$(shasum -a 256 "$cli" | cut -d' ' -f1)"
}

package_one() { # package_one <arch> <app>
  local arch="$1" app="$2"
  local zip="$ARTDIR/Desire-$TAG-macos-$arch.zip"
  ditto -c -k --norsrc --keepParent "$app" "$zip"
  (cd "$ARTDIR" && shasum -a 256 "Desire-$TAG-macos-$arch.zip" > "SHASUMS256-$arch.txt")
  if unzip -l "$zip" | grep -q '/\._'; then
    die "$arch zip 里含 AppleDouble (._) 条目"
  fi
  echo "$arch 打包 ✓ $(basename "$zip") ($(stat -f%z "$zip") bytes)"
}

if should_run package; then
  log "package：签名 + 打包 + 校验和"
  if [ "$FROM" = "package" ] || [ "$FROM" = "build" ]; then
    rm -f "$ARTDIR"/Desire-"$TAG"-macos-*.zip "$ARTDIR"/SHASUMS256-*.txt "$ARTDIR"/SHASUMS256.txt
    verify_app arm64 "$ARM64_APP"
    sign_app arm64 "$ARM64_APP"
    package_one arm64 "$ARM64_APP"
    if [ "$WITH_X86" = "1" ]; then
      verify_app x86_64 "$X86_APP"
      sign_app x86_64 "$X86_APP"
      package_one x86_64 "$X86_APP"
    fi
    if [ "$WITH_X86" = "1" ]; then
      (cd "$ARTDIR" && cat SHASUMS256-arm64.txt SHASUMS256-x86_64.txt > SHASUMS256.txt)
    else
      (cd "$ARTDIR" && cat SHASUMS256-arm64.txt > SHASUMS256.txt)
    fi
    cat "$ARTDIR/SHASUMS256.txt"
  fi
  [ -f "$ARTDIR/Desire-$TAG-macos-arm64.zip" ] || die "缺少 arm64 资产包"
  if [ "$WITH_X86" = "1" ]; then
    [ -f "$ARTDIR/Desire-$TAG-macos-x86_64.zip" ] || die "缺少 x86_64 资产包"
  fi
  [ -f "$ARTDIR/SHASUMS256.txt" ] || die "缺少 SHASUMS256.txt"
fi

remote_tag_sha() {
  local peeled plain
  peeled=$(git ls-remote --tags origin "refs/tags/$TAG^{}" 2>/dev/null | awk '{print $1}' | head -1 || true)
  if [ -n "$peeled" ]; then echo "$peeled"; return; fi
  plain=$(git ls-remote --tags origin "refs/tags/$TAG" 2>/dev/null | awk '{print $1}' | head -1 || true)
  echo "$plain"
}

remote_asset_matches() { # remote_asset_matches <path> — 远端已存在同大小同 sha256 则 true
  local path="$1" name size digest remote
  name=$(basename "$path")
  size=$(stat -f%z "$path")
  digest="sha256:$(shasum -a 256 "$path" | awk '{print $1}')"
  remote=$(gh api "repos/$REPO/releases/tags/$TAG" 2>/dev/null | python3 -c '
import json, sys
name = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for a in data.get("assets", []):
    if a.get("name") == name:
        print(str(a.get("size")) + " " + str(a.get("digest")))
        break
' "$name" || true)
  [ "$remote" = "$size $digest" ]
}

upload_with_retry() { # upload_with_retry <file>
  local file="$1" name attempt ok
  name=$(basename "$file")
  if remote_asset_matches "$file"; then
    echo "↺ 远端已有相同资产，跳过上传：$name"
    return 0
  fi
  ok=no
  for attempt in 1 2 3 4; do
    if gh release upload "$TAG" "$file" --repo "$REPO" --clobber; then ok=yes; break; fi
    echo "上传 $name 失败（第 $attempt 次）——重试中…" >&2
    sleep $((attempt * 10))
  done
  [ "$ok" = yes ] || die "上传失败：$name"
}

if should_run publish; then
  log "publish：创建 tag/Release 并上传资产"
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "发布前工作区有已修改的跟踪文件"
  local_tag=$(git rev-parse -q --verify "refs/tags/$TAG" 2>/dev/null || true)
  if [ -n "$local_tag" ]; then
    local_tag_commit=$(git rev-list -n1 "refs/tags/$TAG")
    [ "$local_tag_commit" = "$HEAD_SHA" ] || die "本地 tag $TAG 指向 ${local_tag_commit}，不是当前提交 ${HEAD_SHA}"
  fi
  R_TAG=$(remote_tag_sha)
  if [ -n "$R_TAG" ] && [ "$R_TAG" != "$HEAD_SHA" ]; then
    die "远端 tag $TAG 已指向 ${R_TAG}，不是当前提交 ${HEAD_SHA}，拒绝覆盖"
  fi
  NOTES="$WORK/release-body.md"
  sed "s|__TAG__|$TAG|g" scripts/install-note.template.md > "$WORK/install-note.md"
  awk -v tag="[$TAG]" '
    index($0, "## " tag) == 1 { flag = 1; next }
    flag && index($0, "## [") == 1 { exit }
    flag { print }
  ' CHANGELOG.md > "$ARTDIR/body.md"
  cat "$WORK/install-note.md" >> "$ARTDIR/body.md"
  cat "$ARTDIR/body.md" > "$NOTES"
  if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    echo "Release $TAG 已存在——更新正文"
    gh release edit "$TAG" --repo "$REPO" --title "$TAG" --notes-file "$NOTES"
  else
    if [ -n "$R_TAG" ]; then
      echo "远端 tag $TAG 已指向已验证提交；创建 Release"
      gh release create "$TAG" --repo "$REPO" --title "$TAG" --notes-file "$NOTES"
    else
      echo "创建 tag $TAG → ${HEAD_SHA} 与 Release"
      gh release create "$TAG" --repo "$REPO" --target "$HEAD_SHA" --title "$TAG" --notes-file "$NOTES"
    fi
  fi
  upload_with_retry "$ARTDIR/Desire-$TAG-macos-arm64.zip"
  if [ "$WITH_X86" = "1" ]; then
    upload_with_retry "$ARTDIR/Desire-$TAG-macos-x86_64.zip"
  fi
  upload_with_retry "$ARTDIR/SHASUMS256.txt"
  printf '{"version":"%s","percent":100}' "$TAG" > "$ARTDIR/rollout.json"
  if ! remote_asset_matches "$ARTDIR/rollout.json"; then
    gh release upload "$TAG" "$ARTDIR/rollout.json" --repo "$REPO" --clobber \
      || echo "⚠ rollout.json 上传失败（非阻塞；客户端按 100% 处理）" >&2
  fi
  echo "Release 已创建/更新：https://github.com/$REPO/releases/tag/$TAG"
fi

if should_run verify; then
  log "verify：本地校验和 + 远端资产 digest + 解包/签名/版本"
  (cd "$ARTDIR" && shasum -a 256 -c SHASUMS256.txt) || die "本地 SHASUMS256.txt 自检失败"
  python3 scripts/verify-release-assets.py "$TAG" "$REPO" "$ARTDIR" || die "远端资产大小/sha256 校验失败"
  if [ "$WITH_SMOKE" = "1" ]; then
    vdir="$WORK/verify"
    rm -rf "$vdir"; mkdir -p "$vdir/arm64"
    ditto -x -k "$ARTDIR/Desire-$TAG-macos-arm64.zip" "$vdir/arm64"
    aapp="$vdir/arm64/Desire.app"
    [ -d "$aapp" ] || die "解包后找不到 Desire.app"
    aver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$aapp/Contents/Info.plist")
    [ "$aver" = "$V" ] || die "解包后版本是 ${aver}，不是 ${V}"
    ab=$(lipo -archs "$aapp/Contents/MacOS/Desire")
    [[ "$ab" == *arm64* ]] || die "arm64 包主程序架构不符：${ab}"
    codesign --verify --deep --strict "$aapp" || die "arm64 包签名校验失败"
    if unzip -l "$ARTDIR/Desire-$TAG-macos-arm64.zip" | grep -q '/\._'; then
      die "arm64 包含 AppleDouble 条目"
    fi
    echo "arm64 解包 ✓ 版本 ${aver} 架构 ${ab}"
    if [ "$WITH_X86" = "1" ]; then
      mkdir -p "$vdir/x86_64"
      ditto -x -k "$ARTDIR/Desire-$TAG-macos-x86_64.zip" "$vdir/x86_64"
      xapp="$vdir/x86_64/Desire.app"
      [ -d "$xapp" ] || die "x86_64 解包后找不到 Desire.app"
      xver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$xapp/Contents/Info.plist")
      [ "$xver" = "$V" ] || die "x86_64 解包后版本是 ${xver}，不是 ${V}"
      xb=$(lipo -archs "$xapp/Contents/MacOS/Desire")
      [[ "$xb" == *x86_64* ]] || die "x86_64 包主程序架构不符：${xb}"
      codesign --verify --deep --strict "$xapp" || die "x86_64 包签名校验失败"
      xs=$(lipo -archs "$xapp/Contents/MacOS/desire-tools")
      [[ "$xs" == *x86_64* ]] || die "x86_64 sidecar 架构不符：${xs}"
      echo "x86_64 解包 ✓ 版本 ${xver} 架构 ${xb}，sidecar ${xs}"
    fi
  fi
  echo ""
  echo "✅ $TAG 本地构建/上传/验证完成"
fi
