#!/usr/bin/env python3
"""跨源 iframe 工具 E2E（v0.9.20 ③-1）：listFrames + frame 参数。

两套本地夹具（同一台机器、不同端口 = 跨源）：
  顶层 http://127.0.0.1:8922/ 内嵌 http://127.0.0.1:8923/frame.html
覆盖：
  1) listFrames 列出子框架（含跨源标记），桥 /frames 同口径；
  2) getPageText 按索引与按 URL 子串读帧内文本，结果带 untrusted 尾注；
  3) click / fill / select / scroll 全部打在帧内（用帧内按钮回读状态验证）；
  4) 越界索引 / 无匹配子串报 Error 并附清单；
  5) 主框架读不受影响；主框架重新导航后帧登记重建。

工具调用走 /diag/tool-chain（真实 execute 分发，不经过模型）。
用法：python3 tests/iframe-tools-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
TOP_PORT = 8922
FRAME_PORT = 8923
checks = []

TOP_PAGE = """<!doctype html><html><head><meta charset="utf-8">
<title>iframe-top</title></head><body>
<h1>iframe-top</h1><div id="main">MAIN-ONLY-MARKER</div>
<div id="msout"></div>
<button id="msy" style="position:fixed;top:0;right:0;z-index:9"
        onclick="document.getElementById('msout').textContent='mainScroll='+Math.round(window.scrollY)">MainScroll</button>
<iframe id="f" src="http://127.0.0.1:%d/frame.html" width="420" height="320"></iframe>
<script>
for (var i = 0; i < 120; i++) {
  var p = document.createElement('p');
  p.textContent = 'top line ' + i + ' ' + new Array(20).join('y');
  document.body.appendChild(p);
}
</script></body></html>
""" % FRAME_PORT

FRAME_PAGE = """<!doctype html><html><head><meta charset="utf-8">
<title>iframe-body</title>
<style>body{height:2000px}</style></head><body>
<h1>iframe-body</h1>
<div id="out">frame-marker-ORION-B7</div>
<input id="t" value="">
<select id="s"><option value="a">A</option><option value="b">B</option></select>
<button id="b" onclick="document.getElementById('out').textContent='CLICKED-IN-FRAME'">Frame Action</button>
<button id="check" onclick="document.getElementById('out').textContent=document.getElementById('t').value+'/'+document.getElementById('s').value">Check</button>
<button id="sy" style="position:fixed;top:0;left:0;z-index:9"
        onclick="document.getElementById('out').textContent='scrollY='+Math.round(window.scrollY)">ScrollY</button>
<script>
for (var i = 0; i < 80; i++) {
  var p = document.createElement('p');
  p.textContent = 'frame line ' + i + ' ' + new Array(20).join('z');
  document.body.appendChild(p);
}
</script></body></html>
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def tool(name, args=None, timeout=180):
    result = call("POST", "/diag/tool-chain",
                  {"steps": [{"tool": name, "args": args or {}}]}, timeout=timeout)
    return result.get("text") or str(result)


def tab():
    tabs = call("GET", "/state").get("tabs") or []
    return tabs[0] if tabs else None


