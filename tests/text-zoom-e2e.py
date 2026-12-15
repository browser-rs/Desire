#!/usr/bin/env python3
r"""网页纯文本缩放 E2E（v0.9.28 ①-1）。

本地 fixture 页面含 h1/p/内联 10px 小字/固定宽图片与容器：
- 初始 computed fontSize；桥设 textScale=150 后 h1/p/小字 1.5×，图片与布局宽度不变；
- SPA 动态插入节点 300ms 内被缩放；标记原内联值/原始计算字号；
- minFontSize + textScale 组合按 max(base*scale/100, min)；
- textScale=100 恢复原内联/计算字号并清标记；scale=90 缩小也生效；
- 站点 A 设置不影响站点 B；桥回显/总览徽标/钳制；sitefont 离屏快照可拍。

用法：python3 tests/text-zoom-e2e.py（bash tests/run-targeted.sh text-zoom）
前置：封闭实例（run-targeted 起）。不占前台。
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

PIXEL = (b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff"
         b"!\xf9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00"
         b"\x00\x02\x02D\x01\x00;")

FIXTURE = """<!doctype html><html><head><meta charset="utf-8">
<title>Text Zoom Fixture</title>
<style>
body { margin: 0; padding: 0; font-size: 16px; }
#box { width: 320px; }
#pic { width: 200px; height: 80px; display: block; }
</style></head><body>
<h1 id="heading">Heading text</h1>
<p id="para">Paragraph text</p>
<p id="tiny" style="font-size: 10px">Tiny text</p>
<div id="box"><p id="inner">Inner text</p><img id="pic" alt="" width="200" height="80" src="/pixel.gif"></div>
<div id="dynamic"></div>
<script>
window.__addDynamic = function() {
  var p = document.createElement('p');
  p.id = 'spawned';
  p.textContent = 'Spawned text';
  document.getElementById('dynamic').appendChild(p);
};
</script></body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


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


def eval_json(script, timeout=20):
    out = call("POST", "/execute", {"js": script}, timeout=timeout)
    raw = out.get("result")
    if isinstance(raw, (dict, list)):
        return raw
    try:
        return json.loads(raw or "{}")
    except Exception:
        return {}


def px(value):
    try:
        return float(str(value).replace("px", ""))
    except Exception:
        return 0.0


def probe():
    return eval_json("""
        (function(){
          function info(id) {
            var el = document.getElementById(id);
            if (!el) return null;
            var cs = getComputedStyle(el);
            return {size: cs.fontSize, width: cs.width,
                    marked: el.hasAttribute('data-desire-minfont'),
                    base: el.getAttribute('data-desire-font-base'),
                    inline: el.style.getPropertyValue('font-size')};
          }
          return JSON.stringify({
            href: location.href,
            ready: document.readyState,
            heading: info('heading'), para: info('para'), tiny: info('tiny'),
            inner: info('inner'), spawned: info('spawned'), pic: info('pic'),
            box: info('box')
          });
        })()
    """)


def wait_probe(pred, timeout=8, interval=0.2):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = probe()
        if last and pred(last):
            return last
        time.sleep(interval)
    return last


def navigate(url, expected_id="para"):
    call("POST", "/navigate", {"url": url})
    return wait_probe(lambda p: p.get("href") == url
                      and p.get("ready") == "complete"
                      and (p.get(expected_id) or {}).get("size"), timeout=15)


def close_enough(a, b, eps=0.15):
    return abs(float(a) - float(b)) <= eps


