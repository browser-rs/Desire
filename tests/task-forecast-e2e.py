#!/usr/bin/env python3
"""定时任务成本预报 E2E（v0.9.10 ④-1）。

假模型跑一次定时任务 → `/agent/tasks/forecast` 用该 run 的 token 产出
中位数/美元/今日剩余预算；`/agent/tasks` 行内也带同一组字段。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/task-forecast-e2e.py
（或 bash tests/run-targeted.sh task-forecast）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
TAG = f"forecast-{int(time.time())}"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=45):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.5)
    return None


def active_profile():
    data = call("GET", "/ai/profiles")
    active = data.get("active")
    return next((p for p in data.get("profiles") or []
                 if p.get("id") == active or p.get("active")), None)


class FakeProvider:
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            if length:
                self.rfile.read(length)
            body = b"data: " + json.dumps({
                "choices": [{"index": 0, "delta": {"role": "assistant", "content": "OK"}}],
                "usage": {"prompt_tokens": 120, "completion_tokens": 5,
                          "total_tokens": 125},
            }).encode() + b"\n\ndata: [DONE]\n\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    original = active_profile()
    original_id = (original or {}).get("id")
    server = ThreadingHTTPServer(("127.0.0.1", 0), FakeProvider.Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    profile_id = None
    task_name = TAG
    model = f"{TAG}-model"
    try:
        created = call("POST", "/ai/profiles", {
            "name": TAG,
            "endpoint": f"http://127.0.0.1:{server.server_address[1]}/v1/chat/completions",
            "model": model,
            "key": "forecast-e2e-key-1234567890",
        })
        profile_id = created.get("id")
        call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/ai/prices", {"models": {model: {"input": 1, "output": 2}}})
        call("POST", "/agent/new", {})

        task = call("POST", "/agent/tasks/create", {
            "name": task_name,
            "prompt": "Reply with OK only.",
            "minutes": 60,
            "dailyTokenBudget": 500_000,
        })
        ok("任务已创建", task.get("ok") is True, task)
        fired = call("POST", "/agent/tasks/fire", {"name": task_name})
        ok("任务已触发", fired.get("ok") is not False, fired)

        def run_ready():
            rows = call("GET", "/agent/tasks")
            for row in rows.get("tasks") or []:
                if row.get("name") != task_name:
                    continue
                if (row.get("monthRuns") or 0) > 0 and (row.get("monthTokens") or 0) > 0:
                    return row
            return None
        row = wait_until(run_ready, 60)
        ok("任务运行记录含 token", row is not None, row)
        if row is None:
            raise SystemExit(1)

        forecast = call("POST", "/agent/tasks/forecast", {"name": task_name})
        ok("预报可用且有样本", forecast.get("ok") is True
           and forecast.get("available") is True
           and (forecast.get("samples") or 0) >= 1, forecast)
        ok("预报 token/美元为正",
           (forecast.get("medianTokens") or 0) > 0
           and forecast.get("estimatedUSDPerRun") is not None
           and float(forecast.get("estimatedUSDPerRun") or 0) > 0, forecast)
        today = forecast.get("todayTokens") or 0
        ok("预算剩余与今日用量一致",
           forecast.get("dailyBudget") == 500_000
           and forecast.get("remainingTokens") == 500_000 - today
           and forecast.get("willExceedDailyBudget") is False, forecast)
        ok("任务行内也带预报字段",
           (row.get("medianTokens") or 0) > 0
           and row.get("forecastSamples", row.get("samples")) is not None, row)
    finally:
        try:
            call("POST", "/agent/tasks/remove", {"name": task_name})
        except Exception:
            pass
        if original_id:
            try:
                call("POST", "/ai/profiles/activate", {"id": original_id})
            except Exception:
                pass
        if profile_id:
            try:
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        try:
            call("POST", "/ai/prices", {"remove": [model]})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\n定时任务成本预报 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