def wait(pred, timeout=40.0, step=0.3):
    end = time.time() + timeout
    while time.time() < end:
        try:
            value = pred()
        except Exception:  # noqa: BLE001
            value = None
        if value:
            return value
        time.sleep(step)
    return None


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        body = (FRAME_PAGE if self.path.startswith("/frame.html") else TOP_PAGE).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main() -> int:
    guard_single_dev_instance()
    top = http.server.ThreadingHTTPServer(("127.0.0.1", TOP_PORT), Handler)
    frame = http.server.ThreadingHTTPServer(("127.0.0.1", FRAME_PORT), Handler)
    threading.Thread(target=top.serve_forever, daemon=True).start()
    threading.Thread(target=frame.serve_forever, daemon=True).start()
    try:
        call("POST", "/switch-tab", {"index": 0})
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{TOP_PORT}/", "index": 0})
        ok("顶层页加载", wait(lambda: (tab() or {}).get("title") == "iframe-top"
                             and ((tab() or {}).get("domNodes") or 0) > 50), str(tab()))
        # 帧登记由文档末探针上报；等桥能列出来。
        registered = wait(lambda: (call("GET", "/frames") or {}).get("count") == 1, 30)
        ok("子框架登记", bool(registered), str(call("GET", "/frames")))
        frames = call("GET", "/frames")
        row = (frames.get("frames") or [{}])[0]
        ok("跨源标记正确", row.get("sameOrigin") is False
           and f"127.0.0.1:{FRAME_PORT}" in (row.get("url") or ""), str(row))

        listing = tool("listFrames")
        ok("listFrames 列出跨源帧", f"127.0.0.1:{FRAME_PORT}/frame.html" in listing
           and "cross-origin" in listing and "[0]" in listing, listing[:300])

        text = tool("getPageText", {"frame": "0"})
        ok("按索引读帧内文本", "frame-marker-ORION-B7" in text, text[:300])
        ok("帧结果带 untrusted 尾注", "[frame 127.0.0.1 — cross-origin" in text
           and "untrusted" in text, text[-160:])
        by_prefix = tool("getPageText", {"frame": f"127.0.0.1:{FRAME_PORT}"})
        ok("按 URL 子串读帧内文本", "frame-marker-ORION-B7" in by_prefix, by_prefix[:200])

        clicked = tool("click", {"frame": "0", "selector": "#b"})
        ok("帧内点击成功", not clicked.startswith("Error:"), clicked[:200])
        after_click = tool("getPageText", {"frame": "0"})
        ok("帧内按钮真的触发", "CLICKED-IN-FRAME" in after_click, after_click[:200])

        filled = tool("fill", {"frame": "0", "selector": "#t", "value": "frame-value"})
        ok("帧内填表成功", not filled.startswith("Error:"), filled[:200])
        selected = tool("select", {"frame": "0", "selector": "#s", "value": "b"})
        ok("帧内下拉成功", not selected.startswith("Error:"), selected[:200])
        tool("click", {"frame": "0", "selector": "#check"})
        state = tool("getPageText", {"frame": "0"})
        ok("帧内填写与下拉生效", "frame-value/b" in state, state[:200])

        # #sy / #msy 是 fixed 定位：click 的 scrollIntoView 不会把滚动位置重置，
        # 这样才能读到滚动后的真实 scrollY。
        scrolled = tool("scroll", {"frame": "0", "x": 0, "y": 120})
        ok("帧内滚动成功", not scrolled.startswith("Error:"), scrolled[:200])
        time.sleep(0.5)
        tool("click", {"frame": "0", "selector": "#sy"})
        scroll_state = tool("getPageText", {"frame": "0"})
        ok("帧内滚动生效", "scrollY=120" in scroll_state, scroll_state[:200])
        tool("click", {"selector": "#msy"})
        main_scroll = tool("getPageText")
        ok("帧内滚动不影响主框架", "mainScroll=0" in main_scroll, main_scroll[:200])

        bad_index = tool("getPageText", {"frame": "9"})
        ok("越界索引报 Error 并附清单", bad_index.startswith("Error:")
           and "out of range" in bad_index and "[0]" in bad_index, bad_index[:240])
        bad_prefix = tool("getPageText", {"frame": "nomatch"})
        ok("无匹配子串报 Error", bad_prefix.startswith("Error:") and "No sub-frame matches" in bad_prefix,
           bad_prefix[:240])

        main_text = tool("getPageText")
        ok("主框架读不受影响", "MAIN-ONLY-MARKER" in main_text
           and "frame-marker-ORION-B7" not in main_text, main_text[:200])

        # 主框架重新导航：旧登记清空、帧重新上报后又能列出。
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{TOP_PORT}/?re=1", "index": 0})
        wait(lambda: (tab() or {}).get("title") == "iframe-top"
             and ((tab() or {}).get("domNodes") or 0) > 50)
        re_listed = wait(lambda: (call("GET", "/frames") or {}).get("count") == 1, 30)
        ok("导航后帧登记重建", bool(re_listed), str(call("GET", "/frames")))
    finally:
        top.shutdown()
        top.server_close()
        frame.shutdown()
        frame.server_close()

    failed = [label for label, passed in checks if not passed]
    print(f"\n跨源 iframe 工具 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
