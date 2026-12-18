#!/usr/bin/env python3
"""新窗口分类 E2E：target=_blank / 无尺寸 window.open → 标签；带显式尺寸 → 真弹窗。
前置：封闭实例（run-targeted --fresh）。不占前台、不联网。"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>new-window-policy</title></head><body>
<a id="link" target="_blank" href="/popup?from=link">link</a>
<button id="plainOpen" onclick="window.open('/popup?from=plain','_blank')">plain</button>
<button id="sizedOpen" onclick="window.__popup=window.open('/popup?from=sized','oauth','width=420,height=320')">sized</button>
<script>
window.__oauthMessage='';
window.addEventListener('message',function(e){ if(e.data) window.__oauthMessage=String(e.data); });
</script></body></html>"""

POPUP = """<!doctype html><html><head><meta charset="utf-8"><title>oauth-popup</title></head><body>
popup<script>try{ if (window.opener) window.opener.postMessage('oauth-ok','*'); }catch(e){}</script>
</body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def execute(js, index=None):
    body = {"js": js}
    if index is not None:
        body["index"] = index
    return call("POST", "/execute", body).get("result")


def wait_until(fn, timeout=10):
    end = time.time() + timeout
    while time.time() < end:
        try:
            val = fn()
            if val:
                return val
        except Exception:
            pass
        time.sleep(.1)
    return None


def tabs():
    return call("GET", "/state").get("tabs") or []


def windows():
    return call("GET", "/windows").get("windows") or []


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        is_popup = urllib.parse.urlparse(self.path).path == "/popup"
        body = (POPUP if is_popup else PAGE).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{port}/page"
    def close_extra_tabs():
        for index in range(len(tabs()) - 1, 0, -1):
            call("POST", "/close-tab", {"index": index})
        call("POST", "/switch-tab", {"index": 0})
        time.sleep(.2)

    try:
        call("POST", "/switch-tab", {"index": 0})
        call("POST", "/navigate", {"url": base, "index": 0})
        loaded = wait_until(lambda: (lambda st: st if st and not st.get("loading")
                                     and st.get("title") == "new-window-policy"
                                     and (st.get("domNodes") or 0) > 0 else None)(
            next((t for t in tabs() if t.get("index") == 0), None)))
        ok("夹具页加载", bool(loaded), tabs())
        if not loaded:
            return 1

        # 1) target=_blank 链接 → 新标签，不是新窗口
        t0, w0 = len(tabs()), len(windows())
        execute("document.getElementById('link').click(); 'clicked'", 0)
        ok("target=_blank 打开新标签", wait_until(lambda: len(tabs()) == t0 + 1)
           and len(tabs()) == t0 + 1 and len(windows()) == w0,
           (len(tabs()), t0, len(windows()), w0))
        close_extra_tabs()

        # 2) 无尺寸 window.open → 新标签，不是独立弹窗（修复 Google 等站点误弹窗）
        t1, w1 = len(tabs()), len(windows())
        execute("document.getElementById('plainOpen').click(); 'clicked'", 0)
        opened_tab = wait_until(lambda: len(tabs()) == t1 + 1)
        ok("无尺寸 window.open 打开新标签而非弹窗",
           bool(opened_tab) and len(windows()) == w1,
           (len(tabs()), t1, len(windows()), w1))
        close_extra_tabs()

        # 3) 带显式尺寸 window.open → 真弹窗，保留 opener（OAuth/SSO 形态）
        t2, w2 = len(tabs()), len(windows())
        execute("document.getElementById('sizedOpen').click(); 'clicked'", 0)
        popup = wait_until(lambda: next((w for w in windows()
                                         if (w.get("title") or "") == "oauth-popup"), None))
        ok("带尺寸 window.open 打开真弹窗窗口",
           bool(popup) and len(tabs()) == t2 and len(windows()) == w2 + 1,
           (len(tabs()), t2, len(windows()), w2, popup))
        if popup:
            frame = popup.get("frame") or {}
            ok("弹窗尺寸采用 windowFeatures", int(frame.get("w", 0)) == 420
               and int(frame.get("h", 0)) >= 320 and int(frame.get("h", 0)) <= 400, frame)
        msg = wait_until(lambda: execute("window.__oauthMessage", 0)
                         if execute("window.__oauthMessage", 0) else None)
        ok("弹窗保留 window.opener postMessage", msg == "oauth-ok", msg)
        execute("window.__popup && window.__popup.close(); 'closed'", 0)
        ok("window.close 关闭弹窗", wait_until(lambda: len(windows()) == w2)
           and len(windows()) == w2, len(windows()))
    finally:
        close_extra_tabs()
        server.shutdown()
        server.server_close()
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
