#!/usr/bin/env python3
"""Context Packs E2E（v0.9.8 件 ③-1）。

两个本地 fixture 标签捕获成包 → 自动附着 → 假模型请求体含 `<context_packs>` 与
两段正文；detach 后不再注入；定时任务带包运行时也注入。不碰用户真实资料。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/context-packs-e2e.py
（或 bash tests/run-targeted.sh context-packs）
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
TAG = f"CTXPACK-{int(time.time())}"

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>%s</title></head>
<body><h1>%s</h1><p>%s</p></body></html>"""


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
    return [
        payload["messages"][0].get("content") or ""
        for payload in requests_seen
        if (payload.get("messages") or []) and payload["messages"][0].get("role") == "system"
    ]


def all_message_text():
    return [
        message.get("content") or ""
        for payload in requests_seen
        for message in payload.get("messages") or []
    ]


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        marker = "ALPHA" if self.path.startswith("/alpha") else "BETA"
        body = (PAGE % (marker, marker, f"{TAG} {marker} text")).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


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
    fixture = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    fake = ThreadingHTTPServer(("127.0.0.1", 0), FakeProvider.Handler)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    threading.Thread(target=fake.serve_forever, daemon=True).start()
    profile_id = None
    task_name = None
    try:
        created = call("POST", "/ai/profiles", {
            "name": "context-pack-e2e",
            "endpoint": f"http://127.0.0.1:{fake.server_address[1]}/v1/chat/completions",
            "model": "context-pack-e2e",
            "key": "context-pack-key-1234567890",
        })
        profile_id = created.get("id")
        call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/agent/new", {})

        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{fixture.server_address[1]}/alpha"})

        # 背景标签在新建后可能还没完成加载；切到前台等 DOM 可读，再建第二个。
        def focus_page(needle, timeout=15.0):
            deadline = time.time() + timeout
            while time.time() < deadline:
                tabs = call("GET", "/state").get("tabs") or []
                for index, tab in enumerate(tabs):
                    if needle.lower() in (tab.get("url") or "").lower():
                        call("POST", "/switch-tab", {"index": index})
                        ready = call("POST", "/execute", {
                            "js": f"document.readyState === 'complete' && "
                                  f"document.body.innerText.includes('{needle.upper()}')"})
                        if ready.get("result") is True:
                            return True
                time.sleep(0.3)
            return False
        ok("alpha 页面就绪", focus_page("alpha"))
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{fixture.server_address[1]}/beta"})
        ok("beta 页面就绪", focus_page("beta"))

        captured = call("POST", "/context/packs/capture", {"name": TAG})
        pack_id = captured.get("id")
        ok("捕获当前标签为 Context Pack",
           captured.get("ok") is True and bool(pack_id) and (captured.get("items") or 0) >= 2,
           captured)
        listing = call("GET", "/context/packs")
        pack = next((p for p in listing.get("packs") or [] if p.get("id") == pack_id), None)
        joined = json.dumps(pack or {}, ensure_ascii=False)
        ok("包内含两页正文", "ALPHA" in joined and "BETA" in joined, joined[:400])
        ok("捕获后自动附着", pack_id in (listing.get("attached") or []), listing)

        requests_seen.clear()
        call("POST", "/agent/send", {"text": "hello with pack"})
        wait_idle()
        prompts = system_prompts()
        ok("请求含 context_packs",
           any("<context_packs>" in p for p in prompts), prompts[:1])
        ok("请求含两页摘要",
           any("ALPHA" in p and "BETA" in p for p in prompts), prompts[:2])

        call("POST", "/context/packs/attach", {"id": pack_id, "attached": False})
        requests_seen.clear()
        call("POST", "/agent/send", {"text": "hello without pack"})
        wait_idle()
        ok("detach 后不再注入",
           all("<context_packs>" not in p for p in system_prompts()), system_prompts()[:1])

        task_name = f"{TAG}-task"
        task = call("POST", "/agent/tasks/create", {
            "name": task_name, "prompt": "task with pack", "minutes": 60,
            "contextPackIDs": [pack_id],
        })
        ok("定时任务可带 Context Pack", task.get("ok") is True, task)
        requests_seen.clear()
        call("POST", "/agent/tasks/fire", {"name": task_name})
        wait_idle(45)
        ok("任务运行时注入 context_packs",
           any("<context_packs>" in text and "ALPHA" in text
               for text in all_message_text()),
           all_message_text()[:2])

        work = f"{TAG}-work"
        call("POST", "/profiles/add", {"name": work})
        call("POST", "/profiles/active", {"name": work})
        scoped = call("GET", "/context/packs")
        ok("切档案后包不可见",
           all(p.get("id") != pack_id for p in scoped.get("packs") or []), scoped)
        call("POST", "/profiles/active", {"name": ""})
        call("POST", "/profiles/remove", {"name": work})
    finally:
        if task_name:
            try:
                call("POST", "/agent/tasks/remove", {"name": task_name})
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
    print(f"\nContext Packs E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
