#!/usr/bin/env python3
"""API 调试面板 E2E（v0.9.44 新模块）：环境变量、HTTP（GET/POST/Auth/404/错误）、
SSE 流、WebSocket 收发、Collections/History、桥协议守卫。封闭实例 + 仅 loopback
本地夹具 HTTP/SSE/WS 服务；不联网、不占前台。
"""
import base64
import hashlib
import json
import pathlib
import socket
import struct
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


class FixtureHandler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _body(self):
        length = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(length).decode("utf-8") if length else ""

    def _send_json(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("X-Fixture", "api-debug")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _handle(self):
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path == "/sse":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "close")
            self.end_headers()
            chunks = [
                "event: greeting\ndata: hello\n\n",
                "data: line1\ndata: line2\n\n",
                "id: 7\nretry: 1200\ndata: done\n\n",
            ]
            try:
                for chunk in chunks:
                    self.wfile.write(chunk.encode("utf-8"))
                    self.wfile.flush()
                    time.sleep(0.05)
                time.sleep(0.6)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if parsed.path == "/status/404":
            return self._send_json(404, {"error": "not found"})
        body = self._body()
        parsed_body = None
        if body:
            try:
                parsed_body = json.loads(body)
            except Exception:
                parsed_body = None
        headers = {k.lower(): v for k, v in self.headers.items()}
        self._send_json(200, {
            "method": self.command,
            "path": parsed.path,
            "query": parsed.query,
            "headers": headers,
            "body": body,
            "json": parsed_body,
        })

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = _handle


def recv_exact(conn, count):
    data = b""
    while len(data) < count:
        chunk = conn.recv(count - len(data))
        if not chunk:
            return None
        data += chunk
    return data


def ws_frame(opcode, payload):
    header = bytearray([0x80 | opcode])
    n = len(payload)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header.extend(struct.pack("!H", n))
    else:
        header.append(127)
        header.extend(struct.pack("!Q", n))
    return bytes(header) + payload


def ws_client(conn):
    try:
        conn.settimeout(4)
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = conn.recv(4096)
            if not chunk:
                return
            buf += chunk
        head = buf.split(b"\r\n\r\n", 1)[0].decode("latin1")
        key = ""
        for line in head.split("\r\n"):
            if line.lower().startswith("sec-websocket-key:"):
                key = line.split(":", 1)[1].strip()
        if not key:
            return
        accept = base64.b64encode(
            hashlib.sha1((key + WS_GUID).encode("latin1")).digest()).decode()
        conn.sendall((
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept}\r\n\r\n").encode("latin1"))
        while True:
            hdr = recv_exact(conn, 2)
            if hdr is None:
                break
            opcode = hdr[0] & 0x0F
            masked = bool(hdr[1] & 0x80)
            n = hdr[1] & 0x7F
            if n == 126:
                ext = recv_exact(conn, 2)
                if ext is None:
                    break
                n = struct.unpack("!H", ext)[0]
            elif n == 127:
                ext = recv_exact(conn, 8)
                if ext is None:
                    break
                n = struct.unpack("!Q", ext)[0]
            mask = recv_exact(conn, 4) if masked else b""
            payload = recv_exact(conn, n) if n else b""
            if payload is None:
                break
            if masked and payload:
                payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            if opcode == 1:
                conn.sendall(ws_frame(1, b"echo:" + payload))
            elif opcode == 9:
                conn.sendall(ws_frame(10, payload))
            elif opcode == 8:
                break
    except Exception:
        pass
    finally:
        try:
            conn.close()
        except Exception:
            pass


class WSServer(threading.Thread):
    def __init__(self):
        super().__init__(daemon=True)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(8)
        self.sock.settimeout(0.4)
        self.port = self.sock.getsockname()[1]
        self.stop_event = threading.Event()

    def run(self):
        while not self.stop_event.is_set():
            try:
                conn, _ = self.sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=ws_client, args=(conn,), daemon=True).start()

    def stop(self):
        self.stop_event.set()
        try:
            self.sock.close()
        except Exception:
            pass


def wait_state(predicate, timeout=12.0, step=0.15):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = call("GET", "/api-debug/state")
        if predicate(last):
            return last
        time.sleep(step)
    return last


