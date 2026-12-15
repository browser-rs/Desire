#!/usr/bin/env python3
r"""工作流 2.2 跨标签页 + 页面变量 E2E（v0.9.27 ③-1）。

本地两页夹具：主页面 + 订单详情页。openTab 打开新标签并记句柄 → extract
(text/value/attribute/title/url) 存变量 → switchTab main → 输入/断言里用 {{var}} →
切回句柄页 closeTab 关掉；导航 URL 插值；未定义变量/元素缺失失败；离屏预检拒绝跨标签；
非法编辑被拒；历史不含变量值；workflowedit 快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/workflow-vars-e2e.py（bash tests/run-targeted.sh workflow-vars）
"""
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
HOST = "127.0.0.1"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
NAME = ""

MAIN = """<!doctype html><html><head><meta charset="utf-8"><title>Vars Main</title></head><body>
<input id="orderOut"><input id="skuOut"><input id="qtyOut">
<input id="titleOut"><input id="urlOut"><input id="seed" value="77">
<div id="marker">main</div>
</body></html>"""

def item_page(n):
    return f"""<!doctype html><html><head><meta charset="utf-8"><title>Item {n}</title></head><body>
<div id="order-id">ORD-{n}</div>
<div id="sku" data-sku="SKU-{n}">Widget</div>
<input id="qty" value="{n}">
<div id="next-id">77</div>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/main":
            body = MAIN
        elif path.startswith("/item/"):
            tail = path.rsplit("/", 1)[-1]
            body = item_page(tail if tail.isdigit() else "42")
        else:
            body = "<!doctype html><title>Other</title>other"
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=90):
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


def workflow():
    rows = call("GET", "/workflow/list").get("workflows") or []
    return next((r for r in rows if r.get("name") == NAME), None)


def steps_of():
    return (workflow() or {}).get("stepDetails") or []


def edit(body):
    return call("POST", "/workflow/edit", {"name": NAME, **body})


def replace(steps):
    return edit({"op": "replace", "steps": steps})


def step(kind, **extra):
    row = {"kind": kind, "selectors": [], "sensitive": False}
    row.update(extra)
    return row


def res(steps, timeout=90):
    return call("POST", "/workflow/run", {"name": NAME}, timeout=timeout)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global NAME
    NAME = f"vars-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    workflow_id = None
    try:
        call("POST", "/new-tab", {"url": f"{base}/main"})
        time.sleep(1.4)
        index = call("GET", "/state").get("selected", 0)
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": f"{base}/main"})
        row = tpl.get("workflow") or {}
        NAME = row.get("name") or NAME
        workflow_id = row.get("id")
        ok("创建基础工作流", bool(workflow_id), tpl)

        flow = [
            step("openTab", url=f"{base}/item/42", variableName="itemTab"),
            step("extract", selectors=["#order-id"], variableName="order", extractMode="text"),
            step("extract", selectors=["#sku"], variableName="sku", extractMode="attribute",
                 extractAttribute="data-sku"),
            step("extract", selectors=["#qty"], variableName="qty", extractMode="value"),
            step("extract", variableName="itemTitle", extractMode="title"),
            step("extract", variableName="itemURL", extractMode="url"),
            step("switchTab", value="main"),
            step("input", selectors=["#orderOut"], value="{{order}}"),
            step("input", selectors=["#skuOut"], value="{{sku}}"),
            step("input", selectors=["#qtyOut"], value="{{qty}}"),
            step("input", selectors=["#titleOut"], value="{{ itemTitle }}"),
            step("input", selectors=["#urlOut"], value="{{itemURL}}"),
            step("assert", selectors=["#orderOut"],
                 assertion={"type": "value-equals", "expected": "{{order}}"}),
            step("assert", selectors=["#skuOut"],
                 assertion={"type": "value-equals", "expected": "{{sku}}"}),
            step("switchTab", value="itemTab"),
            step("closeTab"),
        ]
        rep = replace(flow)
        details = steps_of()
        ok("replace 写入跨标签/变量步骤并回显字段",
           rep.get("ok") is True and len(details) == 16
           and details[0].get("kind") == "openTab" and details[0].get("variableName") == "itemTab"
           and details[1].get("kind") == "extract"
           and details[1].get("extractMode") == "text"
           and details[2].get("extractAttribute") == "data-sku"
           and details[6].get("kind") == "switchTab",
           [d.get("kind") for d in details])

        tabs_before = len(call("GET", "/state").get("tabs") or [])
        run = res(flow)
        results = run.get("results") or []
        kinds = [r.get("kind") for r in results]
        ok("openTab 开新标签、extract 五种模式、switchTab/closeTab 执行成功",
           run.get("ok") is True and len(results) == 16
           and kinds[:7] == ["openTab", "extract", "extract", "extract", "extract", "extract", "switchTab"]
           and kinds[7:12] == ["input", "input", "input", "input", "input"]
           and kinds[12:16] == ["assert", "assert", "switchTab", "closeTab"],
           f"ok={run.get('ok')} kinds={kinds} results={results[:6]+results[12:]}")
        ok("extract 结果消息为安全摘要（不含提取值）",
           "extract → order (6 chars)" in str(results[1].get("message"))
           and "ORD-42" not in json.dumps(results, ensure_ascii=False)
           and "SKU-42" not in json.dumps(results, ensure_ascii=False)
           and "Item 42" not in json.dumps(results, ensure_ascii=False),
           results[1:6])

        call("POST", "/switch-tab", {"index": index})
        time.sleep(0.3)
        page = execute(
            "JSON.stringify({o:document.getElementById('orderOut').value,"
            "s:document.getElementById('skuOut').value,"
            "q:document.getElementById('qtyOut').value,"
            "t:document.getElementById('titleOut').value,"
            "u:document.getElementById('urlOut').value})", index)
        page = json.loads(page) if isinstance(page, str) else (page or {})
        ok("插值写入主页面：文本/属性/输入值/标题/URL 全部正确",
           page.get("o") == "ORD-42" and page.get("s") == "SKU-42"
           and page.get("q") == "42" and page.get("t") == "Item 42"
           and str(page.get("u", "")).endswith("/item/42"),
           page)
        tabs_after = len(call("GET", "/state").get("tabs") or [])
        ok("closeTab 关闭新标签回到原标签（标签数恢复）",
           tabs_after == tabs_before,
           f"{tabs_before} → {tabs_after}")

        runs = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        raw_runs = json.dumps(runs, ensure_ascii=False)
        ok("运行历史不含变量值/展开 URL",
           len(runs) >= 1 and runs[0].get("ok") is True
           and "ORD-42" not in raw_runs and "SKU-42" not in raw_runs
           and "Item 42" not in raw_runs and "/item/42" not in raw_runs
           and len(runs[0].get("steps") or []) == 16,
           raw_runs[:300])

        # 导航 URL 插值：主页面种子值 → /item/{{seed}} → 断言提取值
        nav_flow = [
            step("navigate", url=f"{base}/main"),
            step("extract", selectors=["#seed"], variableName="seed", extractMode="value"),
            step("navigate", url=f"{base}/item/{{{{seed}}}}"),
            step("extract", selectors=["#order-id"], variableName="ord", extractMode="text"),
            step("assert", selectors=["#order-id"],
                 assertion={"type": "text-present", "expected": "{{ord}}"}),
        ]
        ok("replace 导航插值工作流", replace(nav_flow).get("ok") is True)
        call("POST", "/switch-tab", {"index": index})
        time.sleep(0.2)
        nav_run = res(nav_flow)
        nav_results = nav_run.get("results") or []
        path = execute("location.pathname")
        ok("navigate URL 插值 + 断言 expected 插值通过",
           nav_run.get("ok") is True and len(nav_results) == 5
           and [r.get("kind") for r in nav_results] ==
               ["navigate", "extract", "navigate", "extract", "assert"]
           and path == "/item/77", (nav_results, path))
        ok("导航插值结果消息不回显 URL/值",
           "/item/77" not in json.dumps(nav_results, ensure_ascii=False)
           and "ORD-77" not in json.dumps(nav_results, ensure_ascii=False),
           nav_results)

        # openTab 真的在窗口里多开一个标签（随后清掉，保持标签数）
        open_flow = [step("openTab", url=f"{base}/item/42", variableName="openCheck")]
        replace(open_flow)
        call("POST", "/switch-tab", {"index": index})
        t_before_open = len(call("GET", "/state").get("tabs") or [])
        open_run = res(open_flow)
        state_open = call("GET", "/state")
        open_tabs = state_open.get("tabs") or []
        opened_index = state_open.get("selected", -1)
        open_url = open_tabs[opened_index].get("url") if 0 <= opened_index < len(open_tabs) else ""
        ok("openTab 真的开新标签并选中目标页",
           open_run.get("ok") is True and len(open_tabs) == t_before_open + 1
           and str(open_url).endswith("/item/42"),
           (open_run.get("results"), len(open_tabs), open_url))
        call("POST", "/close-tab", {"index": opened_index})
        time.sleep(0.3)
        call("POST", "/switch-tab", {"index": index})
        time.sleep(0.2)

        # 循环内 extract 覆盖同一变量
        loop_flow = [
            step("navigate", url=f"{base}/item/42"),
            step("repeat", repeatCount=2),
            step("extract", selectors=["#order-id"], variableName="ord", extractMode="text"),
            step("endRepeat"),
            step("openTab", url=f"{base}/main", variableName="listTab"),
            step("extract", selectors=["#seed"], variableName="seed", extractMode="value"),
            step("switchTab", value="listTab"),
            step("input", selectors=["#seed"], value="{{ord}}"),
            step("assert", selectors=["#seed"],
                 assertion={"type": "value-equals", "expected": "{{ord}}"}),
            step("closeTab"),
        ]
        replace(loop_flow)
        call("POST", "/switch-tab", {"index": index})
        loop_run = res(loop_flow)
        ok("循环内重复 extract 覆盖变量并继续成功",
           loop_run.get("ok") is True
           and [r.get("kind") for r in (loop_run.get("results") or [])] ==
               ["navigate", "extract", "extract", "openTab", "extract", "switchTab",
                "input", "assert", "closeTab"],
           loop_run.get("results"))

        # 未定义变量失败
        bad_var = [
            step("navigate", url=f"{base}/main"),
            step("input", selectors=["#orderOut"], value="{{missing}}"),
        ]
        replace(bad_var)
        call("POST", "/switch-tab", {"index": index})
        bad_run = res(bad_var)
        bad_res = bad_run.get("results") or []
        ok("未定义变量导致步骤失败并报变量名",
           bad_run.get("ok") is False and len(bad_res) == 2
           and bad_res[1].get("ok") is False
           and "undefined variable missing" in str(bad_res[1].get("message")),
           bad_res)

        # extract 元素缺失失败
        bad_extract = [step("extract", selectors=["#does-not-exist"], variableName="x",
                            extractMode="text")]
        replace(bad_extract)
        ex_run = res(bad_extract)
        ok("extract 目标缺失返回失败",
           ex_run.get("ok") is False
           and "element not found" in str((ex_run.get("results") or [{}])[0].get("message")),
           ex_run.get("results"))

        # 非法编辑被拒且文档不变
        valid_doc = [step("extract", selectors=["#qty"], variableName="qty", extractMode="value")]
        replace(valid_doc)
        before = steps_of()
        bads = [
            replace([step("extract", selectors=["#qty"], variableName="", extractMode="text")]),
            replace([step("extract", selectors=["#qty"], variableName="q", extractMode="html")]),
            replace([step("extract", selectors=[], variableName="q", extractMode="text")]),
            replace([step("extract", selectors=["#qty"], variableName="q", extractMode="attribute")]),
            replace([step("openTab", url="ftp://example.com/x")]),
            replace([step("switchTab", value="bad-name")]),
        ]
        after = steps_of()
        ok("非法编辑（空变量/非法模式/缺选择器/缺属性/非法 URL/非法句柄）被拒且文档不变",
           all("error" in r for r in bads) and before == after,
           [r.get("error") for r in bads])

        # offscreen 预检拒绝跨标签并写历史
        replace([step("openTab", url=f"{base}/main")])
        off = call("POST", "/workflow/run-offscreen", {"name": NAME}, timeout=90)
        off_runs = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        ok("run-offscreen 对跨标签步骤预检拒绝并写失败历史",
           off.get("ok") is False
           and any("cannot open or switch tabs" in str(r.get("message")) for r in off.get("steps") or [])
           and off_runs and off_runs[0].get("trigger") == "offscreen"
           and off_runs[0].get("ok") is False,
           (off, off_runs[:1]))

        # 缺主标签保护：closeTab 作为第一步失败
        replace([step("closeTab")])
        close_main = res([step("closeTab")])
        ok("closeTab 关闭主标签被拒",
           close_main.get("ok") is False
           and "cannot close the main tab" in str((close_main.get("results") or [{}])[0].get("message")),
           close_main.get("results"))

        shot = call("GET", "/panel/snapshot?name=workflowedit", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("workflowedit 快照（含跨标签/变量步骤）拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and (shot.get("steps") or 0) >= 15,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        try:
            if workflow_id:
                call("POST", "/workflow/delete", {"id": workflow_id})
            call("POST", "/workflow/runs/clear", {})
        except Exception:
            pass
        server.shutdown()
    failed = [label for label, good in checks if not good]
    print(f"\n工作流跨标签/变量 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
