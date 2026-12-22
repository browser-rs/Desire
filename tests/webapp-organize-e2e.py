#!/usr/bin/env python3
"""Web Apps 整理 E2E：手动拖动顺序持久化、编辑名称/起始 URL、换源清 manifest 缓存、
以及非法/重复 URL 只读失败。封闭实例 + 本地 manifest fixture，不联网、不占前台。"""
import base64
import json
import pathlib
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish

PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMB/axK"
    "m4sAAAAASUVORK5CYII=")

MANIFEST = {
    "name": "Organize Manifest Fixture",
    "short_name": "OMF",
    "start_url": "./app/start",
    "scope": "./app/",
    "display": "standalone",
    "theme_color": "#225577",
    "background_color": "#FFFFFF",
    "icons": [{"src": "/icons/icon-512.png", "sizes": "512x512", "type": "image/png"}],
}

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8">
<title>Organize Fixture</title><link rel="manifest" href="/manifest.json">
</head><body><h1>fixture</h1></body></html>"""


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
        else:
            body = PAGE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def app_rows():
    return call("GET", "/webapps").get("apps") or []


def app_row(app_id):
    return next((row for row in app_rows() if row.get("id") == app_id), {})


def ordered_ids(ids):
    wanted = set(ids)
    return [row.get("id") for row in app_rows() if row.get("id") in wanted]


def wait_until(fn, timeout=12.0):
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


def main():
    if not require_hermetic():
        return 3
    server = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_address[1]}"
    created = []
    icon_paths = []
    try:
        suffix = uuid.uuid4().hex[:6]
        added = []
        for slug in ("alpha", "beta", "gamma"):
            res = call("POST", "/webapps/add", {
                "url": f"https://{slug}-{suffix}.example/start", "name": f"Z{slug.title()}"})
            app = res.get("app") or {}
            if not app.get("id"):
                ok("准备 Web App fixture", False, res)
                return 1
            added.append(app["id"])
            created.append(app["id"])
        a_id, b_id, c_id = added
        ok("新建三个 Web App 用于排序/编辑", len(added) == 3 and ordered_ids(added) == added,
           app_rows())

        reordered = call("POST", "/webapps/reorder", {"ids": [c_id, a_id, b_id]})
        ok("排序：完整顺序持久化并回写 manualOrder",
           reordered.get("ok") is True
           and ordered_ids(added) == [c_id, a_id, b_id]
           and [row.get("manualOrder") for row in app_rows() if row.get("id") in added]
               == [0, 1, 2], reordered)

        partial = call("POST", "/webapps/reorder", {"ids": [b_id]})
        ok("排序：部分 ids 只前置目标，其余按原序追加",
           partial.get("ok") is True and ordered_ids(added) == [b_id, c_id, a_id], partial)

        d_res = call("POST", "/webapps/add", {
            "url": f"https://delta-{suffix}.example/start", "name": "ZDelta"})
        d_id = (d_res.get("app") or {}).get("id")
        if d_id:
            created.append(d_id)
        ok("排序后新装 Web App 自动排到手动序列末尾",
           bool(d_id) and ordered_ids(added + [d_id]) == [b_id, c_id, a_id, d_id]
           and app_row(d_id).get("manualOrder") == 3, d_res)

        rename = call("POST", "/webapps/edit", {"id": a_id, "name": "ZAlpha Edited"})
        alpha_after = rename.get("app") or {}
        ok("编辑：仅改名称保留起始 URL/手动次序",
           rename.get("ok") is True and alpha_after.get("name") == "ZAlpha Edited"
           and alpha_after.get("startURL") == f"https://alpha-{suffix}.example/start"
           and alpha_after.get("manualOrder") == 2, rename)

        moved = call("POST", "/webapps/edit", {
            "id": b_id, "name": "ZBeta Moved", "url": "https://beta-moved.example/new"})
        beta_after = moved.get("app") or {}
        ok("编辑：改 URL 更新 host/startURL 并保留手动次序",
           moved.get("ok") is True and beta_after.get("host") == "beta-moved.example"
           and beta_after.get("startURL") == "https://beta-moved.example/new"
           and beta_after.get("manualOrder") == 0, moved)

        before_bad = app_row(a_id)
        bad_url = call("POST", "/webapps/edit", {"id": a_id, "url": "ftp://bad.example/x"})
        missing = call("POST", "/webapps/edit", {
            "id": str(uuid.uuid4()), "name": "Nope",
            "url": "https://nope.example/x"})
        dup = call("POST", "/webapps/edit", {
            "id": a_id, "name": "Dup", "url": app_row(c_id).get("startURL")})
        ok("编辑：非法 URL/不存在/重复 URL 明确失败且零写",
           bad_url.get("ok") is False and bad_url.get("code") == "invalid-url"
           and missing.get("code") == "webapp-not-found"
           and dup.get("ok") is False and dup.get("code") == "duplicate-url"
           and app_row(a_id) == before_bad, (bad_url, missing, dup))

        bad_order = call("POST", "/webapps/reorder", {"ids": ["not-a-uuid"]})
        dup_order = call("POST", "/webapps/reorder", {"ids": [a_id, a_id]})
        unknown_order = call("POST", "/webapps/reorder", {"ids": [str(uuid.uuid4())]})
        ok("排序：非法 UUID/重复/未知 id 拒绝",
           bad_order.get("code") == "invalid-input"
           and dup_order.get("code") == "invalid-input"
           and unknown_order.get("code") == "webapp-not-found"
           and ordered_ids(added + ([d_id] if d_id else [])) == [b_id, c_id, a_id] + ([d_id] if d_id else []),
           (bad_order, dup_order, unknown_order))

        installed = call("POST", "/webapps/install", {
            "url": origin + "/", "name": "Manifest Keep", "addToLaunchpad": False})
        manifest_app = installed.get("app") or {}
        m_id = manifest_app.get("id")
        if m_id:
            created.append(m_id)
        ready = wait_until(lambda: (lambda row: row if row.get("iconPath") else None)(
            app_row(m_id)), timeout=12) if m_id else None
        ok("manifest fixture 安装并落图标",
           bool(m_id) and manifest_app.get("manifestName") == MANIFEST["name"]
           and manifest_app.get("themeColor") == "#225577" and ready is not None,
           {"install": installed, "ready": ready})
        if m_id:
            old_icon = (ready or app_row(m_id)).get("iconPath") or ""
            if old_icon:
                icon_paths.append(old_icon)
            same_origin = call("POST", "/webapps/edit", {
                "id": m_id, "name": "Manifest Renamed", "url": f"{origin}/app/other"})
            same_row = same_origin.get("app") or {}
            ok("编辑：同源改名/改路径保留 manifest 缓存",
               same_origin.get("ok") is True
               and same_row.get("manifestName") == MANIFEST["name"]
               and same_row.get("themeColor") == "#225577"
               and bool(same_row.get("iconPath")), same_origin)
            crossed = call("POST", "/webapps/edit", {
                "id": m_id, "name": "Manifest Moved",
                "url": "https://other-origin.example/app/start"})
            crossed_row = crossed.get("app") or {}
            icon_gone = not old_icon or not pathlib.Path(old_icon).exists()
            ok("编辑：换源清 manifest/图标签名并保留 id/手动次序/启动器字段",
               crossed.get("ok") is True
               and crossed_row.get("host") == "other-origin.example"
               and crossed_row.get("manifestName") == ""
               and crossed_row.get("manifestScope") == ""
               and crossed_row.get("manifestDisplay") == ""
               and crossed_row.get("themeColor") == ""
               and crossed_row.get("backgroundColor") == ""
               and crossed_row.get("iconPath") == ""
               and crossed_row.get("id") == m_id
               and icon_gone, crossed)
    finally:
        for app_id in created:
            try:
                call("POST", "/webapps/delete", {"id": app_id})
            except Exception:
                pass
        for path in icon_paths:
            try:
                pathlib.Path(path).unlink(missing_ok=True)
            except Exception:
                pass
        server.shutdown()
        server.server_close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
