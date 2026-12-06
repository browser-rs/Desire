#!/bin/bash
# build-sidecar.sh — 把 Rust 扩展宿主编进 Desire.app/Contents/MacOS/desire-tools。
#
# 由 Xcode 的 "Build Rust sidecar" 脚本阶段调用（Debug / Release 都跑）；也可以手动：
#   bash scripts/build-sidecar.sh --out /tmp/desire-tools
#
# Xcode 提供的环境变量：ARCHS、BUILT_PRODUCTS_DIR、WRAPPER_NAME、
# CODE_SIGNING_ALLOWED、EXPANDED_CODE_SIGN_IDENTITY。
# 设计见 docs/RUST-TOOLS-DESIGN.md §2.3：二进制不随版本变化时差量成本为零，
# 所以这里只做「编译 + 裁符号 + 合并架构 + 拷贝 + 签名」，不做别的。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR=""
if [ "${1:-}" = "--out" ]; then
  OUT_DIR="${2:?usage: build-sidecar.sh --out DIR}"
fi

# Xcode 的脚本环境里没有 Homebrew / rustup 的 PATH。
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
if ! command -v cargo >/dev/null 2>&1; then
  echo "error: cargo not found — install Rust (https://rustup.rs) or add it to PATH" >&2
  exit 1
fi

# 体积口径（2026-12-06 实测 aarch64）：默认 release 10.3MB / 裁符号 9.3MB →
# thin LTO + 单 codegen unit + opt-level=s：7.9MB 裁符号、gzip 后 3.1MB。
# 只影响这次调用（环境变量形式的 profile 覆盖），不动服务端构建的全局 profile。
export CARGO_PROFILE_RELEASE_LTO=thin
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_OPT_LEVEL=s

# ARCHS 由 Xcode 给（例如 "arm64 x86_64"）；手动跑时用本机架构。
ARCHS_LIST="${ARCHS:-$(uname -m)}"
BINARIES=()
for arch in $ARCHS_LIST; do
  case "$arch" in
    arm64) triple="aarch64-apple-darwin" ;;
    x86_64) triple="x86_64-apple-darwin" ;;
    *) echo "error: unsupported arch '$arch'" >&2; exit 1 ;;
  esac
  if command -v rustup >/dev/null 2>&1 && ! rustup target list --installed 2>/dev/null | grep -qx "$triple"; then
    echo ">>> rustup target add $triple（一次性）"
    rustup target add "$triple"
  fi
  echo ">>> cargo build --release --locked -p desire-tools --target $triple"
  ( cd "$ROOT" && cargo build --release --locked -p desire-tools --target "$triple" )
  BINARIES+=("$ROOT/target/$triple/release/desire-tools")
done

# 合并架构 + 裁符号（约 4.3MB → 3.5MB / 架构）。
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
DEST="$TMP/desire-tools"
if [ "${#BINARIES[@]}" -eq 1 ]; then
  cp "${BINARIES[0]}" "$DEST"
else
  lipo -create "${BINARIES[@]}" -output "$DEST"
fi
strip -S -x "$DEST" 2>/dev/null || true

if [ -n "$OUT_DIR" ]; then
  mkdir -p "$OUT_DIR"
  cp "$DEST" "$OUT_DIR/desire-tools"
  echo ">>> built $OUT_DIR/desire-tools ($(lipo -archs "$OUT_DIR/desire-tools"))"
  exit 0
fi

: "${BUILT_PRODUCTS_DIR:?BUILT_PRODUCTS_DIR missing (run from Xcode or pass --out)}"
: "${WRAPPER_NAME:?WRAPPER_NAME missing}"
TARGET_DIR="$BUILT_PRODUCTS_DIR/$WRAPPER_NAME/Contents/MacOS"
mkdir -p "$TARGET_DIR"
cp "$DEST" "$TARGET_DIR/desire-tools"

# 脚本产物不经过 Xcode 的签名步骤，这里用同一身份补签一次。
# （CI 用 CODE_SIGNING_ALLOWED=NO 构建，最后统一由 scripts/sign-app.sh --deep 签。）
if [ "${CODE_SIGNING_ALLOWED:-NO}" != "NO" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp=none \
    --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$TARGET_DIR/desire-tools"
  echo ">>> signed desire-tools with $EXPANDED_CODE_SIGN_IDENTITY"
fi
echo ">>> $TARGET_DIR/desire-tools ($(lipo -archs "$TARGET_DIR/desire-tools"))"
