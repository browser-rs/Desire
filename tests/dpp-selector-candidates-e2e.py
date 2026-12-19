#!/usr/bin/env python3
"""DPP Studio 失败选择器候选推荐 E2E（v0.9.44 F-15）。

覆盖：/dpp/studio/selector-candidates 只读扫描本地夹具页面（稳定属性优先级评分、
唯一可见过滤、重复/隐藏/随机 id 排除、引号/反斜杠转义、≤12 条、无稳定属性
`no-stable-candidates`、2000 元素截断 warning、hint/role 校验、about:blank
unsupported-page、加载中 loading）；表单值/页面文本/URL 查询/HTML/Cookie sentinel
不出现在响应；零 DOM mutation/事件/滚动/存储写；重复调用确定性；快照
`dppselectorcandidates`。封闭实例，仅 loopback 夹具，不占前台/不联网。

用法：python3 tests/dpp-selector-candidates-e2e.py
（bash tests/run-targeted.sh dpp-selector-candidates）
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, finish, ok, require_hermetic, snapshot_ok  # noqa: E402

PORT = 8877
TAB_INDEX = 0

# 优先级 + sentinel 页面：9 条候选（100×2、90、75、65×2、50×3），全部在 12 条上限内。
ROOT_PAGE = """<!doctype html><html><head><title>TEXTSENTINEL Candidate Fixture</title></head>
<body style="min-height:2000px">
<input id="reply-input" name="comment" aria-label="Reply text"
       data-testid="reply-editor" value="VALUE-SENTINEL-9f3a"
       placeholder="PLACEHOLDER-SENTINEL">
