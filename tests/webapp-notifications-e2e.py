#!/usr/bin/env python3
"""Web App 页面通知 E2E（v0.9.14 ①-3）：不联网、不抢前台。

覆盖：
  1) App Mode（Web App 窗口）注册了 `desireNotify` handler；
  2) 站点权限 allow 后 `Notification.requestPermission()` 返回 granted；
  3) `new Notification()` 走同一 `WebNotificationCenter`，可在 /notifications/recent 查到；
  4) 清理自己创建的 web app 与站点规则。

前置：封闭实例（`--data-dir`）。本脚本只删除自己创建的 web app（按 add 响应里的 id）。
用法：python3 tests/webapp-notifications-e2e.py
"""

import json
import pathlib
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8879
checks = []
created_app = None


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


PAGE = """<!doctype html><title>WebApp Notify E2E</title>
<body>web app notification fixture<script>
window.__requestNotification = function () {
  return Notification.requestPermission().then(function (state) {
    if (state === 'granted') {
      new Notification('WebApp E2E', { body: 'hello from web app', tag: 'webapp-e2e' });
    }
    return state;
  });
};
</script></body>"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_args):
        pass


def main() -> int:
    global created_app
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    server = HTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        call("POST", "/notifications/clear", {})
        rule = call("POST", "/permissions",
                    {"host": "127.0.0.1", "type": "notifications", "decision": "allow"})
        ok("站点通知权限设为 allow", rule.get("ok") is not False, rule)

        added = call("POST", "/webapps/add",
                     {"url": f"http://127.0.0.1:{PORT}/", "name": "WebApp Notify E2E"})
        ok("创建 Web App", added.get("ok") is True, added)
        if not added.get("ok"):
            raise SystemExit(1)
        created_app = added["app"]["id"]

        opened = call("POST", "/webapps/open", {"id": created_app})
        ok("打开 Web App 窗口", opened.get("ok") is True, opened)
        deadline = time.time() + 20
        loaded = False
        while time.time() < deadline:
            info = call("GET", f"/webapps/window?id={created_app}")
            info = info.get("window") or info
            if info.get("open") and PORT and str(info.get("url", "")).startswith(f"http://127.0.0.1:{PORT}"):
                loaded = True
                break
            time.sleep(0.25)
        ok("Web App 页面已加载", loaded)
        deadline = time.time() + 10
        probe = {}
        while time.time() < deadline:
            probe = call("POST", "/webapps/eval", {
                "id": created_app,
                "code": "return document.title + '|' + (typeof window.__requestNotification) + '|' + (typeof Notification);",
            })
            if str(probe.get("result", "")).endswith("|function|function"):
                break
            time.sleep(0.25)
        ok("页面脚本就绪（Notification 桥已注入）",
           str(probe.get("result", "")).endswith("|function|function"), probe)

        state = call("POST", "/webapps/eval",
                     {"id": created_app,
                      "code": "return await window.__requestNotification();"})
        ok("Notification.requestPermission() → granted", state.get("result") == "granted", state)

        recent = call("GET", "/notifications/recent").get("recent") or []
        hit = [row for row in recent if row.get("title") == "WebApp E2E"]
        ok("页面通知进入 recent", bool(hit), recent[-3:] if recent else recent)
        if hit:
            ok("通知正文完整", hit[-1].get("body") == "hello from web app", hit[-1])
    finally:
        server.shutdown()
        try:
            call("POST", "/notifications/clear", {})
            call("POST", "/permissions",
                 {"host": "127.0.0.1", "type": "notifications", "decision": "ask"})
            if created_app:
                call("POST", "/webapps/close", {"id": created_app})
                call("POST", "/webapps/delete", {"id": created_app})
        except OSError:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\nwebapp notifications E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
