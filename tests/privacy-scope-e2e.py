#!/usr/bin/env python3
"""隐私控件作用域矩阵 E2E（v0.9.32 B-03）。

/privacy/scope 与 Settings 矩阵同源（5×7=35 行 + 限制码）；正常/无痕标签与
WebApp 默认启用 WebRTC JS 拦截（新页面）、关闭后恢复；WebApp Cookie 策略
（never → 第一方不可写、注册后即时切换策略回第一方）；扩展/离屏矩阵明确
notApplied；privacyscope 离屏快照可拍。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/privacy-scope-e2e.py
"""
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Privacy Scope E2E</title></head>
<body><h1>privacy scope</h1><script>
window.__webrtc = typeof RTCPeerConnection;
window.__gum = 'pending';
if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
  navigator.mediaDevices.getUserMedia({video: true}).then(function(){ window.__gum = 'resolved'; })
    .catch(function(e){ window.__gum = 'denied:' + e.name; });
} else { window.__gum = 'no-media'; }
document.cookie = 'scope=1; SameSite=Lax';
window.__cookie = document.cookie;
</script></body></html>"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        raw = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def js(expr, index=None):
    body = {"js": expr}
    if index is not None:
        body["index"] = index
    return call("POST", "/execute", body).get("result")


def wait_js(expr, index=None, timeout=15):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        try:
            last = js(expr, index)
        except Exception:
            last = None
        if last is not None:
            return last
        time.sleep(0.2)
    return last


def new_tab(url, incognito=False):
    body = {"url": url}
    if incognito:
        body["incognito"] = True
    return call("POST", "/new-tab", body)


def webapp_eval(app_id, code):
    return call("POST", "/webapps/eval", {"id": app_id, "code": code})


