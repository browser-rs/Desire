#!/usr/bin/env python3
r"""工作流 2.1 条件分支与循环 E2E（v0.9.26 ③-1）。

本地夹具页（计数按钮 + 条件横幅）→ 录制得到工作流 → 桥 `op=replace` 写入
if/else/repeat 步骤 → `POST /workflow/run` 真跑：条件真/假、无 else、repeat 3/1、
嵌套 repeat+if+循环内断言、失败提前停止与截图/历史、执行上限、非法整份编辑被拒、
桥摘要 repeatCount、重启保留块结构、offscreen 同样支持、workflowedit 离屏快照。

前置：封闭实例（run-targeted 起）。会退出并重启开发实例，不占前台。
用法：python3 tests/workflow-flow-e2e.py（bash tests/run-targeted.sh workflow-flow）
"""
import http.server
import json
import pathlib
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
ROOT = pathlib.Path(__file__).resolve().parents[1]
NAME = ""
checks = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Flow Fixture</title></head><body>
<div id="banner">Welcome</div>
<div id="count">0</div>
<button id="inc">Inc</button>
<button id="more">More</button>
<script>
var count = 0;
document.getElementById('inc').addEventListener('click', function () {
  count += 1;
  document.getElementById('count').textContent = String(count);
});
document.getElementById('more').addEventListener('click', function () {
  document.getElementById('banner').textContent = 'Loaded';
});
</script></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = PAGE.encode()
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


def steps_of():
    return (workflow() or {}).get("stepDetails") or []


def edit(body):
    return call("POST", "/workflow/edit", {"name": NAME, **body})


def cond(text, kind="text-present"):
    return {"kind": "if", "selectors": [], "sensitive": False,
            "assertion": {"type": kind, "expected": text}}


def marker(kind, repeat=None):
    row = {"kind": kind, "selectors": [], "sensitive": False}
    if repeat is not None:
        row["repeatCount"] = repeat
    return row


def click(selector):
    return {"kind": "click", "selectors": [selector], "sensitive": False}


def assertion(selector):
    return {"kind": "assert", "selectors": [selector], "sensitive": False,
            "assertion": {"type": "selector-exists"}}


def replace(steps):
    return edit({"op": "replace", "steps": steps})


def reset_page(index, base):
    call("POST", "/navigate", {"url": base, "index": index})
    time.sleep(0.8)