def fixture_server():
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):  # noqa: A003
            pass

        def do_GET(self):  # noqa: N802
            if self.path.startswith("/pixel"):
                body, ctype = PIXEL, "image/gif"
            else:
                body, ctype = FIXTURE.encode(), "text/html; charset=utf-8"
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def set_font(host, **fields):
    body = {"host": host}
    body.update(fields)
    return call("POST", "/site-settings/font", body)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = fixture_server()
    port = server.server_address[1]
    url_a = f"http://127.0.0.1:{port}/zoom"
    url_b = f"http://localhost:{port}/zoom"
    host_a, host_b = "127.0.0.1", "localhost"
    try:
        set_font(host_a, textScale=None, minFontSize=None, fontFamily=None)
        set_font(host_b, textScale=None, minFontSize=None, fontFamily=None)
        initial = navigate(url_a)
        h0 = px((initial.get("heading") or {}).get("size"))
        p0 = px((initial.get("para") or {}).get("size"))
        t0 = px((initial.get("tiny") or {}).get("size"))
        pic_w0 = px((initial.get("pic") or {}).get("width"))
        box_w0 = px((initial.get("box") or {}).get("width"))
        ok("初始页面字号与固定宽度正确（h1/p/10px 小字 + img 200/box 320）",
           h0 > 0 and close_enough(p0, 16) and close_enough(t0, 10)
           and close_enough(pic_w0, 200) and close_enough(box_w0, 320),
           (h0, p0, t0, pic_w0, box_w0))

        r1 = set_font(host_a, textScale=150)
        scaled = wait_probe(lambda p: close_enough(px(p["para"]["size"]), p0 * 1.5))
        ok("桥设置 textScale=150 回显生效值与站点显式值",
           r1.get("ok") is True and r1.get("textScale") == 150
           and r1.get("siteTextScale") == 150,
           r1)
        ok("h1/p/小字按 1.5× 缩放，图片与布局宽度不变",
           close_enough(px(scaled["heading"]["size"]), h0 * 1.5)
           and close_enough(px(scaled["para"]["size"]), p0 * 1.5)
           and close_enough(px(scaled["tiny"]["size"]), t0 * 1.5)
           and close_enough(px(scaled["pic"]["width"]), 200)
           and close_enough(px(scaled["box"]["width"]), 320),
           scaled)
        ok("缩放元素带标记并记录原始计算字号",
           (scaled.get("para") or {}).get("marked") is True
           and close_enough(px((scaled.get("para") or {}).get("base")), p0),
           scaled.get("para"))

        eval_json("(window.__addDynamic(), true)")
        spawned = wait_probe(lambda p: (p.get("spawned") or {}).get("size")
                             and close_enough(px(p["spawned"]["size"]), p0 * 1.5), timeout=4)
        ok("SPA 动态插入节点在 300ms 窗口内被缩放",
           close_enough(px(((spawned.get("spawned") or {}).get("size") or "0")), p0 * 1.5),
           spawned.get("spawned"))

        r2 = set_font(host_a, minFontSize=20, textScale=150)
        combo = wait_probe(lambda p: close_enough(px(p["tiny"]["size"]), 20)
                           and close_enough(px(p["para"]["size"]), 24))
        ok("minFontSize + textScale 组合按 max(base*scale, min)",
           r2.get("minFontSize") == 20 and r2.get("textScale") == 150
           and close_enough(px(combo["tiny"]["size"]), 20)
           and close_enough(px(combo["para"]["size"]), 24)
           and close_enough(px(combo["heading"]["size"]), h0 * 1.5),
           combo)

        r3 = set_font(host_a, textScale=100, minFontSize=20)
        min_only = wait_probe(lambda p: close_enough(px(p["tiny"]["size"]), 20)
                              and close_enough(px(p["para"]["size"]), 20))
        ok("textScale=100 时仅最小字号生效（16px 文本抬到 20px，h1 保持原值）",
           r3.get("textScale") == 100
           and close_enough(px(min_only["tiny"]["size"]), 20)
           and close_enough(px(min_only["para"]["size"]), 20)
           and close_enough(px(min_only["heading"]["size"]), h0),
           min_only)

        restored = set_font(host_a, textScale=100, minFontSize=0)
        base_again = wait_probe(lambda p: close_enough(px(p["para"]["size"]), p0)
                                and close_enough(px(p["tiny"]["size"]), t0)
                                and (p["para"] or {}).get("marked") is False)
        ok("设 100/关闭后原内联字号与计算字号原样还原、标记清除",
           restored.get("textScale") == 100 and restored.get("minFontSize") == 0
           and close_enough(px(base_again["heading"]["size"]), h0)
           and close_enough(px(base_again["para"]["size"]), p0)
           and close_enough(px(base_again["tiny"]["size"]), t0)
           and close_enough(px(base_again["tiny"]["inline"]), t0)
           and (base_again["tiny"] or {}).get("marked") is False
           and close_enough(px(base_again["pic"]["width"]), 200)
           and close_enough(px(base_again["box"]["width"]), 320),
           base_again)

        r4 = set_font(host_a, textScale=150)
        got = call("GET", f"/site-settings?host={host_a}")
        sites = call("GET", "/settings/sites").get("sites") or []
        row_a = next((r for r in sites if r.get("host") == host_a), None)
        ok("GET /site-settings 回显 textScale/siteTextScale 与总览 token",
           r4.get("textScale") == 150 and got.get("textScale") == 150
           and got.get("siteTextScale") == 150
           and row_a is not None and "text-scale:150%" in (row_a.get("overrides") or []),
           (got, row_a))

        r5 = set_font(host_a, textScale=999)
        r6 = set_font(host_a, textScale=-10)
        ok("桥对 textScale 越界值钳制到 75…200",
           r5.get("textScale") == 200 and r5.get("siteTextScale") == 200
           and r6.get("textScale") == 75 and r6.get("siteTextScale") == 75,
           (r5, r6))
        set_font(host_a, textScale=150)
        wait_probe(lambda p: close_enough(px(p["para"]["size"]), p0 * 1.5))

        b_page = navigate(url_b)
        b0 = px((b_page.get("para") or {}).get("size"))
        ok("站点 B（localhost）初始不受站点 A 的 textScale 影响",
           close_enough(b0, p0), (b0, p0))
        r7 = set_font(host_b, textScale=90)
        b_scaled = wait_probe(lambda p: close_enough(px(p["para"]["size"]), p0 * 0.9))
        ok("站点 B 设 textScale=90 缩小生效且图片/尺寸不变",
           r7.get("textScale") == 90
           and close_enough(px(b_scaled["para"]["size"]), p0 * 0.9)
           and close_enough(px(b_scaled["tiny"]["size"]), t0 * 0.9)
           and close_enough(px(b_scaled["pic"]["width"]), 200)
           and close_enough(px(b_scaled["box"]["width"]), 320),
           b_scaled)

        navigate(url_a)
        back_a = wait_probe(lambda p: p.get("href") == url_a
                            and close_enough(px(p["para"]["size"]), p0 * 1.5))
        ok("回到站点 A 仍保持其 150% 设置",
           close_enough(px(back_a["para"]["size"]), p0 * 1.5), back_a)

        cleared = set_font(host_a, textScale=None)
        got_cleared = call("GET", f"/site-settings?host={host_a}")
        clear_reset = wait_probe(lambda p: close_enough(px(p["para"]["size"]), p0))
        sites2 = call("GET", "/settings/sites").get("sites") or []
        row_cleared = next((r for r in sites2 if r.get("host") == host_a), None)
        ok("textScale=null 清除站点覆盖走全局默认（100）且总览 token 移除",
           cleared.get("textScale") == 100
           and got_cleared.get("textScale") == 100
           and got_cleared.get("siteTextScale") is None
           and close_enough(px(clear_reset["para"]["size"]), p0)
           and (row_cleared is None
                or "text-scale:100%" not in (row_cleared.get("overrides") or [])),
           (cleared, got_cleared, row_cleared))

        shot = call("GET", "/panel/snapshot?name=sitefont", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("sitefont 离屏快照可拍（含 Text Scale Picker）",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        for host in (host_a, host_b):
            try:
                set_font(host, textScale=None, minFontSize=None, fontFamily=None)
            except Exception:
                pass
        try:
            server.shutdown()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n纯文本缩放 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