<input role="searchbox" type="search">
<button type="submit">Go</button>
<div role="dialog" aria-label="Dialog">Dialog</div>
<a data-testid="link-test" href="/other?secret=HREFSENTINEL">TEXTSENTINEL</a>
<div class="only-class">TEXTSENTINEL</div>
<script>
document.cookie = 'session=COOKIESENTINEL; path=/';
window.__writes = {input: 0, click: 0, submit: 0, change: 0};
['input','click','submit','change'].forEach(function(ev) {
  document.addEventListener(ev, function() { window.__writes[ev] += 1; }, true);
});
window.__startWatch = function() {
  window.__muts = 0;
  window.__watchScroll = window.scrollY;
  if (window.__mo) window.__mo.disconnect();
  window.__mo = new MutationObserver(function(ms) { window.__muts += ms.length; });
  window.__mo.observe(document.documentElement,
    {subtree: true, childList: true, attributes: true, characterData: true});
};
</script></body></html>"""

EDGE_PAGE = """<!doctype html><html><head><title>Edge Fixture</title></head>
<body>
<input id="dup-a" data-testid="dup-test" name="dupname">
<input id="dup-b" data-testid="dup-test" name="dupname">
<input id="dup-hidden-a" data-testid="half-hidden">
<div data-testid="half-hidden" style="display:none">hidden duplicate</div>
<div data-testid="hidden-test" style="display:none">hidden</div>
<div id="a1b2c3d4e5f6a7b8" data-testid="random-id-box">hash</div>
<input id="quote-box" name='quote"slash\\box'>
</body></html>"""

NOSTABLE_PAGE = """<!doctype html><html><head><title>No Stable Fixture</title></head>
<body><a>plain link</a><div>nothing stable here</div></body></html>"""

MANY_PAGE = ("<!doctype html><html><head><title>Many Fixture</title></head><body>"
             + "".join(f'<button id="btn{i}">x</button>' for i in range(2005))
             + "</body></html>")


class FixtureHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path == "/slow":
            time.sleep(1.2)
            body = b"<!doctype html><title>Slow Fixture</title><p>slow</p>"
        elif parsed.path == "/edge":
            body = EDGE_PAGE.encode()
        elif parsed.path == "/nostable":
            body = NOSTABLE_PAGE.encode()
        elif parsed.path == "/many":
            body = MANY_PAGE.encode()
        else:
            body = ROOT_PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Set-Cookie", "session=COOKIESENTINEL; Path=/")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class FixtureServer(http.server.ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


def js(code):
    return call("POST", "/execute", {"js": code, "index": TAB_INDEX}).get("result")


def navigate(url):
    call("POST", "/navigate", {"url": url, "index": TAB_INDEX})
    deadline = time.time() + 20
    while time.time() < deadline:
        ready = js("document.readyState + '|' + (location.href || '')")
        if isinstance(ready, str) and ready.startswith("complete|" + url):
            return True
        time.sleep(0.2)
    return False


def candidates(body=None):
    return call("POST", "/dpp/studio/selector-candidates", body or {})


def main() -> int:
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    server = FixtureServer(("127.0.0.1", PORT), FixtureHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    global TAB_INDEX
    opened = call("POST", "/new-tab", {"url": "about:blank"})
    if isinstance(opened.get("index"), int):
        TAB_INDEX = opened["index"]
    root_url = f"http://127.0.0.1:{PORT}/?secret=QUERYSENTINEL"
    blank_index = None
    try:
        ok("F-15 夹具服务启动并导航成功", navigate(root_url), root_url)
        js("window.__startWatch(); window.__writes={input:0,click:0,submit:0,change:0}; 0")

        res = candidates({"hint": "missing", "role": "field"})
        rows = res.get("candidates") or []
        selectors = [r.get("selector") for r in rows]
        by_sel = {r.get("selector"): r for r in rows}
        ok("候选扫描 ok=true、scanned/truncated 合理、≤12 条",
           res.get("ok") is True and isinstance(res.get("scanned"), int)
           and res.get("scanned") >= 5 and res.get("truncated") is False
           and 1 <= len(rows) <= 12, res)
        ok("候选按 score 降序、同分 selector 升序确定性排序",
           all(rows[i].get("score", 0) >= rows[i + 1].get("score", 0)
               for i in range(len(rows) - 1))
           and all(rows[i].get("score") != rows[i + 1].get("score")
                   or rows[i].get("selector") <= rows[i + 1].get("selector")
                   for i in range(len(rows) - 1))
           and all(set(r.keys()) == {"selector", "score", "reasons", "attribute"}
                   for r in rows), rows)

        reply = by_sel.get('[data-testid="reply-editor"]') or {}
        ok("data-testid 唯一可见：score 100 + reasons",
           reply.get("score") == 100 and reply.get("attribute") == "data-testid"
           and "stable-attribute:data-testid" in (reply.get("reasons") or [])
           and "unique-visible" in (reply.get("reasons") or []), reply)
        ok("稳定 id：score 90",
           (by_sel.get("#reply-input") or {}).get("score") == 90
           and (by_sel.get("#reply-input") or {}).get("attribute") == "id",
           by_sel.get("#reply-input"))
        ok("name：score 75（tag[name] 形态）",
           (by_sel.get('input[name="comment"]') or {}).get("score") == 75,
           by_sel.get('input[name="comment"]'))
        ok("aria-label：score 65",
           (by_sel.get('[aria-label="Reply text"]') or {}).get("score") == 65
           and (by_sel.get('[aria-label="Dialog"]') or {}).get("score") == 65,
           [s for s in selectors if "aria-label" in s])
        ok("role+type/type/role 低优先级：score 50",
           (by_sel.get('input[role="searchbox"][type="search"]') or {}).get("score") == 50
           and (by_sel.get('button[type="submit"]') or {}).get("score") == 50
           and (by_sel.get('div[role="dialog"]') or {}).get("score") == 50,
           [s for s in selectors if "role" in s or "type" in s])

        # 所有候选在真实页面上唯一命中可见元素，且绝不猜 nth-child
        match_rows = []
        for selector in selectors:
            expr = ("(function(){try{var ns=document.querySelectorAll("
                    + json.dumps(selector)
                    + ");var vis=0;for(var i=0;i<ns.length;i++){var r=ns[i].getBoundingClientRect();"
                    "var s=window.getComputedStyle(ns[i]);if(r.width>0&&r.height>0&&s.display!=='none'"
                    "&&s.visibility!=='hidden'&&s.visibility!=='collapse'&&parseFloat(s.opacity||'1')>0)vis++;}"
                    "return JSON.stringify([ns.length,vis]);}catch(e){return JSON.stringify([-1,0]);}})()")
            raw = js(expr)
            try:
                pair = json.loads(raw) if isinstance(raw, str) else [-2, 0]
            except Exception:
                pair = [-3, 0]
            match_rows.append((selector, pair))
        ok("每个候选在页面恰好命中 1 个可见元素、无 nth-child 猜测",
           all(pair == [1, 1] for _, pair in match_rows)
           and all("nth-child" not in s for s in selectors),
           match_rows)

        # sentinel/隐私：值/正文/查询/HTML/Cookie 不出现
        dump = json.dumps(res, ensure_ascii=False)
        ok("响应不含表单值/正文/URL 查询/HTML/Cookie sentinel",
           all(token not in dump for token in [
               "VALUE-SENTINEL-9f3a", "TEXTSENTINEL", "QUERYSENTINEL",
               "HREFSENTINEL", "PLACEHOLDER-SENTINEL", "COOKIESENTINEL",
               "only-class", "127.0.0.1",
           ]) and "<input" not in dump and "value" not in dump.lower(),
           dump[:360])

        # 只读：DOM mutation/事件/滚动/输入值/cookie 全部未变
        time.sleep(0.05)
        watch_raw = js("JSON.stringify({w:window.__writes,m:window.__muts,s:window.scrollY,"
                       "k:document.getElementById('reply-input').value,"
                       "c:document.cookie})")
        watch = json.loads(watch_raw) if isinstance(watch_raw, str) else {}
        ok("只读扫描零 DOM 变更/事件/滚动/输入值/cookie 变化",
           watch.get("w") == {"input": 0, "click": 0, "submit": 0, "change": 0}
           and watch.get("m") == 0 and watch.get("s") == 0
           and watch.get("k") == "VALUE-SENTINEL-9f3a"
           and "COOKIESENTINEL" in (watch.get("c") or ""), watch)

        again = candidates({"hint": "missing", "role": "field"})
        ok("重复调用确定性：候选列表一致",
           again.get("candidates") == rows and again.get("scanned") == res.get("scanned"),
           again)

        for hint in ("ambiguous", "invalid", "hidden"):
            hinted = candidates({"hint": hint})
            ok(f"hint={hint} 接受且只读返回候选",
               hinted.get("ok") is True and hinted.get("candidates") == rows, hinted)
        for bad_body in ({"hint": "bogus"}, {"hint": 12}, {"role": 5}):
            bad = candidates(bad_body)
            ok(f"非法入参 {bad_body} → invalid-input",
               bad.get("ok") is False and bad.get("code") == "invalid-input"
               and bad.get("error") == "Error: invalid-input", bad)

        # 边界页：重复/隐藏/随机 id/转义（总候选 ≤12，不会被上限截掉）
        ok("导航 edge 夹具", navigate(f"http://127.0.0.1:{PORT}/edge"))
        edge = candidates({})
        edge_rows = edge.get("candidates") or []
        edge_sel = [r.get("selector") for r in edge_rows]
        edge_by = {r.get("selector"): r for r in edge_rows}
        ok("重复 data-testid 多元素不推荐；重复 name 不推荐；唯一 id 保留",
           '[data-testid="dup-test"]' not in edge_sel
           and 'input[name="dupname"]' not in edge_sel
           and "#dup-a" in edge_sel and "#dup-b" in edge_sel, edge_sel)
        ok("隐藏元素不推荐；可见+隐藏重复也不推荐",
           '[data-testid="hidden-test"]' not in edge_sel
           and '[data-testid="half-hidden"]' not in edge_sel
           and "#dup-hidden-a" in edge_sel, edge_sel)
        ok("随机长十六进制 id 不推荐，仍保留其 data-testid",
           "#a1b2c3d4e5f6a7b8" not in edge_sel
           and '[data-testid="random-id-box"]' in edge_sel, edge_sel)
        escaped_quote = r'input[name="quote\"slash\\box"]'
        ok("引号/反斜杠正确转义且页面恰好命中 1 个可见元素",
           escaped_quote in edge_by
           and js("(function(){var ns=document.querySelectorAll("
                  + json.dumps(escaped_quote) + ");return ns.length;})()") == 1,
           edge_sel)

        # 无稳定属性页面 → 空候选 + no-stable-candidates
        ok("导航 no-stable 夹具", navigate(f"http://127.0.0.1:{PORT}/nostable"))
        empty = candidates({})
        ok("无稳定属性：ok=true、candidates=[]、reason=no-stable-candidates",
           empty.get("ok") is True and empty.get("candidates") == []
           and empty.get("reason") == "no-stable-candidates"
           and empty.get("truncated") is False, empty)

        # 超过 2000 元素 → 截断保留前 2000 + warning + 仍 ≤12
        ok("导航 2005 元素夹具", navigate(f"http://127.0.0.1:{PORT}/many"))
        many = candidates({})
        many_rows = many.get("candidates") or []
        ok("扫描上限 2000：truncated=true、warning=scan-truncated、仍 ≤12 条",
           many.get("ok") is True and many.get("scanned") == 2000
           and many.get("truncated") is True
           and many.get("warning") == "scan-truncated"
           and 1 <= len(many_rows) <= 12
           and all(r.get("selector", "").startswith("#btn") for r in many_rows),
           (many.get("scanned"), many.get("truncated"), len(many_rows)))

        # about:blank 新标签 → unsupported-page
        blank = call("POST", "/new-tab", {"url": "about:blank"})
        blank_index = blank.get("index")
        if isinstance(blank_index, int):
            call("POST", "/switch-tab", {"index": blank_index})
            time.sleep(0.2)
        unsupported = candidates({})
        ok("unsupported 页面 → unsupported-page",
           unsupported.get("ok") is False and unsupported.get("code") == "unsupported-page"
           and unsupported.get("error") == "Error: unsupported-page", unsupported)
        if isinstance(blank_index, int):
            call("POST", "/tabs/close", {"index": blank_index})
            blank_index = None
            call("POST", "/switch-tab", {"index": TAB_INDEX})

        # 加载中 → loading
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/slow", "index": TAB_INDEX})
        loading = candidates({})
        deadline = time.time() + 1.0
        while loading.get("code") != "loading" and time.time() < deadline:
            time.sleep(0.1)
            loading = candidates({})
        ok("页面加载中 → loading",
           loading.get("ok") is False and loading.get("code") == "loading"
           and loading.get("error") == "Error: loading", loading)

        snap, snap_ok = snapshot_ok("dppselectorcandidates")
        ok("快照 dppselectorcandidates 产出 PNG",
           snap_ok and snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).is_file(), snap)
    finally:
        if isinstance(blank_index, int):
            try:
                call("POST", "/tabs/close", {"index": blank_index})
            except Exception:
                pass
        try:
            call("POST", "/tabs/close", {"index": TAB_INDEX})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
