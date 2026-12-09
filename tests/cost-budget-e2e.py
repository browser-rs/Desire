#!/usr/bin/env python3
"""成本预算 E2E（v0.9.6 件 ②-1）：假端点 + 假单价产生真实成本，断言
80%/100% 各只提醒一次；开硬停后下一回合在发请求前被拒且可见；一次性放行只
放一回合；调大预算恢复；token 预算仍按步独立硬停。

前置：封闭实例（run-targeted 会带 --fresh 启动），实例内没有真实档案/Key。
用法：python3 tests/cost-budget-e2e.py
（或 bash tests/run-targeted.sh cost-budget）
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
checks = []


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


def wait_idle(timeout=40.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if not call("GET", "/agent/messages").get("busy"):
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


def last_assistant():
    messages = call("GET", "/agent/messages").get("messages") or []
    for message in reversed(messages):
        if message.get("role") == "assistant" and message.get("content"):
            return message.get("content") or ""
    return ""


def settle():
    """回合收尾还有标题/记忆的额外请求——等它们放完再计量。"""
    wait_idle()
    time.sleep(1.5)


class FakeProvider:
    requests = 0
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            try:
                payload = json.loads(raw.decode()) if raw else {}
            except Exception:
                payload = {}
            with FakeProvider.lock:
                FakeProvider.requests += 1
            messages = payload.get("messages") or []
            last_user = ""
            for message in reversed(messages):
                if message.get("role") == "user":
                    last_user = message.get("content") or ""
                    break
            has_tool_result = any(message.get("role") == "tool" for message in messages)
            if "COST-TOK" in str(last_user) and not has_tool_result:
                chunks = [{
                    "choices": [{
                        "index": 0,
                        "delta": {"role": "assistant", "tool_calls": [{
                            "index": 0, "id": "call_cost", "type": "function",
                            "function": {"name": "readTab", "arguments": "{}"},
                        }]},
                        "finish_reason": "tool_calls",
                    }],
                }]
            else:
                chunks = [{
                    "choices": [{"index": 0, "delta": {"role": "assistant",
                                                        "content": "COST OK"}}],
                }]
            chunks.append({"choices": [], "usage": {"prompt_tokens": 1000,
                                                     "completion_tokens": 1000,
                                                     "total_tokens": 2000}})
            body = b""
            for chunk in chunks:
                body += ("data: " + json.dumps(chunk) + "\n\n").encode()
            body += b"data: [DONE]\n\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass


def budget_snapshot():
    return call("GET", "/agent/cost-budget")


def set_budget(**kwargs):
    return call("POST", "/agent/cost-budget", kwargs)


def daily_alerts(snapshot):
    day_key = snapshot.get("dayKey") or ""
    return [a for a in (snapshot.get("alerts") or []) if a.startswith(f"daily-{day_key}.")]


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：成本预算 E2E 要起真实回合")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", 0), FakeProvider.Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    port = server.server_address[1]
    profile_id = None
    try:
        created = call("POST", "/ai/profiles", {
            "name": "cost-e2e",
            "endpoint": f"http://127.0.0.1:{port}/v1/chat/completions",
            "model": "cost-test",
            "key": "cost-e2e-key-1234567890",
        })
        profile_id = created.get("id")
        ok("假档案已创建", created.get("ok") is True and bool(profile_id), created)
        ok("假档案已激活",
           call("POST", "/ai/profiles/activate", {"id": profile_id}).get("ok") is True)
        ok("假单价已写入",
           call("POST", "/ai/prices", {
               "models": {"cost-test": {"input": 10, "output": 10}}}).get("ok") is True)
        call("POST", "/agent/new", {})
        set_budget(daily=10, monthly=0, enforce=False)

        # 1) 先产生真实成本（预算远高于花费，不触发提醒）。
        call("POST", "/agent/send", {"text": "COST-1"})
        settle()
        baseline = budget_snapshot()
        spent = (baseline.get("daily") or {}).get("spent") or 0
        ok("回合产生了成本", spent > 0, baseline)
        ok("高预算不提醒", daily_alerts(baseline) == [], baseline.get("alerts"))

        # 2) 把预算压到花费的 ~85% → 80% 档提醒恰好一次。
        set_budget(daily=spent / 0.85)
        check1 = call("POST", "/agent/cost-budget/check", {})
        ok("跨入 80% 提醒一次", (check1.get("daily") or {}).get("level") == "warn80"
           and daily_alerts(check1) == [f"daily-{check1.get('dayKey')}.80"], check1)
        check2 = call("POST", "/agent/cost-budget/check", {})
        ok("重复对账不重复提醒",
           daily_alerts(check2) == [f"daily-{check2.get('dayKey')}.80"], check2.get("alerts"))

        # 3) 压到花费以下 → 100% 提醒恰好一次。
        set_budget(daily=spent * 0.99)
        check3 = call("POST", "/agent/cost-budget/check", {})
        ok("到 100% 提醒一次", (check3.get("daily") or {}).get("level") == "reached"
           and daily_alerts(check3) == sorted([
               f"daily-{check3.get('dayKey')}.80",
               f"daily-{check3.get('dayKey')}.full",
           ]), check3)
        ok("默认不硬停", check3.get("blocked") is None, check3.get("blocked"))
        check4 = call("POST", "/agent/cost-budget/check", {})
        ok("100% 也不重复", len(daily_alerts(check4)) == 2, check4.get("alerts"))

        # 4) 开硬停：下一回合在发请求前被拒且提示可见。
        ok("硬停已开启", set_budget(enforce=True).get("enforce") is True)
        before = FakeProvider.requests
        call("POST", "/agent/send", {"text": "COST-2"})
        settle()
        blocked_text = last_assistant()
        ok("硬停回合没有发请求", FakeProvider.requests == before,
           {"before": before, "after": FakeProvider.requests})
        ok("硬停提示可见", "cost budget reached" in blocked_text.lower(), blocked_text)
        ok("快照显示被拦", (budget_snapshot().get("blocked") or {}).get("scope") == "daily",
           budget_snapshot().get("blocked"))

        # 5) 一次性放行只放一回合。
        ok("放行已挂起",
           call("POST", "/agent/cost-budget/override", {}).get("ok") is True)
        before = FakeProvider.requests
        call("POST", "/agent/send", {"text": "COST-3"})
        settle()
        ok("放行回合确实请求了模型", FakeProvider.requests > before,
           {"before": before, "after": FakeProvider.requests})
        after_override = budget_snapshot()
        ok("放行只消费一次", after_override.get("overrideArmed") is False, after_override)
        ok("放行后仍显示到线",
           (after_override.get("blocked") or {}).get("scope") == "daily",
           after_override.get("blocked"))

        before = FakeProvider.requests
        call("POST", "/agent/send", {"text": "COST-4"})
        settle()
        ok("第二次硬停也没有发请求", FakeProvider.requests == before,
           {"before": before, "after": FakeProvider.requests})
        ok("第二次硬停提示可见",
           "cost budget reached" in last_assistant().lower(), last_assistant())

        # 6) 调大预算恢复。
        raised = set_budget(daily=10.0)
        ok("调大预算", abs((raised.get("dailyLimit") or 0) - 10.0) < 1e-9, raised)
        before = FakeProvider.requests
        call("POST", "/agent/send", {"text": "COST-5"})
        settle()
        ok("调大后放行", FakeProvider.requests > before
           and "cost budget reached" not in last_assistant().lower(),
           {"before": before, "after": FakeProvider.requests,
            "last": last_assistant()[:120]})
        ok("调大后不再被拦", budget_snapshot().get("blocked") is None,
           budget_snapshot().get("blocked"))
        ok("提醒仍只有两条",
           len(daily_alerts(budget_snapshot())) == 2, budget_snapshot().get("alerts"))

        # 7) token 预算仍独立：首步放行、第二步边界停住（需要工具调用才有第二步）。
        call("POST", "/agent/budget", {"tokens": 1})
        call("POST", "/agent/send", {"text": "COST-TOK"})
        settle()
        ok("token 预算仍生效",
           "会话预算" in last_assistant(), last_assistant())
    finally:
        if profile_id:
            try:
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        server.shutdown()
        server.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\n成本预算 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
