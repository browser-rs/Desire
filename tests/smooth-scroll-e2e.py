#!/usr/bin/env python3
"""平滑滚动 E2E（v0.9.24 ①-2）：默认不注入 → 开启后新标签注入 →
WheelEvent 渐变滚动（中间值在 (0,target)、最终到 target）→ 累加目标 →
ctrl+wheel 不接管 → 关掉后新标签不注入。

用法：python3 tests/smooth-scroll-e2e.py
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
    res = call("POST", "/execute", {"js": code})
    return res.get("result")


def wait_ready(marker="SMOOTH"):
    deadline = time.time() + 12
    while time.time() < deadline:
        if marker in str(js("document.body ? document.body.innerText : ''") or ""):
            return True
        time.sleep(0.2)
    return False


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = ("<html><head><title>Smooth</title></head><body style='margin:0'>"
                "<div style='height:6000px'>SMOOTH</div></body></html>").encode()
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
    tabs = []
    try:
        call("POST", "/settings/smooth-scroll", {"enabled": False, "durationMs": 280})
        got = call("GET", "/settings/smooth-scroll")
        ok("默认/关闭状态可读", got.get("enabled") is False and got.get("durationMs") == 280, got)
        off = call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/"}); tabs.append(off.get("index"))
        ok("关闭时页面就绪", wait_ready())
        off_state = js("typeof window.__desireSmoothScroll")
        ok("关闭时不注入平滑滚动", off_state == "undefined", off_state)

        on = call("POST", "/settings/smooth-scroll", {"enabled": True, "durationMs": 180})
        ok("开启设置生效", on.get("enabled") is True and on.get("durationMs") == 180, on)
        tab = call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/"}); tabs.append(tab.get("index"))
        ok("开启后新标签就绪", wait_ready())
        info = json.loads(str(js("JSON.stringify(window.__desireSmoothScroll || null)") or "null"))
        ok("开启后新标签注入且 enabled",
           isinstance(info, dict) and info.get("enabled") is True and info.get("durationMs") == 180,
           info)
        js("window.scrollTo(0,0)")
        time.sleep(0.1)
        js("window.dispatchEvent(new WheelEvent('wheel',{deltaY:300,bubbles:true,cancelable:true}))")
        time.sleep(0.06)
        mid = js("window.scrollY")
        time.sleep(0.6)
        end = js("window.scrollY")
        ok("滚轮触发渐变滚动（中间值在 0 与目标之间）",
           isinstance(mid, (int, float)) and 0 < mid < 300, mid)
        ok("动画最终到目标 300", isinstance(end, (int, float)) and abs(end - 300) < 2, end)
        js("window.dispatchEvent(new WheelEvent('wheel',{deltaY:200,bubbles:true,cancelable:true}))")
        time.sleep(0.7)
        end2 = js("window.scrollY")
        ok("连续滚轮目标累加至 500", abs(end2 - 500) < 2, end2)
        js("window.dispatchEvent(new WheelEvent('wheel',{deltaY:300,bubbles:true,cancelable:true,ctrlKey:true}))")
        time.sleep(0.3)
        end3 = js("window.scrollY")
        ok("Ctrl+滚轮不接管", abs(end3 - 500) < 2, end3)
        # 小增量（触控板样式）不接管
        small = js("window.dispatchEvent(new WheelEvent('wheel',{deltaY:12,bubbles:true,cancelable:true}))")
        time.sleep(0.2)
        end4 = js("window.scrollY")
        ok("小增量不接管（保持原生）", abs(end4 - 500) < 2, end4)
        call("POST", "/settings/smooth-scroll", {"enabled": False})
        tab2 = call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/"}); tabs.append(tab2.get("index"))
        wait_ready()
        ok("再次关闭后新标签不注入",
           js("typeof window.__desireSmoothScroll") == "undefined")
    finally:
        call("POST", "/settings/smooth-scroll", {"enabled": False, "durationMs": 280})
        for idx in tabs:
            if idx is not None:
                try:
                    call("POST", "/close-tab", {"index": idx})
                except Exception:
                    pass
        srv.shutdown()
        srv.server_close()
    failed = [label for label, good in checks if not good]
    print(f"\n平滑滚动 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
