#!/usr/bin/env python3
"""定时唤醒 E2E（v0.9.9 ④-1）：下一次 due 计算、开关状态、开发实例不写
系统 LaunchAgent、run-due 入口可用。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/wake-schedule-e2e.py
（或 bash tests/run-targeted.sh wake-schedule）
"""

import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
TAG = f"WAKE{int(time.time())}"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        task = call("POST", "/agent/tasks/create", {
            "name": TAG, "prompt": "wake probe", "minutes": 60,
        })
        ok("任务已创建", task.get("ok") is True, task)
        enabled = call("POST", "/app/wake", {"enabled": True})
        ok("唤醒开关已开", enabled.get("enabled") is True, enabled)
        now = time.time()
        next_fire = enabled.get("nextFire")
        ok("计算出下一次唤醒", isinstance(next_fire, (int, float)) and next_fire > now,
           enabled)
        ok("开发实例不注册系统 LaunchAgent",
           enabled.get("eligible") is False and enabled.get("agentLoaded") is False,
           enabled)
        plist = pathlib.Path(enabled.get("plistPath") or "")
        ok("plist 落在 dataDir/LaunchAgents",
           "LaunchAgents" in str(plist) and "desire-e2e" in str(plist), str(plist))
        ok("开发实例不写 plist", not plist.is_file(), str(plist))

        request = pathlib.Path(instance_data_dir()) / "wake-request"
        request.write_text(str(time.time()), encoding="utf-8")
        deadline = time.time() + 8
        wake = {}
        while time.time() < deadline:
            wake = call("GET", "/app/wake")
            if wake.get("lastWakeReason") == "wake-request":
                break
            time.sleep(0.25)
        ok("已有实例消费 wake-request", wake.get("lastWakeReason") == "wake-request", wake)
        ok("wake-request 文件已删除", not request.exists())
        ok("bridge 回显 pendingWakeRequest=false", wake.get("pendingWakeRequest") is False, wake)
        ok("bridge 回显 exitAfterTasks=false", wake.get("exitAfterTasks") is False, wake)

        run_due = call("POST", "/app/wake/run-due", {})
        ok("run-due 入口可用", run_due.get("enabled") is True, run_due)
        ok("run-due 记录 manual", run_due.get("lastWakeReason") == "manual", run_due)
        disabled = call("POST", "/app/wake", {"enabled": False})
        ok("关闭唤醒", disabled.get("enabled") is False, disabled)
    finally:
        try:
            call("POST", "/agent/tasks/remove", {"name": TAG})
        except Exception:
            pass
        try:
            call("POST", "/app/wake", {"enabled": False})
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\n定时唤醒 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
