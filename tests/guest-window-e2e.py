#!/usr/bin/env python3
"""访客窗口 E2E（v0.9.9 ①-2）：临时 store、整窗 incognito、不写历史、关窗清理。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/guest-window-e2e.py
（或 bash tests/run-targeted.sh guest-window）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

PAGE = "<!DOCTYPE html><html><head><title>%s</title></head><body><h1>%s</h1></body></html>"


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


def wait_until(fn, timeout=20.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def execute(js):
    return call("POST", "/execute", {"js": js}).get("result")


def state():
    return call("GET", "/state")


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        title = "guest page" if self.path.startswith("/guestpage") else "normal page"
        body = (PAGE % (title, title)).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fixture = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{fixture.server_address[1]}"
    try:
        call("POST", "/navigate", {"url": f"{origin}/normal"})
        ok("普通页就绪", bool(wait_until(lambda: execute("document.readyState === 'complete'") is True)))
        execute("document.cookie = 'normalOnly=1; path=/'")
        ok("普通页写 cookie",
           bool(wait_until(lambda: "normalOnly=1" in (execute("document.cookie") or ""))),
           f"url={execute('location.href')!r} cookie={execute('document.cookie')!r}")

        opened = call("POST", "/guest/window", {})
        guest = wait_until(lambda: (lambda s: s if s.get("guest") else None)(state()))
        ok("访客窗口打开", opened.get("ok") is True and bool(guest), guest)
        ok("访客标签为 incognito",
           bool(guest) and all(t.get("incognito") for t in guest.get("tabs") or []),
           guest)

        call("POST", "/navigate", {"url": f"{origin}/guestpage"})
        ok("访客页面就绪",
           bool(wait_until(lambda: execute("location.pathname === '/guestpage'") is True)))
        cookie = execute("document.cookie") or ""
        ok("访客不继承普通 cookie", "normalOnly=1" not in cookie, cookie)
        execute("document.cookie = 'guestOnly=1; path=/'")
        ok("访客可写自己的临时 cookie",
           bool(wait_until(lambda: "guestOnly=1" in (execute("document.cookie") or ""))))

        time.sleep(1.2)
        history = call("GET", "/history?count=50")
        text = json.dumps(history, ensure_ascii=False)
        ok("访客导航不进历史", "/guestpage" not in text, text[:300])

        ended = call("POST", "/guest/end", {})
        ok("结束访客会话", ended.get("ok") is True, ended)
        normal = wait_until(lambda: (lambda s: s if not s.get("guest") else None)(state()))
        ok("回到普通窗口", bool(normal), normal)
        if normal:
            cookie = execute("document.cookie") or ""
            ok("访客 cookie 不回流普通窗口",
               "normalOnly=1" in cookie and "guestOnly=1" not in cookie,
               f"url={execute('location.href')!r} cookie={cookie!r}")
    finally:
        try:
            call("POST", "/guest/end", {})
        except Exception:
            pass
        fixture.shutdown()
        fixture.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\n访客窗口 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
