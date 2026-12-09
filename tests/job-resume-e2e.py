#!/usr/bin/env python3
"""长任务恢复 E2E（v0.9.8 件 ④-2）：后台命令运行中优雅退出 → 重启 → 作业出现在
`/jobs/interrupted`（resumable）→ Resume 起新作业。只跑短命令，收尾取消。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/job-resume-e2e.py
（或 bash tests/run-targeted.sh job-resume）
"""

import json
import pathlib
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


def wait_until(fn, timeout=30.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.3)
    return None


def main() -> int:
    guard.guard_single_dev_instance()
    data_dir = guard.instance_data_dir()
    bundle = guard.dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    run_id = None
    resumed_id = None
    try:
        started = call("POST", "/jobs/run", {
            "tool": "python3",
            "args": ["-c", "import time; time.sleep(60)"],
            "title": "job-resume-e2e",
            "timeoutMinutes": 5,
        })
        run_id = started.get("jobID")
        ok("后台命令已启动", bool(run_id), started)

        def running():
            rows = call("GET", "/jobs?limit=50").get("jobs") or []
            row = next((j for j in rows if j.get("id") == run_id), None)
            return row if row and row.get("state") == "running" else None
        ok("命令处于 running", bool(wait_until(running)), call("GET", "/jobs?limit=10"))

        ok("优雅退出", guard.quit_dev_instance())
        time.sleep(1.0)
        relaunched = guard.launch_dev_instance(bundle, data_dir)
        ok("重启实例就绪", bool(relaunched), str(relaunched)[:200])
        if not relaunched:
            raise SystemExit(1)

        interrupted = wait_until(lambda: (call("GET", "/jobs/interrupted").get("jobs") or []) or None)
        row = next((j for j in (interrupted or []) if j.get("id") == run_id), None)
        ok("重启后列为 interrupted", row is not None, interrupted)
        ok("命令作业可恢复", bool(row) and row.get("resumable") is True, row)

        if row:
            resumed = call("POST", "/jobs/interrupted/resume", {"id": run_id})
            resumed_id = resumed.get("id")
            ok("Resume 起新作业", resumed.get("ok") is True and bool(resumed_id), resumed)
        if resumed_id:
            call("POST", "/jobs/cancel", {"id": resumed_id})
    finally:
        if resumed_id:
            try:
                call("POST", "/jobs/cancel", {"id": resumed_id})
            except Exception:
                pass

    failed = [name for name, good in checks if not good]
    print(f"\n长任务恢复 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
