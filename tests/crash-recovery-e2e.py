#!/usr/bin/env python3
r"""崩溃恢复提示 E2E（v0.9.22 ①-1）：SIGKILL 开发实例 → 重启看到「异常退出」提示 →
从新开始只留一个新标签页；正常退出后不再提示。

只按 DerivedData 路径/数据目录杀开发实例（e2e_guard）。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/crash-recovery-e2e.py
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
        payload = b"<!doctype html><title>crash-keep</title>keep"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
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
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(timeout=1):
        time.sleep(0.3)
    return not bridge_up(timeout=1)


def kill_instance(data_dir):
    """按数据目录找开发实例 PID 并 SIGKILL（模拟崩溃；不碰 /Applications）。"""
    out = subprocess.run(["pgrep", "-fl", "--", f"--data-dir={data_dir}"],
                         capture_output=True, text=True).stdout
    pids = []
    for line in out.splitlines():
        pid, _, command = line.partition(" ")
        if "Desire.app/Contents/MacOS/Desire" in command and "--data-dir=" in command:
            pids.append(int(pid))
    for pid in pids:
        subprocess.run(["kill", "-9", str(pid)])
    return pids


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    data_dir = startup.get("dataDir")
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        # 干净基线：正常退出再重启，sentinel 必须清掉。
        ok("基线：正常退出", quit_and_wait())
        ok("基线：重启起来", launch(data_dir))
        time.sleep(1.2)
        recovery = call("GET", "/startup/recovery")
        ok("正常退出后 launchedAfterCrash=false 且不提示",
           recovery.get("launchedAfterCrash") is False and recovery.get("visible") is False,
           recovery)

        # 打开一个会被恢复的标签页，然后 SIGKILL。
        call("POST", "/new-tab", {"url": f"{base}/keep"})
        time.sleep(1.2)
        pids = kill_instance(data_dir)
        ok("SIGKILL 开发实例（按数据目录命中）", bool(pids), pids)
        deadline = time.time() + 15
        while time.time() < deadline and bridge_up(timeout=1):
            time.sleep(0.3)
        ok("实例已退出", not bridge_up(timeout=1))

        ok("崩溃后重启起来", launch(data_dir))
        time.sleep(1.5)
        recovery = call("GET", "/startup/recovery")
        ok("重启后 launchedAfterCrash=true", recovery.get("launchedAfterCrash") is True, recovery)
        ok("提示可见且报出恢复标签数",
           recovery.get("visible") is True and (recovery.get("tabCount") or 0) >= 1, recovery)

        resolved = call("POST", "/startup/recovery", {"action": "freshStart"})
        state = call("GET", "/state")
        ok("从新开始只留一个新标签页",
           resolved.get("visible") is False and len(state.get("tabs") or []) == 1,
           (resolved, [t.get("url") for t in state.get("tabs") or []]))

        # 正常退出后的下一次启动不再提示。
        ok("再次正常退出", quit_and_wait())
        ok("再次重启", launch(data_dir))
        time.sleep(1.2)
        recovery = call("GET", "/startup/recovery")
        ok("正常退出后不再提示",
           recovery.get("launchedAfterCrash") is False and recovery.get("visible") is False,
           recovery)

        # 「不再提示」写偏好（清理时删回）。
        call("POST", "/startup/recovery", {"action": "disable"})
        ok("不再提示写入偏好", call("GET", "/startup/recovery").get("disabled") is True)
    finally:
        try:
            call("POST", "/startup/recovery", {"action": "dismiss"})
        except Exception:
            pass
        subprocess.run(["defaults", "delete", "me.siwi.Desire.automation",
                        "crashRecovery.disabled"], capture_output=True)
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n崩溃恢复提示 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
