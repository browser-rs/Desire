#!/usr/bin/env python3
"""定时任务用量账本与日预算 E2E（v0.9.1 件 2）。

假 OpenAI 端点固定返回 100/50 tokens → 任务 fire 一次后 run 记录带
prompt/completion/model，任务行 todayTokens=150；把日预算降到 100 后再 fire
→ 不再请求模型，记一条 skipped run，lastResult 说明原因。
前置：封闭实例（--data-dir）；脚本自起 8880 假端点并负责还原档案。
用法：python3 tests/task-spend-e2e.py（或 bash tests/run-targeted.sh task-spend）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
requests_seen = 0


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=40):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class FakeLLM(BaseHTTPRequestHandler):
    def do_POST(self):
        global requests_seen
        length = int(self.headers.get("Content-Length") or 0)
        payload = self.rfile.read(length) if length else b"{}"
        try:
            model = json.loads(payload).get("model") or "fake-spend"
        except Exception:
            model = "fake-spend"
        requests_seen += 1
        base = {"id": "chatcmpl-spend", "object": "chat.completion.chunk",
                "created": int(time.time()), "model": model}
        chunks = [
            dict(base, choices=[{"index": 0, "delta": {"role": "assistant", "content": "OK"},
                                 "finish_reason": None}]),
            dict(base, choices=[{"index": 0, "delta": {}, "finish_reason": "stop"}]),
            dict(base, choices=[], usage={"prompt_tokens": 100, "completion_tokens": 50,
                                          "total_tokens": 150}),
        ]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        for chunk in chunks:
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
        self.wfile.write(b"data: [DONE]\n\n")
        self.wfile.flush()
        self.close_connection = True

    def log_message(self, *args):
        pass


def runs_for(name):
    data = call("GET", "/agent/tasks")
    return [r for r in data.get("runs", []) if r.get("task") == name], data


def wait_run(name, statuses, timeout=90):
    deadline = time.time() + timeout
    while time.time() < deadline:
        runs, _ = runs_for(name)
        for run in runs:
            if run.get("status") in statuses:
                return run
        time.sleep(0.6)
    return None


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", 8880), FakeLLM)
    threading.Thread(target=server.serve_forever, daemon=True).start()

    suffix = pathlib.Path(instance_data_dir()).name[-6:].upper()
    name = f"SPEND-{suffix}-{uuid.uuid4().hex[:4]}"
    original = None
    try:
        profiles = call("GET", "/ai/profiles")
        target = next((p for p in profiles["profiles"] if p.get("active")), None)
        ok("有活动模型档案", target is not None)
        if target:
            original = dict(target)
            call("POST", "/ai/profiles", {
                "id": target["id"], "name": target["name"],
                "endpoint": "http://127.0.0.1:8880/v1/chat/completions",
                "model": "fake-spend", "models": target.get("models") or [],
                "headers": target.get("headers") or {},
                "apiFormat": target.get("apiFormat"),
                "key": "spend-e2e-key-1234567890",
            })

        created = call("POST", "/agent/tasks/create", {
            "name": name, "prompt": "Reply with OK.", "minutes": 60,
            "dailyTokenBudget": 10_000,
        })
        ok("任务创建", created.get("ok") is True, created)

        before_requests = requests_seen
        call("POST", "/agent/tasks/fire", {"name": name})
        run = wait_run(name, {"success", "failed"})
        ok("首跑结束", run is not None, run)
        if run:
            ok("run 记录 prompt tokens", run.get("promptTokens") == 100, run)
            ok("run 记录 completion tokens", run.get("completionTokens") == 50, run)
            ok("run 记录模型", run.get("model") == "fake-spend", run)
        ok("首跑确实请求了模型", requests_seen > before_requests, requests_seen)

        _, data = runs_for(name)
        row = next((t for t in data.get("tasks", []) if t.get("name") == name), None)
        ok("任务行今日用量", row is not None and row.get("todayTokens") == 150, row)
        ok("任务行 30 天用量", row is not None and row.get("monthTokens") == 150, row)
        ok("任务行预算可见", row is not None and row.get("dailyTokenBudget") == 10_000, row)

        lowered = call("POST", "/agent/tasks/budget", {"name": name, "tokens": 100})
        ok("日预算下调", lowered.get("ok") is True, lowered)
        requests_before_skip = requests_seen
        call("POST", "/agent/tasks/fire", {"name": name})
        skipped = wait_run(name, {"skipped"})
        ok("超预算跳过", skipped is not None, skipped)
        if skipped:
            ok("跳过状态", skipped.get("status") == "skipped", skipped)
        time.sleep(1.5)
        ok("跳过不再请求模型", requests_seen == requests_before_skip, requests_seen)
        _, data = runs_for(name)
        row = next((t for t in data.get("tasks", []) if t.get("name") == name), None)
        ok("任务行显示跳过", row is not None and "skipped" in (row.get("lastResult") or ""), row)
    finally:
        try:
            call("POST", "/agent/tasks/remove", {"name": name})
        except Exception:
            pass
        if original:
            try:
                call("POST", "/ai/profiles", {
                    "id": original["id"], "name": original["name"],
                    "endpoint": original["endpoint"], "model": original["model"],
                    "models": original.get("models") or [],
                    "headers": original.get("headers") or {},
                    "apiFormat": original.get("apiFormat"),
                })
            except Exception:
                pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\n定时任务用量/预算 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
