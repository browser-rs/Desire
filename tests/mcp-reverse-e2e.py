#!/usr/bin/env python3
"""MCP 反向请求 E2E（v0.8.100 件 6）：sampling / elicitation / roots。

假 stdio MCP 服务器在工具调用里向客户端发反向请求；假 OpenAI 端点回 PONG；
elicitation 通过桥代替鼠标作答。前置：封闭实例（Debug 构建）。
用法：python3 tests/mcp-reverse-e2e.py
"""
import http.server
import json
import os
import tempfile
import threading
import time
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
SERVER_NAME = "reverseprobe"
res = []


def call(path, payload=None, timeout=60):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"}) if data else BASE + path
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return json.load(response)


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail else ""))


def wait_until(predicate, timeout=15, interval=0.2):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            last = predicate()
            if last:
                return last
        except Exception as exc:
            last = exc
        time.sleep(interval)
    return last


class FakeModel(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        self.rfile.read(length)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()
        chunks = [
            'data: {"id":"1","object":"chat.completion.chunk","created":0,"model":"eval",'
            '"choices":[{"index":0,"delta":{"role":"assistant","content":"PONG"},"finish_reason":null}]}\n\n',
            'data: {"id":"1","object":"chat.completion.chunk","created":0,"model":"eval",'
            '"choices":[{"index":0,"delta":{},"finish_reason":"stop"}],'
            '"usage":{"prompt_tokens":7,"completion_tokens":2,"total_tokens":9}}\n\n',
            'data: [DONE]\n\n',
        ]
        for text in chunks:
            data = text.encode()
            self.wfile.write(f"{len(data):X}\r\n".encode() + data + b"\r\n")
            self.wfile.flush()
        self.wfile.write(b"0\r\n\r\n")
        self.wfile.flush()


MCP_SERVER = r'''
import json, sys
state = {"tool_call": None}

def send(msg):
    sys.stdout.write(json.dumps(msg) + "\n"); sys.stdout.flush()

TOOLS = [
    {"name": "askSampling", "description": "asks the client model", "inputSchema": {"type": "object", "properties": {}}},
    {"name": "askElicit", "description": "asks the user", "inputSchema": {"type": "object", "properties": {}}},
    {"name": "askRoots", "description": "lists roots", "inputSchema": {"type": "object", "properties": {}}},
]

for line in sys.stdin:
    try: msg = json.loads(line)
    except Exception: continue
    method = msg.get("method"); ident = msg.get("id"); params = msg.get("params") or {}
    if method == "initialize":
        send({"jsonrpc": "2.0", "id": ident, "result": {"protocolVersion": "2025-06-18",
              "capabilities": {}, "serverInfo": {"name": "reverseprobe", "version": "1"}}})
    elif method == "tools/list":
        send({"jsonrpc": "2.0", "id": ident, "result": {"tools": TOOLS}})
    elif method == "tools/call":
        name = params.get("name")
        state["tool_call"] = ident
        if name == "askSampling":
            send({"jsonrpc": "2.0", "id": 9001, "method": "sampling/createMessage", "params": {
                "messages": [{"role": "user", "content": {"type": "text", "text": "Reply with PONG"}}],
                "systemPrompt": "Be terse.", "maxTokens": 32}})
        elif name == "askElicit":
            send({"jsonrpc": "2.0", "id": 9002, "method": "elicitation/create", "params": {
                "message": "Please fill the form",
                "requestedSchema": {"type": "object",
                    "properties": {"name": {"type": "string", "title": "Name"},
                                   "count": {"type": "integer"},
                                   "flag": {"type": "boolean"}},
                    "required": ["name"]}}})
        elif name == "askRoots":
            send({"jsonrpc": "2.0", "id": 9003, "method": "roots/list", "params": {}})
        else:
            send({"jsonrpc": "2.0", "id": ident, "result": {"content": [{"type": "text", "text": "unknown"}]}})
    elif method is None and ident in (9001, 9002, 9003):
        tool_call = state.get("tool_call")
        state["tool_call"] = None
        if msg.get("error"):
            text = "ERROR:" + str(msg["error"].get("message"))
        else:
            text = json.dumps(msg.get("result") or {}, sort_keys=True)
        if tool_call is not None:
            send({"jsonrpc": "2.0", "id": tool_call,
                  "result": {"content": [{"type": "text", "text": text}]}})
'''


def main():
    try:
        call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2

    model = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeModel)
    threading.Thread(target=model.serve_forever, daemon=True).start()
    model_url = f"http://127.0.0.1:{model.server_address[1]}/v1/chat/completions"

    workdir = tempfile.mkdtemp(prefix="mcp-reverse-")
    script = os.path.join(workdir, "server.py")
    with open(script, "w", encoding="utf-8") as handle:
        handle.write(MCP_SERVER)

    profile_id = None
    try:
        call("/mcp/remove", {"name": SERVER_NAME})
        call("/mcp/add", {"name": SERVER_NAME, "command": "python3 " + script})

        def server_ready():
            info = call("/mcp")
            entry = next((s for s in info.get("servers") or [] if s.get("name") == SERVER_NAME), None)
            if entry and "ready" in (entry.get("status") or ""):
                return next((t for t in info.get("tools") or [] if "asksampling" in t.lower()), None)
            return None

        sampling_tool = wait_until(server_ready, timeout=20)
        check("MCP 反向服务器就绪", sampling_tool is not None, sampling_tool)

        # 采样默认关：服务器收到 -32601。
        blocked = call("/diag/tool-chain", {"steps": [{"tool": sampling_tool}]}, timeout=60)
        check("sampling 默认关闭时拒绝", "disabled" in blocked.get("text", "").lower(),
              blocked.get("text", "")[:200])

        created = call("/ai/profiles", {
            "name": "reverse-eval",
            "endpoint": model_url,
            "model": "eval",
            "key": "sk-reverseeval1234567890",
        })
        profiles = call("/ai/profiles")
        entry = next((p for p in profiles.get("profiles", []) if p.get("name") == "reverse-eval"), None)
        profile_id = created.get("id") or (entry or {}).get("id")
        check("假模型档案已创建", profile_id is not None, created)
        if profile_id:
            call("/ai/profiles/activate", {"id": profile_id})

        call("/mcp/sampling", {"name": SERVER_NAME, "allow": True, "requireApproval": False})
        sampled = call("/diag/tool-chain", {"steps": [{"tool": sampling_tool}]}, timeout=90)
        check("sampling 打开后模型回包", "PONG" in sampled.get("text", ""),
              sampled.get("text", "")[:300])

        # v0.9.0 件 4：逐次审批——挂起可查 → 拒绝（-32800 透传到工具）→ 允许一次
        # 仍要求审批 → 总是允许写回 per-server，之后不再挂起。
        call("/mcp/sampling", {"name": SERVER_NAME, "allow": True, "requireApproval": True})

        def run_chain(result):
            result["value"] = call("/diag/tool-chain", {"steps": [{"tool": sampling_tool}]},
                                   timeout=90)

        def pending_sampling():
            return (call("/mcp/sampling").get("pending") or [None])[0]

        denied = {}
        thread = threading.Thread(target=run_chain, args=(denied,), daemon=True)
        thread.start()
        pending = wait_until(pending_sampling, timeout=10)
        check("sampling 逐次审批：挂起可查（带摘要）",
              pending is not None and "PONG" in (pending.get("summary") or ""), pending)
        call("/mcp/sampling/resolve", {"decision": "deny"})
        thread.join(timeout=30)
        check("sampling 逐次审批：拒绝后工具报错",
              "rejected" in (denied.get("value") or {}).get("text", "").lower(),
              (denied.get("value") or {}).get("text", "")[:200])

        once = {}
        thread = threading.Thread(target=run_chain, args=(once,), daemon=True)
        thread.start()
        wait_until(pending_sampling, timeout=10)
        call("/mcp/sampling/resolve", {"decision": "allow"})
        thread.join(timeout=30)
        check("sampling 逐次审批：允许一次后回包",
              "PONG" in (once.get("value") or {}).get("text", ""),
              (once.get("value") or {}).get("text", "")[:200])
        after_once = next((s for s in call("/mcp").get("servers") or []
                           if s.get("name") == SERVER_NAME), {})
        check("sampling 允许一次后仍要求审批",
              after_once.get("samplingRequireApproval") is True, after_once)

        always = {}
        thread = threading.Thread(target=run_chain, args=(always,), daemon=True)
        thread.start()
        wait_until(pending_sampling, timeout=10)
        call("/mcp/sampling/resolve", {"decision": "always"})
        thread.join(timeout=30)
        check("sampling 总是允许：回包", "PONG" in (always.get("value") or {}).get("text", ""),
              (always.get("value") or {}).get("text", "")[:200])
        after_always = next((s for s in call("/mcp").get("servers") or []
                             if s.get("name") == SERVER_NAME), {})
        check("sampling 总是允许后不再要求审批",
              after_always.get("samplingRequireApproval") is False, after_always)
        final = call("/diag/tool-chain", {"steps": [{"tool": sampling_tool}]}, timeout=90)
        check("sampling 总是允许后直接回包", "PONG" in final.get("text", ""),
              final.get("text", "")[:200])

        # Elicitation：链调用在后台阻塞，桥端替用户作答。
        elicit_tool = next((t for t in call("/mcp").get("tools", []) if "askelicit" in t.lower()), None)
        result_holder = {}

        def run_elicit():
            try:
                result_holder["value"] = call("/diag/tool-chain",
                                              {"steps": [{"tool": elicit_tool}]}, timeout=60)
            except Exception as exc:
                result_holder["error"] = str(exc)

        thread = threading.Thread(target=run_elicit, daemon=True)
        thread.start()
        pending = wait_until(lambda: call("/mcp/elicitation").get("pending"), timeout=15)
        check("elicitation 表单挂起", bool(pending),
              call("/mcp/elicitation"))
        resolved = call("/mcp/elicitation/resolve", {
            "action": "accept",
            "content": {"name": "Alice", "count": 3, "flag": True},
        })
        check("elicitation 桥端作答", resolved.get("ok") is True, resolved)
        thread.join(timeout=20)
        text = (result_holder.get("value") or {}).get("text", "")
        check("elicitation 结果回传服务器",
              "Alice" in text and '"count": 3' in text and '"flag": true' in text,
              text[:300])

        roots_tool = next((t for t in call("/mcp").get("tools", []) if "askroots" in t.lower()), None)
        empty_roots = call("/diag/tool-chain", {"steps": [{"tool": roots_tool}]}, timeout=60)
        check("roots 默认不共享", '"roots": []' in empty_roots.get("text", ""),
              empty_roots.get("text", "")[:200])
        call("/mcp/roots", {"name": SERVER_NAME, "allow": True})
        shared_roots = call("/diag/tool-chain", {"steps": [{"tool": roots_tool}]}, timeout=60)
        check("roots 打开后返回工作目录",
              "file://" in shared_roots.get("text", "")
              and "Agent workspace" in shared_roots.get("text", ""),
              shared_roots.get("text", "")[:300])

        # v0.9.0 件 5：额外目录按名返回；失效目录静默剔除。
        extra_dir = tempfile.mkdtemp(prefix="mcp-roots-")
        call("/mcp/roots", {"name": SERVER_NAME, "allow": True,
                            "directories": [extra_dir, "/nonexistent-mcp-roots"]})
        extra_roots = call("/diag/tool-chain", {"steps": [{"tool": roots_tool}]}, timeout=60)
        extra_text = extra_roots.get("text", "")
        check("roots 额外目录已暴露",
              os.path.basename(extra_dir) in extra_text
              and "Agent workspace" in extra_text, extra_text[:300])
        check("roots 失效目录被剔除", "nonexistent-mcp-roots" not in extra_text, extra_text[:300])
    finally:
        try:
            call("/mcp/remove", {"name": SERVER_NAME})
        except Exception:
            pass
        if profile_id:
            try:
                call("/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        model.shutdown()
        model.server_close()

    passed = sum(1 for _, ok in res if ok)
    print(f"\nMCP reverse E2E：{passed}/{len(res)} 通过")
    return 0 if passed == len(res) else 1


if __name__ == "__main__":
    raise SystemExit(main())
