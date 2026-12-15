#!/usr/bin/env python3
r"""阅读模式排版自定义 E2E（v0.9.26 ①-1）：字体/版心/对齐桥读写、站点覆盖与阅读模式 style 摘要。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/reader-typography-e2e.py（bash tests/run-targeted.sh reader-typography）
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

ARTICLE = """<!doctype html><html><head><meta charset="utf-8"><title>Typography Fixture</title></head><body>
<article><h1>Long Article Title</h1>
""" + "".join(f"<p>Paragraph {i} with enough text for reader mode extraction and typography tests. " * 4 + "</p>" for i in range(12)) + """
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


def call(method, path, body=None, timeout=40):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    url = f"http://{HOST}:{server.server_address[1]}/article"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        base = call("GET", "/reader/settings")
        eff = base.get("effective") or {}
        ok("默认排版：system / normal(680) / left / 18px",
           base.get("ok") is True and eff.get("fontFamily") == "system"
           and eff.get("pageWidth") == "normal" and eff.get("maxWidth") == 680
           and eff.get("textAlign") == "left" and eff.get("fontSize") == 18
           and eff.get("fontFamilyCSS") == "-apple-system, Georgia, serif", base)

        set1 = call("POST", "/reader/settings",
                    {"fontFamily": "serif", "pageWidth": "wide", "textAlign": "justify"})
        eff1 = set1.get("effective") or {}
        ok("POST 改 serif / wide / justify 生效",
           set1.get("ok") is True and eff1.get("fontFamily") == "serif"
           and eff1.get("fontFamilyCSS") == 'Georgia, "Times New Roman", serif'
           and eff1.get("pageWidth") == "wide" and eff1.get("maxWidth") == 820
           and eff1.get("textAlign") == "justify", set1)
        reread = call("GET", "/reader/settings").get("effective") or {}
        ok("GET /reader/settings 回读全局设置",
           reread.get("fontFamily") == "serif" and reread.get("pageWidth") == "wide"
           and reread.get("textAlign") == "justify", reread)

        before_invalid = call("GET", "/reader/settings").get("effective") or {}
        bad_font = call("POST", "/reader/settings", {"fontFamily": "comic"})
        bad_width = call("POST", "/reader/settings", {"pageWidth": "giant"})
        bad_align = call("POST", "/reader/settings", {"textAlign": "center"})
        bad_size = call("POST", "/reader/settings", {"fontSize": 99})
        no_host = call("POST", "/reader/settings", {"fontFamily": "mono", "forSite": True})
        after_invalid = call("GET", "/reader/settings").get("effective") or {}
        ok("非法枚举/越界字号/站点缺 host 被拒且不改设置",
           all("error" in r for r in [bad_font, bad_width, bad_align, bad_size, no_host])
           and before_invalid == after_invalid,
           [bad_font, bad_width, bad_align, bad_size, no_host])

        site1 = call("POST", "/reader/settings", {
            "host": "example.com", "forSite": True,
            "fontFamily": "sans", "pageWidth": "narrow"})
        site_override = site1.get("siteOverride") or {}
        site_eff = site1.get("effective") or {}
        ok("站点 forSite 只写差异键并保留其它全局字段",
           site1.get("ok") is True and site_override.get("fontFamily") == "sans"
           and site_override.get("pageWidth") == "narrow"
           and "textAlign" not in site_override
           and site_eff.get("textAlign") == "justify"
           and site_eff.get("maxWidth") == 560, site1)
        host_get = call("GET", "/reader/settings?host=example.com")
        other = call("GET", "/reader/settings?host=other.com")
        ok("站点覆盖按 host 隔离回显",
           (host_get.get("effective") or {}).get("fontFamily") == "sans"
           and (host_get.get("siteOverride") or {}).get("pageWidth") == "narrow"
           and (other.get("effective") or {}).get("fontFamily") == "serif"
           and other.get("siteOverride") == {}, (host_get, other))

        call("POST", "/reader/settings",
             {"fontFamily": "mono", "textAlign": "left"})
        host_after = call("GET", "/reader/settings?host=example.com")
        ok("改全局不改站点覆盖（站点仍 sans/narrow）",
           (host_after.get("effective") or {}).get("fontFamily") == "sans"
           and (host_after.get("effective") or {}).get("pageWidth") == "narrow"
           and (host_after.get("effective") or {}).get("textAlign") == "left"
           and (host_after.get("global") or {}).get("fontFamily") == "mono", host_after)

        cleared = call("POST", "/reader/settings/clear-site", {"host": "example.com"})
        ok("clear-site 后站点回落到全局",
           cleared.get("ok") is True and (cleared.get("siteOverride") or {}) == {}
           and (cleared.get("effective") or {}).get("fontFamily") == "mono"
           and (cleared.get("effective") or {}).get("maxWidth") == 820
           and (cleared.get("effective") or {}).get("textAlign") == "left", cleared)

        call("POST", "/reader/settings",
             {"fontFamily": "serif", "pageWidth": "wide", "textAlign": "justify"})
        # /command 走 CommandBus，只作用于 key window；后台实例必须借用前台。
        with with_foreground() as borrowed:
            if not borrowed:
                print("reader-typography：借不到前台（锁屏/无人在场）——跳过阅读模式部分")
                return 3
            call("POST", "/new-tab", {"url": url})
            time.sleep(1.3)
            index = call("GET", "/state").get("selected", 0)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            deadline = time.time() + 15
            reader = {}
            while time.time() < deadline:
                reader = call("GET", "/reader")
                if reader.get("isReadingMode") is True:
                    break
                time.sleep(0.3)
            style = reader.get("style") or {}
            ok("打开长文并进入阅读模式，/reader 返回 style 摘要",
               reader.get("isReadingMode") is True
               and style.get("fontFamily") == "serif"
               and style.get("maxWidth") == 820
               and style.get("textAlign") == "justify"
               and "--reader-page-width: 820px;" in (style.get("cssVariables") or ""),
               (reader.get("isReadingMode"), style))

            call("POST", "/reader/settings",
                 {"fontFamily": "mono", "pageWidth": "narrow", "textAlign": "left"})
            call("POST", "/command", {"name": "toggleReader", "index": index})
            time.sleep(0.5)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            deadline = time.time() + 15
            reader2 = {}
            while time.time() < deadline:
                reader2 = call("GET", "/reader")
                if reader2.get("isReadingMode") is True:
                    break
                time.sleep(0.3)
            style2 = reader2.get("style") or {}
            ok("重新进入阅读模式后新排版生效（mono/560/left）",
               reader2.get("isReadingMode") is True
               and style2.get("fontFamily") == "mono"
               and style2.get("maxWidth") == 560 and style2.get("textAlign") == "left"
               and style2.get("fontFamilyCSS") == "ui-monospace, Menlo, monospace", style2)
    finally:
        server.shutdown()
    failed = [label for label, passed in checks if not passed]
    print(f"\n阅读排版 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
