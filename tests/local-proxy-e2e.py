#!/usr/bin/env python3
"""本地代理 E2E（批 3a）：节流 / 主机规则 / 账本 / 关闭恢复直连。

前置：应用以 --automation 运行（Debug 构建；/proxy/local 只在桥里存在）。
本套件自己起一个本地 HTTP fixture，用 Python 的 urllib 经代理取它——不联网、不占前台。
用法：python3 tests/local-proxy-e2e.py
"""
import base64
import hashlib
import http.server
import json
import os
import ssl
import sys
import socket
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
res = []
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(BASE + path, data=data,
                                     headers={"Content-Type": "application/json"})
    with opener.open(request, timeout=timeout) as response:
        return json.load(response)


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail else ""))


def main():
    try:
        state = call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2
    # HTTPS 检查用例会生成 CA 并写进（隔离的）钥匙串：非封闭实例一律不跑，
    # 免得把测试 CA 写进用户真实钥匙串。
    startup = state.get("startup") or {}
    if startup.get("secrets") != "file":
        print("refusing to run: instance is not hermetic (startup.secrets=%r)"
              % startup.get("secrets"))
        return 2

    body = b"x" * (40 * 1024)
    slow_body = b"z" * (1024 * 1024)

    class Fixture(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
            if self.path.endswith("/slow"):
                range_header = self.headers.get("Range")
                start, end = 0, len(slow_body) - 1
                if range_header and range_header.startswith("bytes="):
                    first, _, last = range_header[6:].partition("-")
                    start = int(first)
                    end = min(int(last), len(slow_body) - 1) if last else end
                chunk = slow_body[start:end + 1]
                self.send_response(206 if range_header else 200)
                if range_header:
                    self.send_header("Content-Range",
                                     "bytes %d-%d/%d" % (start, end, len(slow_body)))
                self.send_header("Content-Length", str(len(chunk)))
                self.end_headers()
                for piece in [chunk[i:i + 16384] for i in range(0, len(chunk), 16384)]:
                    self.wfile.write(piece)
                    self.wfile.flush()
                    time.sleep(0.03)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):  # noqa: D401
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/data" % server.server_address[1]

    with urllib.request.urlopen(url, timeout=10) as response:
        check("fixture 直连可用", response.read() == body)

    def configure(settings):
        """更新设置（会重启代理），返回状态与代理端口。"""
        status = call("/proxy/local", settings, timeout=30)
        return status, status.get("port") or 0

    def fetch_via_proxy(proxy_port, url):
        """直接向代理端口发 absolute-URI 请求（Python 的 urllib 会按系统清单
        绕过回环地址，测不到代理）。返回 (状态行, body)。"""
        parsed = urllib.parse.urlparse(url)
        with socket.create_connection(("127.0.0.1", proxy_port), timeout=30) as sock:
            request = ("GET %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n"
                       % (url, parsed.netloc))
            sock.sendall(request.encode())
            chunks = []
            while True:
                try:
                    data = sock.recv(65536)
                except ConnectionResetError:
                    break
                if not data:
                    break
                chunks.append(data)
        response = b"".join(chunks)
        head, _, body = response.partition(b"\r\n\r\n")
        status_line = head.split(b"\r\n")[0].decode("latin-1")
        return status_line, body

    def read_response(tls):
        """读一条 Content-Length 定长的 HTTP 响应（长连接下不能读到 EOF）。"""
        data = b""
        while b"\r\n\r\n" not in data:
            chunk = tls.recv(4096)
            if not chunk:
                break
            data += chunk
        head, _, rest = data.partition(b"\r\n\r\n")
        length = 0
        for line in head.split(b"\r\n"):
            if line.lower().startswith(b"content-length:"):
                length = int(line.split(b":", 1)[1].strip())
        body = rest
        while len(body) < length:
            chunk = tls.recv(4096)
            if not chunk:
                break
            body += chunk
        return head.split(b"\r\n")[0], body[:length]

    try:
        status, proxy_port = configure({
            "enabled": True, "bytesPerSecond": 50_000, "latencyMs": 0,
            "blockHosts": [], "allowHosts": [],
        })
        check("本地代理启动", status.get("running") is True and proxy_port > 0, status)
        started = time.time()
        status_line, data = fetch_via_proxy(proxy_port, url)
        elapsed = time.time() - started
        check("经代理取到正文", "200" in status_line and data == body, (status_line, len(data)))
        check("节流生效（40KB @50KB/s ≥ 0.5s）", elapsed >= 0.5, "%.2fs" % elapsed)

        # 共享令牌桶（v0.8.98）：两条并发连接共用一个桶，总时长应接近
        # 80KB @50KB/s ≈ 1.6s；每连接一份桶时两条各自 ~0.8s 就结束了。
        results = []
        def fetch_concurrent():
            results.append(fetch_via_proxy(proxy_port, url))
        started = time.time()
        workers = [threading.Thread(target=fetch_concurrent) for _ in range(2)]
        for worker in workers:
            worker.start()
        for worker in workers:
            worker.join()
        concurrent_elapsed = time.time() - started
        check("并发连接共享一个令牌桶（≥1.2s）",
              len(results) == 2 and all("200" in item[0] for item in results)
              and concurrent_elapsed >= 1.2,
              "%.2fs" % concurrent_elapsed)

        time.sleep(0.4)  # 事件在连接关闭时发；给桥一点时间落账
        status = call("/proxy/local", timeout=15)
        check("账本记到请求与字节",
              status.get("requests", 0) >= 1
              and sum((status.get("hosts") or {}).values()) > 0, status)

        # 检查器（v0.8.98）：事件列表 + 重置端点。
        status = call("/proxy/local", timeout=15)
        events = status.get("events") or []
        check("检查器有请求事件",
              any(event.get("host") == "127.0.0.1"
                  and (event.get("bytesIn") or 0) > 0 for event in events),
              events[:2])
        status = call("/proxy/local/reset", {}, timeout=15)
        check("检查器可清空",
              status.get("requests") == 0 and status.get("blocked") == 0
              and (status.get("events") or []) == [], status)

        status, proxy_port = configure({
            "enabled": True, "bytesPerSecond": 0, "latencyMs": 0,
            "blockHosts": ["127.0.0.1"],
        })
        status_line, _ = fetch_via_proxy(proxy_port, url)
        check("主机规则阻断", "403" in status_line, status_line)
        time.sleep(0.4)
        status = call("/proxy/local", timeout=15)
        check("阻断计数", status.get("blocked", 0) >= 1, status.get("blocked"))

        # WebKit 真的走本地代理：阻断 example.com 后导航，账本里应出现它。
        status, proxy_port = configure({
            "enabled": True, "bytesPerSecond": 0, "latencyMs": 0,
            "blockHosts": ["example.com"],
        })
        call("/navigate", {"url": "http://example.com/"}, timeout=30)
        time.sleep(2.5)
        status = call("/proxy/local", timeout=15)
        hosts = status.get("hosts") or {}
        check("WebKit 走本地代理（example.com 被记账并阻断）",
              "example.com" in hosts and status.get("blocked", 0) >= 1,
              (list(hosts), status.get("blocked")))

        # URLSession 下载也走本地代理（v0.8.97）：阻断一个不存在的域名，定时下载
        # 到点后应被代理挡下——证明 DownloadStore 的会话优先本地代理。
        status, proxy_port = configure({
            "enabled": True, "preset": "custom", "bytesPerSecond": 0, "latencyMs": 0,
            "blockHosts": ["blocked.example"],
        })
        blocked_before = call("/proxy/local", timeout=15).get("blocked", 0)
        # 必须用 https：ATS 会直接拒绝明文 http（错误在到达代理之前）。
        call("/downloads/schedule",
             {"url": "https://blocked.example/file.bin", "inSeconds": 0}, timeout=15)
        failed = False
        for _ in range(50):
            time.sleep(0.5)
            rows = call("/downloads", timeout=15).get("downloads") or []
            row = next((item for item in rows if item.get("file") == "file.bin"), None)
            if row and row.get("state") == "failed":
                failed = True
                break
        # 引擎的失败结果可能先于代理的 request 事件回到应用——轮询等账本落账。
        status = call("/proxy/local", timeout=15)
        for _ in range(10):
            if (status.get("blocked", 0) > blocked_before
                    and "blocked.example" in (status.get("hosts") or {})):
                break
            time.sleep(0.3)
            status = call("/proxy/local", timeout=15)
        check("URLSession 下载走本地代理（被阻断）",
              failed and "blocked.example" in (status.get("hosts") or {})
              and status.get("blocked", 0) > blocked_before,
              (failed, status.get("hosts"), status.get("blocked")))

        # Rust 下载引擎（v0.8.97）：无阻断时下载应完成，并带上 SHA-256。
        status, proxy_port = configure({
            "enabled": True, "preset": "custom", "bytesPerSecond": 0, "latencyMs": 0,
            "blockHosts": [], "allowHosts": [],
        })
        call("/downloads/schedule", {"url": url, "inSeconds": 0}, timeout=15)
        completed = None
        for _ in range(60):
            time.sleep(0.5)
            rows = call("/downloads", timeout=15).get("downloads") or []
            row = next((item for item in rows if item.get("file") == "data"), None)
            if row and row.get("state") == "completed":
                completed = row
                break
        expected_sha = hashlib.sha256(body).hexdigest()
        ok = False
        if completed and completed.get("path"):
            with open(completed["path"], "rb") as handle:
                ok = handle.read() == body
        check("Rust 下载引擎完成并给出 SHA-256",
              ok and (completed or {}).get("sha256") == expected_sha,
              (completed, expected_sha))

        # 每下载限速（v0.8.99）：桥设置后行上可见（实际节流由 Rust 单测覆盖）。
        if completed:
            call("/downloads/limit",
                 {"id": completed["id"], "bytesPerSecond": 100_000}, timeout=15)
            row = next((item for item in call("/downloads").get("downloads") or []
                        if item.get("id") == completed["id"]), None)
            check("下载限速可设置", (row or {}).get("speedLimit") == 100_000, row)

        # 引擎暂停/恢复（v0.8.97）：慢速 1MB 下暂停，字节冻结；恢复后续传完成。
        call("/downloads/schedule",
             {"url": url.rsplit("/", 1)[0] + "/slow", "inSeconds": 0}, timeout=15)
        target = None
        for _ in range(40):
            time.sleep(0.5)
            rows = call("/downloads", timeout=15).get("downloads") or []
            target = next((item for item in rows if item.get("file") == "slow"), None)
            if target and target.get("bytes", 0) > 0:
                break
        check("引擎下载进行中", target is not None and target.get("state") == "inProgress",
              target)
        if target:
            call("/downloads/pause", {"id": target["id"]}, timeout=15)
            time.sleep(1.2)
            paused = next((item for item in call("/downloads", timeout=15).get("downloads") or []
                           if item.get("id") == target["id"]), None)
            frozen = (paused or {}).get("bytes", -1)
            time.sleep(1.0)
            again = next((item for item in call("/downloads", timeout=15).get("downloads") or []
                          if item.get("id") == target["id"]), None)
            check("暂停后字节冻结",
                  (paused or {}).get("paused") is True
                  and (again or {}).get("bytes") == frozen, (paused, again))
            call("/downloads/resume", {"id": target["id"]}, timeout=15)
            done = None
            for _ in range(40):
                time.sleep(0.5)
                row = next((item for item in call("/downloads", timeout=15).get("downloads") or []
                            if item.get("id") == target["id"]), None)
                if row and row.get("state") == "completed":
                    done = row
                    break
            expected_slow = hashlib.sha256(slow_body).hexdigest()
            check("恢复后续传完成",
                  done is not None and done.get("sha256") == expected_slow, done)

        # HTTPS 检查（批 3b）：经桥生成 CA；CONNECT 后用该 CA 校验代理签的叶证书，
        # mock 命中时不碰源站（example.com 不会被解析）。
        ca = call("/proxy/mitm/ca", {"action": "generate"}, timeout=60)
        check("生成本地 CA",
              ca.get("ok") is True
              and "BEGIN CERTIFICATE" in (ca.get("certPem") or ""), ca.get("error"))
        ca_dir = tempfile.mkdtemp(prefix="desire-mitm-ca-")
        ca_path = os.path.join(ca_dir, "mitm-ca.pem")
        with open(ca_path, "w", encoding="utf-8") as handle:
            handle.write(ca.get("certPem") or "")

        status, proxy_port = configure({
            "enabled": True, "preset": "custom", "bytesPerSecond": 0, "latencyMs": 0,
            "blockHosts": [], "allowHosts": [],
            "httpsInspection": True, "mitmHosts": ["example.com"],
            "mocks": [{"urlContains": "/mocked", "status": 200,
                       "contentType": "text/plain", "body": "mitm-mock-body"},
                      {"urlContains": "/big", "status": 200,
                       "contentType": "text/plain", "body": "y" * 40000},
                      {"urlContains": "/held", "status": 200,
                       "contentType": "text/plain", "body": "held-allowed"}],
        })
        check("HTTPS 检查已启用",
              status.get("running") is True
              and (status.get("settings") or {}).get("httpsInspection") is True,
              status.get("error"))
        try:
            context = ssl.create_default_context(cafile=ca_path)
            with socket.create_connection(("127.0.0.1", proxy_port), timeout=15) as raw:
                raw.sendall(b"CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
                head = b""
                while b"\r\n\r\n" not in head:
                    head += raw.recv(1024)
                check("CONNECT 隧道建立", b"200" in head.split(b"\r\n")[0], head[:80])
                with context.wrap_socket(raw, server_hostname="example.com") as tls:
                    tls.sendall(b"GET /mocked HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n")
                    data = b""
                    while True:
                        chunk = tls.recv(65536)
                        if not chunk:
                            break
                        data += chunk
            check("MITM 返回 mock 正文", b"mitm-mock-body" in data, data[:160])
        except Exception as error:
            check("MITM 返回 mock 正文", False, repr(error))

        # 长连接（v0.8.98）：同一 CONNECT 上两个请求，第二次才 close。
        try:
            with socket.create_connection(("127.0.0.1", proxy_port), timeout=15) as raw:
                raw.sendall(b"CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
                head = b""
                while b"\r\n\r\n" not in head:
                    head += raw.recv(1024)
                with context.wrap_socket(raw, server_hostname="example.com") as tls:
                    tls.sendall(b"GET /mocked HTTP/1.1\r\nHost: example.com\r\n\r\n")
                    first_status, first_body = read_response(tls)
                    tls.sendall(b"GET /mocked HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n")
                    second_status, second_body = read_response(tls)
            check("MITM 长连接（同一 CONNECT 两个请求）",
                  b"200" in first_status and b"200" in second_status
                  and b"mitm-mock-body" in first_body and b"mitm-mock-body" in second_body,
                  (first_status[:40], second_status[:40]))
        except Exception as error:
            check("MITM 长连接（同一 CONNECT 两个请求）", False, repr(error))

        # 请求/响应体捕获（v0.8.100）：POST body、mock 响应体、32KB 截断。
        try:
            with socket.create_connection(("127.0.0.1", proxy_port), timeout=15) as raw:
                raw.sendall(b"CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
                head = b""
                while b"\r\n\r\n" not in head:
                    head += raw.recv(1024)
                with context.wrap_socket(raw, server_hostname="example.com") as tls:
                    payload = b'{"hello":"world"}'
                    tls.sendall(b"POST /mocked HTTP/1.1\r\nHost: example.com\r\n"
                                b"Content-Type: application/json\r\n"
                                b"Content-Length: " + str(len(payload)).encode()
                                + b"\r\nConnection: close\r\n\r\n" + payload)
                    read_response(tls)
            with socket.create_connection(("127.0.0.1", proxy_port), timeout=15) as raw:
                raw.sendall(b"CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
                head = b""
                while b"\r\n\r\n" not in head:
                    head += raw.recv(1024)
                with context.wrap_socket(raw, server_hostname="example.com") as tls:
                    tls.sendall(b"GET /big HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n")
                    read_response(tls)
        except Exception as error:
            check("体捕获请求成功", False, repr(error))

        captured = {}
        for _ in range(20):
            time.sleep(0.2)
            events = call("/proxy/local", timeout=15).get("events") or []
            for event in events:
                event_url = event.get("url") or ""
                if event_url.endswith("/mocked") and event.get("requestBody"):
                    captured["mocked"] = event
                if event_url.endswith("/big") and event.get("responseBody"):
                    captured["big"] = event
            if "mocked" in captured and "big" in captured:
                break
        check("体捕获：请求体与响应体",
              (captured.get("mocked") or {}).get("requestBody") == '{"hello":"world"}'
              and (captured.get("mocked") or {}).get("responseBody") == "mitm-mock-body",
              captured.get("mocked"))
        check("体捕获：请求头",
              "Content-Type: application/json" in
              ((captured.get("mocked") or {}).get("requestHeaders") or ""),
              (captured.get("mocked") or {}).get("requestHeaders"))
        big = captured.get("big") or {}
        check("体捕获：超 32KB 截断",
              big.get("bodyTruncated") is True
              and len(big.get("responseBody") or "") == 32 * 1024
              and (big.get("responseBody") or "").startswith("yyy"),
              (big.get("bodyTruncated"), len(big.get("responseBody") or "")))

        # 事件从 sidecar 读线程经 MainActor 落到 LocalProxy，给一两拍。
        status = call("/proxy/local", timeout=15)
        events = status.get("events") or []
        for _ in range(10):
            if any(event.get("method") == "GET" and event.get("status") == 200
                   for event in events):
                break
            time.sleep(0.2)
            status = call("/proxy/local", timeout=15)
            events = status.get("events") or []
        check("检查器事件带方法与状态",
              any(event.get("method") == "GET" and event.get("status") == 200
                  for event in events),
              [(event.get("method"), event.get("status")) for event in events[:2]])

        time.sleep(0.4)
        status = call("/proxy/local", timeout=15)
        check("URL 级日志与 mock 计数",
              any("https://example.com/mocked" in url for url in (status.get("urls") or []))
              and status.get("mocked", 0) >= 1,
              (status.get("urls"), status.get("mocked")))
        # 断点（v0.8.100）：挂起 → block / mock / allow 三种决策。
        rules = call("/proxy/breakpoints/rules",
                     {"rules": [{"pattern": "/held"}]}, timeout=30)
        check("断点规则已设置", rules.get("ok") is True and rules.get("count") == 1, rules)
        time.sleep(0.5)
        port_now = call("/proxy/local", timeout=15).get("port") or proxy_port

        def held_request(method="GET", body=None):
            """发一个 {method} /held（在后台线程里，等断点决策；body 可选）。"""
            wanted = {}

            def run():
                try:
                    with socket.create_connection(("127.0.0.1", port_now), timeout=20) as raw:
                        raw.sendall(b"CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
                        head = b""
                        while b"\r\n\r\n" not in head:
                            head += raw.recv(1024)
                        with context.wrap_socket(raw, server_hostname="example.com") as tls:
                            lines = [f"{method} /held HTTP/1.1",
                                     "Host: example.com",
                                     "Connection: close"]
                            if body is not None:
                                lines.append(f"Content-Length: {len(body)}")
                            payload = ("\r\n".join(lines) + "\r\n\r\n").encode()
                            if body is not None:
                                payload += body.encode()
                            tls.sendall(payload)
                            wanted["value"] = read_response(tls)
                except Exception as error:
                    wanted["error"] = repr(error)

            thread = threading.Thread(target=run, daemon=True)
            thread.start()
            pending = None
            for _ in range(60):
                data = call("/proxy/breakpoints", timeout=15)
                pending = next((item for item in data.get("pending") or []
                                if (item.get("url") or "").endswith("/held")
                                and item.get("method") == method), None)
                if pending:
                    break
                time.sleep(0.1)
            return thread, wanted, pending

        thread, wanted, pending = held_request()
        check("断点挂起待决策", pending is not None, pending)
        if pending:
            call("/proxy/breakpoints/resolve",
                 {"id": pending["id"], "decision": "block"}, timeout=15)
        thread.join(timeout=15)
        status_line, response_body = wanted.get("value", (b"", b""))
        check("断点：block 返回 403",
              b"403" in status_line and b"Blocked by a breakpoint" in response_body,
              (status_line[:40], response_body[:80]))

        thread, wanted, pending = held_request()
        if pending:
            call("/proxy/breakpoints/resolve",
                 {"id": pending["id"], "decision": "mock",
                  "status": 418, "body": "bp-mock"}, timeout=15)
        thread.join(timeout=15)
        status_line, response_body = wanted.get("value", (b"", b""))
        check("断点：mock 返回指定正文",
              b"418" in status_line and b"bp-mock" in response_body,
              (status_line[:40], response_body[:80]))

        thread, wanted, pending = held_request()
        if pending:
            call("/proxy/breakpoints/resolve",
                 {"id": pending["id"], "decision": "allow"}, timeout=15)
        thread.join(timeout=15)
        status_line, response_body = wanted.get("value", (b"", b""))
        check("断点：allow 后走 mock 规则",
              b"200" in status_line and b"held-allowed" in response_body,
              (status_line[:40], response_body[:80]))

        # 断点体改写（v0.9.0 件 6）：挂起事件带请求体预览；modify 替换请求体后
        # Content-Length 重算、记录里的 requestBody 是替换后的体。响应体改写由
        # Rust 单测覆盖（/held 走 mock 规则、不产生上游往返；命中 mock 规则时
        # 以 mock 响应为准——v1 语义）。
        thread, wanted, pending = held_request(method="POST", body="original-body")
        check("断点体改写：挂起带请求体预览",
              pending is not None and pending.get("requestBody") == "original-body", pending)
        if pending:
            call("/proxy/breakpoints/resolve",
                 {"id": pending["id"], "decision": "modify",
                  "requestBody": "rewritten-body"}, timeout=15)
        thread.join(timeout=15)
        status_line, response_body = wanted.get("value", (b"", b""))
        check("断点体改写：替换后正常返回 mock 响应",
              b"200" in status_line and b"held-allowed" in response_body,
              (status_line[:40], response_body[:80]))
        recorded_body = None
        for _ in range(20):
            time.sleep(0.2)
            for event in call("/proxy/local", timeout=15).get("events") or []:
                if (event.get("url") or "").endswith("/held") and event.get("method") == "POST":
                    recorded_body = event.get("requestBody")
            if recorded_body:
                break
        check("断点体改写：记录里是替换后的请求体",
              recorded_body == "rewritten-body", recorded_body)

        # 上游代理认证（v0.8.100）：本地代理链路 → 假上游要求 Basic。
        expected_auth = "Basic " + base64.b64encode(b"user:pass").decode()

        class AuthUpstream(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_CONNECT(self):  # noqa: N802
                auth = self.headers.get("Proxy-Authorization") or ""
                self.server.seen_auth.append(auth)
                if auth != expected_auth:
                    self.send_response(407)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                host, _, port_text = self.path.partition(":")
                try:
                    target = socket.create_connection((host, int(port_text)), timeout=10)
                except Exception:
                    self.send_response(502)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                self.send_response(200, "Connection Established")
                self.end_headers()
                self.connection.settimeout(None)

                def pump(source, destination):
                    try:
                        while True:
                            chunk = source.recv(65536)
                            if not chunk:
                                break
                            destination.sendall(chunk)
                    except Exception:
                        pass
                    finally:
                        try:
                            destination.shutdown(socket.SHUT_WR)
                        except Exception:
                            pass

                threading.Thread(target=pump,
                                 args=(self.connection, target), daemon=True).start()
                pump(target, self.connection)
                target.close()

            def log_message(self, *args):  # noqa: D401
                pass

        upstream_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), AuthUpstream)
        upstream_server.seen_auth = []
        upstream_port = upstream_server.server_address[1]
        threading.Thread(target=upstream_server.serve_forever, daemon=True).start()
        try:
            def proxy_get(port):
                parsed = urllib.parse.urlparse(url)
                with socket.create_connection(("127.0.0.1", port), timeout=30) as sock:
                    sock.sendall(("GET %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n"
                                  % (url, parsed.netloc)).encode())
                    data = b""
                    while True:
                        chunk = sock.recv(65536)
                        if not chunk:
                            break
                        data += chunk
                return data

            call("/settings/proxy", {"enabled": True, "kind": "http",
                                     "host": "127.0.0.1", "port": upstream_port,
                                     "username": "user", "password": "pass"}, timeout=30)
            _, chain_port = configure({"enabled": True, "preset": "wifi"})
            data = proxy_get(chain_port)
            check("上游认证：带凭据链路成功",
                  b"200" in data.split(b"\r\n")[0] and body in data,
                  (data[:60], len(data)))
            check("上游认证：Proxy-Authorization 正确",
                  expected_auth in upstream_server.seen_auth,
                  upstream_server.seen_auth[:3])

            call("/settings/proxy", {"enabled": True, "kind": "http",
                                     "host": "127.0.0.1", "port": upstream_port,
                                     "username": "user", "password": "wrong"}, timeout=30)
            _, chain_port = configure({"enabled": True, "preset": "wifi"})
            data = proxy_get(chain_port)
            check("上游认证：错误密码被上游拒绝",
                  b"502" in data.split(b"\r\n")[0], data[:80])
        finally:
            call("/settings/proxy", {"enabled": False, "username": "", "password": ""},
                 timeout=15)
            upstream_server.shutdown()
            upstream_server.server_close()

        call("/proxy/mitm/ca", {"action": "delete"}, timeout=30)

        status, _ = configure({"enabled": False})
        check("关闭后不再运行", status.get("running") is False, status)
        try:
            with urllib.request.urlopen(url, timeout=15) as response:
                direct = response.read()
            check("关闭后直连正常", direct == body, len(direct))
        except Exception as error:
            check("关闭后直连正常", False, repr(error))
    finally:
        server.shutdown()
        try:
            call("/proxy/local", {"enabled": False}, timeout=15)
        except Exception:
            pass

    failed = [item for item in res if not item[1]]
    print("\nRESULT %d/%d" % (len(res) - len(failed), len(res)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
