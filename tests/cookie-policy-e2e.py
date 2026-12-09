#!/usr/bin/env python3
"""Cookie 策略诚实化 E2E（v0.9.7 件 ①-1）：WebKit 默认阻止第三方 Cookie；
Cookie 选项只控制第一方/全部。第一方在 allow 下可写、block-all 下不可写；
第三方在任何策略下都读不到（引擎行为），不再给用户假开关。

前置：封闭实例（run-targeted 会带 --fresh 启动）。本脚本自起
127.0.0.1:8878（主页面，用 localhost 访问）与 127.0.0.1:8879（第三方 iframe，
用 127.0.0.1 访问，构成跨站）。
用法：python3 tests/cookie-policy-e2e.py
（或 bash tests/run-targeted.sh cookie-policy）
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
PORT = 8878
FRAME_PORT = 8879
checks = []

PAGE = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Cookie policy fixture</title></head>
<body>
<h1>first party</h1>
<iframe id="third" src="http://127.0.0.1:8879/frame"></iframe>
<script>
  document.cookie = 'fp=1; SameSite=Lax';
  window.__fp = document.cookie;
  window.__tp = null;
  window.addEventListener('message', function (e) {
    if (e.origin !== 'http://127.0.0.1:8879') { return; }
    window.__tp = String(e.data && e.data.cookie || '');
  });
</script>
</body></html>
"""

FRAME = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>third party</title></head>
<body>
<script>
  document.cookie = 'tp=1; SameSite=Lax';
  parent.postMessage({cookie: document.cookie}, '*');
</script>
</body></html>
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=30) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def js(expr):
    return call("POST", "/execute", {"js": expr}).get("result")


def wait_ready(timeout=15.0):
    probe = ("document.readyState === 'complete' && window.__tp !== null"
             " && window.__fp !== undefined")
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if js(probe) is True:
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


class MainHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if not self.path.startswith("/page"):
            self.send_response(404)
            self.end_headers()
            return
        raw = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


class FrameHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        raw = FRAME.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


def state():
    return call("GET", "/privacy/cookie-policy")


def reload_fixture():
    call("POST", "/navigate", {"url": f"http://localhost:{PORT}/page"})
    return wait_ready()


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    main_server = ThreadingHTTPServer(("127.0.0.1", PORT), MainHandler)
    frame_server = ThreadingHTTPServer(("127.0.0.1", FRAME_PORT), FrameHandler)
    threading.Thread(target=main_server.serve_forever, daemon=True).start()
    threading.Thread(target=frame_server.serve_forever, daemon=True).start()
    try:
        initial = state()
        ok("策略状态可读", initial.get("ok") is True, initial)
        ok("第三方由 WebKit 默认拦截",
           initial.get("thirdPartyCookieBlocking") == "webkit-default", initial)
        ok("追踪保护缺省开", initial.get("trackingProtection") is True, initial)

        ok("fixture 就绪", reload_fixture(), {})
        fp = js("window.__fp") or ""
        tp = js("window.__tp") or ""
        ok("第一方可写", "fp=1" in fp, fp)
        ok("第三方默认读不到", "tp=1" not in tp, tp)

        allow = call("POST", "/privacy/cookie-policy", {"policy": "always"})
        ok("切换 allow", allow.get("policy") == "always", allow)
        ok("allow 后就绪", reload_fixture(), {})
        fp_allow = js("window.__fp") or ""
        tp_allow = js("window.__tp") or ""
        ok("allow 后第一方仍可写", "fp=1" in fp_allow, fp_allow)
        ok("allow 也不会放回第三方（引擎默认）", "tp=1" not in tp_allow, tp_allow)

        never = call("POST", "/privacy/cookie-policy", {"policy": "never"})
        ok("切换 block-all", never.get("policy") == "never", never)
        call("POST", "/privacy/clear-site", {"host": "localhost"})
        ok("block-all 后就绪", reload_fixture(), {})
        fp_never = js("window.__fp") or ""
        ok("block-all 后第一方不可写", "fp=1" not in fp_never, fp_never)

        back = call("POST", "/privacy/cookie-policy",
                    {"policy": "onlyFromMainDocumentDomain"})
        ok("恢复默认策略", back.get("policy") == "onlyFromMainDocumentDomain", back)
        ok("恢复后就绪", reload_fixture(), {})
        ok("恢复后第一方恢复", "fp=1" in (js("window.__fp") or ""), js("window.__fp"))

        bad = call("POST", "/privacy/cookie-policy", {"policy": "nonsense"})
        ok("非法策略拒绝", "error" in bad, bad)
    finally:
        main_server.shutdown()
        main_server.server_close()
        frame_server.shutdown()
        frame_server.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\nCookie 策略 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