def main() -> int:
    guard_single_dev_instance()
    if (call("GET", "/state").get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}/scope"
    app_id = None
    try:
        scope = call("GET", "/privacy/scope")
        rows = scope.get("rows") or []
        by_key = {(r.get("control"), r.get("target")): r for r in rows}
        ok("矩阵 5 控件 × 7 目标 = 35 行并带限制码",
           scope.get("ok") is True and scope.get("version") == 1
           and len(scope.get("controls") or []) == 5
           and len(scope.get("targets") or []) == 7 and len(rows) == 35
           and (scope.get("limitations") or []) ==
               ["third-party-cookies-webkit-default", "webrtc-js-level-not-network-kill-switch"],
           scope)
        ok("WebApp 矩阵：Cookie currentAndNew、WebRTC newPages",
           by_key[("cookiePolicy", "webApp")]["timing"] == "currentAndNew"
           and by_key[("cookiePolicy", "webApp")]["note"] == "webapp-window-registered"
           and by_key[("webRTCBlock", "webApp")]["timing"] == "newPages", rows[:3])
        ok("扩展/离屏矩阵：不应用且标隔离说明",
           by_key[("webRTCBlock", "extensionHost")]["timing"] == "notApplied"
           and by_key[("webRTCBlock", "extensionHost")]["note"] == "extension-host-isolated"
           and by_key[("cookiePolicy", "offscreenHelper")]["timing"] == "notApplied"
           and by_key[("cookiePolicy", "offscreenHelper")]["note"] == "offscreen-helper-isolated",
           by_key.get(("webRTCBlock", "extensionHost")))
        ok("矩阵：HTTPS 仅浏览器导航、WebApp 不覆盖",
           by_key[("httpsUpgrade", "browserTab")]["timing"] == "newPages"
           and by_key[("httpsUpgrade", "browserTab")]["note"] == "browser-navigation-only"
           and by_key[("httpsUpgrade", "webApp")]["timing"] == "notApplied",
           by_key.get(("httpsUpgrade", "webApp")))

        # 默认限制 WebRTC：普通标签与无痕标签
        call("POST", "/privacy/webrtc", {"enabled": True})
        normal = new_tab(url)
        normal_index = normal.get("index")
        kind = wait_js("window.__webrtc === undefined ? 'missing' : (typeof RTCPeerConnection)")
        # after script runs __webrtc is string 'undefined'; distinguish from before-load undefined
        result = wait_js("window.__webrtc")
        ok("普通新标签：WebRTC 被 JS 补丁移除",
           result == "undefined"
           and wait_js("window.__gum") in ("denied:NotAllowedError", "denied:Error")
           and js("document.cookie") == "scope=1",
           (kind, result, wait_js("window.__gum"), js("document.cookie")))
        call("POST", "/privacy/webrtc", {"enabled": False})
        new_tab(url)
        enabled = wait_js("window.__webrtc")
        ok("关闭限制后新标签恢复 RTCPeerConnection",
           enabled == "function", enabled)
        call("POST", "/privacy/webrtc", {"enabled": True})
        incognito = new_tab(url, incognito=True)
        inc_index = incognito.get("index")
        tabs = call("GET", "/state").get("tabs") or []
        inc_tab = next((t for t in tabs if t.get("index") == inc_index), {})
        ok("无痕新标签同样应用 WebRTC 拦截",
           inc_tab.get("incognito") is True
           and wait_js("window.__webrtc") == "undefined"
           and str(wait_js("window.__gum")).startswith("denied:"),
           (inc_tab, wait_js("window.__webrtc"), wait_js("window.__gum")))

        # WebApp：Cookie 策略 never 阻止第一方写；WebRTC 拦截；注册后改策略重载生效
        never = call("POST", "/privacy/cookie-policy", {"policy": "never"})
        ok("切到 Cookie 策略 never", never.get("policy") == "never", never)
        created = call("POST", "/webapps/add", {"url": url, "name": "Privacy Scope E2E"})
        app_id = (created.get("app") or {}).get("id")
        ok("安装 WebApp", bool(app_id), created)
        opened = call("POST", "/webapps/open", {"id": app_id})
        ok("打开 WebApp 窗口", opened.get("ok") is True, opened)
        end = time.time() + 20
        title = None
        while time.time() < end:
            info = call("GET", f"/webapps/window?id={app_id}")
            title = info.get("title")
            if title == "Privacy Scope E2E":
                break
            time.sleep(0.25)
        ok("WebApp 页面就绪", title == "Privacy Scope E2E", title)
        wa_webrtc = webapp_eval(app_id, "return window.__webrtc").get("result")
        wa_gum = webapp_eval(app_id, "return window.__gum").get("result")
        wa_cookie = webapp_eval(app_id, "return window.__cookie").get("result")
        ok("WebApp：WebRTC 拦截生效",
           wa_webrtc == "undefined" and str(wa_gum).startswith("denied:"),
           (wa_webrtc, wa_gum))
        ok("WebApp：Cookie 策略 never 阻止第一方写入",
           wa_cookie in (None, ""), wa_cookie)
        restored = call("POST", "/privacy/cookie-policy",
                        {"policy": "onlyFromMainDocumentDomain"})
        webapp_eval(app_id, "location.reload(); return 'reloading'")
        time.sleep(1.2)
        end = time.time() + 15
        cookie_after = None
        while time.time() < end:
            cookie_after = webapp_eval(app_id, "return window.__cookie").get("result")
            if cookie_after == "scope=1":
                break
            webapp_eval(app_id, "location.reload(); return 'reloading'")
            time.sleep(1.0)
        ok("WebApp：策略改回默认并重载后第一方可写",
           restored.get("policy") == "onlyFromMainDocumentDomain"
           and cookie_after == "scope=1", cookie_after)
        disabled = call("POST", "/privacy/webrtc", {"enabled": False})
        call("POST", "/webapps/close", {"id": app_id})
        call("POST", "/webapps/open", {"id": app_id})
        end = time.time() + 20
        while time.time() < end:
            if call("GET", f"/webapps/window?id={app_id}").get("title") == "Privacy Scope E2E":
                break
            time.sleep(0.25)
        end = time.time() + 15
        restored_conn = None
        while time.time() < end:
            restored_conn = webapp_eval(app_id, "return typeof RTCPeerConnection").get("result")
            if restored_conn == "function":
                break
            time.sleep(0.3)
        ok("WebApp：关闭 WebRTC 限制后新开窗口恢复连接器",
           disabled.get("enabled") is False and restored_conn == "function",
           (disabled, restored_conn))
        # 清理 WebApp
        call("POST", "/webapps/close", {"id": app_id})
        call("POST", "/webapps/delete", {"id": app_id})
        app_id = None
        call("POST", "/privacy/cookie-policy", {"policy": "onlyFromMainDocumentDomain"})
        call("POST", "/privacy/webrtc", {"enabled": False})

        snap = call("GET", "/panel/snapshot?name=privacyscope&width=900&height=560")
        snap_ok = bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
        ok("privacyscope 离屏快照可拍且 35 行/限制码",
           snap_ok and snap.get("rows") == 35
           and len(snap.get("limitations") or []) == 2, snap)
        ok("非法隐私策略仍被拒绝",
           "error" in call("POST", "/privacy/cookie-policy", {"policy": "nonsense"}))
        tabs_after = call("GET", "/state").get("tabs") or []
        ok("普通标签仍保留在实例中",
           normal_index is not None
           and any(t.get("index") == normal_index for t in tabs_after), normal)
    finally:
        if app_id:
            try:
                call("POST", "/webapps/close", {"id": app_id})
                call("POST", "/webapps/delete", {"id": app_id})
            except Exception:
                pass
        try:
            call("POST", "/privacy/cookie-policy", {"policy": "onlyFromMainDocumentDomain"})
            call("POST", "/privacy/webrtc", {"enabled": False})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\n隐私作用域矩阵 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
