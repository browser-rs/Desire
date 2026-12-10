#!/usr/bin/env python3
"""唤醒完成契约 E2E（v0.9.14 ②-1）：隐藏实例跑完 due 后退出。

覆盖：
  1) `--wake-due --exit-after-tasks` 隐藏启动后进程真的消失（不是留一个看不见的常驻）；
  2) `/app/wake` 回显 `exitAfterTasks`；
  3) 结束后恢复一个正常封闭实例，供后续套件使用。

前置：封闭实例（脚本会经桥退出并用同一 dataDir 重启）。
用法：python3 tests/wake-exit-e2e.py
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


def call(method, path, body=None, timeout=20):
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
        web = call("GET", "/app/wake")
        ok("普通实例 exitAfterTasks=false", web.get("exitAfterTasks") is False, web)

        guard.quit_dev_instance()
        time.sleep(1)
        subprocess.run(["open", "-g", "-n", bundle, "--args", "--automation",
                        f"--data-dir={data_dir}", "--background",
                        "--wake-due", "--exit-after-tasks"], capture_output=True)
        appeared = False
        exited = False
        deadline = time.time() + 25
        while time.time() < deadline:
            pids = guard.pids_with_data_dir(data_dir)
            if pids:
                appeared = True
            elif appeared:
                exited = True
                break
            time.sleep(0.25)
        ok("wake 实例确实启动过", appeared)
        ok("跑完后自动退出", exited)
        if not exited:
            for pid in guard.pids_with_data_dir(data_dir):
                try:
                    import os
                    os.kill(pid, 9)
                except OSError:
                    pass
    finally:
        time.sleep(1)
        guard.launch_dev_instance(bundle, data_dir)
        restored = guard.wait_bridge(20)
        ok("恢复普通封闭实例", bool(restored))

    failed = [label for label, passed in checks if not passed]
    print(f"\nwake exit E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
