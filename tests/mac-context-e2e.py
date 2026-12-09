#!/usr/bin/env python3
"""Mac 系统上下文 E2E（v0.9.8 件 ②-1）。

用桥 seed 一份假 snapshot，验证：关闭时不注入 `<system_context>`；开启并 seed 后
假模型请求里带笔记摘要；再关闭后不再注入。Mail 默认关闭由 `/context/system`
配置回显断言。不启动 Mail/Notes，不触发 TCC。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/mac-context-e2e.py
（或 bash tests/run-targeted.sh mac-context）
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
requests_seen = []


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


def wait_idle(timeout=30.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if not call("GET", "/agent/messages").get("busy"):
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


def system_prompts():
    prompts = []
    for payload in requests_seen:
        messages = payload.get("messages") or []
        if messages and messages[0].get("role") == "system":
            prompts.append(messages[0].get("content") or "")
    return prompts


class FakeProvider:
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            try:
                payload = json.loads(raw.decode())
            except Exception:
                payload = {}
            requests_seen.append(payload)
            body = b"data: " + json.dumps({
                "choices": [{"index": 0, "delta": {"role": "assistant", "content": "OK"}}],
                "usage": {"prompt_tokens": 20, "completion_tokens": 2, "total_tokens": 22},
            }).encode() + b"\n\ndata: [DONE]\n\n"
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
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fake_server = None
    profile_id = None
    try:
        initial = call("GET", "/context/system")
        ok("Mac Context 默认关闭", initial.get("enabled") is False, initial)
        ok("Mail 默认关闭", (initial.get("sources") or {}).get("mail") is False, initial)

        fake_server = ThreadingHTTPServer(("127.0.0.1", 0), FakeProvider.Handler)
        threading.Thread(target=fake_server.serve_forever, daemon=True).start()
        created = call("POST", "/ai/profiles", {
            "name": "mac-context-e2e",
            "endpoint": f"http://127.0.0.1:{fake_server.server_address[1]}/v1/chat/completions",
            "model": "mac-context-e2e",
            "key": "mac-context-key-1234567890",
        })
        profile_id = created.get("id")
        call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/agent/new", {})

        requests_seen.clear()
        call("POST", "/agent/send", {"text": "hello without context"})
        wait_idle()
        ok("关闭时请求不含 system_context",
           all("<system_context>" not in p for p in system_prompts()), system_prompts()[:1])

        call("POST", "/context/system/config", {
            "enabled": True, "calendar": False, "reminders": False,
            "notes": False, "mail": False,
        })
        seeded = call("POST", "/context/system/seed", {
            "snapshot": {
                "capturedAt": 0,
                "notes": [{"title": "MACCTX-SECRET", "folder": "Work",
                           "excerpt": "context pack fixture"}],
                "reminders": [{"title": "MACCTX-REMINDER"}],
            },
        })
        ok("seed 快照可回读",
           "MACCTX-SECRET" in json.dumps(seeded.get("snapshot") or {}), seeded)

        requests_seen.clear()
        call("POST", "/agent/send", {"text": "hello with context"})
        wait_idle()
        prompts = system_prompts()
        ok("开启后请求含 system_context",
           any("<system_context>" in p for p in prompts), prompts[:1])
        ok("上下文包含笔记与提醒",
           any("MACCTX-SECRET" in p and "MACCTX-REMINDER" in p for p in prompts), prompts[:2])

        call("POST", "/context/system/config", {"enabled": False})
        requests_seen.clear()
        call("POST", "/agent/send", {"text": "hello after disable"})
        wait_idle()
        ok("关闭后不再注入",
           all("<system_context>" not in p for p in system_prompts()), system_prompts()[:1])
    finally:
        if profile_id:
            try:
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        if fake_server:
            fake_server.shutdown()
            fake_server.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\nMac 上下文 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
