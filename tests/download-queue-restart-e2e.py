#!/usr/bin/env python3
"""下载队列跨重启 E2E（v0.9.3 件 1-1）：排队标记持久化。

并发上限 1 时触发 3 个下载 → 1 在传 + 2 排队 → 经桥退出 → 同 dataDir 重启：
排队行仍是 queued（或被启动泵放行一个），**不能**伪装成"用户暂停"让
`Resume All` 一次性绕过并发闸门。

前置：封闭实例（脚本会经桥退出并用 tools/launch-hermetic.sh 重启同一个 dataDir）。
用法：python3 tests/download-queue-restart-e2e.py
      （bash tests/run-targeted.sh download-queue 会带上）
"""

import json
import pathlib
import subprocess
import sys
import threading
import time
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
BODY = b"q" * (512 * 1024)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as resp:
        return json.load(resp)


def bridge_up(timeout=2):
    try:
        call("/state", timeout=timeout)
        return True
    except Exception:
        return False


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if not self.path.startswith("/file/"):
            self.send_response(404)
            self.end_headers()
            return
        name = self.path.rsplit("/", 1)[-1] or "file.bin"
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", f'attachment; filename="{name}.bin"')
        self.send_header("Content-Length", str(len(BODY)))
        self.end_headers()
        try:
            for start in range(0, len(BODY), 16 * 1024):
                self.wfile.write(BODY[start:start + 16 * 1024])
                self.wfile.flush()
                time.sleep(0.06)
        except Exception:
            pass
        self.close_connection = True

    def log_message(self, *args):
        pass


def rows():
    return call("/downloads").get("downloads", [])


def main() -> int:
    state = call("/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = startup.get("dataDir") or ""
    if not data_dir:
        print("✗ 需要 dataDir")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", 8882), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    created = []
    try:
        for row in rows():
            if "127.0.0.1:8882/" in (row.get("source") or ""):
                try:
                    call("/downloads/remove", {"id": row["id"]})
                except Exception:
                    pass
        tag = uuid.uuid4().hex[:6]
        call("/downloads/concurrency", {"max": 1})
        for index, name in enumerate(("a", "b", "c")):
            call("/navigate", {"url": f"http://127.0.0.1:8882/file/{tag}-{name}"})
            time.sleep(0.4)
            if index < 2:
                call("/new-tab", {})
        for _ in range(50):
            current = [r for r in rows() if f"8882/file/{tag}-" in (r.get("source") or "")]
            if len(current) >= 3:
                break
            time.sleep(0.2)
        current = [r for r in rows() if f"8882/file/{tag}-" in (r.get("source") or "")]
        created = [r["id"] for r in current]
        ok("三条行已出现", len(current) == 3, current)
        queued = [r for r in current if r.get("queued")]
        ok("并发 1：两个排队", len(queued) == 2, [r.get("queued") for r in current])
        before_queued = {r["id"] for r in queued}
        # 等 DiskStore 防抖落盘（排队标记入库）。
        time.sleep(2.5)

        try:
            call("/app/quit", {}, timeout=10)
        except Exception:
            pass
        deadline = time.time() + 20
        while time.time() < deadline and bridge_up(timeout=1):
            time.sleep(0.3)
        ok("旧实例已退出", not bridge_up(timeout=1))
        subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                       check=True, capture_output=True)
        deadline = time.time() + 40
        while time.time() < deadline:
            if bridge_up(timeout=1):
                break
            time.sleep(0.4)
        ok("新实例桥就绪", bridge_up())
        time.sleep(1.5)

        after = [r for r in rows() if r.get("id") in created]
        ok("重启后至少两条行仍在（含原排队行）",
           len(after) >= 2 and any(r["id"] in before_queued for r in after), after)
        restored = [r for r in after if r["id"] in before_queued]
        # 合法形态：仍 queued，或被启动泵放行成"在传且非 queued"。
        ok("原排队行不伪装成用户暂停",
           all(r.get("queued") or (r.get("state") == "inProgress" and not r.get("queued"))
               for r in restored), restored)
        active = [r for r in after if r.get("state") == "inProgress" and not r.get("queued")]
        ok("重启后同时只放行一个", len(active) <= 1, active)
        ok("重启后仍有排队或已接上", any(r.get("queued") for r in restored) or len(restored) == 1,
           restored)
    finally:
        for jid in created:
            try:
                call("/downloads/remove", {"id": jid})
            except Exception:
                pass
        try:
            call("/downloads/concurrency", {"max": 0})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    failed = [label for label, good in checks if not good]
    print(f"\n下载队列跨重启 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
