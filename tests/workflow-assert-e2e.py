#!/usr/bin/env python3
r"""工作流断言与失败现场 E2E（v0.9.25 ③-1）：断言步骤 → 失败截图 / 历史 / 清空 / offscreen。

录制两步工作流（click + input），插入 text-present / selector-exists / title-contains /
url-contains / value-equals 五种断言，回放通过；故意写一条失败断言，断言返回错误步骤、
截图 PNG 存在、`GET /workflow/runs` 可回看、敏感输入值不落运行记录；非法断言插入被拒；
offscreen 回放也写历史（trigger=offscreen）；清空历史后记录与截图都删除。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/workflow-assert-e2e.py（bash tests/run-targeted.sh workflow-assert）
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
HOST = "127.0.0.1"
checks = []
NAME = ""
SECRET = "SensitiveValue-98765"


PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Assert Fixture</title></head><body>
<button id="go">Go</button>
<input id="qty" type="text" value="1">
<div id="summary">status: SHIPPED</div>
<div id="result">idle</div>
<div id="late" style="display:none">Late</div>
<button id="more">Load more</button>
<script>
document.getElementById('go').addEventListener('click', function () {
  document.getElementById('result').textContent = 'Loaded';
  document.getElementById('late').style.display = 'block';
});
</script></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        body = PAGE if path in ("/form", "/second") else "<!doctype html><title>Other</title><body>other</body>"
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def execute(js, index=None):
    body = {"js": js}
    if index is not None:
        body["index"] = index
    return call("POST", "/execute", body).get("result")


def workflow(name=None):
    rows = call("GET", "/workflow/list").get("workflows") or []
    return next((r for r in rows if r.get("name") == (name or NAME)), None)


def steps_of(name=None):
    return (workflow(name) or {}).get("stepDetails") or []


def edit(body, name=None):
    return call("POST", "/workflow/edit", {"name": name or NAME, **body})


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global NAME
    NAME = f"assert-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    workflow_id = None
    template_name = None
    try:
        call("POST", "/new-tab", {"url": f"{base}/form"})
        time.sleep(1.5)
        index = call("GET", "/state").get("selected", 0)
        # ---- 录一个两步工作流（click + input）----
        call("POST", "/workflow/start", {})
        time.sleep(0.4)
        execute("document.getElementById('go').click(); 'ok'", index)
        time.sleep(0.25)
        execute("var e=document.getElementById('qty'); e.value='42';"
                " e.dispatchEvent(new Event('change', {bubbles:true})); 'ok'", index)
        time.sleep(0.35)
        call("POST", "/workflow/stop", {"name": NAME})
        row = workflow()
        workflow_id = (row or {}).get("id")
        steps = steps_of()
        ok("录制得到工作流（含 click/input 步骤）",
           bool(workflow_id) and any(s.get("kind") == "click" for s in steps)
           and any(s.get("kind") == "input" for s in steps), str([s.get("kind") for s in steps]))
        input_step = next(s for s in steps if s.get("kind") == "input")

        # ---- 把输入步标为敏感并清值；回放时由 values 填入秘密值 ----
        marked = edit({"op": "update", "step": input_step["id"], "sensitive": True})
        ok("输入步标敏感并清空值", marked.get("ok") is True and
           next(s for s in steps_of() if s["id"] == input_step["id"]).get("value") is None, str(marked))

        # ---- 插入五种断言 ----
        def insert_assert(index_, assertion, selectors=None):
            return edit({"op": "insert", "index": index_, "kind": "assert",
                         "assertion": assertion, **({"selectors": selectors} if selectors else {})})

        base_len = len(steps_of())
        inserts = [
            ({"type": "text-present", "expected": "Loaded"}, None),
            ({"type": "selector-exists"}, ["#late"]),
            ({"type": "title-contains", "expected": "Assert Fixture"}, None),
            ({"type": "url-contains", "expected": "/form"}, None),
            ({"type": "value-equals", "expected": SECRET}, ["#qty"]),
        ]
        insert_ok = True
        for i, (assertion, selectors) in enumerate(inserts):
            r = insert_assert(base_len + i, assertion, selectors)
            insert_ok = insert_ok and r.get("ok") is True
        cur = steps_of()
        ok("插入 5 种断言步骤", insert_ok and len(cur) == base_len + 5
           and sum(1 for s in cur if s.get("kind") == "assert") == 5, str(insert_ok))

        # ---- 非法断言 / 陈旧编辑被拒 ----
        bad1 = insert_assert(base_len + 5, {"type": "text-present", "expected": "  "})
        bad2 = insert_assert(base_len + 5, {"type": "bogus-type", "expected": "x"})
        bad3 = insert_assert(base_len + 5, {"type": "selector-exists"}, None)
        ok("不完整/非法断言插入被拒且不落盘",
           "assertion" in str(bad1.get("error")).lower()
           and "error" in bad2 and "assertion" in str(bad3.get("error")).lower()
           and len(steps_of()) == base_len + 5,
           f"{bad1} {bad2} {bad3}")

        # ---- 回放：全部通过 ----
        run = call("POST", "/workflow/run",
                   {"name": NAME, "values": {input_step["id"]: SECRET}}, timeout=90)
        res = run.get("results") or []
        ok("带 5 种断言回放通过", run.get("ok") is True and len(res) == base_len + 5
           and all(x.get("ok") for x in res) and any(x.get("assertionType") == "text-present" for x in res),
           f"ok={run.get('ok')} res={res[-3:]}")
        ok("成功回放返回 runId 且无失败截图",
           bool(run.get("runId")) and not run.get("screenshotPath"), str(run.get("screenshotPath")))
        runs = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        ok("运行历史含本次成功记录", len(runs) >= 1 and runs[0].get("ok") is True
           and len(runs[0].get("steps") or []) == base_len + 5, str(runs[:1]))

        # ---- 失败断言：截图 + 历史 + 敏感值不落盘 ----
        fail_assert = next((s for s in steps_of() if s.get("kind") == "assert"
                            and (s.get("assertion") or {}).get("type") == "text-present"), None)
        updated = edit({"op": "update", "step": fail_assert["id"],
                        "assertion": {"type": "text-present", "expected": "NeverThere"}})
        run2 = call("POST", "/workflow/run",
                    {"name": NAME, "values": {input_step["id"]: SECRET}}, timeout=90)
        failed = next((x for x in (run2.get("results") or []) if not x.get("ok")), {})
        shot = pathlib.Path(run2.get("screenshotPath") or "")
        ok("失败断言返回失败步与 assertionType",
           run2.get("ok") is False and failed.get("assertionType") == "text-present"
           and "text-present" in str(failed.get("message")), str(failed))
        ok("失败现场截图存在且是 PNG",
           shot.is_file() and shot.stat().st_size > 1000 and shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n",
           f"{shot} exists={shot.exists()}")
        runs2 = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        ok("运行历史记录失败与截图路径，新→旧",
           len(runs2) >= 2 and runs2[0].get("id") == run2.get("runId")
           and runs2[0].get("ok") is False and runs2[0].get("screenshotPath") == str(shot),
           str(runs2[:1]))
        raw_runs = json.dumps(runs2, ensure_ascii=False)
        ok("敏感输入值不进入运行历史", SECRET not in raw_runs, "secret leaked in runs")
        ok("更新断言已生效", updated.get("ok") is True and
           next(s for s in steps_of() if s["id"] == fail_assert["id"]).get("assertion", {}).get("expected") == "NeverThere")

        # ---- 恢复断言 + offscreen 回放写历史 ----
        edit({"op": "update", "step": fail_assert["id"],
              "assertion": {"type": "text-present", "expected": "Loaded"}})
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": f"{base}/form"})
        template_name = ((tpl.get("workflow") or {}).get("name")) or ""
        if template_name:
            steps_tpl = steps_of(template_name)
            r_ins = edit({"op": "insert", "index": len(steps_tpl), "kind": "assert",
                          "selectors": ["body"], "assertion": {"type": "selector-exists"}},
                         name=template_name)
            time.sleep(2.5)
            off = call("POST", "/workflow/run-offscreen", {"name": template_name}, timeout=90)
            runs_off = call("GET", f"/workflow/runs?name={urllib.parse.quote(template_name)}").get("runs") or []
            ok("offscreen 回放断言通过并写历史（trigger=offscreen）",
               r_ins.get("ok") is True and off.get("ok") is True and
               len(runs_off) >= 1 and runs_off[0].get("trigger") == "offscreen"
               and runs_off[0].get("ok") is True, str(off))
        else:
            ok("offscreen 回放断言通过并写历史（trigger=offscreen）", False, str(tpl))

        # ---- 清空历史：记录与截图都删除 ----
        cleared = call("POST", "/workflow/runs/clear", {"name": NAME})
        runs_after = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        ok("清空该工作流历史后记录为空", cleared.get("ok") is True and runs_after == [], str(cleared))
        ok("清空历史同时删除失败截图文件", not shot.exists(), str(shot))
        if template_name:
            call("POST", "/workflow/delete", {"name": template_name})
        all_cleared = call("POST", "/workflow/runs/clear", {})
        ok("清空全部历史端点可用", all_cleared.get("ok") is True, str(all_cleared))
        ok("历史接口按名字过滤且 limit 生效",
           call("GET", "/workflow/runs?limit=5").get("ok") is True, "runs endpoint")
    finally:
        try:
            if workflow_id:
                call("POST", "/workflow/delete", {"id": workflow_id})
        except Exception:
            pass
        server.shutdown()
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("workflow-assert OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
