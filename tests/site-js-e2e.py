#!/usr/bin/env python3
"""按站点禁用 JavaScript + GPC 信号 E2E（v0.8.95 件 6）。

封闭实例（后台）上：本地 fixture 页面用脚本改标题（标题 = JS 是否执行的证据）→
按站点关 JS → 重新导航后标题不变、`executeJS` 返回明确错误 → 恢复跟随全局；
GPC：开关打开后新标签读到 navigator.globalPrivacyControl = true，关闭后不是 true。

用法：python3 tests/site-js-e2e.py [--keep]
"""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"

FIXTURE = """<!doctype html><html><head><title>fixture</title></head>
<body><div id="out">before</div><img src="/pixel.png" width="1" height="1" alt="">
<script>document.title = "JS-ON"; document.getElementById("out").textContent = "rendered";</script>
</body></html>"""


def http(method, url, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def wait_condition(label, fn, timeout=25, interval=0.4):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"{label} timed out (last={last!r})")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:  # noqa: BLE001
        pass
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:  # noqa: BLE001
            return
        time.sleep(0.3)


REQUESTS = []
PIXEL = (b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff"
         b"!\xf9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00"
         b"\x00\x02\x02D\x01\x00;")


def fixture_server():
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):  # noqa: A003
            pass

        def do_GET(self):  # noqa: N802
            REQUESTS.append((self.path, dict(self.headers)))
            if self.path.startswith("/pixel"):
                body = PIXEL
                ctype = "image/gif"
            else:
                body = FIXTURE.encode()
                ctype = "text/html; charset=utf-8"
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def tab_title(index=0):
    tabs = bridge("GET", "/state").get("tabs") or []
    return next((t.get("title") for t in tabs if t.get("index") == index), None)


def main():
    keep = "--keep" in sys.argv
    checks = []

    def ok(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    out = subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), "--fresh"],
                         capture_output=True, text=True, check=True).stdout
    data_dir = next(line.split(":", 1)[1].strip() for line in out.splitlines()
                    if line.startswith("dataDir:"))
    server = fixture_server()
    url = f"http://127.0.0.1:{server.server_address[1]}/js"
    try:
        wait_bridge(data_dir)
        state = bridge("GET", "/state")
        startup = state.get("startup") or {}
        ok("封闭实例四项齐全",
           startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked",
           str(startup))

        # 1) 默认：页面脚本执行（标题被脚本改成 JS-ON）。
        bridge("POST", "/navigate", {"url": url})
        wait_condition("页面加载", lambda: tab_title() == "JS-ON")
        ok("默认：页面脚本执行", tab_title() == "JS-ON", str(tab_title()))

        # 2) 按站点关 JS：重新导航后脚本不执行，executeJS 给明确错误。
        bridge("POST", "/site-settings/javascript", {"host": "127.0.0.1", "enabled": False})
        bridge("POST", "/navigate", {"url": url})
        wait_condition("重新加载完成", lambda: tab_title() == "fixture", timeout=25)
        ok("关 JS：页面脚本不执行", tab_title() == "fixture", str(tab_title()))
        executed = bridge("POST", "/execute", {"js": "document.title"})
        ok("关 JS：executeJS 返回明确错误",
           str(executed.get("result") or "").startswith("Error: JavaScript is disabled"),
           str(executed))
        ok("关 JS：工具栏状态可读（桥）",
           bridge("GET", "/site-settings?host=127.0.0.1").get("javaScript") is False,
           str(bridge("GET", "/site-settings?host=127.0.0.1")))

        # 3) 恢复跟随全局：脚本重新执行。
        bridge("POST", "/site-settings/javascript", {"host": "127.0.0.1", "follow": True})
        bridge("POST", "/navigate", {"url": url})
        wait_condition("恢复后加载", lambda: tab_title() == "JS-ON", timeout=25)
        ok("恢复跟随全局：脚本重新执行", tab_title() == "JS-ON", str(tab_title()))

        # 4) GPC：开启后新标签读到 true；关闭后不是 true。
        bridge("POST", "/settings/gpc", {"enabled": True})
        ok("GPC：状态可读", bridge("GET", "/settings/gpc").get("enabled") is True)
        bridge("POST", "/new-tab", {"url": url})
        time.sleep(1.5)
        gpc = bridge("POST", "/execute", {"js": "String(navigator.globalPrivacyControl)"})
        ok("GPC 开：新标签读到 true", str(gpc.get("result")) == "true", str(gpc))
        bridge("POST", "/settings/gpc", {"enabled": False})
        bridge("POST", "/new-tab", {"url": url})
        time.sleep(1.5)
        gpc_off = bridge("POST", "/execute", {"js": "String(navigator.globalPrivacyControl)"})
        ok("GPC 关：新标签不是 true", str(gpc_off.get("result")) != "true", str(gpc_off))

        # 5) GPC 请求头（v0.8.96 件 9，macOS 27+）：文档与子资源都带 Sec-GPC: 1；
        #    关闭后没有。26.x 没有公开接口，这一节按能力跳过。
        def header_value(headers):
            return next((v for k, v in headers.items() if k.lower() == "sec-gpc"), None)

        bridge("POST", "/settings/gpc", {"enabled": True})
        gpc_state = bridge("GET", "/settings/gpc")
        if gpc_state.get("header") is True:
            REQUESTS.clear()
            bridge("POST", "/new-tab", {"url": url})
            time.sleep(2)
            doc = next((h for p, h in REQUESTS if p.startswith("/js")), {})
            sub = next((h for p, h in REQUESTS if p.startswith("/pixel")), {})
            ok("GPC：文档请求带 Sec-GPC: 1", header_value(doc) == "1", str(doc))
            ok("GPC：子资源请求带 Sec-GPC: 1", header_value(sub) == "1", str(sub))
            bridge("POST", "/settings/gpc", {"enabled": False})
            REQUESTS.clear()
            bridge("POST", "/new-tab", {"url": url})
            time.sleep(2)
            doc_off = next((h for p, h in REQUESTS if p.startswith("/js")), {})
            ok("GPC 关：没有 Sec-GPC 头", header_value(doc_off) is None, str(doc_off))
        else:
            ok("GPC 请求头（跳过：系统 < macOS 27）", True)
        bridge("POST", "/settings/gpc", {"enabled": False})
        return 0
    finally:
        server.shutdown()
        try:
            quit_app()
        except Exception:  # noqa: BLE001
            pass
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept data dir: {data_dir}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
        failed = [name for name, good in checks if not good]
        print(f"\n站点 JS / GPC E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
