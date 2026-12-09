#!/usr/bin/env python3
"""页面监视 → Agent 动作 E2E（v0.9.6 件 ④-1）：首检只建基线；内容变化后
jobTemplate 起后台作业（不产生 Agent 回合）、prompt 只跑一回合、suggest 只出
建议；同内容/冷却内再变不重复触发；禁用后不触发。

前置：封闭实例（run-targeted 会带 --fresh 启动）。本脚本自起 127.0.0.1:8878
的 fixture（固定端口）与一个假 OpenAI 端点（随机端口）。
用法：python3 tests/pagewatch-action-e2e.py
（或 bash tests/run-targeted.sh pagewatch-action）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8878
checks = []
state = {"version": 0}


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=60) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def watch(name):
    rows = call("GET", "/watches").get("watches") or []
    return next((w for w in rows if w.get("name") == name), None)


def wait_watch(name, predicate, timeout=20.0):
    deadline = time.time() + timeout
    latest = None
    while time.time() < deadline:
        latest = watch(name)
        if latest is not None and predicate(latest):
            return latest
        time.sleep(0.25)
    return latest


def jobs(query):
    return call("GET", "/jobs?q=" + urllib.parse.quote(query)).get("jobs") or []


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/page"):
            body = ("<html><body><h1>Watch fixture</h1><p>version %d</p></body></html>"
                    % state["version"]).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/bump"):
            state["version"] += 1
            body = json.dumps({"version": state["version"]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(404)
        self.end_headers()

    def log_message(self, *args):
        pass


class FakeProvider:
    requests = 0
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            if length:
                self.rfile.read(length)
            with FakeProvider.lock:
                FakeProvider.requests += 1
            chunk = {"choices": [{"index": 0, "delta": {"role": "assistant",
                                                        "content": "ACTION DONE"}}]}
            usage = {"choices": [], "usage": {"prompt_tokens": 10,
                                              "completion_tokens": 5,
                                              "total_tokens": 15}}
            body = ("data: " + json.dumps(chunk) + "\n\n"
                    + "data: " + json.dumps(usage) + "\n\n"
                    + "data: [DONE]\n\n").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：页面监视动作 E2E 要起离屏检查与回合")
        return 2

    fixture = ThreadingHTTPServer(("127.0.0.1", PORT), Fixture)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    fake = ThreadingHTTPServer(("127.0.0.1", 0), FakeProvider.Handler)
    threading.Thread(target=fake.serve_forever, daemon=True).start()
    fake_port = fake.server_address[1]
    profile_id = None
    template_name = "watch-template-e2e"
    page = f"http://127.0.0.1:{PORT}/page"
    try:
        created = call("POST", "/ai/profiles", {
            "name": "watch-e2e",
            "endpoint": f"http://127.0.0.1:{fake_port}/v1/chat/completions",
            "model": "watch-test",
            "key": "watch-e2e-key-1234567890",
        })
        profile_id = created.get("id")
        ok("假档案已创建", created.get("ok") is True, created)
        call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/agent/new", {})

        saved = call("POST", "/jobs/templates", {
            "name": template_name,
            "tool": "python3",
            "args": ["-c", "print('watch-action-ok')"],
            "timeoutMinutes": 1,
        })
        ok("作业模板已保存", saved.get("ok") is True, saved)

        # 1) jobTemplate + run：变化 → 起后台作业，不产生 Agent 回合。
        added = call("POST", "/watches/add", {
            "name": "job-watch", "url": page, "minutes": 5,
            "actionKind": "jobTemplate", "actionValue": template_name,
            "actionMode": "run",
        })
        ok("作业监视已添加", added.get("ok") is True, added)
        call("POST", "/watches/check", {"name": "job-watch"})
        first = watch("job-watch")
        ok("首检只建基线", first and not first.get("actionCount")
           and not first.get("lastActionResult"), first)
        before_agent = FakeProvider.requests
        urllib.request.urlopen(f"http://127.0.0.1:{PORT}/bump", timeout=5).read()
        call("POST", "/watches/check", {"name": "job-watch"})
        fired = wait_watch("job-watch", lambda w: (w.get("lastActionResult") or "") != "")
        ok("作业动作已触发", fired and fired.get("actionCount") == 1, fired)
        deadline = time.time() + 20
        found = []
        while time.time() < deadline:
            found = [job for job in jobs(template_name)
                     if job.get("title") == template_name]
            if found:
                break
            time.sleep(0.3)
        ok("后台作业已创建", bool(found), jobs(template_name))
        ok("作业动作不产生 Agent 回合", FakeProvider.requests == before_agent,
           {"before": before_agent, "after": FakeProvider.requests})

        # 2) 冷却内再变不重复触发。
        urllib.request.urlopen(f"http://127.0.0.1:{PORT}/bump", timeout=5).read()
        call("POST", "/watches/check", {"name": "job-watch"})
        cooled = watch("job-watch")
        ok("冷却内不重复触发", cooled and cooled.get("actionCount") == 1, cooled)

        # 3) prompt + run：变化 → 恰好一回合，提示词含动作与 URL。
        call("POST", "/watches/add", {
            "name": "prompt-watch", "url": page, "minutes": 5,
            "actionKind": "prompt", "actionValue": "ACTION-E2E summarize",
            "actionMode": "run",
        })
        call("POST", "/watches/check", {"name": "prompt-watch"})
        before_agent = FakeProvider.requests
        urllib.request.urlopen(f"http://127.0.0.1:{PORT}/bump", timeout=5).read()
        call("POST", "/watches/check", {"name": "prompt-watch"})
        done = wait_watch("prompt-watch",
                          lambda w: (w.get("lastActionResult") or "").startswith("done"))
        ok("prompt 动作完成", done is not None, watch("prompt-watch"))
        messages = call("GET", "/agent/messages").get("messages") or []
        carried = [m for m in messages
                   if m.get("role") == "user" and "ACTION-E2E" in (m.get("content") or "")]
        ok("提示词带动作值", bool(carried), messages[-3:])
        ok("prompt 动作起了回合", FakeProvider.requests > before_agent,
           {"before": before_agent, "after": FakeProvider.requests})

        # 4) 未变化不触发：再查一次（无 bump）。
        count_before = (watch("prompt-watch") or {}).get("actionCount")
        call("POST", "/watches/check", {"name": "prompt-watch"})
        unchanged = watch("prompt-watch")
        ok("未变化不触发", unchanged and unchanged.get("actionCount") == count_before, unchanged)

        # 5) suggest：只出建议，不请求模型。
        call("POST", "/watches/add", {
            "name": "suggest-watch", "url": page, "minutes": 5,
            "actionKind": "prompt", "actionValue": "SUGGEST-E2E",
            "actionMode": "suggest",
        })
        call("POST", "/watches/check", {"name": "suggest-watch"})
        before_agent = FakeProvider.requests
        urllib.request.urlopen(f"http://127.0.0.1:{PORT}/bump", timeout=5).read()
        call("POST", "/watches/check", {"name": "suggest-watch"})
        suggested = wait_watch("suggest-watch",
                               lambda w: (w.get("lastActionResult") or "") == "suggested")
        ok("suggest 只出建议", suggested is not None, watch("suggest-watch"))
        ok("suggest 不请求模型", FakeProvider.requests == before_agent,
           {"before": before_agent, "after": FakeProvider.requests})

        # 6) 禁用后检查直接跳过。
        call("POST", "/watches/enable", {"name": "prompt-watch", "enabled": False})
        count_before = (watch("prompt-watch") or {}).get("actionCount")
        urllib.request.urlopen(f"http://127.0.0.1:{PORT}/bump", timeout=5).read()
        disabled = call("POST", "/watches/check", {"name": "prompt-watch"})
        ok("禁用监视不检查", disabled.get("changed") is False, disabled)
        ok("禁用后不触发",
           (watch("prompt-watch") or {}).get("actionCount") == count_before,
           watch("prompt-watch"))
        call("POST", "/watches/enable", {"name": "prompt-watch", "enabled": True})
    finally:
        for name in ("job-watch", "prompt-watch", "suggest-watch"):
            try:
                call("POST", "/watches/remove", {"name": name})
            except Exception:
                pass
        try:
            call("POST", "/jobs/templates", {"action": "delete", "name": template_name})
        except Exception:
            pass
        if profile_id:
            try:
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        fixture.shutdown()
        fixture.server_close()
        fake.shutdown()
        fake.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\n页面监视动作 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
