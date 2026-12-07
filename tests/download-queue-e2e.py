#!/usr/bin/env python3
"""下载队列语义 E2E（v0.9.2 件 1）：排队不是暂停、Resume 不绕过并发闸门。

1) 并发上限 1 时同时触发 3 个 WebKit 下载 → 1 个传输、2 个 queued；
2) 对 queued 行调用 /downloads/resume 不改变排队态（不绕过名额）；
3) WebKit 行 speedLimitSupported=false（限速菜单不再显示假控制）；
4) 第一个完成后排队项自动接上（任意时刻在传 ≤ 1）。
前置：封闭实例；脚本自起 8881 fixture，不占用户端口。
"""

import json
import os
import sys
import threading
import uuid
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
BODY = b"d" * (1536 * 1024)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as resp:
        return json.load(resp)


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
            for start in range(0, len(BODY), 32 * 1024):
                self.wfile.write(BODY[start:start + 32 * 1024])
                self.wfile.flush()
                time.sleep(0.08)   # ~3.8s/文件，确保 Resume 断言期间首项仍在传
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

    server = ThreadingHTTPServer(("127.0.0.1", 8881), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    created = []
    try:
        # 清掉上一轮/手工残留的同端口行，避免计数串台。
        for row in rows():
            if "127.0.0.1:8881/" in (row.get("source") or ""):
                try:
                    call("/downloads/remove", {"id": row["id"]})
                except Exception:
                    pass
        tag = uuid.uuid4().hex[:6]
        call("/downloads/concurrency", {"max": 1})
        for index, name in enumerate(("one", "two", "three")):
            call("/navigate", {"url": f"http://127.0.0.1:8881/file/{tag}-{name}"})
            time.sleep(0.4)
            if index < 2:
                call("/new-tab", {})

        # 等三条行出现。
        for _ in range(40):
            current = rows()
            if len([r for r in current if f"8881/file/{tag}-" in (r.get("source") or "")]) >= 3:
                break
            time.sleep(0.2)
        current = [r for r in rows() if f"8881/file/{tag}-" in (r.get("source") or "")]
        created = [r["id"] for r in current]
        ok("三条下载行已出现", len(current) == 3, current)
        queued = [r for r in current if r.get("queued")]
        active = [r for r in current if r.get("state") == "inProgress" and not r.get("queued")]
        ok("并发 1：恰好一个在传", len(active) == 1, [r.get("state") for r in current])
        ok("并发 1：其余两个排队", len(queued) == 2, [r.get("queued") for r in current])
        ok("WebKit 行不支持限速",
           all(r.get("speedLimitSupported") is False for r in current),
           [(r.get("queued"), r.get("speedLimitSupported")) for r in current])

        if queued:
            qid = queued[0]["id"]
            call("/downloads/resume", {"id": qid})
            time.sleep(0.2)
            again = next((r for r in rows() if r.get("id") == qid), None)
            ok("Resume 不绕过排队", again is not None and again.get("queued") is True, again)

        # 采样在传数，等全部完成。
        max_parallel = 0
        completed = False
        deadline = time.time() + 30
        while time.time() < deadline:
            current = [r for r in rows() if r.get("id") in created]
            parallel = len([r for r in current
                            if r.get("state") == "inProgress" and not r.get("queued")])
            max_parallel = max(max_parallel, parallel)
            if current and all(r.get("state") == "completed" for r in current):
                completed = True
                break
            time.sleep(0.15)
        ok("排队项在第一项完成后接上", completed, [r.get("state") for r in rows() if r.get("id") in created])
        ok("任意时刻在传不超过 1", max_parallel <= 1, max_parallel)
    finally:
        for jid in created:
            try:
                call("/downloads/remove", {"id": jid})
            except Exception:
                pass
        call("/downloads/concurrency", {"max": 0})
        server.shutdown()
        server.server_close()

    failed = [label for label, good in checks if not good]
    print(f"\n下载队列 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    if failed:
        for label in failed:
            print("  -", label)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
