#!/usr/bin/env python3
r"""工作流步骤编辑 E2E（v0.9.21 ③-1）：录制 → 改值 → 回放用新值 → 移动 / 删除 / 插入 / 标敏感 → 重启仍在。

步骤由录制产生（模板只有一步，录制才有 click / input / select 三种）：
本地夹具页上点「Accept all」、填邮箱、改下拉，`workflow-recorder.js` 把三件事记成三步。
编辑都走桥 `POST /workflow/edit`（update / move / delete / insert），与编辑器界面同一套
`WorkflowEditCore` 校验；回放走 `POST /workflow/run`，断言页面真的用上了新值、新顺序、
新插入的导航。

会退出并重启开发实例（POST /app/quit + tools/launch-hermetic.sh <dataDir>），全程不占前台。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/workflow-edit-e2e.py（bash tests/run-targeted.sh workflow-edit）
"""

import http.server
import json
import pathlib
import subprocess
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
ROOT = pathlib.Path(__file__).resolve().parents[1]
SUSTAINED_SECONDS = 1.0
checks = []
NAME = ""


FORM = """<!doctype html><html><head><meta charset="utf-8"><title>workflow-e2e</title></head><body>
<button id="accept">Accept all</button>
<input id="email" type="email" name="email" placeholder="you@example.com">
<select id="plan" name="plan"><option value="free">Free</option><option value="pro">Pro</option></select>
<div id="status">idle</div>
<div id="where">%(where)s</div>
<script>
document.getElementById('accept').addEventListener('click', function () {
  document.getElementById('status').textContent = 'accepted';
});
</script></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/second":
            body = FORM % {"where": "second"}
        elif path == "/form":
            body = FORM % {"where": "form"}
        else:
            body = "<!doctype html><title>other</title>other"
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


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge_up(timeout=2):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def execute(js, index=None):
    body = {"js": js}
    if index is not None:
        body["index"] = index
    return call("POST", "/execute", body).get("result")


def workflow():
    rows = call("GET", "/workflow/list").get("workflows") or []
    return next((row for row in rows if row.get("name") == NAME), None)


def steps_of(row):
    return (row or {}).get("stepDetails") or []


def edit(body):
    return call("POST", "/workflow/edit", {"name": NAME, **body})


def instance_active():
    try:
        return bool(call("GET", "/state", timeout=5).get("isActive"))
    except Exception:
        return False


def return_foreground():
    try:
        target = (call("GET", "/state", timeout=5).get("focus") or {}).get("from")
    except Exception:
        return
    if target and target != "com.apple.loginwindow":
        subprocess.run(["open", "-b", target], capture_output=True, timeout=15)


_activation = {"since": None, "sustained": None}


def watch_activation(stop):
    while not stop[0]:
        if instance_active():
            if _activation["since"] is None:
                _activation["since"] = time.time()
            elif _activation["sustained"] is None \
                    and time.time() - _activation["since"] > SUSTAINED_SECONDS:
                _activation["sustained"] = time.strftime("%H:%M:%S")
                return_foreground()
        else:
            _activation["since"] = None
        time.sleep(0.15)


def relaunch(data_dir):
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(timeout=1):
        time.sleep(0.3)
    ok("旧实例已退出", not bridge_up(timeout=1))
    subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                   check=True, capture_output=True)
    deadline = time.time() + 40
    while time.time() < deadline:
        if bridge_up(timeout=1):
            break
        time.sleep(0.4)
    ok("新实例桥就绪", bridge_up())
    time.sleep(1.5)


def select_my_tab(url_marker):
    state = call("GET", "/state")
    index = next((i for i, tab in enumerate(state.get("tabs") or [])
                  if url_marker in (tab.get("url") or "")), -1)
    if index >= 0 and state.get("selected") != index:
        call("POST", "/switch-tab", {"index": index})
        time.sleep(0.6)
    return index


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = startup["dataDir"]
    global NAME
    NAME = f"edit-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    watch_stop = [False]
    watcher = threading.Thread(target=watch_activation, args=(watch_stop,), daemon=True)
    watcher.start()
    workflow_id = None
    try:
        # ---------------- 录一个三步工作流 ----------------
        call("POST", "/new-tab", {"url": f"{base}/form"})
        time.sleep(1.6)
        index = call("GET", "/state").get("selected", 0)
        call("POST", "/workflow/start", {})
        time.sleep(0.5)
        execute("document.getElementById('accept').click(); 'ok'", index)
        time.sleep(0.3)
        execute("var e=document.getElementById('email'); e.value='old@example.com';"
                " e.dispatchEvent(new Event('change', {bubbles:true})); 'ok'", index)
        time.sleep(0.3)
        execute("var s=document.getElementById('plan'); s.value='pro';"
                " s.dispatchEvent(new Event('change', {bubbles:true})); 'ok'", index)
        time.sleep(0.5)
        stopped = call("POST", "/workflow/stop", {"name": NAME})
        row = workflow()
        workflow_id = (row or {}).get("id")
        kinds = [step.get("kind") for step in steps_of(row)]
        ok("录制得到 3 步（click / input / select）",
           stopped.get("ok") is not False and sorted(kinds) == ["click", "input", "select"]
           and len(kinds) == 3, f"{kinds} stopped={stopped}")

        # ---------------- 改值 → 读回 → 回放用新值 ----------------
        input_step = next(step for step in steps_of(row) if step.get("kind") == "input")
        result = edit({"op": "update", "step": input_step["id"], "value": "new@example.com"})
        row = workflow()
        updated = next((step for step in steps_of(row) if step.get("id") == input_step["id"]), {})
        ok("改第 2 步（email）的值 → /workflow/list 读回新值",
           result.get("ok") is True and updated.get("value") == "new@example.com",
           f"{result.get('error')} value={updated.get('value')}")

        execute("document.getElementById('status').textContent = 'idle'; 'ok'", index)
        run = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        time.sleep(1.0)
        played = execute("JSON.stringify({email: document.getElementById('email').value,"
                         " status: document.getElementById('status').textContent,"
                         " plan: document.getElementById('plan').value})", index)
        played = json.loads(played) if isinstance(played, str) else (played or {})
        ok("回放用到了新值（email = new@example.com，点击与下拉照常）",
           run.get("ok") is True and played.get("email") == "new@example.com"
           and played.get("status") == "accepted" and played.get("plan") == "pro",
           f"{played} results={(run.get('results') or [])[:3]}")

        # ---------------- 非法改动被拒、不动文档 ----------------
        before = steps_of(workflow())
        rejected = edit({"op": "update", "step": input_step["id"], "selectors": ["text:", "  "]})
        after = steps_of(workflow())
        ok("非法选择器被拒且不改文档",
           "invalid selector" in str(rejected.get("error")) and before == after,
           f"{rejected}")

        # ---------------- 移动 ----------------
        ordered = steps_of(workflow())
        moved = edit({"op": "move", "from": 2, "to": 0})
        reordered = steps_of(workflow())
        ok("移动第 3 步到第 1 位",
           moved.get("ok") is True
           and [step["id"] for step in reordered] == [ordered[2]["id"], ordered[0]["id"], ordered[1]["id"]],
           f"{[step.get('kind') for step in reordered]}")
        bad_move = edit({"op": "move", "from": 0, "to": 99})
        ok("超界移动被拒", "index out of range" in str(bad_move.get("error")), str(bad_move))

        # ---------------- 重启后顺序仍在 ----------------
        relaunch(data_dir)
        row = workflow()
        persisted = steps_of(row)
        ok("重启后步骤顺序仍在",
           [step["id"] for step in persisted] == [step["id"] for step in reordered],
           f"{[step.get('kind') for step in persisted]}")

        # ---------------- 删除 ----------------
        target = persisted[0]
        deleted = edit({"op": "delete", "step": target["id"]})
        row = workflow()
        remaining = steps_of(row)
        ok("删除 1 步后剩 2 步", deleted.get("ok") is True and len(remaining) == 2,
           f"{[step.get('kind') for step in remaining]}")

        # ---------------- 标敏感 ----------------
        input_step = next(step for step in remaining if step.get("kind") == "input")
        marked = edit({"op": "update", "step": input_step["id"], "sensitive": True})
        row = workflow()
        current = next(step for step in steps_of(row) if step.get("id") == input_step["id"])
        blocked = edit({"op": "update", "step": input_step["id"], "value": "should-not-stick"})
        ok("标敏感后值被清空、再填值被拒",
           marked.get("ok") is True and current.get("sensitive") is True
           and current.get("value") is None and "sensitive" in str(blocked.get("error")),
           f"{current} {blocked.get('error')}")
        # 敏感步回放要先给值：这里改回不敏感，避免后面的回放被缺值挡住。
        edit({"op": "update", "step": input_step["id"], "sensitive": False,
              "value": "new@example.com"})

        # ---------------- 插入 navigate → 回放先到新 URL ----------------
        inserted = edit({"op": "insert", "index": 0, "kind": "navigate",
                         "url": f"{base}/second", "note": "Go to second"})
        row = workflow()
        kinds_after = [step.get("kind") for step in steps_of(row)]
        index = select_my_tab("/form")
        if index < 0:
            call("POST", "/new-tab", {"url": f"{base}/form"})
            time.sleep(1.6)
            index = call("GET", "/state").get("selected", 0)
        run = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        time.sleep(1.0)
        where = execute("location.pathname", index)
        ok("插入 navigate 步后回放先到新 URL",
           inserted.get("ok") is True and kinds_after[0] == "navigate" and where == "/second",
           f"kinds={kinds_after} path={where} run={run.get('ok')}")
        ok("回放在新页面上把剩下的步骤也走完",
           execute("document.getElementById('status').textContent", index) == "accepted",
           execute("document.getElementById('status').textContent", index))

        # ---------------- 编辑面板离屏快照（不需要屏幕） ----------------
        shot = call("GET", "/panel/snapshot?name=workflowedit", timeout=60)
        path = pathlib.Path(shot.get("path") or "")
        ok("编辑面板离屏快照拍得出来", path.is_file() and path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
        ok("全程没有占住前台", _activation["sustained"] is None, _activation["sustained"])
    finally:
        watch_stop[0] = True
        watcher.join(timeout=3)
        try:
            if workflow_id:
                call("POST", "/workflow/delete", {"id": workflow_id})
        except Exception:
            pass
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n工作流步骤编辑 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
