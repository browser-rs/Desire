#!/usr/bin/env python3
"""本地代理 E2E（批 3a）：节流 / 主机规则 / 账本 / 关闭恢复直连。

前置：应用以 --automation 运行（Debug 构建；/proxy/local 只在桥里存在）。
本套件自己起一个本地 HTTP fixture，用 Python 的 urllib 经代理取它——不联网、不占前台。
用法：python3 tests/local-proxy-e2e.py
"""
import http.server
import json
import os
import sys
import socket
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
        call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2

    body = b"x" * (40 * 1024)

    class Fixture(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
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

        time.sleep(0.4)  # 事件在连接关闭时发；给桥一点时间落账
        status = call("/proxy/local", timeout=15)
        check("账本记到请求与字节",
              status.get("requests", 0) >= 1
              and sum((status.get("hosts") or {}).values()) > 0, status)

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
