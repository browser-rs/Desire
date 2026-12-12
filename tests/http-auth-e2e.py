#!/usr/bin/env python3
"""HTTP Basic 认证提示 E2E（v0.9.19 ①-2）。

此前非证书质询一律默认处理：401 直接变错误页。现在 Basic/Digest 会挂起一个
账号密码提示（桥 `/auth/pending` + `/auth/respond`），同一保护空间的多个挑战
共用一次输入；会话内缓存后不再重复弹。

用法：python3 tests/http-auth-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import base64
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8917
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        realm = "e2e-realm-2" if self.path.startswith("/other") else "e2e-realm"
        # 第二个 realm 要**另一组**凭据：否则缓存的 ada:secret 会被直接接受，
        # 根本不会产生新挑战（WebKit 对同一主机预发 Basic 凭据）。
        credentials = b"bob:pw2" if self.path.startswith("/other") else b"ada:secret"
        expected = "Basic " + base64.b64encode(credentials).decode()
        if self.headers.get("Authorization") == expected:
            body = "<html><body><h1>AUTH-OK-MARKER</h1><p>protected page</p></body></html>".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(401)
        self.send_header("WWW-Authenticate", f'Basic realm="{realm}"')
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


def wait(condition, timeout=15.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = condition()
        except Exception:
            value = None
        if value:
            return value
        time.sleep(0.2)
    return None


def page_text(index):
    return call("POST", "/execute", {"js": "document.body.innerText", "index": index}).get("result") or ""


def main() -> int:
    guard_single_dev_instance()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        opened = call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/"})
        index = int(opened.get("index", -1))
        ok("打开受保护页面", opened.get("ok") is True, str(opened))
        pending = wait(lambda: call("GET", "/auth/pending").get("pending") and
                       call("GET", "/auth/pending"))
        ok("出现认证提示（host/realm）",
           bool(pending) and pending.get("host") == "127.0.0.1"
           and pending.get("realm") == "e2e-realm", str(pending))
        ok("错误口令被拒", call("POST", "/auth/respond", {"user": "", "password": ""}).get("ok") is not True,
           "")

        answered = call("POST", "/auth/respond", {"user": "ada", "password": "secret"})
        ok("提交账号密码", answered.get("ok") is True, str(answered))
        loaded = wait(lambda: "AUTH-OK-MARKER" in page_text(index), 20)
        ok("认证后页面加载", bool(loaded), page_text(index)[:200])
        ok("提示已收起", call("GET", "/auth/pending").get("pending") is False)

        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/again", "index": index})
        time.sleep(1.5)
        ok("会话内缓存：同一 realm 不再弹",
           call("GET", "/auth/pending").get("pending") is False)
        ok("缓存后页面直接打开",
           wait(lambda: "AUTH-OK-MARKER" in page_text(index), 15) is not None,
           page_text(index)[:200])

        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/other", "index": index})
        pending2 = wait(lambda: call("GET", "/auth/pending").get("pending") and
                        call("GET", "/auth/pending"))
        ok("换 realm 重新提示",
           bool(pending2) and pending2.get("realm") == "e2e-realm-2", str(pending2))
        cancelled = call("POST", "/auth/respond", {"cancel": True})
        ok("取消提示", cancelled.get("ok") is True and cancelled.get("cancelled") is True,
           str(cancelled))
        time.sleep(1.0)
        ok("取消后不再挂起", call("GET", "/auth/pending").get("pending") is False)
        ok("取消后页面没有内容", "AUTH-OK-MARKER" not in page_text(index))
        call("POST", "/close-tab", {"index": index})
    finally:
        server.shutdown()
        server.server_close()

    failed = [label for label, passed in checks if not passed]
    print(f"\nHTTP 认证 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