def stream_texts(state):
    return [str(item.get("text", "")) for item in (state.get("streamItems") or [])]


def main():
    if not require_hermetic():
        return 3
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler)
    httpd.daemon_threads = True
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{httpd.server_address[1]}"
    wss = WSServer()
    wss.start()
    try:
        # 环境变量：baseUrl / token / who
        env = call("POST", "/api-debug/environment", {
            "name": "E2E",
            "variables": {"baseUrl": base, "token": "tok-123", "who": "Ada"}})
        ok("环境：创建并激活变量环境", env.get("ok") is True and env.get("id"), env)
        st = call("GET", "/api-debug/state")
        ok("环境：state 回显 activeEnvironmentID 与变量数量",
           st.get("activeEnvironmentID") == env.get("id")
           and any(e.get("name") == "E2E" and e.get("variableCount") == 3
                   for e in (st.get("environments") or [])), st.get("environments"))

        # GET + 模板 + Bearer + 请求头
        call("POST", "/api-debug/request", {
            "protocol": "http", "method": "get", "url": "{{baseUrl}}/echo?x=1",
            "headers": [{"name": "X-Trace", "value": "{{token}}"}],
            "authType": "bearer", "authToken": "{{token}}", "timeoutSeconds": 10})
        st = call("GET", "/api-debug/state")
        ok("草稿：桥写入请求且 auth 密钥不回显",
           st.get("request", {}).get("protocol") == "http"
           and st.get("request", {}).get("url") == "{{baseUrl}}/echo?x=1"
           and "authToken" not in json.dumps(st.get("request") or {}), st.get("request"))
        workspace_tabs = st.get("tabs") or []
        ok("工作区：state 回显标签列表/活动标签/请求分区",
           len(workspace_tabs) >= 1
           and any(t.get("id") == st.get("activeTabID")
                   and t.get("requestSection") == "params"
                   and t.get("url") == "{{baseUrl}}/echo?x=1"
                   for t in workspace_tabs)
           and bool(st.get("activeTabID")), (st.get("activeTabID"), workspace_tabs))
        res = call("POST", "/api-debug/send", {})
        payload = {}
        try:
            payload = json.loads((res.get("response") or {}).get("body") or "{}")
        except Exception:
            pass
        hdrs = payload.get("headers") or {}
        ok("HTTP GET：模板/query/Bearer/自定义头到达服务端",
           res.get("ok") is True
           and (res.get("response") or {}).get("status") == 200
           and payload.get("method") == "GET" and payload.get("path") == "/echo"
           and payload.get("query") == "x=1"
           and hdrs.get("authorization") == "Bearer tok-123"
           and hdrs.get("x-trace") == "tok-123", (res, payload))
        ok("HTTP GET：响应耗时/大小/头与 History 落账",
           (res.get("response") or {}).get("durationMs", -1) >= 0
           and (res.get("response") or {}).get("sizeBytes", 0) > 0
           and any(h.get("name") == "X-Fixture" for h in (res.get("response") or {}).get("headers") or [])
           and wait_state(lambda s: len(s.get("history") or []) >= 1, timeout=3).get("history", [{}])[0].get("status") == 200,
           res.get("response"))
        timing = (res.get("response") or {}).get("timing") or {}
        ok("HTTP GET：URLSession 阶段耗时进入响应时间线字段",
           timing.get("totalMs", -1) >= 0 and timing.get("ttfbMs", -1) >= 0,
           timing)

        # POST JSON + API Key header + 环境变量正文
        post = call("POST", "/api-debug/request", {
            "protocol": "http", "method": "post", "url": "{{baseUrl}}/echo",
            "headers": [{"name": "Content-Type", "value": "application/json"}],
            "bodyMode": "json", "body": "{\"name\":\"{{who}}\"}",
            "authType": "apiKey", "apiKeyName": "X-Api-Key",
            "apiKeyValue": "key-9", "apiKeyLocation": "header"})
        res = call("POST", "/api-debug/send", {})
        payload = {}
        try:
            payload = json.loads((res.get("response") or {}).get("body") or "{}")
        except Exception:
            pass
        hdrs = payload.get("headers") or {}
        ok("HTTP POST JSON：变量替换正文 + API Key 请求头",
           post.get("ok") is True and res.get("ok") is True
           and payload.get("method") == "POST"
           and payload.get("json") == {"name": "Ada"}
           and hdrs.get("x-api-key") == "key-9"
           and "json" in hdrs.get("content-type", ""), (post, res, payload))
        ok("HTTP POST：state.response 与 response headers 可读",
           (call("GET", "/api-debug/state").get("response") or {}).get("status") == 200
           and (call("GET", "/api-debug/state").get("response") or {}).get("headers"))
        assertion_req = call("POST", "/api-debug/request", {
            "protocol": "http", "method": "get", "url": "{{baseUrl}}/echo",
            "assertions": [
                {"target": "statusCode", "comparison": "equals", "expected": "200",
                 "name": "", "enabled": True},
                {"target": "jsonPath", "comparison": "exists", "expected": "",
                 "name": "$.method", "enabled": True}
            ]})
        st_assert = call("GET", "/api-debug/state")
        parsed_assertions = (st_assert.get("request") or {}).get("assertions") or []
        ok("桥断言字段：request 读写 assertions",
           assertion_req.get("ok") is True and len(parsed_assertions) == 2
           and parsed_assertions[0].get("target") == "statusCode"
           and parsed_assertions[1].get("name") == "$.method"
           and parsed_assertions[1].get("comparison") == "exists", parsed_assertions)

        # 404 不吞状态码
        call("POST", "/api-debug/request", {
            "protocol": "http", "method": "get", "url": "{{baseUrl}}/status/404"})
        res = call("POST", "/api-debug/send", {})
        ok("HTTP 404：请求成功返回，状态码保留",
           res.get("ok") is True and (res.get("response") or {}).get("status") == 404,
           res)

        # 未解析变量与网络错误
        call("POST", "/api-debug/request", {
            "protocol": "http", "method": "get", "url": "{{missing}}/x"})
        bad = call("POST", "/api-debug/send", {})
        st = call("GET", "/api-debug/state")
        ok("HTTP 错误：未解析变量拒绝发送并记错误",
           bad.get("ok") is False and bad.get("code") == "request-failed"
           and st.get("error") not in (None, "", "<null>"), (bad, st.get("error")))
        call("POST", "/api-debug/request", {
            "protocol": "http", "method": "get", "url": "http://127.0.0.1:1/unreachable",
            "timeoutSeconds": 1})
        bad = call("POST", "/api-debug/send", {})
        ok("HTTP 错误：连接失败返回结构化错误并记历史",
           bad.get("ok") is False and bad.get("code") == "request-failed"
           and bool(call("GET", "/api-debug/state").get("history")),
           bad)

        # Collections / History
        saved = call("POST", "/api-debug/save", {"name": "Echo Check", "folder": "Core"})
        st = call("GET", "/api-debug/state")
        ok("Collections：保存请求并回读（含文件夹分组）",
           saved.get("ok") is True and saved.get("id") and saved.get("folder") == "Core"
           and any(x.get("id") == saved.get("id") and x.get("name") == "Echo Check"
                   and x.get("folder") == "Core"
                   for x in (st.get("saved") or [])), (saved, st.get("saved")))
        deleted = call("POST", "/api-debug/saved/delete", {"id": saved.get("id")})
        ok("Collections：删除保存请求",
           deleted.get("ok") is True
           and not any(x.get("id") == saved.get("id")
                       for x in (call("GET", "/api-debug/state").get("saved") or [])))
        ok("History：清空历史",
           call("POST", "/api-debug/history/clear", {}).get("ok") is True
           and call("GET", "/api-debug/state").get("history") == [])

        # 协议守卫
        call("POST", "/api-debug/request", {
            "protocol": "http", "method": "get", "url": "{{baseUrl}}/echo"})
        wrong = call("POST", "/api-debug/sse/start", {})
        ok("协议守卫：HTTP 草稿不可启动 SSE/WS",
           wrong.get("ok") is False and wrong.get("code") == "wrong-protocol"
           and call("POST", "/api-debug/ws/connect", {}).get("code") == "wrong-protocol", wrong)

        # SSE
        call("POST", "/api-debug/request", {
            "protocol": "sse", "method": "get", "url": "{{baseUrl}}/sse",
            "timeoutSeconds": 5})
        started = call("POST", "/api-debug/sse/start", {})
        st = wait_state(lambda s: any("data: done" in t for t in stream_texts(s)), timeout=10)
        texts = stream_texts(st)
        ok("SSE：连接成功并按事件流解析 event/data/id/retry",
           started.get("ok") is True
           and (st.get("response") or {}).get("status") == 200
           and any("event: greeting" in t and "data: hello" in t for t in texts)
           and any("data: line1" in t and "data: line2" in t for t in texts)
           and any("id: 7" in t and "retry: 1200" in t and "data: done" in t for t in texts),
           (started, st))
        ok("SSE：streamItems 标记 received 且连接状态可见",
           any(i.get("kind") == "received" for i in (st.get("streamItems") or []))
           and st.get("isStreaming") is True, st.get("streamItems"))
        stop = call("POST", "/api-debug/stop", {})
        st = wait_state(lambda s: not s.get("isStreaming") and not s.get("streamConnected"), timeout=5)
        ok("SSE：停止后状态复位",
           stop.get("ok") is True and st.get("isStreaming") is False
           and st.get("streamConnected") is False, st)

        # WebSocket
        call("POST", "/api-debug/request", {
            "protocol": "websocket", "url": f"ws://127.0.0.1:{wss.port}/ws",
            "headers": [{"name": "X-WS", "value": "1"}], "timeoutSeconds": 5})
        started = call("POST", "/api-debug/ws/connect", {})
        st = wait_state(lambda s: s.get("streamConnected") is True, timeout=6)
        ok("WebSocket：连接建立",
           started.get("ok") is True and st.get("streamConnected") is True
           and st.get("isStreaming") is True, (started, st))
        sent = call("POST", "/api-debug/ws/send", {"message": "hello-ws"})
        st = wait_state(lambda s: any("echo:hello-ws" in t for t in stream_texts(s)), timeout=6)
        ok("WebSocket：发送文本并收到回显",
           sent.get("ok") is True
           and any(i.get("kind") == "sent" and i.get("text") == "hello-ws"
                   for i in (st.get("streamItems") or []))
           and any(i.get("kind") == "received" and i.get("text") == "echo:hello-ws"
                   for i in (st.get("streamItems") or [])), (sent, st.get("streamItems")))
        stop = call("POST", "/api-debug/stop", {})
        st = wait_state(lambda s: not s.get("isStreaming") and not s.get("streamConnected"), timeout=5)
        ok("WebSocket：断开后状态复位并保留发送记录",
           stop.get("ok") is True and st.get("isStreaming") is False
           and st.get("streamConnected") is False
           and any("hello-ws" in t for t in stream_texts(st)), st)

        # 独立全屏内置页：desire://apidebug + 旧工具箱深链重定向
        def tab_with_url(url, timeout=8.0):
            deadline = time.time() + timeout
            while time.time() < deadline:
                tabs = call("GET", "/state").get("tabs") or []
                if any(t.get("url") == url for t in tabs):
                    return True
                time.sleep(0.15)
            return False

        call("POST", "/new-tab", {"url": "desire://apidebug"})
        ok("页面路由：desire://apidebug 作为独立全屏内置页打开",
           tab_with_url("desire://apidebug"), call("GET", "/state").get("tabs"))
        call("POST", "/new-tab", {"url": "desire://tools/apidebug"})
        redirected = tab_with_url("desire://apidebug", timeout=4)
        tabs = call("GET", "/state").get("tabs") or []
        ok("页面路由：工具箱旧入口重定向到独立全屏页",
           redirected and not any(t.get("url") == "desire://tools/apidebug" for t in tabs), tabs)

        # AI 端点：无模型时应返回结构化失败，不崩溃
        ai = call("POST", "/api-debug/ai/generate", {"prompt": "GET /health"})
        ok("AI 桥端点：无模型时返回结构化失败",
           isinstance(ai, dict) and "ok" in ai and (ai.get("ok") is True or ai.get("code") == "ai-failed"),
           ai)
    finally:
        try:
            call("POST", "/api-debug/stop", {})
        except Exception:
            pass
        try:
            httpd.shutdown()
            httpd.server_close()
        except Exception:
            pass
        wss.stop()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
