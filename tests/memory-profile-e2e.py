#!/usr/bin/env python3
"""Agent 记忆按浏览器档案隔离 E2E（v0.9.7 件 ②-1）：Work 档案里 remember 的事实
只在 Work 可 recall；切回 Default 查不到；切回 Work 又能查到。附站点记忆开关。

前置：封闭实例（run-targeted --fresh）。不需要假模型（走工具链 remember/
recallMemory，不产生模型回合）。
用法：python3 tests/memory-profile-e2e.py
（或 bash tests/run-targeted.sh memory-profile）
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
TAG = f"PROFILE-WORK-{int(time.time())}"


class FakeProvider:
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            if length:
                self.rfile.read(length)
            chunks = [
                {"choices": [{"index": 0, "delta": {"role": "assistant",
                                                    "content": "OK"}}]},
                {"choices": [], "usage": {"prompt_tokens": 10,
                                          "completion_tokens": 5,
                                          "total_tokens": 15}},
            ]
            body = b""
            for chunk in chunks:
                body += ("data: " + json.dumps(chunk) + "\n\n").encode()
            body += b"data: [DONE]\n\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass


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


def tool(step):
    return call("POST", "/diag/tool-chain", {"steps": [step]})


def profile_id(name):
    rows = call("GET", "/profiles").get("profiles") or []
    return next((p.get("id") for p in rows if p.get("name") == name), None)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    work = f"memory-work-{int(time.time())}"
    fake_server = None
    ai_profile = None
    try:
        fake_server = ThreadingHTTPServer(("127.0.0.1", 0), FakeProvider.Handler)
        threading.Thread(target=fake_server.serve_forever, daemon=True).start()
        fake_port = fake_server.server_address[1]
        created_ai = call("POST", "/ai/profiles", {
            "name": "memory-e2e",
            "endpoint": f"http://127.0.0.1:{fake_port}/v1/chat/completions",
            "model": "memory-e2e",
            "key": "memory-e2e-key-1234567890",
        })
        ai_profile = created_ai.get("id")
        ok("假模型档案已创建", bool(ai_profile), created_ai)
        call("POST", "/ai/profiles/activate", {"id": ai_profile})
        added = call("POST", "/profiles/add", {"name": work})
        work_id = added.get("id") or profile_id(work)
        ok("测试档案已创建", bool(work_id), added)
        ok("切到测试档案", call("POST", "/profiles/active", {"name": work}).get("ok") is True)
        call("POST", "/agent/new", {})

        saved = tool({"tool": "remember",
                      "args": {"fact": f"{TAG} fact", "category": "fact"}})
        ok("Work 档案写入记忆", saved.get("ok") is True
           and "Remembered" in (saved.get("text") or ""), saved)

        work_recall = tool({"tool": "recallMemory", "args": {"query": TAG}})
        ok("Work 档案可 recall",
           "Memory recall" in (work_recall.get("text") or "")
             and TAG in (work_recall.get("text") or ""), work_recall)

        facts = call("GET", "/memory").get("facts") or []
        work_facts = [f for f in facts if TAG in (f.get("content") or "")]
        ok("记忆带 Work 档案 id",
           bool(work_facts) and all(f.get("profileID") == work_id for f in work_facts),
           work_facts)

        call("POST", "/agent/new", {})
        call("POST", "/agent/send", {"text": "hello work profile"})
        wait_idle()
        conversations = call("GET", "/conversations").get("conversations") or []
        work_convs = [c for c in conversations
                      if c.get("profileID") == work_id]
        ok("Work 会话带 Work 档案 id", bool(work_convs), conversations[:3])
        created_ids = [f["id"] for f in work_facts]

        ok("切回 Default", call("POST", "/profiles/active", {"name": ""}).get("ok") is True)
        call("POST", "/agent/new", {})
        default_recall = tool({"tool": "recallMemory", "args": {"query": TAG}})
        ok("Default 查不到 Work 记忆",
           "Memory recall" not in (default_recall.get("text") or ""), default_recall)

        default_fact = f"DEFAULT-{TAG} fact"
        saved_default = tool({"tool": "remember",
                              "args": {"fact": default_fact, "category": "fact"}})
        ok("Default 可写自己的记忆",
           "Remembered" in (saved_default.get("text") or ""), saved_default)
        default_recall2 = tool({"tool": "recallMemory", "args": {"query": default_fact}})
        ok("Default 可 recall 自己的记忆",
           "Memory recall" in (default_recall2.get("text") or "")
             and default_fact in (default_recall2.get("text") or ""), default_recall2)

        call("POST", "/agent/new", {})
        call("POST", "/agent/send", {"text": "hello default profile"})
        wait_idle()
        conversations = call("GET", "/conversations").get("conversations") or []
        latest = conversations[0] if conversations else {}
        ok("Default 会话带空档案 id", latest.get("profileID") == "", latest)

        ok("切回 Work", call("POST", "/profiles/active", {"name": work}).get("ok") is True)
        call("POST", "/agent/new", {})
        work_recall2 = tool({"tool": "recallMemory", "args": {"query": TAG}})
        ok("Work 仍能 recall 自己的记忆",
           "Memory recall" in (work_recall2.get("text") or "")
             and TAG in (work_recall2.get("text") or ""), work_recall2)
        ok("Work 查不到 Default 记忆",
           default_fact not in (work_recall2.get("text") or ""), work_recall2)

        site_fact = f"SITE-SECRET-{int(time.time())} scoped fact"
        call("POST", "/memory/site", {"host": "example.com", "disabled": False})
        tool({"tool": "remember", "args": {"fact": site_fact, "scope": "example.com"}})
        site_recall = tool({"tool": "recallMemory", "args": {"query": site_fact}})
        ok("站点记忆开启时可 recall",
           site_fact in (site_recall.get("text") or ""), site_recall)

        site = call("POST", "/memory/site", {"host": "example.com", "disabled": True})
        ok("站点记忆可关闭", site.get("disabled") is True, site)
        ok("站点记忆可回读",
           call("GET", "/memory/site?host=example.com").get("disabled") is True)
        off_recall = tool({"tool": "recallMemory", "args": {"query": site_fact}})
        ok("站点记忆关闭后不 recall",
           site_fact not in (off_recall.get("text") or ""), off_recall)
        ok("站点记忆可恢复",
           call("POST", "/memory/site", {"host": "example.com", "disabled": False})
           .get("disabled") is False)
    finally:
        if ai_profile:
            try:
                call("POST", "/ai/profiles/delete", {"id": ai_profile})
            except Exception:
                pass
        if fake_server:
            fake_server.shutdown()
            fake_server.server_close()
        try:
            call("POST", "/profiles/active", {"name": ""})
            call("POST", "/profiles/remove", {"name": work})
        except Exception:
            pass
        try:
            for fact_id in locals().get("created_ids", []):
                call("POST", "/memory/facts/delete", {"id": fact_id})
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\n记忆档案 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
