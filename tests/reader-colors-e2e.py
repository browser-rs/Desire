#!/usr/bin/env python3
r"""阅读器自定义配色 E2E（v0.9.27 ①-1）。

桥层：默认 customColors / 三色 HEX 归一化 / 非法值拒绝 / 低对比度 contrast 数值 /
站点 forSite 只写差异键 / clear-site 清除 / 高对比度通过；前台阅读模式：
进入阅读模式 → `/reader` style 摘要带 customColors 且 theme=custom →
改三色/主题后重载生效（custom→新配色→light 无 customColors）→ 快照 readercolors。

用法：python3 tests/reader-colors-e2e.py（bash tests/run-targeted.sh reader-colors）
前置：封闭实例（run-targeted 起）。桥层不需要前台；阅读模式部分借用前台，借不到退出 3。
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
from e2e_guard import guard_single_dev_instance, with_foreground  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
HOST = "127.0.0.1"
SITE_HOST = "reader-colors-e2e.example"

ARTICLE = """<!doctype html><html><head><meta charset="utf-8"><title>Colors Fixture</title></head><body>
<article><h1>Long Color Article</h1>
""" + "".join(
    f"<p>Paragraph {i} with enough text for reader mode extraction and custom color tests. " * 4 + "</p>"
    for i in range(12)) + """
<pre><code>sample code block</code></pre>
<blockquote>quoted passage</blockquote>
<a href="/more">sample link</a>
</article></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = ARTICLE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=45):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def settings_get(host=None):
    path = "/reader/settings" + (f"?host={host}" if host else "")
    return call("GET", path)


def style_summary():
    return call("GET", "/reader")


def wait_reader(timeout=15):
    deadline = time.time() + timeout
    payload = {}
    while time.time() < deadline:
        payload = style_summary()
        if payload.get("isReadingMode") is True:
            return payload
        time.sleep(0.3)
    return payload


