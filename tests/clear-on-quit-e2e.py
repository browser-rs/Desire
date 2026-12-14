#!/usr/bin/env python3
r"""退出时自动清除浏览数据 E2E（v0.9.22 ①-2）：勾选 cookies/localStorage → 正常退出
→ 重启后同一站点的 cookie/localStorage 已清空；不开范围时数据保留。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/clear-on-quit-e2e.py
"""

import http.server
import json
import pathlib
import subprocess
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
ROOT = pathlib.Path(__file__).resolve().parents[1]
HOST = "127.0.0.1"
checks = []


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = b"<!doctype html><title>clear-keep</title>clear"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge_up(timeout=2):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def launch(data_dir):
    subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                   check=True, capture_output=True)
    deadline = time.time() + 40
    while time.time() < deadline:
        if bridge_up(timeout=1):
            return True
        time.sleep(0.4)
    return False


def quit_and_wait():
    try:
        call("POST", "/app/quit", {}, timeout=15)
    except Exception:
        pass
    deadline = time.time() + 25
    while time.time() < deadline and bridge_up(timeout=1):
        time.sleep(0.3)
    return not bridge_up(timeout=1)


def open_page(url):
    call("POST", "/new-tab", {"url": url})
    time.sleep(1.4)
    return call("GET", "/state").get("selected", 0)


def execute(js, index):
    return call("POST", "/execute", {"js": js, "index": index}).get("result")


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    data_dir = startup.get("dataDir")
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    url = f"http://{HOST}:{server.server_address[1]}/keep"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        # 干净基线：确保 sentinel 清掉，避免崩溃恢复横幅干扰。
        ok("基线：正常退出", quit_and_wait())
        ok("基线：重启起来", launch(data_dir))
        time.sleep(1.0)

        index = open_page(url)
        execute("document.cookie='desireclear=1; path=/; max-age=86400';"
                "localStorage.setItem('desireclear','1'); 'ok'", index)
        cookie = execute("document.cookie", index) or ""
        stored = execute("localStorage.getItem('desireclear')", index)
        ok("基线数据已写入", "desireclear=1" in cookie and stored == "1",
           f"cookie={cookie} ls={stored}")

        set_scopes = call("POST", "/settings/clear-on-quit",
                          {"scopes": ["cookies", "localStorage"]})
        ok("设置退出清理范围", set_scopes.get("enabled") is True
           and sorted(set_scopes.get("scopes") or []) == ["cookies", "localStorage"],
           set_scopes)

        ok("带清理退出", quit_and_wait())
        ok("重启（清理由退出路径执行）", launch(data_dir))
        time.sleep(1.0)
        ok("没有遗留的 pending 标记",
           call("GET", "/startup/pending-clear").get("pending") is False)

        index = open_page(url)
        cookie = execute("document.cookie", index) or ""
        stored = execute("localStorage.getItem('desireclear')", index)
        ok("重启后 cookie 已清空", "desireclear" not in cookie, cookie)
        ok("重启后 localStorage 已清空", stored in (None, ""), stored)

        # 控制组：范围清空后数据保留。
        call("POST", "/settings/clear-on-quit", {"scopes": []})
        execute("document.cookie='desirekeep=1; path=/; max-age=86400';"
                "localStorage.setItem('desirekeep','1'); 'ok'", index)
        ok("控制组：正常退出", quit_and_wait())
        ok("控制组：重启", launch(data_dir))
        time.sleep(1.0)
        index = open_page(url)
        cookie = execute("document.cookie", index) or ""
        stored = execute("localStorage.getItem('desirekeep')", index)
        ok("未开清理时 cookie/localStorage 保留",
           "desirekeep=1" in cookie and stored == "1", f"cookie={cookie} ls={stored}")
    finally:
        try:
            call("POST", "/settings/clear-on-quit", {"scopes": []})
        except Exception:
            pass
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n退出自动清除 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
