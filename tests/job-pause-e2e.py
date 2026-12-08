#!/usr/bin/env python3
"""后台命令暂停/恢复 E2E（v0.9.5 件 4-1）：SIGSTOP/SIGCONT 整组、暂停期间不写日志、
超时不推进、恢复继续同一日志；排队作业不能暂停；暂停中可取消。

前置：封闭实例在跑（run-targeted 默认起，带随包 desire-tools）。
用法：python3 tests/job-pause-e2e.py
      （或 bash tests/run-targeted.sh job-pause）
"""

import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
created = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=60):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


def job(job_id):
    return next((j for j in call("/jobs").get("jobs", []) if j.get("id") == job_id), None)


def state(job_id):
    record = job(job_id)
    return (record or {}).get("state")


def wait_state(job_id, wanted, timeout=30.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if state(job_id) in wanted:
            return state(job_id)
        time.sleep(0.15)
    return state(job_id)


def log_lines(job_id):
    tail = call("/jobs/log?id=" + job_id + "&lines=200").get("tail") or ""
    return [line for line in tail.splitlines() if line.strip()]


def start(seconds: float, ticks: int, timeout_minutes: float = 0.1, title: str = "pause-e2e"):
    script = ("import time\n"
              f"for i in range({ticks}):\n"
              "    print('tick', i, flush=True)\n"
              f"    time.sleep({seconds})\n")
    response = call("/jobs/run", {
        "tool": "python3", "args": ["-u", "-c", script],
        "title": title, "timeoutMinutes": timeout_minutes,
    })
    job_id = response.get("jobID")
    if job_id:
        created.append(job_id)
    return job_id, response


def main() -> int:
    guard_single_dev_instance()

    try:
        # 1) 基本生命周期：pause 后日志停止、state=paused；resume 到完成、日志连续。
        job_id, response = start(0.2, 10, title="pause-e2e-basic")
        ok("启动命令", bool(job_id), response)
        if not job_id:
            raise SystemExit(1)
        deadline = time.time() + 10
        while time.time() < deadline and len(log_lines(job_id)) < 2:
            time.sleep(0.1)
        paused = call("/jobs/pause", {"id": job_id})
        ok("暂停成功", paused.get("ok") is True and state(job_id) == "paused", paused)
        before = log_lines(job_id)
        time.sleep(2.0)
        after = log_lines(job_id)
        ok("暂停期间不写日志", len(after) == len(before), (len(before), len(after)))
        resumed = call("/jobs/resume", {"id": job_id})
        ok("恢复成功", resumed.get("ok") is True and state(job_id) == "running", resumed)
        final = wait_state(job_id, {"done", "failed", "cancelled"}, timeout=30)
        ok("恢复后跑完", final == "done", final)
        text = "\n".join(log_lines(job_id))
        ok("日志连续包含首尾 tick", "tick 0" in text and "tick 9" in text, text[-200:])

        # 2) 暂停超过超时上限不失败：脚本活动 ~2s、timeout 0.1min=6s，暂停 6s 墙钟。
        job2, response2 = start(0.2, 10, timeout_minutes=0.1, title="pause-e2e-timeout")
        ok("启动超时用例", bool(job2), response2)
        if job2:
            deadline = time.time() + 10
            while time.time() < deadline and len(log_lines(job2)) < 1:
                time.sleep(0.1)
            call("/jobs/pause", {"id": job2})
            time.sleep(6.0)
            ok("暂停超过 timeout 仍是 paused", state(job2) == "paused", state(job2))
            call("/jobs/resume", {"id": job2})
            final2 = wait_state(job2, {"done", "failed", "cancelled"}, timeout=30)
            ok("恢复后未因暂停判超时", final2 == "done", final2)

        # 3) 暂停中取消：仍能终止。
        job3, response3 = start(0.5, 40, timeout_minutes=2, title="pause-e2e-cancel")
        ok("启动长命令", bool(job3), response3)
        if job3:
            deadline = time.time() + 10
            while time.time() < deadline and len(log_lines(job3)) < 1:
                time.sleep(0.1)
            call("/jobs/pause", {"id": job3})
            call("/jobs/cancel", {"id": job3})
            final3 = wait_state(job3, {"cancelled", "failed", "done"}, timeout=15)
            ok("暂停中可取消", final3 == "cancelled", final3)

        # 4) 排队作业不能暂停（并发 3 满时第 4 个进队列）。
        blockers = [start(0.5, 120, timeout_minutes=5, title=f"pause-e2e-block-{i}")[0]
                    for i in range(3)]
        ok("三个占位命令启动", all(blockers), blockers)
        time.sleep(0.6)
        queued, response4 = start(0.2, 5, title="pause-e2e-queued")
        ok("第四个进入队列", bool(queued) and wait_state(queued, {"queued"}, 5) == "queued",
           (queued, response4))
        if queued:
            rejected = call("/jobs/pause", {"id": queued})
            ok("排队作业拒绝暂停", bool(rejected.get("error")), rejected)
        for job_id in [queued] + blockers:
            if job_id:
                call("/jobs/cancel", {"id": job_id})
    finally:
        for job_id in created:
            try:
                current = state(job_id)
                if current in ("running", "paused", "queued"):
                    call("/jobs/cancel", {"id": job_id})
            except Exception:
                pass

    passed = sum(1 for _, value in checks if value)
    print(f"\n后台命令暂停/恢复 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
