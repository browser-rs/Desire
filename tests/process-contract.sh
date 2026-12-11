#!/bin/bash
# N15 进程契约（v0.9.18）：Foundation-only 队列文件在 SIGKILL 后仍可解码。
# 只证明文件/编解码契约；CI 可跑（不需要激活应用/WindowServer）。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
cp "$ROOT/tests/process-contract-main.swift" "$SANDBOX/main.swift"
swiftc -O -o "$SANDBOX/contract" \
  "$SANDBOX/main.swift" \
  "$ROOT/apps/macos/Desire/Features/UserScripts/ExtensionEventQueueCore.swift"
QUEUE="$SANDBOX/queue.json"
"$SANDBOX/contract" write "$QUEUE" >"$SANDBOX/writer.log" 2>&1 &
WRITER=$!
for _ in $(seq 1 100); do
  [ -s "$QUEUE" ] && break
  sleep 0.05
done
if [ ! -s "$QUEUE" ]; then
  echo "✗ writer never produced a file"
  kill -9 "$WRITER" 2>/dev/null || true
  exit 1
fi
kill -9 "$WRITER" 2>/dev/null || true
wait "$WRITER" 2>/dev/null || true
if ! OUT=$("$SANDBOX/contract" read "$QUEUE"); then
  echo "✗ decode after SIGKILL failed"
  exit 1
fi
echo "PASS process contract: $OUT"
