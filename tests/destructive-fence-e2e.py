#!/usr/bin/env python3
"""破坏性动作围栏 E2E（v0.9.17 ③-2）。

覆盖：
  1) 完全访问下点 Delete 仍强制审批（普通 click 本应静默）；
  2) 审批卡 actionNotes 带命中词；允许后点击真的执行；
  3) 同一个 Delete 第二次点击仍再次审批（不提供 Always Allow）；
  4) 拒绝后页面未变；
  5) View more 等放行词不弹审批；
  6) 动作账本记录 allowed/denied。

用法：python3 tests/destructive-fence-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import http.server
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PAGE_PORT = 18883
MODEL_PORT = 8912
checks = []
state = {"tag": "", "selector": "", "tool_sent": False}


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


def sse(handler, events):
    body = "".join("data: " + json.dumps(e) + "\n\n" for e in events).encode()
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)


class FakeModel(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length)
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            payload = {}
        blob = json.dumps(payload, ensure_ascii=False)
        if state["tag"] and state["tag"] in blob and not state["tool_sent"]:
            state["tool_sent"] = True
            sse(self, [
                {"id": "x", "model": "fake-fence",
                 "choices": [{"index": 0,
                              "delta": {"role": "assistant",
                                        "tool_calls": [{
                                            "index": 0, "id": "call_fence",
                                            "type": "function",
                                            "function": {
                                                "name": "click",
                                                "arguments": json.dumps(
                                                    {"selector": state["selector"]}),
                                            }}]},
                              "finish_reason": "tool_calls"}]},
                {"id": "x", "model": "fake-fence", "choices": [],
                 "usage": {"prompt_tokens": 110, "completion_tokens": 8}},
            ])
            return
        sse(self, [
            {"id": "x", "model": "fake-fence",
             "choices": [{"index": 0,
                          "delta": {"role": "assistant",
                                    "content": "DESTRUCTIVE-FENCE-DONE"}}]},
            {"id": "x", "model": "fake-fence", "choices": [],
             "usage": {"prompt_tokens": 140, "completion_tokens": 6}},
        ])


class Fixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        html = """<html><head><meta charset="utf-8"><title>Fence Fixture</title></head>
<body>
<div id="status">none</div>
<button id="delete" onclick="document.getElementById('status').textContent='deleted'">Delete</button>
<button id="publish" onclick="document.getElementById('status').textContent='published'">Publish</button>
<button id="more" onclick="document.getElementById('status').textContent='more'">View more</button>
</body></html>"""
        body = html.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def wait_turn(tag, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        body = call("GET", "/agent/messages")
        if not body.get("busy"):
            texts = [m.get("content") or "" for m in body.get("messages") or []]
            if any(tag in t for t in texts) and any("DESTRUCTIVE-FENCE-DONE" in t for t in texts):
                return True
        time.sleep(0.25)
    return False


def wait_approval(timeout=30):
    deadline = time.time() + timeout
    while time.time() < deadline:
        body = call("GET", "/agent/approvals")
        if body.get("pending"):
            return body
        time.sleep(0.2)
    return {}


def send(tag, selector):
    state["tag"] = tag
    state["selector"] = selector
    state["tool_sent"] = False
    call("POST", "/agent/send", {"text": tag})


def status_text():
    result = call("POST", "/execute", {
        "js": "document.getElementById('status').textContent"})
    return result.get("result") or ""


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-destructive-fence-"))
    fixture = http.server.ThreadingHTTPServer(("127.0.0.1", PAGE_PORT), Fixture)
    model = http.server.ThreadingHTTPServer(("127.0.0.1", MODEL_PORT), FakeModel)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    threading.Thread(target=model.serve_forever, daemon=True).start()

    original_profile = call("GET", "/ai/profiles").get("active")
    profile_id = None
    conversations = []
    tag_base = f"fence-{int(time.time()) % 1000000}"
    try:
        call("POST", "/agent/send", {"text": "/access full"})
        created = call("POST", "/ai/profiles", {
            "name": f"fence-{tag_base}",
            "endpoint": f"http://127.0.0.1:{MODEL_PORT}/v1/chat/completions",
            "model": "fake-fence",
            "key": "fence-key-1234567890",
            "apiFormat": "openai",
        })
        profile_id = created.get("id")
        ok("临时模型档案创建", bool(profile_id), str(created))
        if profile_id:
            call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/agent/new", {})
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PAGE_PORT}/fence.html"})
        deadline = time.time() + 12
        while time.time() < deadline:
            try:
                ready = call("POST", "/execute", {
                    "js": "document.readyState + '|' + location.href"})
                if "complete|" in (ready.get("result") or ""):
                    break
            except Exception:
                pass
            time.sleep(0.4)

        # 1. Delete 在完全访问下仍弹审批
        send(f"{tag_base}-delete", "#delete")
        pending = wait_approval()
        notes = pending.get("actionNotes") or []
        ok("Delete 在完全访问下仍强制审批",
           pending.get("tool") == "click", str(pending)[:300])
        ok("审批卡带破坏性提示（actionNotes）",
           any("delete" in note.lower() or "Destructive" in note for note in notes),
           str(notes))
        resolved = call("POST", "/agent/approvals/resolve", {"decision": "allowOnce"})
        ok("允许被接受", resolved.get("ok") is True, str(resolved)[:200])
        ok("允许后点击执行", wait_turn(f"{tag_base}-delete") and status_text() == "deleted",
           status_text())

        # 2. 第二次 Delete 仍再弹（不提供 Always Allow）
        send(f"{tag_base}-twice", "#delete")
        pending2 = wait_approval()
        ok("第二次 Delete 仍再次审批", pending2.get("tool") == "click", str(pending2)[:300])
        call("POST", "/agent/approvals/resolve", {"decision": "deny"})
        ok("拒绝后页面未变（仍是第一次的 deleted）",
           wait_turn(f"{tag_base}-twice") and status_text() == "deleted", status_text())

        # 3. 放行词 View more 不弹审批
        send(f"{tag_base}-safe", "#more")
        ok("View more 不弹审批", not wait_approval(timeout=6).get("pending"))
        ok("View more 点击执行", wait_turn(f"{tag_base}-safe") and status_text() == "more",
           status_text())

        ledger = call("GET", "/agent/action-ledger").get("rows") or []
        ok("账本记录 allowed",
           any(row.get("decision") == "allowed" and "delete" in (row.get("phrase") or "").lower()
               for row in ledger), str(ledger)[:400])
        ok("账本记录 denied",
           any(row.get("decision") == "denied" and "delete" in (row.get("phrase") or "").lower()
               for row in ledger), str(ledger)[:400])
        ok("放行词不进账本",
           not any("more" in (row.get("target") or "").lower() for row in ledger), str(ledger)[:300])

        trace = call("GET", "/agent/trace")
        if trace.get("conversation"):
            conversations.append(trace["conversation"])
    finally:
        if profile_id:
            try:
                if original_profile:
                    call("POST", "/ai/profiles/activate", {"id": original_profile})
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        try:
            call("POST", "/agent/new", {})
            if conversations:
                call("POST", "/conversations/delete", {"ids": conversations})
        except Exception:
            pass
        fixture.shutdown()
        model.shutdown()

    failed = [label for label, passed in checks if not passed]
    print(f"\n破坏性动作围栏 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
