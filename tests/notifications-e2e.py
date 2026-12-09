#!/usr/bin/env python3
"""站点通知桥 E2E（v0.9.8 件 ①-1）。

本地 fixture 页面里 requestPermission / new Notification / close 走宿主的
页面通知桥：按站点规则允许/拒绝、最近记录、同 tag 覆盖、关闭移除。只验证
运行期路径（本版本不做 Web Push）。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/notifications-e2e.py
（或 bash tests/run-targeted.sh notifications）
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
TAG = f"NTF-{int(time.time())}"

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>notify fixture</title></head>
<body><h1>notify fixture</h1></body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=15.0):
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


def recent():
    return call("GET", "/notifications/recent").get("recent") or []


def set_rule(decision):
    call("POST", "/permissions", {
        "host": "127.0.0.1", "type": "notifications", "decision": decision,
    })


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def open_fixture(port):
    call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/"})
    deadline = time.time() + 15
    while time.time() < deadline:
        tabs = call("GET", "/state").get("tabs") or []
        for index, tab in enumerate(tabs):
            if f"127.0.0.1:{port}" in (tab.get("url") or ""):
                call("POST", "/switch-tab", {"index": index})
                ready = execute("document.readyState === 'complete' && !!document.body")
                if ready is True:
                    return True
        time.sleep(0.2)
    return False


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fixture = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    port = fixture.server_address[1]
    try:
        set_rule("allow")
        ok("fixture 页面就绪", open_fixture(port))

        # documentStart 的 permission 查询应把规则回填给页面。
        ok("允许后 Notification.permission = granted",
           bool(wait_until(lambda: execute("Notification.permission") == "granted")),
           execute("Notification.permission"))

        execute("window.__perm = null; Notification.requestPermission().then(p => window.__perm = p); 'started'")
        ok("requestPermission 返回 granted",
           bool(wait_until(lambda: execute("window.__perm") == "granted")),
           execute("window.__perm"))

        call("POST", "/notifications/clear", {})
        execute(f"new Notification('{TAG}-TITLE', {{body: '{TAG}-BODY', tag: 'main'}}); 'ok'")
        rows = wait_until(lambda: recent() or None)
        row = next((r for r in (rows or []) if r.get("title") == f"{TAG}-TITLE"), None)
        ok("new Notification 进入 recent", row is not None, rows)
        ok("recent 带 body/host/url/tag",
           bool(row) and row.get("body") == f"{TAG}-BODY"
           and row.get("host") == "127.0.0.1"
           and f"127.0.0.1:{port}" in (row.get("url") or "")
           and row.get("tag") == "main", row)

        # 同 tag 覆盖：只保留最新一条（浏览器 tag 语义）。
        call("POST", "/notifications/clear", {})
        execute(f"new Notification('{TAG}-A', {{tag: 'same'}}); new Notification('{TAG}-B', {{tag: 'same'}}); 'ok'")
        rows = wait_until(lambda: (recent() or None))
        time.sleep(0.5)
        rows = recent()
        same = [r for r in rows if r.get("tag") == "same"]
        ok("同 tag 只保留最新", len(same) == 1 and same[0].get("title") == f"{TAG}-B", rows)

        # close() 从 recent 移除。
        call("POST", "/notifications/clear", {})
        execute(f"window.__closable = new Notification('{TAG}-CLOSE', {{tag: 'close'}}); 'ok'")
        wait_until(lambda: (recent() or None))
        execute("window.__closable.close(); 'ok'")
        ok("close() 从 recent 移除",
           bool(wait_until(lambda: all(r.get("title") != f"{TAG}-CLOSE" for r in recent()))),
           recent())

        # 拒绝后不再记录；重新加载页面后 permission 也应回填 denied。
        set_rule("deny")
        execute(f"new Notification('{TAG}-DENIED', {{body: 'no'}}); 'ok'")
        time.sleep(1.0)
        ok("拒绝后不记录",
           all(r.get("title") != f"{TAG}-DENIED" for r in recent()), recent())
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{port}/"})
        ok("拒绝后重载 Notification.permission = denied",
           bool(wait_until(lambda: execute("Notification.permission") == "denied")),
           execute("Notification.permission"))

        # 桥上的站点规则视图（与 /permissions 同源）。
        set_rule("ask")
        site = call("GET", "/notifications/site?host=127.0.0.1")
        ok("站点通知桥：ask = default",
           site.get("decision") == "ask" and site.get("effective") == "default", site)
        site_deny = call("POST", "/notifications/site",
                         {"host": "127.0.0.1", "decision": "deny"})
        ok("站点通知桥：deny 立即生效",
           site_deny.get("effective") == "denied", site_deny)

        # 点击：tabID 优先 + 把点击回注给页面的 Notification 对象。
        set_rule("allow")
        call("POST", "/notifications/clear", {})
        execute(f"window.__clicked = 0; window.__clickable = new Notification('{TAG}-CLICK', {{tag: 'click'}}); "
                f"window.__clickable.onclick = () => {{ window.__clicked += 1; }}; 'ok'")
        click_row = wait_until(lambda: next(
            (r for r in recent() if r.get("title") == f"{TAG}-CLICK"), None))
        ok("点击用例已记录且带 tabID", bool(click_row) and bool(click_row.get("tabID")), click_row)
        if click_row:
            call("POST", "/notifications/action", {
                "category": "WEB_NOTIFICATION",
                "action": "default",
                "identifier": f"desire.web.127.0.0.1.{click_row.get('tag')}",
                "userInfo": {
                    "url": click_row.get("url"),
                    "tabID": click_row.get("tabID"),
                    "pageID": click_row.get("id"),
                },
            })
            ok("点击回注到页面 Notification.onclick",
               bool(wait_until(lambda: execute("window.__clicked") == 1)),
               execute("window.__clicked"))

        # 限流：同一站点每分钟最多 5 条（第 6 条被拒，不进 recent）。
        call("POST", "/notifications/clear", {})
        delivered = [
            call("POST", "/notifications/site/test", {
                "host": "127.0.0.1", "title": f"{TAG}-RATE-{i}",
                "body": "rate", "tag": f"rate-{i}",
            }).get("delivered")
            for i in range(6)
        ]
        ok("每分钟限流 5 条", delivered[:5] == [True] * 5 and delivered[5] is False, delivered)
        ok("限流拒收不进 recent",
           len([r for r in recent() if (r.get("title") or "").startswith(f"{TAG}-RATE-")]) == 5,
           recent())

        call("POST", "/notifications/clear", {})
        ok("clear 清空 recent", recent() == [], recent())

        rules = call("GET", "/permissions")
        matrix = next((r for r in rules.get("matrix") or [] if r.get("host") == "127.0.0.1"), None)
        ok("权限矩阵含 notifications 决策",
           bool(matrix) and (matrix.get("decisions") or {}).get("notifications") == "allow",
           matrix)
    finally:
        try:
            set_rule("ask")
        except Exception:
            pass
        fixture.shutdown()
        fixture.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\n站点通知桥 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
