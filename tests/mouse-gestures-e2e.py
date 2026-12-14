#!/usr/bin/env python3
"""鼠标手势自定义 + 超级拖拽即开即用 E2E（v0.9.24 ①-1）。

校验：默认五式映射、非法映射拒绝、自定义轨迹分发（back/scroll-bottom/zoom-in/
close-tab）、冲突替换、恢复默认、superDrag 对所有已有标签挂上 handler、
诊断轨迹未映射报错。

用法：python3 tests/mouse-gestures-e2e.py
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


def wait_for(fn, timeout=6):
    deadline = time.time() + timeout
    while time.time() < deadline:
        value = fn()
        if value:
            return value
        time.sleep(0.2)
    return None


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/b"):
                body = b"<html><head><title>B</title></head><body style='height:5000px'><h1>B</h1></body></html>"
            else:
                body = b"<html><head><title>A</title></head><body style='height:5000px'><a href='/b'>B</a><h1>A</h1></body></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        def log_message(self, *args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    opened_index = None
    try:
        got = call("GET", "/settings/mouse-gestures")
        dm = got.get("defaultMapping") or {}
        ok("默认五式映射与动作词表",
           got.get("mapping", {}).get("l") == "back"
           and dm.get("u") == "close-tab" and dm.get("lr") == "reload"
           and "scroll-bottom" in (got.get("actions") or [])
           and "reopen-closed-tab" in (got.get("actions") or []),
           got)
        tabs = len(state.get("tabs") or [])
        ok("已有标签全部挂上超级拖拽 handler（即开即用）",
           got.get("superDragWiredTabs") == tabs and tabs >= 1,
           (got.get("superDragWiredTabs"), tabs))
        bad = call("POST", "/settings/mouse-gestures",
                   {"mapping": {"l": "explode"}})
        ok("未知动作映射被拒", bad.get("ok") is False and "Unknown gesture action" in (bad.get("error") or ""), bad)
        bad_trail = call("POST", "/settings/mouse-gestures",
                         {"mapping": {"z": "back"}})
        ok("非法轨迹键被拒", bad_trail.get("ok") is False, bad_trail)

        custom = {"l": "back", "r": "forward", "lr": "reload", "rl": "reload",
                  "d": "new-tab", "u": "close-tab", "du": "scroll-bottom",
                  "ud": "scroll-top", "lu": "zoom-in", "ul": "zoom-out",
                  "rd": "reopen-closed-tab"}
        saved = call("POST", "/settings/mouse-gestures", {"mapping": custom})
        ok("保存自定义映射", saved.get("ok") is True and saved.get("mapping", {}).get("du") == "scroll-bottom", saved)
        conflict = call("POST", "/settings/mouse-gestures",
                        {"mapping": {"l": "back", "r": "back"}})
        ok("同动作多轨迹合法（r→back）", conflict.get("ok") is True, conflict)
        # restore custom after that test
        call("POST", "/settings/mouse-gestures", {"mapping": custom})

        opened = call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/a"})
        opened_index = opened.get("index")
        def ready(fragment, marker):
            row = call("GET", "/page/url")
            text = call("GET", "/page/text").get("text") or ""
            return (fragment in str(row.get("url") or "")
                    and row.get("isLoading") is False and marker in text)
        ok("打开测试页 A", wait_for(lambda: ready("/a", "A")), opened)
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{port}/b"})
        ok("导航到 B 页", wait_for(lambda: ready("/b", "B")), call("GET", "/page/url"))
        time.sleep(0.3)
        back = call("POST", "/diag/mouse-gesture", {"trail": "l"})
        ok("轨迹 l → back 返回动作", back.get("ok") is True and back.get("action") == "back", back)
        ok("后退到 A 页", wait_for(lambda: ready("/a", "A"), timeout=8), call("GET", "/page/url"))

        call("POST", "/execute", {"js": "window.scrollTo(0,0)"})
        time.sleep(0.2)
        scroll = call("POST", "/diag/mouse-gesture", {"trail": "du"})
        pos = wait_for(lambda: (lambda y: y if isinstance(y, (int, float)) and y > 100 else None)(
            call("POST", "/execute", {"js": "window.scrollY"}).get("result")))
        ok("自定义 du → scroll-bottom 生效", scroll.get("action") == "scroll-bottom" and pos is not None,
           (scroll, pos))
        zoom_before = call("GET", "/page/url").get("zoom")
        zoomin = call("POST", "/diag/mouse-gesture", {"trail": "lu"})
        time.sleep(0.4)
        zoom_after = call("GET", "/page/url").get("zoom")
        ok("映射 lu → zoom-in 改变页面缩放",
           zoomin.get("action") == "zoom-in" and isinstance(zoom_after, (int, float))
           and (not isinstance(zoom_before, (int, float)) or zoom_after > zoom_before),
           (zoom_before, zoomin, zoom_after))
        call("POST", "/diag/mouse-gesture", {"trail": "ul"})  # 复原缩放

        tabs_before = len(call("GET", "/state").get("tabs") or [])
        call("POST", "/new-tab", {"url": "about:blank"})
        tabs_mid = len(call("GET", "/state").get("tabs") or [])
        call("POST", "/close-tab", {"index": tabs_mid - 1})
        time.sleep(0.3)
        reopen = call("POST", "/diag/mouse-gesture", {"trail": "rd"})
        restored = wait_for(lambda: len(call("GET", "/state").get("tabs") or []) == tabs_before + 1)
        ok("映射 rd → reopen-closed-tab 重开标签",
           reopen.get("action") == "reopen-closed-tab" and restored, (tabs_before, reopen))

        unmapped = call("POST", "/diag/mouse-gesture", {"trail": "rlr"})
        ok("未映射轨迹返回错误", unmapped.get("ok") is False, unmapped)
        # superDrag setting round-trip
        toggled = call("POST", "/settings/mouse-gestures", {"superDragEnabled": True})
        ok("superDrag 开关可写", toggled.get("ok") is True and toggled.get("superDragEnabled") is True, toggled)
        call("POST", "/settings/mouse-gestures", {"superDragEnabled": False})
        reset = call("POST", "/settings/mouse-gestures", {"mapping": dm})
        ok("恢复默认映射", reset.get("ok") is True and reset.get("mapping") == dm, reset)
    finally:
        call("POST", "/settings/mouse-gestures",
             {"mapping": call("GET", "/settings/mouse-gestures").get("defaultMapping") or {},
              "superDragEnabled": False})
        if opened_index is not None:
            call("POST", "/close-tab", {"index": opened_index})
        server.shutdown()
        server.server_close()
    failed = [label for label, good in checks if not good]
    print(f"\n鼠标手势 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
