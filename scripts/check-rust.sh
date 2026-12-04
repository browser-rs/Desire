#!/usr/bin/env bash
# Rust 质量门（v0.8.92 件 10）：fmt + clippy + test，与 CI 的 rust job 是同一套。
# build-api.sh / build-migrate.sh 在构建镜像前调用它；DESIRE_SKIP_CHECKS=1 跳过（在调用方判断）。
# clippy 按警告即失败：镜像构建是发版前最后一道本地闸门，别把新警告带上线。
set -euo pipefail
cd "$(dirname "$0")/.."

cargo fmt --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
