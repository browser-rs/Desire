#!/usr/bin/env python3
r"""工作流事件触发 + 定时作业链 E2E（v0.9.22 ③-2 / ④-1）。

③-2：录一段"点按钮 → 跳 /hit"的工作流 → 排程时挂 deeplink 触发器 → 断言任务行带
trigger、强制触发后 offscreen 回放真的请求了 /hit。
④-1：存一条两步命令链模板 → 建任务绑 jobTemplate → 强制触发 → /jobs/chains 出现
两步都 done 的链（此前这里只跑第一步的命令）。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/job-triggers-e2e.py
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
HITS = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>wftrig</title></head><body>
<button id="go" onclick="location.href='/hit'">go</button>
<div id="where">wf</div>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/hit":
            HITS.append(time.time())
            body = "<!doctype html><title>hit</title>hit"
        else:
            body = PAGE
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


SKIPPED = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def skip(label, why):
    SKIPPED.append((label, why))
    print(f"－ {label} —— {why}（不计失败，也不代表通过）")


def screen_locked():
    try:
        return (call("GET", "/state", timeout=5).get("focus") or {}).get("from") == "com.apple.loginwindow"
    except Exception:
        return True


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


def tasks():
    return call("GET", "/agent/tasks").get("tasks") or []


def task_row(name):
    return next((t for t in tasks() if (t.get("name") or "").lower() == name.lower()), None)


def wait_until(fn, timeout=25):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(0.5)
    return False


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    stamp = str(int(time.time()))
    wf_name = f"wftrig-{stamp}"
    chain_name = f"chain-e2e-{stamp}"
    task_name = f"chain-task-{stamp}"
    wf_task = None
    chain_task = None
    try:
        # ---------------- ③-2：录制 + 排程带 trigger ----------------
        call("POST", "/new-tab", {"url": f"{base}/wf"})
        time.sleep(1.6)
        index = call("GET", "/state").get("selected", 0)
        call("POST", "/workflow/start", {})
        time.sleep(0.5)
        execute("document.getElementById('go').click(); 'ok'", index)
        time.sleep(0.8)
        call("POST", "/workflow/stop", {"name": wf_name})
        scheduled = call("POST", "/workflow/schedule", {
            "name": wf_name, "everyMinutes": 60,
            "trigger": {"kind": "deeplink", "value": f"wftrig-{stamp}", "minIntervalSeconds": 0},
        })
        ok("工作流排程接受 deeplink 触发器", scheduled.get("ok") is True
           and (scheduled.get("trigger") or {}).get("kind") == "deeplink", scheduled)
        wf_task = task_row(wf_name)
        ok("任务行带 trigger 配置",
           wf_task is not None
           and (wf_task.get("trigger") or {}).get("kind") == "deeplink", wf_task)
        hits_before = len(HITS)
        fired = call("POST", "/agent/tasks/trigger", {"name": wf_name, "force": True})
        ok("强制触发工作流任务", fired.get("fired") is True, fired)
        if screen_locked():
            skip("触发后 offscreen 回放真的点到了 /hit", "锁屏：定时投递被 SessionGuard 挂起")
        else:
            played = wait_until(lambda: len(HITS) > hits_before, timeout=25)
            ok("触发后 offscreen 回放真的点到了 /hit", played,
               f"hits={len(HITS)} lastResult={(task_row(wf_name) or {}).get('lastResult')}")

        # ---------------- ④-1：两步链模板 → 任务 → 强制触发 ----------------
        saved = call("POST", "/jobs/templates", {
            "action": "save", "name": chain_name,
            "steps": [
                {"kind": "command", "params": {"tool": "python3", "args": "[\"-c\",\"print('s1')\"]"}},
                {"kind": "command", "params": {"tool": "python3", "args": "[\"-c\",\"print('s2')\"]"}},
            ],
        })
        ok("两步链模板保存成功", saved.get("ok") is True, saved)
        notify_saved = call("POST", "/jobs/templates", {
            "action": "save", "name": f"chain-notify-{stamp}",
            "steps": [
                {"kind": "command", "params": {"tool": "python3", "args": "[\"-c\",\"print('n1')\"]"}},
                {"kind": "notify", "params": {"title": "Chain done", "body": "step 1 finished"}},
            ],
        })
        ok("command → notify 链模板保存成功", notify_saved.get("ok") is True, notify_saved)
        bad_prompt = call("POST", "/jobs/templates", {
            "action": "save", "name": f"chain-bad-{stamp}",
            "steps": [{"kind": "prompt", "params": {}}],
        })
        ok("prompt 步缺 prompt 被拒", bool(bad_prompt.get("error")), bad_prompt)

        # ④-2：直接跑 command → notify 链（不经过调度器的锁屏守卫）——验证新步骤类型。
        ran = call("POST", "/jobs/templates", {"action": "run", "name": f"chain-notify-{stamp}"})
        ok("直接启动 notify 链", ran.get("ok") is True, ran)

        def notify_chain_done():
            chains = call("GET", "/jobs/chains").get("chains") or []
            run = next((c for c in chains if c.get("name") == f"chain-notify-{stamp}"), None)
            if run is None:
                return False
            states = [s.get("status") for s in (run.get("steps") or [])]
            return run.get("state") == "finished" and states == ["done", "done"]

        ok("notify 链两步都完成", wait_until(notify_chain_done, timeout=30),
           json.dumps((call("GET", "/jobs/chains").get("chains") or [])[:2], ensure_ascii=False)[:300])
        created = call("POST", "/agent/tasks/create", {
            "name": task_name, "prompt": "", "minutes": 60, "jobTemplate": chain_name,
        })
        chain_task = task_row(task_name)
        ok("任务绑定链模板", created.get("ok") is not False
           and chain_task is not None and chain_task.get("jobTemplate") == chain_name,
           (created, chain_task))
        fired = call("POST", "/agent/tasks/trigger", {"name": task_name, "force": True})
        ok("强制触发链任务", fired.get("fired") is True, fired)

        def chain_done():
            chains = call("GET", "/jobs/chains").get("chains") or []
            run = next((c for c in chains
                        if any(step.get("title", "").startswith(chain_name)
                               or chain_name in (step.get("title") or "")
                               for step in (c.get("steps") or []))
                        or chain_name in (c.get("name") or "")), None)
            if run is None:
                return False
            states = [s.get("status") for s in (run.get("steps") or [])]
            return run.get("state") == "finished" and len(states) == 2 and all(s == "done" for s in states)

        if screen_locked():
            skip("链跑完两步（不是只跑第一步）", "锁屏：定时投递被 SessionGuard 挂起")
        else:
            ok("链跑完两步（不是只跑第一步）", wait_until(chain_done, timeout=40),
               f"lastResult={(task_row(task_name) or {}).get('lastResult')} chains="
               + json.dumps((call("GET", "/jobs/chains").get("chains") or [])[:2], ensure_ascii=False)[:300])
    finally:
        for name in (task_name, wf_name):
            try:
                call("POST", "/agent/tasks/remove", {"name": name})
            except Exception:
                pass
        for name in (chain_name, f"chain-notify-{stamp}", f"chain-bad-{stamp}"):
            try:
                call("POST", "/jobs/templates", {"action": "remove", "name": name})
            except Exception:
                pass
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n工作流触发 + 作业链 E2E：{len(checks) - len(failed)}/{len(checks)} 通过"
          + (f"，跳过 {len(SKIPPED)} 项" if SKIPPED else ""))
    for label in failed:
        print("  -", label)
    if failed:
        return 1
    return 3 if SKIPPED else 0


if __name__ == "__main__":
    sys.exit(main())
