#!/usr/bin/env python3
r"""工作流 2.3 输入参数 + 步骤重试/超时 E2E（v0.9.28 ③-1）。

桥创建带 inputs 的工作流 → 列表只回声明不回值 → 必填/未知输入被拒 → 桥 inputs
插值到输入/断言、默认值生效、历史/结果不含值 → 定时/离屏预检（必填无默认/敏感输入
拒绝，离屏显式 inputs 拒绝，默认值可跑）→ retry/timeout（首个等待超时失败，第二次
重试成功且 attempts=2；超时/控制流时序校验；null 清除）→ 输入与 extract 变量冲突
→ workflowedit 快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/workflow-params-e2e.py（bash tests/run-targeted.sh workflow-params）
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

MAIN = """<!doctype html><html><head><meta charset="utf-8"><title>Params Main</title></head><body>
<input id="out"><input id="secretOut"><div id="marker">main</div>
</body></html>"""

LATE = """<!doctype html><html><head><meta charset="utf-8"><title>Late</title></head><body>
<div id="ready">waiting</div>
<script>
setTimeout(function () {
  var d = document.createElement('div');
  d.id = 'late';
  d.textContent = 'arrived';
  document.body.appendChild(d);
}, 2200);
</script>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/late":
            body = LATE
        else:
            body = MAIN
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


def call(method, path, body=None, timeout=120):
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


def set_inputs(rows):
    return edit({"op": "inputs", "inputs": rows})


def step(kind, **extra):
    row = {"kind": kind, "selectors": [], "sensitive": False}
    row.update(extra)
    return row


def run(inputs=None, timeout=120):
    body = {"name": NAME}
    if inputs is not None:
        body["inputs"] = inputs
    return call("POST", "/workflow/run", body, timeout=timeout)


