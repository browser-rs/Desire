#!/bin/bash
# build-cli.sh — 编译原生 `desire` CLI 并放进 Desire.app/Contents/Helpers/desire。
# 由 Xcode 的 "Build CLI helper" 脚本阶段调用（Debug / Release 都跑）；也可手动：
#   bash scripts/build-cli.sh --out /tmp/desire
# 不依赖 SPM / 外部包：只编译 CLI 入口 + 共享 Foundation Core。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_FILE=""
if [ "${1:-}" = "--out" ]; then
  OUT_FILE="${2:?usage: build-cli.sh --out FILE}"
fi

ARCHS_LIST="${ARCHS:-$(uname -m)}"
SDK="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
DEPLOY="${MACOSX_DEPLOYMENT_TARGET:-26.5}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SOURCES=(
  "$ROOT/apps/macos/DesireCLI/main.swift"
  "$ROOT/apps/macos/Desire/Features/CLIControl/CLIContractCore.swift"
)
BINARIES=()
for arch in $ARCHS_LIST; do
  case "$arch" in
    arm64|x86_64) ;;
    *) echo "error: unsupported arch '$arch'" >&2; exit 1 ;;
  esac
  out="$TMP/desire-$arch"
  xcrun swiftc -O -sdk "$SDK" -target "${arch}-apple-macos${DEPLOY}" \
    -module-name DesireCLI -o "$out" "${SOURCES[@]}"
  BINARIES+=("$out")
done

DEST="$TMP/desire"
if [ "${#BINARIES[@]}" -eq 1 ]; then
  cp "${BINARIES[0]}" "$DEST"
else
  lipo -create "${BINARIES[@]}" -output "$DEST"
fi
chmod 755 "$DEST"

if [ -n "$OUT_FILE" ]; then
  mkdir -p "$(dirname "$OUT_FILE")"
  cp "$DEST" "$OUT_FILE"
  echo ">>> built $OUT_FILE ($(lipo -archs "$OUT_FILE"))"
  exit 0
fi

: "${BUILT_PRODUCTS_DIR:?BUILT_PRODUCTS_DIR missing (run from Xcode or pass --out)}"
: "${WRAPPER_NAME:?WRAPPER_NAME missing}"
TARGET_DIR="$BUILT_PRODUCTS_DIR/$WRAPPER_NAME/Contents/Helpers"
mkdir -p "$TARGET_DIR"
cp "$DEST" "$TARGET_DIR/desire"
chmod 755 "$TARGET_DIR/desire"

GUIDE_DIR="$BUILT_PRODUCTS_DIR/$WRAPPER_NAME/Contents/Resources/CLI"
mkdir -p "$GUIDE_DIR"
cp "$ROOT/apps/macos/DesireCLI/desire-skill.md" "$GUIDE_DIR/desire-skill.md"

if [ "${CODE_SIGNING_ALLOWED:-NO}" != "NO" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp=none \
    --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$TARGET_DIR/desire"
  echo ">>> signed desire with $EXPANDED_CODE_SIGN_IDENTITY"
fi
echo ">>> $TARGET_DIR/desire ($(lipo -archs "$TARGET_DIR/desire"))"
