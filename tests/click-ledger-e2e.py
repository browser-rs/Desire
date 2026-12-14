#!/usr/bin/env python3
"""点击账本 E2E（v0.9.24 ③-1）：主框架点击入账、跨导航保留、敏感密码框跳过、
草稿转为工作流（换页插 navigate）、清空。

用法：python3 tests/click-ledger-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def js(code):
    return call("POST", "/execute", {"js": code}).get("result")


def wait_url(fragment, timeout=10):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if fragment in str(call("GET", "/page/url").get("url") or ""):
            return True
        time.sleep(0.2)
    return False


def wait_clicks(n, timeout=8):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = call("GET", "/page/clicks")
        if last.get("count") == n:
            return last
        time.sleep(0.2)
    return call("GET", "/page/clicks")


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/b"):
            body = ("<html><body><button id='b'>Second Action</button>"
                    "<h1>B</h1></body></html>").encode()
        else:
            body = ("<html><body><button id='go' aria-label='Go Action'>Go</button>"
                    "<input id='pw' type='password'><h1>A</h1></body></html>").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main() -> int:
    guard_single_dev_instance()
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    tab = None
    try:
        opened = call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/a"})
        tab = opened.get("index")
        ok("打开测试页 A", wait_url("/a"))
        deadline = time.time() + 8
        while time.time() < deadline and "Go" not in str(js("document.body ? document.body.innerText : ''") or ""):
            time.sleep(0.2)
        js("document.querySelector('#go').click()")
        state = wait_clicks(1)
        entries = state.get("entries") or []
        ok("点击入账：选择器与文本、URL 去 query",
           state.get("count") == 1 and entries and entries[0].get("selector") == "#go"
           and entries[0].get("text") == "Go Action"
           and entries[0].get("url") == f"http://127.0.0.1:{port}/a",
           entries)
        js("document.querySelector('#pw').click()")
        time.sleep(0.3)
        ok("密码框点击不记录", call("GET", "/page/clicks").get("count") == 1)
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{port}/b"})
        ok("导航到 B 页", wait_url("/b"))
        deadline = time.time() + 8
        while time.time() < deadline and "Second Action" not in str(js("document.body ? document.body.innerText : ''") or ""):
            time.sleep(0.2)
        js("document.querySelector('#b').click()")
        state = wait_clicks(2)
        entries = state.get("entries") or []
        ok("跨导航保留：两条记录且 URL 各自正确",
           state.get("count") == 2 and len(entries) == 2
           and entries[0].get("url", "").endswith("/a")
           and entries[1].get("url", "").endswith("/b")
           and entries[1].get("selector") == "#b" and entries[1].get("text") == "Second Action",
           entries)
        draft = call("POST", "/page/clicks/draft", {"name": "E2E click flow"})
        ok("草稿生成工作流（含换页 navigate 与两次 click）",
           draft.get("ok") is True and draft.get("steps") == 4
           and draft.get("host") == "127.0.0.1" and "E2E click flow" in (draft.get("name") or ""),
           draft)
        cleared = call("POST", "/page/clicks/clear", {})
        ok("清空账本", cleared.get("ok") is True and call("GET", "/page/clicks").get("count") == 0, cleared)
    finally:
        if tab is not None:
            try:
                call("POST", "/close-tab", {"index": tab})
            except Exception:
                pass
        srv.shutdown()
        srv.server_close()
    failed = [label for label, good in checks if not good]
    print(f"\n点击账本 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
