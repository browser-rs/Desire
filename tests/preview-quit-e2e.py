#!/usr/bin/env python3
"""预览窗退出回归（v0.9.6 R2）：打开表单预览窗后经桥退出，进程必须在 5 秒内
消失——v0.9.5 的 SwiftUI 模态 sheet 曾让 AppKit 在 terminate 前拒绝退出。

自管实例（`instance: self`）：启动一个新的封闭实例 → 打开 /forms/preview →
POST /app/quit → 计时。不占前台。
用法：python3 tests/preview-quit-e2e.py
（或 bash tests/run-targeted.sh preview-quit）
"""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (bridge_pid, dev_instance_pids, guard_single_dev_instance,  # noqa: E402
                       kill_dev_instances, wait_bridge)

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
PORT = 8878
checks = []

PAGE = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Quit fixture</title></head>
<body><form>
  <label>Name <input id="name" name="name" type="text" value=""></label>
</form></body></html>
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=30) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_ready(timeout=20.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if call("POST", "/execute", {
                "js": "document.readyState === 'complete' && !!document.querySelector('#name')"
                      " && typeof window.__desireFormCapture === 'function'"}).get("result") is True:
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/form"):
            body = PAGE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(404)
        self.end_headers()

    def log_message(self, *args):
        pass


def pid_alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    data_dir = tempfile.mkdtemp(prefix="desire-preview-quit-")
    try:
        launched = subprocess.run(
            [str(ROOT / "tools/launch-hermetic.sh"), data_dir],
            capture_output=True, text=True, check=True)
        ok("封闭实例已启动", "dataDir:" in launched.stdout, launched.stderr[-200:])
        state = wait_bridge(40)
        ok("桥就绪", state is not None, state)
        if not state:
            return 1
        pid = bridge_pid()
        ok("拿到实例 pid", pid is not None, pid)
        if pid is None:
            return 1
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/form"})
        ok("fixture 就绪", wait_ready(), {})
        preview = call("POST", "/forms/preview", {"fields": [
            {"selector": "#name", "value": "Ada"},
        ]})
        ok("预览窗已打开", preview.get("ok") is True
           and bool(preview.get("draftID")), preview)
        started = time.time()
        try:
            call("POST", "/app/quit", {})
        except Exception:
            pass  # 退出中的连接被掐断是预期
        deadline = time.time() + 8
        while time.time() < deadline and pid_alive(pid):
            time.sleep(0.1)
        elapsed = time.time() - started
        ok("进程在 5 秒内退出", not pid_alive(pid) and elapsed < 5.0,
           {"alive": pid_alive(pid), "elapsed": round(elapsed, 2)})
    finally:
        kill_dev_instances()
        server.shutdown()
        server.server_close()
        shutil.rmtree(data_dir, ignore_errors=True)
        subprocess.run(["defaults", "delete", "me.siwi.Desire.automation"],
                       capture_output=True)

    failed = [name for name, good in checks if not good]
    print(f"\n预览窗退出 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