def runs():
    return call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global NAME
    NAME = f"params-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    workflow_id = None
    try:
        call("POST", "/navigate", {"url": f"{base}/main"})
        time.sleep(1.4)
        index = call("GET", "/state").get("selected", 0)
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": f"{base}/main"})
        row = tpl.get("workflow") or {}
        NAME = row.get("name") or NAME
        workflow_id = row.get("id")
        ok("创建基础工作流", bool(workflow_id), tpl)

        original_inputs = [
            {"name": "order", "description": "Order id", "defaultValue": "A-1", "required": True},
            {"name": "token", "required": True, "sensitive": True},
        ]
        made = set_inputs(original_inputs)
        listed = workflow() or {}
        listed_inputs = listed.get("inputs") or []
        ok("op=inputs 写入输入声明并在列表回显（不含值；敏感无默认）",
           made.get("ok") is True and len(listed_inputs) == 2
           and listed_inputs[0].get("name") == "order"
           and listed_inputs[0].get("required") is True
           and listed_inputs[0].get("defaultValue") == "A-1"
           and listed_inputs[1].get("name") == "token"
           and listed_inputs[1].get("sensitive") is True
           and "defaultValue" not in listed_inputs[1],
           listed_inputs)

        bad_sensitive = set_inputs([{"name": "s", "sensitive": True, "defaultValue": "x"}])
        bad_duplicate = set_inputs([{"name": "a"}, {"name": "a"}])
        bad_name = set_inputs([{"name": "bad-name"}])
        ok("输入声明校验拒绝：敏感默认值/重名/非法名（原声明不变）",
           bad_sensitive.get("ok") is not True
           and "sensitive input cannot store a default value" in str(bad_sensitive.get("error"))
           and bad_duplicate.get("ok") is not True
           and "duplicate input name" in str(bad_duplicate.get("error"))
           and bad_name.get("ok") is not True
           and "invalid input name" in str(bad_name.get("error"))
           and len((workflow() or {}).get("inputs") or []) == 2,
           (bad_sensitive, bad_duplicate, bad_name))

        input_steps = [
            step("navigate", url=f"{base}/main"),
            step("input", selectors=["#out"], value="{{order}}"),
            step("input", selectors=["#secretOut"], value="{{token}}"),
            step("assert", selectors=["#out"],
                 assertion={"type": "value-equals", "expected": "{{order}}"}),
        ]
        rep = replace(input_steps)
        ok("replace 写入含 {{input}} 步骤", rep.get("ok") is True, rep)

        missing = run({"order": "ORD-9"})
        unknown = run({"order": "ORD-9", "token": "t", "bogus": "z"})
        ok("缺少 required 输入/未知输入被桥拒绝且不运行",
           missing.get("ok") is not True and "missing required input: token" in str(missing.get("error"))
           and unknown.get("ok") is not True and "unknown input: bogus" in str(unknown.get("error")),
           (missing, unknown))

        good = run({"order": "ORD-9", "token": "s3cr3t-tok"})
        results = good.get("results") or []
        call("POST", "/switch-tab", {"index": index})
        time.sleep(0.2)
        out_val = execute("document.getElementById('out').value", index)
        secret_val = execute("document.getElementById('secretOut').value", index)
        ok("桥 inputs 插值写入页面并断言通过",
           good.get("ok") is True and len(results) == 4
           and [r.get("kind") for r in results] == ["navigate", "input", "input", "assert"]
           and out_val == "ORD-9" and secret_val == "s3cr3t-tok",
           (results, out_val, secret_val))
        ok("运行结果不含输入值",
           "ORD-9" not in json.dumps(results, ensure_ascii=False)
           and "s3cr3t-tok" not in json.dumps(results, ensure_ascii=False),
           results)
        hist = runs()
        raw_hist = json.dumps(hist, ensure_ascii=False)
        ok("运行历史不含输入值（含敏感值）",
           len(hist) >= 1 and "ORD-9" not in raw_hist and "s3cr3t-tok" not in raw_hist,
           raw_hist[:300])

        defaults = run({"token": "t2"})
        time.sleep(0.2)
        default_val = execute("document.getElementById('out').value", index)
        ok("省略非敏感输入时使用默认值",
           defaults.get("ok") is True and default_val == "A-1",
           (defaults.get("results"), default_val))

        # required 无默认 / 敏感输入：定时与离屏预检
        set_inputs([{"name": "q", "required": True}, {"name": "order", "defaultValue": "A"}])
        sched_required = call("POST", "/workflow/schedule", {"name": NAME, "dailyAt": "09:00"})
        off_required = call("POST", "/workflow/run-offscreen", {"name": NAME})
        ok("定时/离屏预检拒绝无默认值的必填输入",
           "required input needs a default value: q" in str(sched_required.get("error"))
           and off_required.get("ok") is not True
           and "required input needs a default value: q" in str(off_required.get("steps")),
           (sched_required, off_required))

        set_inputs(original_inputs)
        sched_sensitive = call("POST", "/workflow/schedule", {"name": NAME, "dailyAt": "09:00"})
        off_sensitive = call("POST", "/workflow/run-offscreen", {"name": NAME})
        ok("定时/离屏预检拒绝敏感输入并写失败历史",
           "cannot fill sensitive inputs" in str(sched_sensitive.get("error"))
           and off_sensitive.get("ok") is not True
           and "cannot fill sensitive inputs" in str(off_sensitive.get("steps")),
           (sched_sensitive, off_sensitive))

        set_inputs([{"name": "order", "defaultValue": "A-1", "required": True}])
        replace([
            step("navigate", url=f"{base}/main"),
            step("input", selectors=["#out"], value="{{order}}"),
            step("assert", selectors=["#out"],
                 assertion={"type": "value-equals", "expected": "{{order}}"}),
        ])
        off_explicit = call("POST", "/workflow/run-offscreen",
                            {"name": NAME, "inputs": {"order": "X"}})
        off_default = call("POST", "/workflow/run-offscreen", {"name": NAME})
        ok("离屏拒绝显式 inputs，允许默认值跑通",
           off_explicit.get("ok") is not True
           and "explicit inputs are not supported" in str(off_explicit.get("error"))
           and off_default.get("ok") is True,
           (off_explicit, off_default))
        sched_ok = call("POST", "/workflow/schedule", {"name": NAME, "dailyAt": "09:00"})
        unsched = call("POST", "/workflow/unschedule", {"name": NAME})
        ok("定时允许带默认值的非敏感输入并可取消",
           sched_ok.get("ok") is True and unsched.get("ok") is True,
           (sched_ok, unsched))

        # retry / timeout
        set_inputs([])
        rep = replace([
            step("navigate", url=f"{base}/late"),
            step("waitFor", selectors=["#late"], timeoutSeconds=1),
        ])
        first = run()
        first_results = first.get("results") or []
        runs_after_first = runs()
        ok("waitFor 超时首轮失败（无 retry attempts 不出现）",
           rep.get("ok") is True and first.get("ok") is not True and len(first_results) == 2
           and first_results[1].get("ok") is not True
           and "element did not appear" in str(first_results[1].get("message"))
           and "attempts" not in first_results[1]
           and runs_after_first and runs_after_first[0].get("ok") is not True,
           (rep, first_results))

        wait_id = next((s.get("id") for s in steps_of() if s.get("kind") == "waitFor"), None)
        updated = call("POST", "/workflow/edit", {
            "name": NAME, "op": "update", "step": wait_id,
            "retryCount": 2, "timeoutSeconds": 1,
        })
        wait_detail = next((s for s in steps_of() if s.get("id") == wait_id), {})
        ok("op=update 设置 retryCount/timeoutSeconds 并回显",
           updated.get("ok") is True and wait_detail.get("retryCount") == 2
           and wait_detail.get("timeoutSeconds") == 1,
           (updated, wait_detail))

        call("POST", "/navigate", {"url": f"{base}/main"})
        time.sleep(0.8)
        retried = run()
        retried_results = retried.get("results") or []
        hist = runs()
        hist_step = None
        if hist and hist[0].get("steps"):
            hist_step = hist[0]["steps"][1] if len(hist[0]["steps"]) > 1 else None
        ok("waitFor 首次超时、第二次重试成功且 attempts=2",
           retried.get("ok") is True and len(retried_results) == 2
           and retried_results[1].get("ok") is True
           and retried_results[1].get("attempts") == 2
           and hist_step is not None and hist_step.get("attempts") == 2,
           (retried_results, hist_step))

        cleared = call("POST", "/workflow/edit", {
            "name": NAME, "op": "update", "step": wait_id,
            "retryCount": None, "timeoutSeconds": None})
        cleared_detail = next((s for s in steps_of() if s.get("id") == wait_id), {})
        ok("op=update 用 null 清除 retryCount/timeoutSeconds",
           cleared.get("ok") is True and "retryCount" not in cleared_detail
           and "timeoutSeconds" not in cleared_detail,
           (cleared, cleared_detail))

        bad_timeout = call("POST", "/workflow/edit", {
            "name": NAME, "op": "update", "step": wait_id, "timeoutSeconds": 0})
        ok("非法超时被拒（0 秒）",
           bad_timeout.get("ok") is not True
           and "timeout must be between 1 and 60 seconds" in str(bad_timeout.get("error")),
           bad_timeout)

        replace([
            step("navigate", url=f"{base}/main"),
            step("click", selectors=["#marker"]),
            step("if", selectors=["#marker"], assertion={"type": "selector-exists"}),
            step("endIf"),
        ])
        click_id = next((s.get("id") for s in steps_of() if s.get("kind") == "click"), None)
        if_id = next((s.get("id") for s in steps_of() if s.get("kind") == "if"), None)
        bad_click_timeout = call("POST", "/workflow/edit", {
            "name": NAME, "op": "update", "step": click_id, "timeoutSeconds": 10})
        bad_marker = call("POST", "/workflow/edit", {
            "name": NAME, "op": "update", "step": if_id, "retryCount": 0})
        ok("timeout 仅限 navigate/openTab/waitFor；控制流步拒绝 retry",
           bad_click_timeout.get("ok") is not True
           and "timeout is only supported" in str(bad_click_timeout.get("error"))
           and bad_marker.get("ok") is not True
           and "control-flow steps cannot have retry or timeout" in str(bad_marker.get("error")),
           (bad_click_timeout, bad_marker))

        # 输入名与 extract 变量冲突
        replace([step("navigate", url=f"{base}/main"),
                 step("extract", selectors=["#marker"], variableName="order")])
        conflict = set_inputs([{"name": "order"}])
        ok("输入名与 extract 变量冲突被拒",
           conflict.get("ok") is not True
           and "input name conflicts with a step variable" in str(conflict.get("error")),
           conflict)

        shot = call("GET", "/panel/snapshot?name=workflowedit", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("workflowedit 快照（含输入/时序编辑区）拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        if workflow_id:
            try:
                call("POST", "/workflow/unschedule", {"name": NAME})
                call("POST", "/workflow/delete", {"id": workflow_id})
                call("POST", "/workflow/runs/clear", {"name": NAME})
            except Exception:
                pass
        server.shutdown()
    failed = [label for label, good in checks if not good]
    print(f"\n工作流 2.3 输入/重试 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
