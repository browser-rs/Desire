#!/usr/bin/env python3
"""页面监视变更历史 E2E（v0.9.1 件 5）：变更留痕、噪声不记、数值随记录、桥可读。

前置：封闭实例（PageWatchStore 的落盘目录在 --data-dir 下）；本脚本自起一个
127.0.0.1 临时 HTTP fixture（端口 0 自动分配），不联网、不占用户端口。
用法：python3 tests/pagewatch-history-e2e.py
（或 bash tests/run-targeted.sh pagewatch）
"""

import json
import pathlib
import sys
import threading
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=40) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class FixtureHandler(BaseHTTPRequestHandler):
    state = {"content": "Alpha", "price": "100", "time": "12:00:00"}

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/set":
            q = urllib.parse.parse_qs(parsed.query)
            for key in ("content", "price", "time"):
                if key in q:
                    self.state[key] = q[key][0]
            self._send(b"ok", "text/plain")
            return
        if parsed.path == "/page":
            body = (
                "<html><body>"
                f"<div id='content'>{self.state['content']}</div>"
                f"<div id='price'>{self.state['price']}</div>"
                f"<div>Updated {self.state['time']}</div>"
                "</body></html>"
            ).encode()
            self._send(body, "text/html")
            return
        self.send_response(404)
        self.end_headers()

    def _send(self, body, content_type):
        self.send_response(200)
        self.send_header("Content-Type", content_type + "; charset=utf-8")
        self.send_header("Cache-Control", "no-store, no-cache, must-revalidate")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：本脚本会新建/删除一个 PageWatch")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler)
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    suffix = pathlib.Path(instance_data_dir()).name[-6:].upper()
    name = f"PW-HISTORY-{suffix}"
    url = f"http://127.0.0.1:{port}/page"
    try:
        call("POST", "/watches/remove", {"name": name})
        added = call("POST", "/watches/add", {
            "name": name, "url": url, "selector": "#content",
            "minutes": 5, "numericSelector": "#price",
        })
        ok("新建监视", added.get("ok") is True, added)

        # 1) 首次检查 = 基线：不记历史。
        first = call("POST", "/watches/check", {"name": name})
        ok("首次检查建立基线", first.get("changed") is False, first)
        empty = call("GET", "/watches/history?name=" + urllib.parse.quote(name))
        ok("基线不产生历史", empty.get("history") == [], empty)

        # 2) 内容 + 数值一起变：一条历史，摘要含首处差异和数值。
        urllib.request.urlopen(f"http://127.0.0.1:{port}/set?content=Beta&price=120", timeout=10).read()
        second = call("POST", "/watches/check", {"name": name})
        ok("第二次检查报告变化", second.get("changed") is True, second)
        history = call("GET", "/watches/history?name=" + urllib.parse.quote(name)).get("history", [])
        ok("变化产生一条历史", len(history) == 1, history)
        if history:
            row = history[0]
            ok("历史带增删行计数",
               isinstance(row.get("addedLines"), int) and isinstance(row.get("removedLines"), int), row)
            excerpt = row.get("excerpt", "")
            ok("摘录含旧文本 Alpha", "Alpha" in excerpt, excerpt)
            ok("摘录含新文本 Beta", "Beta" in excerpt, excerpt)
            ok("历史带同次数值", row.get("value") == 120, row.get("value"))

        # 3) 只有时间戳变化 → 噪声被归一，不再记历史。
        urllib.request.urlopen(f"http://127.0.0.1:{port}/set?time=12:02:00", timeout=10).read()
        third = call("POST", "/watches/check", {"name": name})
        ok("纯时间戳变化不算变化", third.get("changed") is False, third)
        history = call("GET", "/watches/history?name=" + urllib.parse.quote(name)).get("history", [])
        ok("纯时间戳变化不记历史", len(history) == 1, history)

        # 4) 再变一次 → 新记录在最前（新→旧）。
        urllib.request.urlopen(f"http://127.0.0.1:{port}/set?content=Gamma&price=130", timeout=10).read()
        fourth = call("POST", "/watches/check", {"name": name})
        ok("第三次内容变化", fourth.get("changed") is True, fourth)
        data = call("GET", "/watches/history?name=" + urllib.parse.quote(name))
        history = data.get("history", [])
        ok("历史累计两条", len(history) == 2, history)
        ok("最新一条在最前且含 Gamma",
           bool(history) and "Gamma" in history[0].get("excerpt", ""), history)
        ok("changeCount 与历史一致", data.get("changeCount") == 2, data.get("changeCount"))
    finally:
        call("POST", "/watches/remove", {"name": name})
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\n页面监视历史 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
