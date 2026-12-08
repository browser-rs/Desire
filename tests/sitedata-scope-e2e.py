#!/usr/bin/env python3
"""Site Data 作用域 E2E（v0.9.4 件 1-1）：档案库与默认库各自列出/清除，不串库。

夹具 /login 设置 cookie；先在默认档案访问，再切 Work 档案开新标签访问。
断言 /sitedata?scope=… 只看到本库记录，清除 Work 不影响默认库。

前置：封闭实例在跑（run-targeted 起）。不抢前台。
用法：python3 tests/sitedata-scope-e2e.py
      （或 bash tests/run-targeted.sh sitedata-scope）
"""

import json
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8886
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"<html><body>ok</body></html>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Set-Cookie", "sitedata_scope=1; Path=/")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def host_in_scope(scope):
    encoded = urllib.parse.quote(scope, safe=":")
    rows = call("GET", f"/sitedata?scope={encoded}").get("records") or []
    return any("127.0.0.1" in str(row.get("displayName") or "") for row in rows), rows


def wait_host(scope, timeout=8):
    deadline = time.time() + timeout
    last = []
    while time.time() < deadline:
        found, last = host_in_scope(scope)
        if found:
            return True, last
        time.sleep(0.4)
    return False, last


def main() -> int:
    guard_single_dev_instance()
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    tag = uuid.uuid4().hex[:6]
    work_name = f"SiteData-{tag}"
    work_id = ""
    try:
        # 默认档案先种一条本站记录。
        call("POST", "/profiles/active", {"name": ""})
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/login"})
        time.sleep(1.5)
        ok("默认库出现本站记录", wait_host("default")[0])

        created = call("POST", "/profiles/add", {"name": work_name})
        ok("创建 Work 档案", created.get("ok") is True, created)
        work_id = created.get("id") or ""
        call("POST", "/profiles/active", {"name": work_name})
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/login"})
        time.sleep(1.5)
        scope = f"profile:{work_id}"
        ok("Work 库出现本站记录", wait_host(scope)[0])
        default_found, _ = host_in_scope("default")
        ok("默认库仍有自己的记录（未被串库）", default_found)

        removed = call("POST", "/sitedata/remove", {"scope": scope, "host": "127.0.0.1"})
        ok("按 Work 作用域清除", removed.get("ok") is True and (removed.get("removed") or 0) >= 1,
           removed)
        deadline = time.time() + 5
        while time.time() < deadline and host_in_scope(scope)[0]:
            time.sleep(0.3)
        ok("Work 库已清空本站记录", not host_in_scope(scope)[0])
        ok("默认库记录仍在", host_in_scope("default")[0])

        cleared = call("POST", "/sitedata/remove", {"scope": "default", "host": "127.0.0.1"})
        ok("按默认作用域清除",
           cleared.get("ok") is True and (cleared.get("removed") or 0) >= 1, cleared)
        deadline = time.time() + 5
        while time.time() < deadline and host_in_scope("default")[0]:
            time.sleep(0.3)
        remaining = host_in_scope("default")[1]
        row = next((r for r in remaining if "127.0.0.1" in str(r.get("displayName"))), None)
        # 页面还开着时 WebKit 会立刻重建 cache 记录——只要求登录态数据被清掉。
        ok("默认库已清空本站登录态",
           row is None or row.get("types") == ["cache"], row)
    finally:
        call("POST", "/profiles/active", {"name": ""})
        if work_id:
            call("POST", "/profiles/remove", {"name": work_name})
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\nSite Data 作用域 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
