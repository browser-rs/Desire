#!/usr/bin/env python3
"""应用内代理 E2E（v0.8.95 件 9）。

封闭实例（后台）上：本地起一个记录请求的假 HTTP 代理（同时支持 CONNECT 与
absolute-URI GET）与一个 fixture 站点 → 打开代理 → 网页导航经代理（CONNECT
日志）、更新检查的 URLSession 请求经代理（absolute-URI 日志）→ 关闭代理后
导航直连（代理日志不再增长）。不碰系统代理，也不碰 /Applications。

用法：python3 tests/proxy-e2e.py [--keep]
"""

import json
import pathlib
import select
import socket as socketlib
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"

PAGE = b"""<!doctype html><html><head><title>PROXY-OK</title></head>
<body>proxy e2e</body></html>"""


def http(method, url, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def wait_condition(label, fn, timeout=25, interval=0.4):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"{label} timed out (last={last!r})")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:  # noqa: BLE001
        pass
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:  # noqa: BLE001
            return
        time.sleep(0.3)


def fixture_server():
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):  # noqa: A003
            pass

        def do_GET(self):  # noqa: N802
            if self.path.startswith("/latest.json"):
                body = json.dumps({"tag_name": "v9.9.9",
                                   "html_url": "http://127.0.0.1/notes",
                                   "assets": []}).encode()
            else:
                body = PAGE
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("0.0.0.0", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


class FakeProxy:
    """记录请求的最小 HTTP 代理：CONNECT 隧道 + absolute-URI GET。"""

    def __init__(self):
        self.log = []
        self.lock = threading.Lock()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), self._handler())
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def entries(self):
        with self.lock:
            return list(self.log)

    def _record(self, kind, target):
        with self.lock:
            self.log.append((kind, target))

    def _handler(self):
        proxy = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):  # noqa: A003
                pass

            def do_CONNECT(self):  # noqa: N802
                proxy._record("CONNECT", self.path)
                host, _, port = self.path.partition(":")
                try:
                    upstream = socket.create_connection((host, int(port)), timeout=10)
                except Exception:  # noqa: BLE001
                    self.send_error(502)
                    return
                self.send_response(200, "Connection Established")
                self.end_headers()
                sockets = [self.connection, upstream]
                try:
                    while True:
                        readable, _, _ = select.select(sockets, [], [], 10)
                        if not readable:
                            break
                        for src in readable:
                            data = src.recv(65536)
                            if not data:
                                return
                            (upstream if src is self.connection else self.connection).sendall(data)
                except OSError:
                    pass
                finally:
                    upstream.close()

            def do_GET(self):  # noqa: N802
                if not self.path.startswith("http://"):
                    self.send_error(400)
                    return
                proxy._record("GET", self.path)
                rest = self.path[len("http://"):]
                hostport, _, path = rest.partition("/")
                host, _, port = hostport.partition(":")
                try:
                    upstream = socket.create_connection((host, int(port or 80)), timeout=10)
                except Exception:  # noqa: BLE001
                    self.send_error(502)
                    return
                request = f"GET /{path} HTTP/1.1\r\nHost: {hostport}\r\n"
                for key, value in self.headers.items():
                    if key.lower() in ("proxy-connection", "host", "connection"):
                        continue
                    request += f"{key}: {value}\r\n"
                request += "Connection: close\r\n\r\n"
                upstream.sendall(request.encode())
                chunks = []
                while True:
                    data = upstream.recv(65536)
                    if not data:
                        break
                    chunks.append(data)
                upstream.close()
                self.connection.sendall(b"".join(chunks))

        return Handler


def tab_title(index=0):
    tabs = bridge("GET", "/state").get("tabs") or []
    return next((t.get("title") for t in tabs if t.get("index") == index), None)


def main():
    keep = "--keep" in sys.argv
    checks = []

    def ok(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    out = subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), "--fresh"],
                         capture_output=True, text=True, check=True).stdout
    data_dir = next(line.split(":", 1)[1].strip() for line in out.splitlines()
                    if line.startswith("dataDir:"))
    fixture = fixture_server()
    proxy = FakeProxy()
    # WebKit 对 loopback / 私有网段**直连**（实测 192.168.x 不产生 CONNECT），
    # 所以网页侧用公网 example.com 断言 CONNECT；URLSession 侧用 loopback
    # fixture（URLSession 不绕本地地址），断言 absolute-URI GET。
    page_url = "http://example.com/"
    feed_url = f"http://127.0.0.1:{fixture.server_address[1]}/latest.json"
    try:
        wait_bridge(data_dir)
        # 更新检查的 apiURL 是启动期静态值；WKWebView 的 proxyConfigurations 也
        # 要求"在建 webview 之前"设好（SDK：改动会中断进行中的网络操作）。两者都
        # 写进隔离偏好后重启同一实例——这也是真实用户的生效路径（重启后生效）。
        quit_app()
        subprocess.run(["defaults", "write", ISOLATED_PREFS, "update.apiURL", "-string", feed_url],
                       check=True)
        subprocess.run(["defaults", "write", ISOLATED_PREFS, "update.seenTag", "-string", "v9.9.9"],
                       check=True)
        proxy_json = json.dumps({"enabled": True, "kind": "http",
                                 "host": "127.0.0.1", "port": proxy.port})
        subprocess.run(["defaults", "write", ISOLATED_PREFS, "proxy.settings", "-string", proxy_json],
                       check=True)
        subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), data_dir],
                       check=True, stdout=subprocess.DEVNULL)
        wait_bridge(data_dir)
        ok("代理设置已加载", bridge("GET", "/settings/proxy").get("valid") is True,
           str(bridge("GET", "/settings/proxy")))

        # 1) 网页经代理：WKWebView 用 CONNECT 隧道（公网目标；私有网段会直连）。
        bridge("POST", "/navigate", {"url": page_url})
        connect = wait_condition(
            "代理收到 CONNECT",
            lambda: next((e for e in proxy.entries()
                          if e[0] == "CONNECT" and e[1].startswith("example.com:80")), None),
            timeout=30)
        ok("代理日志：网页走 CONNECT", bool(connect), str(proxy.entries()))

        # 2) URLSession 经代理：更新检查请求（absolute-URI GET）。
        bridge("POST", "/update/check", {})
        got = wait_condition(
            "代理收到更新检查",
            lambda: next((e for e in proxy.entries() if e[0] == "GET" and feed_url in e[1]), None))
        ok("代理日志：URLSession 请求经代理", bool(got), str(proxy.entries()))
        ok("更新检查经代理拿到了 feed",
           bridge("GET", "/update").get("latestTag") == "v9.9.9",
           str(bridge("GET", "/update")))

        # 3) 关闭代理：重启后导航直连，代理日志不再增长。
        before = len(proxy.entries())
        bridge("POST", "/settings/proxy", {"enabled": False})
        quit_app()
        subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), data_dir],
                       check=True, stdout=subprocess.DEVNULL)
        wait_bridge(data_dir)
        bridge("POST", "/navigate", {"url": page_url})
        time.sleep(5)
        ok("关闭后不再经代理", len(proxy.entries()) == before,
           f"{before} -> {len(proxy.entries())}: {proxy.entries()[before:]}")
        return 0
    finally:
        fixture.shutdown()
        proxy.server.shutdown()
        try:
            quit_app()
        except Exception:  # noqa: BLE001
            pass
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept data dir: {data_dir}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
        failed = [name for name, good in checks if not good]
        print(f"\n应用内代理 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
