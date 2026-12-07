#!/usr/bin/env python3
"""跨标签查找片段 E2E（v0.9.1 件 1）：FindBar 的 other-tabs 扫描带首处命中片段。

两个本地标签各含同一关键词（其中一个两次），桥端点 `/find/other-tabs` 应返回
每个标签的计数与包含关键词的上下文片段，供 popover 直接辨认。
前置：封闭实例在跑（本脚本只开/关自己的标签，不写偏好）。
用法：python3 tests/cross-tab-find-e2e.py（或 bash tests/run-targeted.sh find）
"""

import json
import pathlib
import sys
import threading
import uuid
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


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


PAGES = {
    "/a": "<html><body><h1>Alpha</h1><p>The invoice number is INV-7788 and the zebra stays.</p></body></html>",
    "/b": "<html><body><h1>Beta</h1><p>First INV-7788 here.</p><p>Second INV-7788 here.</p></body></html>",
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path in PAGES:
            body = PAGES[path].encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(404)
        self.end_headers()

    def log_message(self, *args):
        pass


def js(index, expr):
    return call("POST", "/execute", {"js": expr, "index": index}).get("result")


def tab_index(url_part):
    state = call("GET", "/state")
    for tab in state.get("tabs", []):
        if url_part in (tab.get("url") or ""):
            return tab.get("index")
    return None


def wait_tab_index(url_part, timeout=10):
    deadline = time.time() + timeout
    while time.time() < deadline:
        index = tab_index(url_part)
        if index is not None:
            return index
        time.sleep(0.3)
    return None


def wait_text(index, needle, timeout=12):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if needle in str(js(index, "document.body ? document.body.innerText : ''")):
            return True
        time.sleep(0.4)
    return False


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    # 用固定测试端口：WebKit/系统代理链路对随机高端端口会拒绝导航（实测
    # 127.0.0.1:<ephemeral> 停在 Desire 空白页；8878 正常）。8878 是测试约定端口，
    # 不占用户的真实服务。
    server = ThreadingHTTPServer(("127.0.0.1", 8878), Handler)
    port = 8878
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        run = uuid.uuid4().hex[:6]
        url_a = f"http://127.0.0.1:{port}/a?run={run}"
        url_b = f"http://127.0.0.1:{port}/b?run={run}"

        # 当前选中标签导航 A（比连开两个后台标签可靠：后台新标签的 webview
        # 可能懒建，而且 App 不在前台时新建导航会被 WebKit 忽略）。
        call("POST", "/navigate", {"url": url_a})
        state = call("GET", "/state")
        selected = state.get("selected", 0)
        ok("标签 A 已加载", wait_text(selected, "Alpha"))

        opened_b = call("POST", "/new-tab", {"url": url_b})
        ok("新建标签 B", opened_b.get("ok") is True, opened_b)
        index_b = wait_tab_index(f":{port}/b?run={run}")
        if index_b is not None:
            call("POST", "/switch-tab", {"index": index_b})
        ok("标签 B 已加载", index_b is not None and wait_text(index_b, "Beta"))

        result = call("POST", "/find/other-tabs", {"q": "INV-7788"})
        matches = [m for m in result.get("matches", [])
                   if f"run={run}" in (m.get("url") or "")]
        ok("扫描返回两个标签", len(matches) == 2, matches)
        a = next((m for m in matches if f"/a?run={run}" in m.get("url", "")), None)
        b = next((m for m in matches if f"/b?run={run}" in m.get("url", "")), None)
        ok("标签 A 计数 1", a is not None and a.get("count") == 1, a)
        ok("标签 B 计数 2", b is not None and b.get("count") == 2, b)
        ok("片段含关键词", all("INV-7788" in (m.get("snippet") or "") for m in matches), matches)
        ok("片段含上下文（invoice）",
           any("invoice" in (m.get("snippet") or "") for m in matches), matches)
        ok("片段长度受控",
           all(len(m.get("snippet") or "") < 200 for m in matches), matches)

        # 排除选中标签（FindBar 当前页不进列表）→ 只剩另一个。
        exclude = a.get("tabID") if a else None
        if exclude:
            filtered = call("POST", "/find/other-tabs", {"q": "INV-7788", "exclude": exclude})
            filtered = [m for m in filtered.get("matches", [])
                        if f"run={run}" in (m.get("url") or "")]
            ok("可按标签排除", len(filtered) == 1, filtered)
    finally:
        # 关掉本脚本开的标签（按 URL 取索引，降序关避免索引位移）。
        try:
            state = call("GET", "/state")
            indices = [t.get("index") for t in state.get("tabs", [])
                       if f"run={run}" in (t.get("url") or "")]
            for idx in sorted([i for i in indices if isinstance(i, int)], reverse=True):
                call("POST", "/close-tab", {"index": idx}, timeout=10)
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\n跨标签查找片段 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
