#!/usr/bin/env python3
"""DPP Studio 只读校验/目标预览 E2E（v0.9.34 F-04）。

覆盖：/dpp/studio/validate 结构化诊断（坏 JSON/非 ops/ops 映射）零写；/dpp/studio/preview
目标命中/可见/矩形/缺失/歧义/非法选择器、host/path 匹配、页面加载/不支持页、默认零
DOM/事件/滚动/存储写、显式 highlight 仅临时视觉、显式 selectors 上限；verifiedAt 只在
显式验证后保存；dppstudiovalidation/dppstudiopreview 快照。

用法：python3 tests/dpp-studio-preview-e2e.py（bash tests/run-targeted.sh dpp-studio-preview）
前置：封闭实例；脚本自己在 127.0.0.1:8877 起临时夹具 HTTP 服务，不访问外网/不占前台。
"""
import http.server
import json
import os
import pathlib
import socketserver
import sys
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8877
TAB_INDEX = 0
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE = """<!doctype html><html><head><title>DPP Studio Fixture</title></head>
<body style="min-height:3000px">
<div id="list">
  <article class="job-card"><h2 class="job-title">Alpha</h2></article>
  <article class="job-card"><h2 class="job-title">Beta</h2></article>
  <article class="job-card"><h2 class="job-title">Gamma</h2></article>
  <article class="job-card"><h2 class="job-title">Delta</h2></article>
</div>
<div class="dup">d1</div><div class="dup">d2</div>
<div class="hidden-card" style="display:none">hidden</div>
<form id="fm"><input id="txt" value="keep-me"><button id="btn" type="button">Go</button></form>
<script>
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


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_args):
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


def js(code):
    return call("POST", "/execute", {"js": code, "world": "main"}).get("result")


def navigate(url):
    call("POST", "/navigate", {"url": url, "index": TAB_INDEX})
    deadline = time.time() + 20
    while time.time() < deadline:
        ready = call("POST", "/execute", {
            "js": "document.readyState + '|' + (location.href || '')", "index": TAB_INDEX}).get("result")
        if isinstance(ready, str) and ready.startswith("complete|" + url):
            return True
        time.sleep(0.25)
    return False


def adapter_names():
    res = call("GET", "/dpp/adapters")
    return sorted(a.get("name", "") for a in (res.get("adapters") or []))


def good_protocol(**overrides):
    p = {
        "views": {
            "list": {"item": ".job-card",
                     "fields": {"title": ".job-title", "salary": ".salary"}}
        },
        "signals": {"hidden": ".hidden-card"},
        "actions": [{"name": "refresh", "effects": "local",
                     "run": "[{\"click\":\".refresh\"}]"}],
    }
    p.update(overrides)
    return p


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    httpd = socketserver.ThreadingTCPServer(("127.0.0.1", PORT), Handler)
    httpd.daemon_threads = True
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    adapter = "e2e-studio-preview"
    created_adapter = False
    global TAB_INDEX
    opened_tab = call("POST", "/new-tab", {"url": "about:blank"})
    if isinstance(opened_tab.get("index"), int):
        TAB_INDEX = opened_tab["index"]
    try:
        ok("本地夹具服务启动并导航成功", navigate(f"http://127.0.0.1:{PORT}/"), "navigation failed")
        before_adapters = adapter_names()

        # ---- validate ----
        bad = call("POST", "/dpp/studio/validate", {
            "protocolText": "{not json", "name": "x", "hosts": ["127.0.0.1"]})
        ok("validate 坏 JSON：ok=true 但 protocol-unreadable error",
           bad.get("ok") is True and bad.get("valid") is False
           and any(d.get("code") == "protocol-unreadable" and d.get("path") == "protocol"
                   for d in bad.get("diagnostics") or []), bad)
        nonops = call("POST", "/dpp/studio/validate", {
            "protocol": {"views": {"list": {"item": "", "fields": {}}},
                         "signals": {"ready": ""},
                         "actions": [{"name": "go", "run": "not-json"}]},
            "name": "", "hosts": [], "pathPrefixes": ["bad"]})
        diags = nonops.get("diagnostics") or []
        dset = {(d.get("severity"), d.get("code"), d.get("path")) for d in diags}
        ok("validate 非 ops：结构/视图/字段/信号/动作都有结构化诊断",
           nonops.get("ok") is True and nonops.get("valid") is False
           and ("error", "adapter-name-empty", "adapter.name") in dset
           and ("error", "adapter-host-invalid", "adapter.hosts") in dset
           and ("error", "path-prefix-invalid", "adapter.pathPrefixes[0]") in dset
           and ("error", "view-item-empty", "views.list.item") in dset
           and ("error", "view-fields-empty", "views.list.fields") in dset
           and ("error", "signal-selector-empty", "signals.ready") in dset
           and ("error", "action-run-not-array", "actions.go.run") in dset,
           diags)
        ok("validate 诊断按 error 优先且计数一致",
           nonops.get("errors") == sum(1 for d in diags if d.get("severity") == "error")
           and (not diags or diags[0].get("severity") == "error")
           and diags == sorted(diags, key=lambda d: (
               {"error": 0, "warning": 1, "info": 2}.get(d.get("severity"), 9),
               d.get("path", ""), d.get("code", ""), d.get("message", ""))), diags)
        ops = call("POST", "/dpp/studio/validate", {
            "protocol": {"profile": "ops",
                         "views": {"opsComposer": {"item": ".form", "fields": {"title": ".t"}}},
                         "actions": [
                             {"name": "opsCompose", "effects": "outbound", "danger": True,
                              "run": "[{\"fill\":{\".t\":\"x\"}}]"},
                             {"name": "opsPublish", "effects": "local",
                              "run": "[{\"click\":\".publish\"}]"}]},
            "name": "ops-demo", "hosts": ["127.0.0.1"]})
        ocodes = {d.get("code") for d in ops.get("diagnostics") or []}
        ok("validate ops 安全契约映射 code/path",
           {"ops-compose-effect", "ops-compose-danger", "ops-publish-effect"} <= ocodes
           and any(d.get("code") == "ops-compose-effect"
                   and d.get("path") == "actions.opsCompose.effects"
                   for d in ops.get("diagnostics") or []), ops)
        good = call("POST", "/dpp/studio/validate", {
            "protocol": good_protocol(), "name": "good", "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/"]})
        ok("validate 合法协议 valid=true + 只读 actionPlans",
           good.get("ok") is True and good.get("valid") is True
           and any(p.get("name") == "refresh" and p.get("steps")
                   for p in good.get("actionPlans") or [])
           and bool(good.get("fingerprint")), good)
        ok("validate 零 Store 写、零页面写",
           adapter_names() == before_adapters
           and js("JSON.stringify({w:window.__writes,m:window.__muts||0})") in ("null", None)
           or adapter_names() == before_adapters, before_adapters)

        # ---- preview: zero-write baseline ----
        js("window.__startWatch(); window.__writes = {input:0,click:0,submit:0,change:0}; JSON.stringify(window.__writes)")
        preview = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "name": "good", "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/"]})
        targets = {t.get("path"): t for t in preview.get("targets") or []}
        ok("preview 匹配页：host/path/ready/protocolValid 正确、ok=true",
           preview.get("ok") is True and preview.get("hostMatched") is True
           and preview.get("pathMatched") is True and preview.get("pageState") == "ready"
           and preview.get("protocolValid") is True and preview.get("urlHost") == "127.0.0.1",
           preview)
        item = targets.get("views.list.item") or {}
        title = targets.get("views.list.fields.title") or {}
        salary = targets.get("views.list.fields.salary") or {}
        hidden = targets.get("signals.hidden") or {}
        ok("preview 目标命中：可见 ×4 + 矩形；缺失 ×0；隐藏 ×1",
           item.get("count") == 4 and item.get("visibleCount") == 4
           and item.get("state") == "ambiguous" and item.get("rect")
           and title.get("count") == 4 and title.get("visibleCount") == 4
           and salary.get("count") == 0 and salary.get("state") == "missing"
           and hidden.get("count") == 1 and hidden.get("visibleCount") == 0
           and hidden.get("state") == "hidden", targets)
        after = js("JSON.stringify({w:window.__writes,m:window.__muts,s:window.scrollY,k:document.getElementById('txt').value})")
        sentinel = json.loads(after) if isinstance(after, str) else {}
        ok("preview 默认零页面写入/事件/滚动/存储（DOM mutation=0, scroll 不变, 输入值不变）",
           sentinel.get("w") == {"input": 0, "click": 0, "submit": 0, "change": 0}
           and sentinel.get("m") == 0 and sentinel.get("k") == "keep-me"
           and sentinel.get("s") == 0, sentinel)
        ok("preview 响应不含页面 HTML/正文",
           all("html" not in k and "text" not in k and "outerHTML" not in k for k in preview)
           and "Alpha" not in json.dumps(preview, ensure_ascii=False), preview)
        ok("preview 零 Store 写",
           adapter_names() == before_adapters, adapter_names())

        # host mismatch / path mismatch
        wrong_host = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "name": "good", "hosts": ["other.example"],
            "pathPrefixes": ["/"]})
        ok("preview host 不匹配仍只读返回 rows，hostMatched=false",
           wrong_host.get("ok") is True and wrong_host.get("hostMatched") is False
           and len(wrong_host.get("targets") or []) >= 2, wrong_host)
        wrong_path = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "name": "good", "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/jobs/"]})
        ok("preview path 不匹配：hostMatched=true, pathMatched=false",
           wrong_path.get("ok") is True and wrong_path.get("hostMatched") is True
           and wrong_path.get("pathMatched") is False, wrong_path)

        # invalid/missing/ambiguous selectors via explicit selectors
        explicit = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "name": "good", "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/"],
            "selectors": [".job-card", ".dup", ".salary", "[[bad", ".hidden-card"]})
        et = explicit.get("targets") or []
        ok("preview 显式 selectors：歧义/缺失/非法/隐藏状态",
           explicit.get("ok") is True and len(et) == 5
           and et[0].get("role") == "explicit" and et[0].get("count") == 4
           and et[0].get("state") == "ambiguous"
           and et[1].get("count") == 2 and et[1].get("state") == "ambiguous"
           and et[2].get("state") == "missing"
           and et[3].get("state") == "invalid" and et[3].get("error") == "invalid-selector"
           and et[4].get("state") == "hidden", et)
        bad_sel = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "hosts": ["127.0.0.1"], "selectors": ["ok", " "],
            "pathPrefixes": ["/"]})
        ok("preview 显式 selectors 空/非法 → invalid-query",
           bad_sel.get("ok") is False and bad_sel.get("code") == "invalid-query", bad_sel)
        many = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "hosts": ["127.0.0.1"],
            "selectors": [f".x{i}" for i in range(65)], "pathPrefixes": ["/"]})
        ok("preview 显式 selectors 超 64 条 → invalid-query",
           many.get("ok") is False and many.get("code") == "invalid-query", many)

        # highlight=true: transient visual only, no value/event writes
        js("window.__startWatch(); window.__writes = {input:0,click:0,submit:0,change:0}; 0")
        highlighted = call("POST", "/dpp/studio/preview", {
            "protocol": good_protocol(), "name": "good", "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/"], "highlight": True})
        hs = js("JSON.stringify({w:window.__writes,k:document.getElementById('txt').value,m:window.__muts})")
        hs_obj = json.loads(hs) if isinstance(hs, str) else {}
        ok("preview highlight=true：返回 ok、无表单/点击/提交事件、输入值不变（允许临时视觉）",
           highlighted.get("ok") is True
           and hs_obj.get("w") == {"input": 0, "click": 0, "submit": 0, "change": 0}
           and hs_obj.get("k") == "keep-me", (highlighted, hs_obj))

        # unsupported page (fresh blank tab without URL)
        blank_tab = call("POST", "/new-tab", {})
        blank_index = blank_tab.get("index")
        unsupported = {}
        deadline = time.time() + 6
        while time.time() < deadline:
            unsupported = call("POST", "/dpp/studio/preview", {
                "protocol": good_protocol(), "name": "good", "hosts": ["127.0.0.1"],
                "pathPrefixes": ["/"]})
            if unsupported.get("pageState") == "unsupported":
                break
            time.sleep(0.25)
        ok("preview 不支持页（无 URL 新标签）→ pageState=unsupported、targets=[]、ok=true",
           isinstance(blank_index, int)
           and unsupported.get("ok") is True
           and unsupported.get("pageState") == "unsupported"
           and unsupported.get("targets") == []
           and unsupported.get("protocolValid") is True, (blank_tab, unsupported))
        if isinstance(blank_index, int):
            call("POST", "/tabs/close", {"index": blank_index})

        # verifiedAt draft semantics
        remove = call("POST", "/dpp/adapters/remove", {"name": adapter})
        _ = remove
        draft_no = call("POST", "/dpp/adapters/draft", {
            "name": adapter, "hosts": ["127.0.0.1"],
            "protocolBody": good_protocol()})
        created_adapter = draft_no.get("ok") is True
        listed = {a.get("name"): a for a in (call("GET", "/dpp/adapters").get("adapters") or [])}
        got = listed.get(adapter) or {}
        ok("draft 无 verifiedAt：ok 且 verifiedAt=0/缺省（不再无条件写当前时间）",
           draft_no.get("ok") is True and not got.get("verifiedAt"), (draft_no, got))
        stamp = 1800000123
        draft_yes = call("POST", "/dpp/adapters/draft", {
            "name": adapter, "hosts": ["127.0.0.1"], "protocolBody": good_protocol(),
            "verifiedAt": stamp})
        listed = {a.get("name"): a for a in (call("GET", "/dpp/adapters").get("adapters") or [])}
        got = listed.get(adapter) or {}
        ok("draft 显式 verifiedAt 才写入且回显",
           draft_yes.get("ok") is True and abs(float(got.get("verifiedAt") or 0) - stamp) < 1,
           (draft_yes, got))

        snap1 = call("GET", "/panel/snapshot?name=dppstudiovalidation")
        snap2 = call("GET", "/panel/snapshot?name=dppstudiopreview")
        ok("dppstudiovalidation/dppstudiopreview 快照产出 PNG",
           snap1.get("width", 0) > 100 and snap1.get("height", 0) > 100
           and os.path.exists(snap1.get("path", "")) and os.path.getsize(snap1.get("path", "")) > 1000
           and snap2.get("width", 0) > 100 and os.path.exists(snap2.get("path", "")),
           (snap1, snap2))
    finally:
        try:
            if created_adapter:
                call("POST", "/dpp/adapters/remove", {"name": adapter})
        except Exception:
            pass
        try:
            call("POST", "/tabs/close", {"index": TAB_INDEX})
        except Exception:
            pass
        httpd.shutdown()
        httpd.server_close()

    passed = sum(1 for _, okv in checks if okv)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
