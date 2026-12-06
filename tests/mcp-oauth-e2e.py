#!/usr/bin/env python3
"""MCP OAuth 2.1 E2E（v0.8.99 件 12）：发现 / 动态注册 / PKCE / 换 token /
401 重试 / refresh / 登出。

假 OAuth 授权服务器 + 假 MCP 服务器（同一进程、随机端口）。交互式登录
（ASWebAuthenticationSession）由用户目测；这里用桥的 start/complete 注入授权码，
全链路可程序化断言。

前置：封闭实例（tools/launch-hermetic.sh --fresh）。
用法：python3 tests/mcp-oauth-e2e.py
"""
import base64
import hashlib
import http.server
import json
import os
import queue
import re
import threading
import time
import urllib.parse
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
SERVER_NAME = "oauthprobe"
res = []


def call(path, payload=None, timeout=30):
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
        except Exception as exc:  # transient during reconnect
            last = exc
        time.sleep(interval)
    return last


class FakeOAuthMCP(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    state = {
        "challenge": None,
        "state": None,
        "code": "auth-code-1",
        "client_id": None,
        "redirect_uri": None,
        "valid_access": set(),
        "refresh_count": 0,
        "last_auth": None,
        "announced": False,
        "sse_clients": [],
    }
    lock = threading.Lock()

    def log_message(self, fmt, *args):
        pass

    @property
    def base(self):
        return f"http://127.0.0.1:{self.server.server_address[1]}"

    def send_json(self, obj, status=200, headers=None):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        for key, value in (headers or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/mcp" and "text/event-stream" in (self.headers.get("Accept") or ""):
            # 长活 GET SSE 通道：工具变更通知从这里推给客户端。
            events = queue.Queue()
            with self.lock:
                self.state["sse_clients"].append(events)
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            try:
                while True:
                    try:
                        payload = events.get(timeout=0.5)
                    except queue.Empty:
                        continue
                    data = json.dumps(payload)
                    chunk = f"event: message\ndata: {data}\n\n".encode()
                    self.wfile.write(f"{len(chunk):X}\r\n".encode() + chunk + b"\r\n")
                    self.wfile.flush()
            except Exception:
                pass
            finally:
                with self.lock:
                    if events in self.state["sse_clients"]:
                        self.state["sse_clients"].remove(events)
            return
        if parsed.path == "/.well-known/oauth-protected-resource":
            return self.send_json({"resource": self.base + "/mcp",
                                   "authorization_servers": [self.base]})
        if parsed.path == "/.well-known/oauth-authorization-server":
            return self.send_json({
                "issuer": self.base,
                "authorization_endpoint": self.base + "/authorize",
                "token_endpoint": self.base + "/token",
                "registration_endpoint": self.base + "/register",
                "code_challenge_methods_supported": ["S256"],
            })
        if parsed.path == "/authorize":
            query = urllib.parse.parse_qs(parsed.query)
            with self.lock:
                self.state["challenge"] = query.get("code_challenge", [None])[0]
                self.state["state"] = query.get("state", [None])[0]
                code = self.state["code"]
            return self.send_json({"code": code, "state": self.state["state"]})
        self.send_json({"error": "not found"}, status=404)

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b""
        if parsed.path == "/register":
            try:
                body = json.loads(raw or b"{}")
            except Exception:
                body = {}
            with self.lock:
                self.state["client_id"] = "fake-client"
                self.state["redirect_uri"] = (body.get("redirect_uris") or [None])[0]
            return self.send_json({"client_id": "fake-client",
                                   "redirect_uris": body.get("redirect_uris", [])})
        if parsed.path == "/token":
            form = urllib.parse.parse_qs(raw.decode())
            grant = form.get("grant_type", [""])[0]
            with self.lock:
                if grant == "authorization_code":
                    verifier = form.get("code_verifier", [""])[0]
                    digest = hashlib.sha256(verifier.encode()).digest()
                    challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode()
                    ok = (form.get("code", [""])[0] == self.state["code"]
                          and form.get("client_id", [""])[0] == self.state["client_id"]
                          and challenge == self.state["challenge"])
                    if not ok:
                        return self.send_json({"error": "invalid_grant"}, status=400)
                    self.state["valid_access"] = {"access-1"}
                    return self.send_json({"access_token": "access-1",
                                           "refresh_token": "refresh-1",
                                           "token_type": "Bearer",
                                           "expires_in": 3600})
                if grant == "refresh_token":
                    if form.get("refresh_token", [""])[0] != "refresh-1":
                        return self.send_json({"error": "invalid_grant"}, status=400)
                    self.state["refresh_count"] += 1
                    self.state["valid_access"] = {"access-2"}
                    return self.send_json({"access_token": "access-2",
                                           "refresh_token": "refresh-2",
                                           "token_type": "Bearer",
                                           "expires_in": 3600})
            return self.send_json({"error": "unsupported_grant"}, status=400)
        if parsed.path == "/revoke":
            with self.lock:
                self.state["valid_access"] = set()
            return self.send_json({"ok": True})
        if parsed.path == "/announce":
            with self.lock:
                self.state["announced"] = True
                clients = list(self.state["sse_clients"])
            for events in clients:
                events.put({"jsonrpc": "2.0",
                            "method": "notifications/tools/list_changed"})
            return self.send_json({"ok": True, "clients": len(clients)})
        if parsed.path == "/mcp":
            auth = self.headers.get("Authorization") or ""
            with self.lock:
                self.state["last_auth"] = auth
                valid = auth.startswith("Bearer ") and auth[7:] in self.state["valid_access"]
            if not valid:
                return self.send_json(
                    {"error": "unauthorized"}, status=401,
                    headers={"WWW-Authenticate":
                             f'Bearer resource_metadata="{self.base}/.well-known/oauth-protected-resource"'})
            try:
                body = json.loads(raw or b"{}")
            except Exception:
                body = {}
            method = body.get("method")
            if method == "notifications/initialized":
                self.send_response(202)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            result = {}
            if method == "initialize":
                result = {"protocolVersion": "2025-06-18", "capabilities": {},
                          "serverInfo": {"name": "fake-oauth", "version": "1"}}
            elif method == "tools/list":
                tools = [{
                    "name": "echo",
                    "description": "Echo text back",
                    "inputSchema": {"type": "object",
                                    "properties": {"text": {"type": "string"}}},
                    "annotations": {"readOnlyHint": True},
                }]
                if self.state["announced"]:
                    tools.append({
                        "name": "notifyTest",
                        "description": "Added after list_changed",
                        "inputSchema": {"type": "object", "properties": {}},
                    })
                result = {"tools": tools}
            elif method == "tools/call":
                text = (body.get("params") or {}).get("arguments", {}).get("text", "")
                result = {"content": [{"type": "text", "text": text}]}
            return self.send_json({"jsonrpc": "2.0", "id": body.get("id"), "result": result})
        self.send_json({"error": "not found"}, status=404)


def main():
    try:
        call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeOAuthMCP)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    base = f"http://127.0.0.1:{server.server_address[1]}"

    try:
        call("/mcp/remove", {"name": SERVER_NAME})
        added = call("/mcp/add", {"name": SERVER_NAME, "url": base + "/mcp"})
        check("添加服务器", added.get("ok", False), added)

        required = wait_until(lambda: call("/mcp/oauth?name=" + SERVER_NAME).get("required"))
        check("无令牌时连接 401 → authorization required", bool(required))
        status = call("/mcp")["servers"]
        row = next((s for s in status if s["name"] == SERVER_NAME), {})
        check("401 后状态为 failed", row.get("status", "").startswith("failed"), row.get("status"))

        started = call("/mcp/oauth/start", {"name": SERVER_NAME})
        check("发现 + 动态注册成功", started.get("ok", False), started)
        auth_url = started.get("url", "")
        query = urllib.parse.parse_qs(urllib.parse.urlparse(auth_url).query)
        check("授权 URL 带 PKCE S256",
              query.get("code_challenge_method") == ["S256"]
              and bool(query.get("code_challenge", [""])[0]),
              auth_url[:160])
        check("授权 URL 带 resource（RFC 8707）",
              query.get("resource") == [base + "/mcp"], query.get("resource"))
        check("授权 URL 用注册的 client_id", query.get("client_id") == ["fake-client"])
        check("动态注册收到回调 scheme",
              FakeOAuthMCP.state["redirect_uri"] == "desire-mcp://oauth",
              FakeOAuthMCP.state["redirect_uri"])

        with urllib.request.urlopen(auth_url, timeout=10) as response:
            granted = json.load(response)
        completed = call("/mcp/oauth/complete", {
            "name": SERVER_NAME,
            "code": granted.get("code", ""),
            "state": granted.get("state", ""),
        }, timeout=60)
        check("授权码换 token 并重连", completed.get("ok", False), completed)
        check("PKCE 校验通过（token 端点接受 verifier）",
              FakeOAuthMCP.state["valid_access"] == {"access-1"})

        ready = wait_until(lambda: call("/mcp")["servers"]
                           and next((s for s in call("/mcp")["servers"]
                                     if s["name"] == SERVER_NAME), {}).get("status", "").startswith("ready"))
        check("OAuth 后服务器 ready", bool(ready))
        row = next(s for s in call("/mcp")["servers"] if s["name"] == SERVER_NAME)
        check("工具经 OAuth 连接可见",
              any("echo" in name for name in row.get("tools", [])), row.get("tools"))
        oauth_state = call("/mcp/oauth?name=" + SERVER_NAME)
        check("状态报告已登录", oauth_state.get("authorized") is True, oauth_state)

        # GET SSE（v0.8.100）：服务器发 tools/list_changed → 工具表热刷新。
        with urllib.request.urlopen(urllib.request.Request(
                base + "/announce", data=b"{}", method="POST",
                headers={"Content-Type": "application/json"}), timeout=10) as response:
            announced = json.load(response)
        check("HTTP SSE 通道已连接", announced.get("clients", 0) >= 1, announced)
        hot = wait_until(lambda: any("notifytest" in name.lower() for name in
                                     next((s for s in call("/mcp")["servers"]
                                           if s["name"] == SERVER_NAME), {}).get("tools", [])),
                         timeout=10)
        check("HTTP 通知：list_changed 触发工具热刷新", bool(hot),
              next((s for s in call("/mcp")["servers"]
                    if s["name"] == SERVER_NAME), {}).get("tools"))

        # token 只在钥匙串：数据目录里除 keychain/ 外不应出现 access-1。
        startup = call("/state").get("startup", {})
        data_dir = startup.get("dataDir", "")
        leaked = []
        if data_dir and os.path.isdir(data_dir):
            for root, dirs, files in os.walk(data_dir):
                dirs[:] = [d for d in dirs if d != "keychain"]
                for name in files:
                    path = os.path.join(root, name)
                    try:
                        with open(path, "rb") as handle:
                            if b"access-1" in handle.read():
                                leaked.append(path)
                    except Exception:
                        pass
        # FileKeychain 的记录是 JSON，`data` 字段为 base64 —— 解码后再找令牌。
        keychain_has_token = False
        keychain_dir = os.path.join(data_dir, "keychain")
        if os.path.isdir(keychain_dir):
            for root, _, files in os.walk(keychain_dir):
                for name in files:
                    try:
                        with open(os.path.join(root, name), "rb") as handle:
                            record = json.loads(handle.read() or b"{}")
                        payload = base64.b64decode(record.get("data", ""))
                        if b"access-1" in payload:
                            keychain_has_token = True
                    except Exception:
                        pass
        check("令牌不落普通存储（只在钥匙串）", not leaked, leaked[:3])
        check("令牌确实写进封闭钥匙串", keychain_has_token)

        # 撤销访问令牌 → 重连触发 401 → refresh → 新令牌重试成功。
        with urllib.request.urlopen(urllib.request.Request(
                base + "/revoke", data=b"{}", method="POST",
                headers={"Content-Type": "application/json"}), timeout=10) as response:
            json.load(response)
        call("/mcp/reconnect", {"name": SERVER_NAME})
        refreshed = wait_until(lambda: FakeOAuthMCP.state["refresh_count"] == 1
                               and FakeOAuthMCP.state["last_auth"] == "Bearer access-2", timeout=20)
        check("401 → refresh → 用新令牌重连", bool(refreshed),
              {"refresh_count": FakeOAuthMCP.state["refresh_count"],
               "last_auth": FakeOAuthMCP.state["last_auth"]})
        ready = wait_until(lambda: next((s for s in call("/mcp")["servers"]
                                         if s["name"] == SERVER_NAME), {}).get("status", "").startswith("ready"))
        check("refresh 后服务器 ready", bool(ready))

        call("/mcp/oauth/signout", {"name": SERVER_NAME})
        signed_out = wait_until(lambda: call("/mcp/oauth?name=" + SERVER_NAME).get("authorized") is False
                                and call("/mcp/oauth?name=" + SERVER_NAME).get("required") is True)
        check("登出后回到 authorization required", bool(signed_out),
              call("/mcp/oauth?name=" + SERVER_NAME))
    finally:
        try:
            call("/mcp/remove", {"name": SERVER_NAME})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, ok in res if ok)
    print(f"\nMCP OAuth E2E：{passed}/{len(res)} 通过")
    return 0 if passed == len(res) else 1


if __name__ == "__main__":
    raise SystemExit(main())
