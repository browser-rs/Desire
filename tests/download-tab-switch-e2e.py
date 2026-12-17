#!/usr/bin/env python3
"""WebKit 下载跨标签页 E2E（v0.9.18 下载卡死修复）。

本地 HTTP 服务返回 `Content-Disposition: attachment`（触发 WKDownload），
限速让下载持续数秒：发起后切到另一个标签页 → 行必须继续前进并最终 completed，
文件完整落到封闭实例的 Downloads。回归的根因：WKDownload delegate/progress
曾挂在标签页 Coordinator 上，切标签后完成回调丢失、UI 停在最后进度。

用法：python3 tests/download-tab-switch-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8879
SIZE = 8 * 1024 * 1024
CHUNK = 256 * 1024
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        name = self.path.rsplit("/", 1)[-1] or "slow.bin"
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.send_header("Content-Length", str(SIZE))
        self.end_headers()
        left = SIZE
        payload = b"x" * CHUNK
        try:
            while left > 0:
                n = min(CHUNK, left)
                self.wfile.write(payload[:n])
                self.wfile.flush()
                left -= n
                time.sleep(0.25)   # ~1 MB/s
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, *args):
        pass


def row(name):
    for item in call("GET", "/downloads").get("downloads") or []:
        if item.get("file") == name:
            return item
    return None


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）：下载会落进实例自己的 Downloads")
        return 2
    name = f"slow-{uuid.uuid4().hex[:8]}.bin"
    path = pathlib.Path(data_dir) / "Downloads" / name
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    download_id = None
    try:
        opened = call("POST", "/new-tab",
                      {"url": f"http://127.0.0.1:{PORT}/{name}"})
        ok("打开附件链接", opened.get("ok") is True, opened)

        deadline = time.time() + 15
        item = None
        while time.time() < deadline:
            item = row(name)
            if item and item.get("state") == "inProgress" and (item.get("bytes") or 0) > 0:
                break
            time.sleep(0.25)
        ok("下载行进入 inProgress", item is not None and item.get("state") == "inProgress",
           str(item))
        if item is None:
            return 1
        download_id = item.get("id")
        first_bytes = item.get("bytes") or 0
        ok("已有实际进度（不是 0 字节占位）", first_bytes > 0, str(first_bytes))
        ok("活动 WebKit 下载如实显示 transferring，不误标为已暂停",
           item.get("paused") is False and item.get("recoveryPhase") == "transferring",
           str(item))

        # 切走：修复前 Coordinator 会被拆掉，进度与完成回调从此丢失。
        switched = call("POST", "/new-tab", {"url": "about:blank"})
        ok("切到另一个标签页", switched.get("ok") is True, switched)

        deadline = time.time() + 40
        final = None
        while time.time() < deadline:
            final = row(name)
            if final and final.get("state") in ("completed", "failed"):
                break
            time.sleep(0.5)
        ok("切标签后仍能完成", final is not None and final.get("state") == "completed",
           str(final))
        ok("进度没有停在切换点",
           final is not None and (final.get("bytes") or 0) >= SIZE,
           f"{first_bytes} -> {(final or {}).get('bytes')}")
        ok("文件完整落到实例 Downloads",
           path.is_file() and path.stat().st_size == SIZE,
           f"{path.stat().st_size if path.is_file() else 'missing'}")
    finally:
        if download_id:
            call("POST", "/downloads/remove", {"id": download_id})
        try:
            path.unlink()
        except FileNotFoundError:
            pass
        server.shutdown()
        server.server_close()

    failed = [label for label, passed in checks if not passed]
    print(f"\n下载切标签 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
