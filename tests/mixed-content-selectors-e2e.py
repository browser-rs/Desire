#!/usr/bin/env python3
"""混合内容扫描选择器 E2E（v0.9.2 件 12）：只数真正会发请求的子资源。

背景（用户实测）：YouTube 视频页里有一条 schema.org 微数据
`<link itemprop="url" href="http://www.youtube.com/@jawed">`——它从不作为
子资源加载，但旧版被动档选择器 `link[href^="http:"]` 一把抓，把它算成
"不安全资源"；播放过视频的标签重启恢复后，地址栏常亮橙色警告三角。

本脚本把 `WebView.mixedContentScanInlineJS` 从 Swift 源码里原样取出，
在真实 DOM 上执行（夹具页走本地 http，扫描语句本身与 scheme 无关），
断言：微数据 / canonical / alternate / preconnect / dns-prefetch / icon /
无 rel 的 link 不算；img/script/iframe/stylesheet/poster/track/input[type=image]
/preload 等仍按主动/被动两档计数。

前置：封闭实例在跑（脚本只导航自己的标签）。
用法：python3 tests/mixed-content-selectors-e2e.py
      （或 bash tests/run-targeted.sh mixed-content）
"""

import json
import pathlib
import re
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8893
REPO = pathlib.Path(__file__).resolve().parents[1]
SCAN_SOURCE = REPO / "apps/macos/Desire/Features/Browsing/WebView.swift"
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


def js(index, expr):
    return call("POST", "/execute", {"js": expr, "index": index}).get("result")


def product_scan_snippet():
    """从产品源码取出内联扫描段（契约：测试跑的就是发版的那段 JS）。"""
    text = SCAN_SOURCE.read_text(encoding="utf-8")
    m = re.search(r'mixedContentScanInlineJS\s*=\s*"""\n(.*?)\n\s*"""', text, re.S)
    if not m:
        raise SystemExit(f"✗ 在 {SCAN_SOURCE} 里找不到 mixedContentScanInlineJS")
    body = "\n".join(line.strip() for line in m.group(1).splitlines())
    if "itemprop" in body:
        raise SystemExit("✗ 扫描段里不该出现 itemprop（白名单已收口）")
    return body


# 待扫页：真正会发请求的子资源（应被计数）。
RESOURCES_PAGE = """<!doctype html><html><head>
<link rel="stylesheet" href="http://127.0.0.1:8893/style.css">
<link rel="preload" as="image" href="http://127.0.0.1:8893/pre.png">
<script src="http://127.0.0.1:8893/app.js"></script>
</head><body>
<img src="http://127.0.0.1:8893/a.png">
<video poster="http://127.0.0.1:8893/p.jpg"><source src="http://127.0.0.1:8893/v.mp4"></video>
<audio src="http://127.0.0.1:8893/a.mp3"></audio>
<video><track src="http://127.0.0.1:8893/t.vtt"></video>
<input type="image" src="http://127.0.0.1:8893/btn.png">
<iframe src="http://127.0.0.1:8893/frame.html"></iframe>
<object data="http://127.0.0.1:8893/obj"></object>
<embed src="http://127.0.0.1:8893/e.swf">
<source src="http://127.0.0.1:8893/v2.mp4">
</body></html>"""

# 待扫页：全是"从不加载"的 link（应零计数；第一条就是 YouTube 的微数据）。
LINKS_ONLY_PAGE = """<!doctype html><html><head>
<link itemprop="url" href="http://www.youtube.com/@jawed">
<link rel="canonical" href="http://127.0.0.1:8893/canonical">
<link rel="alternate" type="application/rss+xml" href="http://127.0.0.1:8893/feed">
<link rel="preconnect" href="http://127.0.0.1:8893/">
<link rel="dns-prefetch" href="http://127.0.0.1:8893/">
<link rel="icon" href="http://127.0.0.1:8893/favicon.ico">
<link rel="apple-touch-icon" href="http://127.0.0.1:8893/touch.png">
<link href="http://127.0.0.1:8893/no-rel">
</head><body><p>links only</p></body></html>"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        pages = {"/resources": RESOURCES_PAGE, "/links-only": LINKS_ONLY_PAGE}
        if path in pages:
            body = pages[path].encode()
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


def wait_loaded(index, path, timeout=12):
    """等到**目标页**真正加载完——只查 readyState 会在导航开始前就命中旧页。"""
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            where = js(index, "location.pathname + '|' + document.readyState")
            if where == f"{path}|complete":
                return True
        except Exception:
            pass
        time.sleep(0.3)
    return False


def goto(index, path):
    """导航到夹具页；若上一页还在加载，重发一次（导航可能被前一次吞掉）。"""
    url = f"http://127.0.0.1:{PORT}{path}"
    call("POST", "/navigate", {"url": url})
    if wait_loaded(index, path, timeout=6):
        return True
    call("POST", "/navigate", {"url": url})
    return wait_loaded(index, path)


def scan(index, snippet):
    wrapper = (
        "(function(){var mixed={total:-1,scripts:-1};"
        + snippet
        + ";return JSON.stringify(mixed);})()"
    )
    raw = js(index, wrapper)
    return json.loads(raw) if isinstance(raw, str) else {}


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    snippet = product_scan_snippet()
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        state = call("GET", "/state")
        index = state.get("selected", 0)

        # 1) 资源页：主动/被动分档与新增的 poster/track/input[type=image]。
        ok("资源夹具已加载", goto(index, "/resources"))
        got = scan(index, snippet)
        # active = script + iframe + object + embed + stylesheet
        ok("主动档计数 5", got.get("scripts") == 5, got)
        # passive = preload + img + poster + source×2 + audio + track + input[type=image]
        ok("被动档计数 8", got.get("total", 0) - got.get("scripts", 0) == 8, got)
        ok("总数 13", got.get("total") == 13, got)

        # 2) 只有不加载的 link（含 YouTube 微数据）：必须零计数。
        ok("links-only 夹具已加载", goto(index, "/links-only"))
        raw_links = js(index, "document.querySelectorAll('link[href^=\"http:\"]').length")
        ok("夹具里确实有 8 条 http link", raw_links == 8, raw_links)
        got = scan(index, snippet)
        ok("微数据/canonical/alternate/preconnect/dns-prefetch/icon 不算",
           got.get("total") == 0 and got.get("scripts") == 0, got)
    finally:
        try:
            server.shutdown()
            server.server_close()
        except Exception:
            pass

    passed = sum(1 for _, value in checks if value)
    print(f"\n混合内容选择器 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
