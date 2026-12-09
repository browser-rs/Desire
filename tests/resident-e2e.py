#!/usr/bin/env python3
"""常驻模式 E2E（v0.9.8 件 ④-1）：开发实例不注册登录项；设置落盘；`--background`
启动后不建可见主窗但桥/标签仍在。补跑汇总文案由 harness 覆盖。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/resident-e2e.py
（或 bash tests/run-targeted.sh resident）
"""

import json
import pathlib
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard.guard_single_dev_instance()
    data_dir = guard.instance_data_dir()
    bundle = guard.dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        state = call("GET", "/app/resident")
        ok("开发包不允许注册登录项",
           state.get("canUseLoginItem") is False
           and state.get("loginItemStatus") == "unavailable", state)
        attempt = call("POST", "/app/resident/login-item", {"enabled": True})
        ok("开发包注册被拒且给出原因",
           attempt.get("openAtLogin") is False and bool(attempt.get("lastError")), attempt)

        configured = call("POST", "/app/resident", {"startInMenuBar": True,
                                                    "notifyMissedRuns": False})
        ok("常驻设置可写",
           configured.get("startInMenuBar") is True
           and configured.get("notifyMissedRuns") is False, configured)

        guard.quit_dev_instance()
        subprocess.run(["open", "-g", bundle, "--args", "--automation",
                        f"--data-dir={data_dir}", "--background"], capture_output=True)
        relaunched = guard.wait_bridge(30)
        ok("后台启动实例就绪", bool(relaunched), str(relaunched)[:200])
        if not relaunched:
            raise SystemExit(1)
        time.sleep(1.6)
        state = call("GET", "/app/resident")
        ok("--background 启动后标记为 menu-bar resident",
           state.get("startedHidden") is True and state.get("startInMenuBar") is True, state)
        live = call("GET", "/state")
        ok("无 key 主窗但桥与标签仍在",
           live.get("hasKeyWindow") is False and live.get("tabs") is not None, live.get("hasKeyWindow"))
    finally:
        # 恢复前台呈现/设置，避免影响后续套件（实例可能仍后台）
        try:
            call("POST", "/app/resident", {"startInMenuBar": False})
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\n常驻模式 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