def dom(index):
    raw = execute("JSON.stringify({count: document.getElementById('count').textContent,"
                  " banner: document.getElementById('banner').textContent})", index)
    return json.loads(raw) if isinstance(raw, str) else (raw or {})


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


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = startup["dataDir"]
    global NAME
    NAME = f"flow-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    base = f"http://127.0.0.1:{server.server_address[1]}/flow"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    workflow_id = None
    try:
        call("POST", "/new-tab", {"url": base})
        time.sleep(1.4)
        index = call("GET", "/state").get("selected", 0)
        # 录制一步点击得到唯一命名的带 host/startURL 工作流，再整份替换成控制流步骤。
        call("POST", "/workflow/start", {})
        time.sleep(0.35)
        execute("document.getElementById('inc').click(); 'ok'", index)
        time.sleep(0.3)
        stopped = call("POST", "/workflow/stop", {"name": NAME})
        row = workflow()
        workflow_id = (row or {}).get("id")
        ok("录制得到基础工作流", stopped.get("ok") is not False and bool(workflow_id)
           and len(steps_of()) >= 1, (stopped, row and row.get("id")))

        # 1) if 真走 then 跳过 else
        steps = [cond("Welcome"), click("#more"), marker("else"), click("#inc"), marker("endIf")]
        res = replace(steps)
        reset_page(index, base)
        run = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        results = run.get("results") or []
        page = dom(index)
        ok("if 条件真走 then 分支（点击 More，不点 Inc）",
           res.get("ok") is True and run.get("ok") is True
           and [r.get("kind") for r in results] == ["if", "click"]
           and results[1].get("index") == 1
           and results[0].get("assertionType") == "text-present"
           and "then" in str(results[0].get("message"))
           and page.get("banner") == "Loaded" and page.get("count") == "0",
           f"res={res} run={run.get('results')} page={page}")

        # 2) 同一页面再跑：条件已不成立 → 走 else 分支
        run2 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        results2 = run2.get("results") or []
        page2 = dom(index)
        ok("if 条件假走 else 分支（点击 Inc，不点 More）",
           run2.get("ok") is True
           and [r.get("kind") for r in results2] == ["if", "click"]
           and results2[1].get("index") == 3
           and "else" in str(results2[0].get("message"))
           and page2.get("count") == "1",
           f"run={run2.get('results')} page={page2}")

        # 3) 无 else：条件假跳过整块
        replace([cond("NeverThere"), click("#inc"), marker("endIf")])
        reset_page(index, base)
        run3 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        page3 = dom(index)
        ok("if 假且无 else 时跳过整块",
           run3.get("ok") is True
           and [r.get("kind") for r in (run3.get("results") or [])] == ["if"]
           and page3.get("count") == "0" and page3.get("banner") == "Welcome",
           f"run={run3.get('results')} page={page3}")

        # 4) repeat 3 执行 3 次，历史记录重复步骤
        replace([marker("repeat", 3), click("#inc"), marker("endRepeat")])
        reset_page(index, base)
        run4 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        results4 = run4.get("results") or []
        page4 = dom(index)
        runs = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        ok("repeat 3 执行 3 次且历史按执行顺序记录",
           run4.get("ok") is True and len(results4) == 3
           and all(r.get("kind") == "click" and r.get("index") == 1 for r in results4)
           and page4.get("count") == "3"
           and len((runs[0] if runs else {}).get("steps") or []) == 3,
           f"results={results4} page={page4} runs={runs[:1]}")

        # 5) repeat 1 只执行一次
        replace([marker("repeat", 1), click("#inc"), marker("endRepeat")])
        reset_page(index, base)
        run5 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        ok("repeat 1 执行一次",
           run5.get("ok") is True and len(run5.get("results") or []) == 1
           and dom(index).get("count") == "1", run5.get("results"))

        # 6) 嵌套 repeat + if + 循环内断言
        nested = [marker("repeat", 2), cond("Welcome"), click("#inc"), assertion("#count"),
                  marker("else"), click("#more"), marker("endIf"), marker("endRepeat")]
        replace(nested)
        reset_page(index, base)
        run6 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        results6 = run6.get("results") or []
        page6 = dom(index)
        ok("嵌套 repeat 内 if + 断言按迭代顺序执行",
           run6.get("ok") is True
           and [r.get("kind") for r in results6] == ["if", "click", "assert", "if", "click", "assert"]
           and page6.get("count") == "2" and page6.get("banner") == "Welcome",
           f"results={[(r.get('kind'), r.get('index')) for r in results6]} page={page6}")

        # 7) 循环内失败立即停止（不再点后面的步骤）并截图/记历史
        failing = [marker("repeat", 3), click("#missing-target"), click("#inc"), marker("endRepeat")]
        replace(failing)
        reset_page(index, base)
        run7 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        results7 = run7.get("results") or []
        page7 = dom(index)
        shot = pathlib.Path(run7.get("screenshotPath") or "")
        runs7 = call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []
        ok("循环内失败立即停止并返回失败步",
           run7.get("ok") is False and len(results7) == 1
           and results7[0].get("ok") is False and results7[0].get("index") == 1
           and page7.get("count") == "0" and page7.get("banner") == "Welcome",
           f"results={results7} page={page7}")
        ok("失败现场截图是 PNG 且历史记录失败步",
           shot.is_file() and shot.stat().st_size > 1000
           and shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
           and len(runs7) >= 1 and runs7[0].get("ok") is False
           and runs7[0].get("screenshotPath") == str(shot)
           and len(runs7[0].get("steps") or []) == 1,
           f"shot={shot} runs={runs7[:1]}")

        # 8) 执行上限：三层空 repeat 50×50×50 在 500 次后失败
        limit = [marker("repeat", 50), marker("repeat", 50), marker("repeat", 50),
                 marker("endRepeat"), marker("endRepeat"), marker("endRepeat")]
        replace(limit)
        reset_page(index, base)
        run8 = call("POST", "/workflow/run", {"name": NAME}, timeout=60)
        failed8 = next((r for r in (run8.get("results") or []) if not r.get("ok")), {})
        ok("执行上限 500 触发失败而不是挂死",
           run8.get("ok") is False and "execution limit" in str(failed8.get("message")).lower()
           and len(run8.get("results") or []) <= 500,
           f"failed={failed8} n={len(run8.get('results') or [])}")

        # 9) 非法整份编辑被拒且文档不变
        valid = [marker("repeat", 2), click("#inc"), marker("endRepeat")]
        replace(valid)
        before = steps_of()
        bad_unbalanced = replace([cond("Welcome"), click("#inc")])
        bad_dup_else = replace([cond("Welcome"), marker("else"), marker("else"), marker("endIf")])
        bad_assertion = replace([{"kind": "if", "selectors": [], "sensitive": False},
                                 marker("endIf")])
        bad_count = replace([marker("repeat", 0), click("#inc"), marker("endRepeat")])
        bad_count2 = replace([marker("repeat", 51), click("#inc"), marker("endRepeat")])
        bad_insert = edit({"op": "insert", "index": 0, "kind": "repeat", "repeatCount": 99})
        after = steps_of()
        ok("非法控制流编辑被拒（不配对/重复 else/缺断言/次数越界）",
           all("error" in r for r in [bad_unbalanced, bad_dup_else, bad_assertion,
                                      bad_count, bad_count2, bad_insert])
           and "assertion" in str(bad_assertion.get("error")).lower()
           and "repeat count" in str(bad_count.get("error")).lower()
           and "repeat count" in str(bad_count2.get("error")).lower()
           and before == after,
           f"{bad_unbalanced} {bad_dup_else} {bad_assertion} {bad_count} {bad_count2} {bad_insert}")

        # 10) 摘要读出 repeatCount / if / endIf
        replace([cond("Welcome"), click("#inc"), marker("else"), click("#more"),
                 marker("endIf"), marker("repeat", 4), click("#inc"), marker("endRepeat")])
        summary_steps = steps_of()
        kinds = [s.get("kind") for s in summary_steps]
        repeats = [s.get("repeatCount") for s in summary_steps if s.get("kind") == "repeat"]
        ok("桥摘要包含控制流 kind 与 repeatCount",
           kinds == ["if", "click", "else", "click", "endIf", "repeat", "click", "endRepeat"]
           and repeats == [4], (kinds, repeats))

        # 11) 重启后块结构保留，仍可回放
        relaunch(data_dir)
        state_after = call("GET", "/state")
        idx_after = state_after.get("selected", 0)
        call("POST", "/navigate", {"url": base, "index": idx_after})
        time.sleep(0.9)
        persisted = steps_of()
        persisted_kinds = [s.get("kind") for s in persisted]
        persisted_repeat = [s.get("repeatCount") for s in persisted if s.get("kind") == "repeat"]
        run9 = call("POST", "/workflow/run", {"name": NAME}, timeout=90)
        ok("重启后保留块结构且仍可回放",
           persisted_kinds == ["if", "click", "else", "click", "endIf", "repeat", "click", "endRepeat"]
           and persisted_repeat == [4] and run9.get("ok") is True,
           f"kinds={persisted_kinds} repeat={persisted_repeat} run={run9.get('ok')}")
        index = idx_after

        # 12) offscreen 回放同样支持控制流
        replace([marker("repeat", 2), click("#inc"), marker("endRepeat"), assertion("#count")])
        reset_page(index, base)
        off = call("POST", "/workflow/run-offscreen", {"name": NAME}, timeout=90)
        off_results = off.get("steps") or []
        ok("run-offscreen 支持循环与断言",
           off.get("ok") is True and [r.get("kind") for r in off_results] == ["click", "click", "assert"],
           off)

        # 13) workflowedit 快照夹具带嵌套块
        shot = call("GET", "/panel/snapshot?name=workflowedit", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("workflowedit 快照（带 if/else/repeat 块）拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and (shot.get("steps") or 0) >= 10,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        try:
            if workflow_id:
                call("POST", "/workflow/delete", {"id": workflow_id})
            call("POST", "/workflow/runs/clear", {})
        except Exception:
            pass
        server.shutdown()
    failed = [label for label, passed in checks if not passed]
    print(f"\n工作流控制流 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
