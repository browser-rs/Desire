#!/usr/bin/env python3
"""DPP Action 参数契约审批前预检 E2E（v0.9.46 F-18）。

覆盖：/dpp/action/preflight（provided/page、valid/missing/number/boolean/unknown/
no-protocol/invalid-input）、/protocol/inspect actions params、/dpp/studio/validate
actionPreflight 可选键、Agent 回合缺参 pageAction 在审批前被拦截（不弹审批、
历史 blocked、工具回执 blocked）、合法参数照常执行、快照 dppactionpreflight；
临时适配包/模型档案/会话均清理。不占前台、不联网。
用法：python3 tests/dpp-action-preflight-e2e.py（run-targeted dpp-action-preflight）
前置：封闭实例（run-targeted 起）。
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PROTOCOL = {
    "protocolVersion": "desire/1",
    "views": {
        "panel": {
            "item": "body",
            "fields": {"title": {"selector": "#title"}},
        }
    },
    "actions": [{
        "name": "opsCompose",
        "description": "Compose fixture",
        "effects": "local",
        "params": {
            "topic": {"type": "string", "description": "Topic", "required": True},
            "count": {"type": "number", "required": True},
            "confirm": {"type": "boolean", "required": False},
        },
        "run": [{"click": "#go"}],
    }],
}

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>DPP Preflight Fixture</title></head>
<body><h1 id="title">Preflight</h1><input id="topic"><div id="status">idle</div>
<button id="go" type="button" onclick="document.getElementById('status').textContent='clicked'">Go</button>
</body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


class PageHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def sse(handler, events):
    body = "".join("data: " + json.dumps(e) + "\n\n" for e in events).encode()
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)


STATE = {"tag": "", "mode": "invalid", "tool_sent": False}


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
        if STATE["tag"] and STATE["tag"] in blob and not STATE["tool_sent"]:
            STATE["tool_sent"] = True
            if STATE["mode"] == "invalid":
                args = {"name": "opsCompose", "args": {"topic": "launch"}}
            else:
                args = {"name": "opsCompose",
                        "args": {"topic": "launch", "count": 2, "confirm": True}}
            sse(self, [
                {"id": "x", "model": "fake-preflight",
                 "choices": [{"index": 0, "delta": {
                     "role": "assistant",
                     "tool_calls": [{
                         "index": 0, "id": f"call_preflight_{STATE['mode']}",
                         "type": "function",
                         "function": {"name": "pageAction",
                                      "arguments": json.dumps(args)},
                     }]}, "finish_reason": "tool_calls"}]},
                {"id": "x", "model": "fake-preflight", "choices": [],
                 "usage": {"prompt_tokens": 90, "completion_tokens": 8}},
            ])
            return
        sse(self, [
            {"id": "x", "model": "fake-preflight",
             "choices": [{"index": 0, "delta": {
                 "role": "assistant", "content": "DPP-PREFLIGHT-DONE"}}]},
            {"id": "x", "model": "fake-preflight", "choices": [],
             "usage": {"prompt_tokens": 120, "completion_tokens": 6}},
        ])


def wait_ready():
    deadline = time.time() + 12
    while time.time() < deadline:
        st = call("GET", "/state")
        if any(t.get("title") == "DPP Preflight Fixture" and t.get("loading") is False
               for t in st.get("tabs") or []):
            return True
        time.sleep(0.25)
    return False


def wait_turn(tag, timeout=45):
    deadline = time.time() + timeout
    while time.time() < deadline:
        body = call("GET", "/agent/messages")
        texts = [m.get("content") or "" for m in body.get("messages") or []]
        if not body.get("busy") and any(tag in t for t in texts) and any(
                "DPP-PREFLIGHT-DONE" in t for t in texts):
            return body
        time.sleep(0.25)
    return {}


def page_status():
    return call("POST", "/execute", {
        "js": "document.getElementById('status').textContent"}).get("result") or ""


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    adapter = f"preflight-{tag}"
    profile_id = None
    original_profile = call("GET", "/ai/profiles").get("active")
    page_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), PageHandler)
    model_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeModel)
    threading.Thread(target=page_server.serve_forever, daemon=True).start()
    threading.Thread(target=model_server.serve_forever, daemon=True).start()
    page_url = f"http://127.0.0.1:{page_server.server_port}/preflight"
    try:
        # ---- 桥预检（provided protocol）----
        good = call("POST", "/dpp/action/preflight", {
            "protocol": PROTOCOL, "action": "opsCompose",
            "args": {"topic": "launch", "count": 3, "confirm": True}})
        ok("preflight provided valid", good.get("ok") is True and good.get("valid") is True
           and good.get("source") == "provided" and good.get("normalizedArgCount") == 3, good)
        missing = call("POST", "/dpp/action/preflight", {
            "protocol": PROTOCOL, "action": "opsCompose", "args": {"topic": "launch"}})
        ok("preflight missing-required",
           missing.get("ok") is True and missing.get("valid") is False
           and missing.get("code") == "missing-required"
           and missing.get("missing") == ["count"], missing)
        bad_num = call("POST", "/dpp/action/preflight", {
            "protocol": PROTOCOL, "action": "opsCompose",
            "args": {"topic": "launch", "count": "three", "confirm": True}})
        ok("preflight invalid-number", bad_num.get("code") == "invalid-number"
           and bad_num.get("valid") is False and bad_num.get("invalid") == ["count"], bad_num)
        bad_bool = call("POST", "/dpp/action/preflight", {
            "protocol": PROTOCOL, "action": "opsCompose",
            "args": {"topic": "launch", "count": 1, "confirm": "maybe"}})
        ok("preflight invalid-boolean", bad_bool.get("code") == "invalid-boolean"
           and bad_bool.get("invalid") == ["confirm"], bad_bool)
        unknown = call("POST", "/dpp/action/preflight", {
            "protocol": PROTOCOL, "action": "nope", "args": {}})
        ok("preflight unknown-action", unknown.get("code") == "unknown-action"
           and "opsCompose" in (unknown.get("message") or ""), unknown)
        no_proto = call("POST", "/dpp/action/preflight", {
            "protocolText": "{not json", "action": "opsCompose", "args": {}})
        ok("preflight malformed protocol -> no-protocol",
           no_proto.get("ok") is True and no_proto.get("valid") is False
           and no_proto.get("code") == "no-protocol", no_proto)
        ok("preflight invalid-input",
           call("POST", "/dpp/action/preflight", {"action": ""}).get("code") == "invalid-input"
           and call("POST", "/dpp/action/preflight", {
               "protocol": PROTOCOL, "action": "opsCompose", "args": []}).get("code")
               == "invalid-input")

        # ---- Studio validate 可选 actionPreflight ----
        val_plain = call("POST", "/dpp/studio/validate", {
            "name": "demo", "hosts": ["127.0.0.1"], "protocol": PROTOCOL})
        ok("Studio validate 无 action 不带 actionPreflight",
           val_plain.get("ok") is True and "actionPreflight" not in val_plain, val_plain)
        val_ok = call("POST", "/dpp/studio/validate", {
            "name": "demo", "hosts": ["127.0.0.1"], "protocol": PROTOCOL,
            "action": "opsCompose", "args": {"topic": "t", "count": 1}})
        pre = val_ok.get("actionPreflight") or {}
        ok("Studio validate 带 action -> actionPreflight valid",
           val_ok.get("ok") is True and pre.get("valid") is True
           and pre.get("normalizedArgCount") == 2 and pre.get("action") == "opsCompose",
           val_ok)
        val_bad = call("POST", "/dpp/studio/validate", {
            "name": "demo", "hosts": ["127.0.0.1"], "protocol": PROTOCOL,
            "action": "opsCompose", "args": {"topic": "t"}})
        pre_bad = val_bad.get("actionPreflight") or {}
        ok("Studio validate actionPreflight missing-required",
           pre_bad.get("valid") is False and pre_bad.get("code") == "missing-required"
           and pre_bad.get("missing") == ["count"], val_bad)
        ok("Studio validate action 非字符串拒绝",
           call("POST", "/dpp/studio/validate", {
               "name": "demo", "hosts": ["127.0.0.1"], "protocol": PROTOCOL,
               "action": 123}).get("code") == "invalid-input")

        # ---- 页面协议 + /protocol/inspect params + page source ----
        installed = call("POST", "/dpp/adapters/draft", {
            "name": adapter, "hosts": ["127.0.0.1"], "pathPrefixes": ["/preflight"],
            "notes": "preflight fixture", "protocolBody": PROTOCOL, "enabled": True})
        ok("临时适配包装配", installed.get("ok") is True, installed)
        call("POST", "/navigate", {"url": page_url})
        ok("页面就绪", wait_ready(), page_url)
        inspected = {}
        deadline = time.time() + 10
        while time.time() < deadline:
            inspected = call("GET", "/protocol/inspect")
            if any(a.get("name") == "opsCompose" for a in inspected.get("actions") or []):
                break
            time.sleep(0.25)
        act = next((a for a in inspected.get("actions") or []
                    if a.get("name") == "opsCompose"), {})
        params = act.get("params") or []
        ok("/protocol/inspect actions 带排序 params 声明（无值）",
           [p.get("name") for p in params] == ["confirm", "count", "topic"]
           and next((p for p in params if p.get("name") == "topic"), {}).get("required") is True
           and next((p for p in params if p.get("name") == "confirm"), {}).get("required") is False
           and all("value" not in p for p in params), params)
        page_pre = call("POST", "/dpp/action/preflight", {
            "action": "opsCompose", "args": {"topic": "launch"}})
        ok("preflight page source 读取 effectiveProtocol",
           page_pre.get("ok") is True and page_pre.get("valid") is False
           and page_pre.get("source") == "page" and page_pre.get("code") == "missing-required",
           page_pre)
        page_ok = call("POST", "/dpp/action/preflight", {
            "action": "opsCompose",
            "args": {"topic": "launch", "count": "2", "confirm": "false"}})
        ok("preflight page valid（类型字符串规范化）",
           page_ok.get("ok") is True and page_ok.get("valid") is True
           and page_ok.get("source") == "page", page_ok)

        # ---- 审批前拦截（Agent 回合 + fake model）----
        call("POST", "/agent/send", {"text": "/access full"})
        created_profile = call("POST", "/ai/profiles", {
            "name": f"preflight-{tag}",
            "endpoint": f"http://127.0.0.1:{model_server.server_port}/v1/chat/completions",
            "model": "fake-preflight", "key": "preflight-key-1234567890",
            "apiFormat": "openai"})
        profile_id = created_profile.get("id")
        ok("临时模型档案创建", bool(profile_id), created_profile)
        if profile_id:
            call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/agent/new", {})
        call("POST", "/navigate", {"url": page_url})
        ok("回合前页面就绪", wait_ready())
        deadline = time.time() + 8
        while time.time() < deadline:
            if any(a.get("name") == "opsCompose"
                   for a in (call("GET", "/protocol/inspect").get("actions") or [])):
                break
            time.sleep(0.25)

        hist_before = call("GET", "/approvals/history?count=100").get("history") or []
        STATE.update({"tag": f"invalid-{tag}", "mode": "invalid", "tool_sent": False})
        call("POST", "/agent/send", {"text": f"invalid-{tag}"})
        done_body = wait_turn(f"invalid-{tag}")
        texts = [m.get("content") or "" for m in done_body.get("messages") or []]
        ok("缺参 pageAction：回合继续并返回 blocked 回执",
           any("[pageAction blocked before approval:" in t
               and "missing required argument(s): count" in t for t in texts), texts[-3:])
        ok("缺参 pageAction：未执行页面动作", page_status() == "idle", page_status())
        pending = call("GET", "/approvals")
        ok("缺参 pageAction：不挂审批", pending.get("pending") is not True, pending)
        hist_after = call("GET", "/approvals/history?count=100").get("history") or []
        new_rows = hist_after[:max(0, len(hist_after) - len(hist_before))]
        ok("审批历史只记 blocked（source=dpp preflight）",
           any(r.get("tool") == "pageAction"
               and r.get("decision") == "blocked (DPP action preflight)"
               and r.get("source") == "dpp preflight" for r in new_rows)
           and not any(r.get("decision") in ("allowed", "denied") for r in new_rows),
           new_rows)

        STATE.update({"tag": f"valid-{tag}", "mode": "valid", "tool_sent": False})
        call("POST", "/agent/send", {"text": f"valid-{tag}"})
        deadline = time.time() + 20
        saw_pending = False
        while time.time() < deadline:
            p = call("GET", "/approvals")
            if p.get("pending"):
                saw_pending = True
                ok("合法 pageAction 审批卡可正常出现",
                   p.get("tool") == "pageAction", p)
                call("POST", "/agent/approvals/resolve", {"decision": "allowOnce"})
                break
            msgs = call("GET", "/agent/messages")
            if not msgs.get("busy") and any(
                    "DPP-PREFLIGHT-DONE" in (m.get("content") or "")
                    for m in msgs.get("messages") or []):
                break
            time.sleep(0.25)
        wait_turn(f"valid-{tag}")
        ok("合法 pageAction 成功执行（页面状态变化）",
           page_status() == "clicked", (page_status(), saw_pending))
        hist_final = call("GET", "/approvals/history?count=100").get("history") or []
        ok("合法参数不新增 blocked 记录",
           sum(1 for r in hist_final if r.get("decision") == "blocked (DPP action preflight)") == 1,
           hist_final[:4])

        shot = call("GET", "/panel/snapshot?name=dppactionpreflight", timeout=60)
        p = pathlib.Path(shot.get("path") or "")
        ok("快照 dppactionpreflight PNG",
           p.is_file() and p.stat().st_size > 1000,
           {k: v for k, v in shot.items() if k != "path"})
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": adapter})
        except Exception:
            pass
        if profile_id:
            try:
                if original_profile:
                    call("POST", "/ai/profiles/activate", {"id": original_profile})
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        try:
            call("POST", "/agent/new", {})
        except Exception:
            pass
        page_server.shutdown()
        model_server.shutdown()
    failed = [label for label, value in checks if not value]
    print(f"\nDPP Action 预检 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