def main() -> int:
    guard_single_dev_instance()
    st = call("GET", "/state")
    if (st.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    url = f"http://{HOST}:{server.server_address[1]}/article"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        base = settings_get()
        eff = base.get("effective") or {}
        cc = eff.get("customColors") or {}
        ok("默认设置：四档主题默认 auto，customColors 默认三色 + 对比度",
           base.get("ok") is True and eff.get("theme") == "auto"
           and cc.get("background") == "#FBF7EE" and cc.get("text") == "#2B2620"
           and cc.get("accent") == "#2F6FEB"
           and isinstance(cc.get("contrast"), (int, float)) and cc.get("contrast", 0) > 3,
           eff)

        set1 = call("POST", "/reader/settings", {
            "theme": "custom", "customBackground": "#abc",
            "customText": "#123456", "customAccent": " #00ff99 "})
        eff1 = set1.get("effective") or {}
        cc1 = eff1.get("customColors") or {}
        ok("POST 自定义三色：HEX 归一化（#RGB→#RRGGBB 大写）并回读",
           set1.get("ok") is True and eff1.get("theme") == "custom"
           and cc1.get("background") == "#AABBCC" and cc1.get("text") == "#123456"
           and cc1.get("accent") == "#00FF99"
           and isinstance(cc1.get("contrast"), (int, float)),
           set1)

        before_bad = settings_get().get("effective") or {}
        bad_bg = call("POST", "/reader/settings", {"customBackground": "red"})
        bad_text = call("POST", "/reader/settings", {"customText": "#12345"})
        bad_accent = call("POST", "/reader/settings", {"customAccent": "##123456"})
        after_bad = settings_get().get("effective") or {}
        ok("非法 customBackground/Text/Accent 被拒且不改偏好",
           all(r.get("ok") is False and bool(r.get("error")) for r in (bad_bg, bad_text, bad_accent))
           and before_bad == after_bad,
           (bad_bg, bad_text, bad_accent))

        low = call("POST", "/reader/settings", {
            "theme": "custom", "customBackground": "#888888",
            "customText": "#777777", "customAccent": "#00FF00"})
        low_cc = (low.get("effective") or {}).get("customColors") or {}
        ok("低对比度配色可保存且 contrast < 3",
           low.get("ok") is True and isinstance(low_cc.get("contrast"), (int, float))
           and low_cc.get("contrast", 99) < 3.0, low_cc)

        call("POST", "/reader/settings", {
            "theme": "custom", "customBackground": "#101010",
            "customText": "#F0F0F0", "customAccent": "#33AAFF"})
        site = call("POST", "/reader/settings", {
            "host": SITE_HOST, "forSite": True, "customBackground": "#000000"})
        site_override = site.get("siteOverride") or {}
        site_eff = (site.get("effective") or {}).get("customColors") or {}
        ok("forSite 只写差异键（仅 customBackground）且其它分量继承全局",
           site.get("ok") is True and site_override == {"customBackground": "#000000"}
           and site_eff.get("background") == "#000000"
           and site_eff.get("text") == "#F0F0F0"
           and site_eff.get("accent") == "#33AAFF",
           (site_override, site_eff))
        host_get = settings_get(SITE_HOST)
        other = settings_get("other-colors.example")
        ok("站点自定义配色按 host 隔离回显",
           ((host_get.get("effective") or {}).get("customColors") or {}).get("background") == "#000000"
           and ((other.get("effective") or {}).get("customColors") or {}).get("background") == "#101010"
           and other.get("siteOverride") == {},
           (host_get.get("siteOverride"), other.get("siteOverride")))

        cleared = call("POST", "/reader/settings/clear-site", {"host": SITE_HOST})
        cleared_cc = (cleared.get("effective") or {}).get("customColors") or {}
        ok("clear-site 一并清掉自定义配色并回落全局",
           cleared.get("ok") is True and cleared.get("siteOverride") == {}
           and cleared_cc.get("background") == "#101010",
           (cleared.get("siteOverride"), cleared_cc))

        shot = call("GET", "/panel/snapshot?name=readercolors", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("readercolors 离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))

        # 阅读模式部分需要前台 /command
        with with_foreground() as borrowed:
            if not borrowed:
                print("reader-colors：借不到前台（锁屏/无人在场）——跳过阅读模式部分")
                return 3
            call("POST", "/new-tab", {"url": url})
            time.sleep(1.3)
            index = call("GET", "/state").get("selected", 0)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            reader = wait_reader()
            style = reader.get("style") or {}
            cc_reader = style.get("customColors") or {}
            ok("进入阅读模式：style 摘要 theme=custom 且含 customColors",
               reader.get("isReadingMode") is True and style.get("theme") == "custom"
               and cc_reader.get("background") == "#101010"
               and cc_reader.get("text") == "#F0F0F0"
               and cc_reader.get("accent") == "#33AAFF",
               (reader.get("isReadingMode"), style))

            call("POST", "/reader/settings", {
                "theme": "custom", "customBackground": "#222222",
                "customText": "#EEEEEE", "customAccent": "#FF8800"})
            call("POST", "/command", {"name": "toggleReader", "index": index})
            time.sleep(0.5)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            reader2 = wait_reader()
            style2 = reader2.get("style") or {}
            cc2 = style2.get("customColors") or {}
            ok("重进阅读模式后新配色生效",
               reader2.get("isReadingMode") is True and style2.get("theme") == "custom"
               and cc2.get("background") == "#222222"
               and cc2.get("text") == "#EEEEEE"
               and cc2.get("accent") == "#FF8800",
               style2)

            call("POST", "/reader/settings", {"theme": "light"})
            call("POST", "/command", {"name": "toggleReader", "index": index})
            time.sleep(0.5)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            reader3 = wait_reader()
            style3 = reader3.get("style") or {}
            ok("切回 light 主题：style 摘要不再带 customColors",
               reader3.get("isReadingMode") is True and style3.get("theme") == "light"
               and "customColors" not in style3,
               style3)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            try:
                call("POST", "/close-tab", {"index": index})
            except Exception:
                pass
    finally:
        server.shutdown()
        try:
            call("POST", "/reader/settings", {
                "theme": "auto", "customBackground": "#FBF7EE",
                "customText": "#2B2620", "customAccent": "#2F6FEB"})
            call("POST", "/reader/settings/clear-site", {"host": SITE_HOST})
            call("POST", "/reader/settings/clear-site", {"host": "other-colors.example"})
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n阅读器自定义配色 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
