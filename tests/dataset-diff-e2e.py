#!/usr/bin/env python3
"""数据集快照差异 E2E（v0.9.3 件 4-1）：同一命名规格两次采集 → +added/-removed。

本地夹具提供可变列表页；桥先保存命名规格（/dataset/specs），再采集两次：
第一次无基线，页面增删一行后第二次给出 +1/-1，GET /dataset/diff 与之一致。
前置：封闭实例（脚本自起 8883 fixture）。
用法：python3 tests/dataset-diff-e2e.py
      （或 bash tests/run-targeted.sh dataset-diff）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8883
checks = []
ROWS = [("apple", "1"), ("banana", "2"), ("cherry", "3")]
lock = threading.Lock()


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def page() -> bytes:
    with lock:
        items = "".join(
            f'<li class="item"><span class="name">{name}</span>'
            f'<span class="price">{price}</span></li>'
            for name, price in ROWS)
    return f"<!doctype html><html><body><ul>{items}</ul></body></html>".encode()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.split("?", 1)[0] != "/list":
            self.send_response(404)
            self.end_headers()
            return
        body = page()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    name = f"e2e-diff-{uuid.uuid4().hex[:6]}"
    try:
        saved = call("POST", "/dataset/specs", {
            "name": name,
            "url": f"http://127.0.0.1:{PORT}/list",
            "rowSelector": "li.item",
            "fieldsText": "name=.name\nprice=.price",
            "dedupeKey": "name",
            "maxPages": 1,
            "maxRows": 100,
        })
        ok("命名规格已保存", saved.get("ok") is True, saved)

        first = call("POST", "/dataset/collect", {"name": name})
        ok("首次采集成功", first.get("ok") is True, first)
        ok("首次为基线", first.get("baseline") is True, first)
        ok("首次行数 3", first.get("rows") == 3, first)

        with lock:
            ROWS.clear()
            ROWS.extend([("apple", "1"), ("cherry", "3"), ("durian", "4")])

        second = call("POST", "/dataset/collect", {"name": name})
        ok("二次采集成功", second.get("ok") is True, second)
        ok("新增 1 行", second.get("added") == 1, second)
        ok("移除 1 行", second.get("removed") == 1, second)

        diff = call("GET", f"/dataset/diff?name={urllib.parse.quote(name)}")
        ok("差异端点可读", diff.get("name") == name and diff.get("added") == 1
           and diff.get("removed") == 1, diff)
        ok("差异记录行数 3", diff.get("rows") == 3, diff)
        ok("差异记录了键集", diff.get("keys") == 3, diff)

        specs = call("GET", "/dataset/specs").get("specs", [])
        ok("规格列表含本条", any(s.get("name") == name for s in specs), specs)
    finally:
        call("POST", "/dataset/specs/remove", {"name": name})
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\n数据集快照差异 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
