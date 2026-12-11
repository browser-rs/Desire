#!/usr/bin/env python3
"""PWA manifest 安装 E2E（v0.9.9 ①-1）。

本地 fixture 页面声明 manifest（相对 start_url/scope、图标、主题色）；桥读取
manifest → 安装 → `/webapps` 字段/图标落盘 → 独立窗口加载 start_url。无
manifest 页面应明确回退/拒绝，不伪造安装。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/webapp-manifest-e2e.py
（或 bash tests/run-targeted.sh webapp-manifest）
"""

import base64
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
checks = []
RUN = uuid.uuid4().hex[:8]

PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMB/axK"
    "m4sAAAAASUVORK5CYII=")

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8">
<title>Manifest Fixture</title>
<link rel="manifest" href="/manifest.json">
</head><body><h1>%s</h1></body></html>"""

MANIFEST = {
    "name": "Desire Manifest Fixture",
    "short_name": "DMF",
    "start_url": "./app/start",
    "scope": "./app/",
    "display": "standalone",
    "theme_color": "#336699",
    "background_color": "#FFFFFF",
    "icons": [
        {"src": "/icons/icon-192.png", "sizes": "192x192", "type": "image/png"},
        {"src": "/icons/icon-512.png", "sizes": "512x512", "type": "image/png"},
    ],
}


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=15.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def execute(js):
    return call("POST", "/execute", {"js": js}).get("result")


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/manifest.json":
            body = json.dumps(MANIFEST).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/manifest+json")
        elif self.path.startswith("/icons/"):
            body = PNG
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
        elif self.path == "/plain":
            body = (PAGE % "plain").replace(
                '<link rel="manifest" href="/manifest.json">', "").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
        else:
            body = (PAGE % f"page {self.path}").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def open_page(url: str):
    call("POST", "/new-tab", {"url": url})
    deadline = time.time() + 15
    while time.time() < deadline:
        tabs = call("GET", "/state").get("tabs") or []
        for index, tab in enumerate(tabs):
            if url in (tab.get("url") or ""):
                call("POST", "/switch-tab", {"index": index})
                if execute("document.readyState === 'complete'") is True:
                    return True
        time.sleep(0.2)
    return False


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fixture = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{fixture.server_address[1]}"
    app_id = None
    try:
        ok("fixture 页面就绪", open_page(f"{origin}/"))
        manifest_url = "/webapps/manifest?url=" + urllib.parse.quote(f"{origin}/", safe="")
        manifest = wait_until(lambda: (lambda m: m if m.get("found") else None)(
            call("GET", manifest_url))) or call("GET", manifest_url)
        ok("桥发现 manifest",
           manifest.get("found") is True and manifest.get("name") == MANIFEST["name"], manifest)
        ok("manifest start_url/scope/display/主题色",
           manifest.get("startURL") == f"{origin}/app/start"
           and manifest.get("scope") == f"{origin}/app/"
           and manifest.get("display") == "standalone"
           and manifest.get("themeColor") == "#336699", manifest)
        ok("manifest 选出 512 图标",
           manifest.get("icon") == f"{origin}/icons/icon-512.png", manifest)

        installed = call("POST", "/webapps/install", {
            "url": f"{origin}/", "name": "", "addToLaunchpad": False,
        })
        app = installed.get("app") or {}
        app_id = app.get("id")
        ok("按 manifest 安装",
           installed.get("ok") is True and bool(app_id)
           and app.get("startURL") == f"{origin}/app/start"
           and app.get("manifestDisplay") == "standalone"
           and app.get("manifestScope") == f"{origin}/app/", installed)
        ok("standalone 窗口隐藏 chrome", app.get("chromeMode") == "hidden"
           and app.get("chromeVisible") is False, app)
        ok("themeColor 前景可读", app.get("themeForeground") == "#FFFFFF", app)

        def icon_ready():
            rows = call("GET", "/webapps").get("apps") or []
            row = next((r for r in rows if r.get("id") == app_id), None)
            path = pathlib.Path((row or {}).get("iconPath") or "")
            return row if row and path.is_file() and path.stat().st_size > 0 else None
        row = wait_until(icon_ready)
        ok("manifest 图标落盘", row is not None and pathlib.Path(row["iconPath"]).is_file(),
           row)

        opened = call("POST", "/webapps/open", {"id": app_id})
        window = wait_until(lambda: (lambda w: w if w.get("open") else None)(
            call("GET", f"/webapps/window?id={app_id}")))
        ok("独立窗口打开", opened.get("ok") is True and bool(window), (opened, window))
        if window:
            ok("窗口加载 manifest start_url",
               window.get("url", "").startswith(f"{origin}/app/start"), window)

        plain_ok = open_page(f"{origin}/plain")
        plain = call("GET", "/webapps/manifest?url=" +
                     urllib.parse.quote(f"{origin}/plain", safe=""))
        ok("无 manifest 明确回退", plain_ok and plain.get("found") is False, plain)
    finally:
        if app_id:
            try:
                call("POST", "/webapps/close", {"id": app_id})
                call("POST", "/webapps/delete", {"id": app_id})
            except Exception:
                pass
        fixture.shutdown()
        fixture.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\nPWA manifest E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
