#!/usr/bin/env python3
"""Webhook 触发 E2E（v0.9.24 ④-1）：创建 webhook 任务 → 监听状态/URL →
POST 触发/节流/404/405/413 → 多任务 token 隔离 → 轮换 token → 停用后停听。

用法：python3 tests/webhook-trigger-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import http.client
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def post_url(url, body=None, proxy_free=True):
    data = json.dumps(body).encode() if body is not None else b""
    req = urllib.request.Request(url, data=data, method="POST",
                                 headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
        try:
            return exc.code, json.loads(raw or "{}")
        except Exception:
            return exc.code, {"raw": raw[:120]}


def wait_triggers(pred, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        payload = call("GET", "/agent/tasks/triggers")
        if pred(payload):
            return payload
        time.sleep(0.2)
    return call("GET", "/agent/tasks/triggers")


def trigger_row(payload, name):
    return next((r for r in payload.get("triggers") or [] if r.get("name") == name), None)


def main() -> int:
    guard_single_dev_instance()
    names = ["E92 webhook one", "E92 webhook two"]
    for n in names:
        call("POST", "/agent/tasks/remove", {"name": n})
    try:
        created = call("POST", "/agent/tasks/create", {
            "name": names[0], "prompt": "webhook task one",
            "hours": 24, "minutes": 0, "trigger": {"kind": "webhook"}})
        ok("创建 webhook 任务", created.get("ok") is True, created)
        state = wait_triggers(lambda p: (p.get("webhook") or {}).get("listening") is True)
        wh = state.get("webhook") or {}
        row1 = trigger_row(state, names[0]) or {}
        url1 = row1.get("webhookURL") or ""
        ok("监听器在 127.0.0.1 启动并给出 URL",
           wh.get("listening") is True and isinstance(wh.get("port"), int)
           and url1.startswith(f"http://127.0.0.1:{wh.get('port')}/hook/")
           and row1.get("kind") == "webhook" and row1.get("armed") is True,
           (wh, row1))
        status, body = post_url(url1, {"event": "ping", "n": 1})
        ok("POST 命中返回 200 fired", status == 200 and body.get("ok") is True and body.get("fired") is True,
           (status, body))
        triggered = wait_triggers(lambda p: isinstance((trigger_row(p, names[0]) or {}).get("lastTriggeredAt"), (int, float)))
        ok("任务 lastTriggeredAt 更新",
           isinstance((trigger_row(triggered, names[0]) or {}).get("lastTriggeredAt"), (int, float)),
           trigger_row(triggered, names[0]))
        status, body = post_url(url1, {"event": "second"})
        ok("节流窗内再次触发返回 429",
           status == 429 and body.get("reason") == "throttled", (status, body))
        bad = post_url(url1.replace("/hook/", "/hook/0"))
        ok("未知 token 返回 404", bad[0] == 404, bad)
        # GET 405
        parsed = urllib.parse.urlparse(url1)
        conn = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=10)
        conn.request("GET", parsed.path)
        resp = conn.getresponse()
        ok("GET 方法返回 405", resp.status == 405, resp.status)
        resp.read(); conn.close()
        # 413：只发头，Content-Length 超过 16KB
        conn = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=10)
        conn.putrequest("POST", parsed.path)
        conn.putheader("Content-Length", str(16384 + 1))
        conn.endheaders()
        resp = conn.getresponse()
        ok("超大请求体返回 413", resp.status == 413, resp.status)
        resp.read(); conn.close()
        # 第二个任务：token 隔离 + 轮换
        call("POST", "/agent/tasks/create", {
            "name": names[1], "prompt": "webhook task two",
            "hours": 24, "minutes": 0, "trigger": {"kind": "webhook"}})
        state = wait_triggers(lambda p: "webhookURL" in (trigger_row(p, names[1]) or {}))
        row2 = trigger_row(state, names[1]) or {}
        url2 = row2.get("webhookURL") or ""
        ok("第二任务独立 token", bool(url2) and url2 != url1, (url1, url2))
        rotated = call("POST", "/agent/tasks/webhook/rotate", {"name": names[1]})
        url2b = rotated.get("webhookURL") or ""
        ok("轮换 token 返回新 URL", rotated.get("ok") is True and bool(url2b) and url2b != url2,
           rotated)
        old = post_url(url2)
        ok("旧 token 轮换后 404", old[0] == 404, old)
        status, body = post_url(url2b, {"hello": "two"})
        ok("新 token 触发第二任务", status == 200 and body.get("fired") is True, (status, body))
        fired2 = wait_triggers(lambda p: isinstance((trigger_row(p, names[1]) or {}).get("lastTriggeredAt"), (int, float)))
        fired_row1 = trigger_row(fired2, names[0]) or {}
        ok("触发第二任务不误触第一任务",
           isinstance((trigger_row(fired2, names[1]) or {}).get("lastTriggeredAt"), (int, float))
           and isinstance(fired_row1.get("lastTriggeredAt"), (int, float)),
           (fired_row1, trigger_row(fired2, names[1])))
        # 删除两个任务 → 监听停止
        for n in names:
            call("POST", "/agent/tasks/remove", {"name": n})
        stopped = wait_triggers(lambda p: (p.get("webhook") or {}).get("listening") is False)
        ok("无 webhook 任务后停止监听",
           (stopped.get("webhook") or {}).get("listening") is False
           and not [r for r in stopped.get("triggers") or [] if r.get("kind") == "webhook"],
           stopped.get("webhook"))
    finally:
        for n in names:
            call("POST", "/agent/tasks/remove", {"name": n})
    failed = [label for label, good in checks if not good]
    print(f"\nwebhook 触发 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
