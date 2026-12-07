#!/usr/bin/env python3
"""作业队列恢复与依赖编排 E2E（v0.9.2 件 7）。

覆盖两条已修行为：
  1) 排队命令可以依赖**任意 kind** 的作业：office 作业终态一到，命令自动启动
     （此前只有命令自己结束才 drain）；
  2) 重启对账覆盖非 command 作业：残留的 office “运行中”行变 interrupted，
     不再永远 running。

前置：封闭实例在跑（脚本会经桥退出并重启同一个 dataDir）。
用法：python3 tests/jobs-recovery-e2e.py
"""

import json
import os
import subprocess
import sys
import time
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as resp:
        return json.load(resp)


def wait_bridge(timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with opener.open(BASE + "/state", timeout=2) as resp:
                state = json.load(resp)
            if state.get("tabs") is not None:
                return state
        except Exception:
            pass
        time.sleep(0.5)
    return None


def job_row(job_id):
    for job in call("/jobs").get("jobs", []):
        if job.get("id") == job_id:
            return job
    return None


def main() -> int:
    state = wait_bridge(10)
    if state is None:
        print("✗ 应用未以 --automation 运行")
        return 2
    startup = state.get("startup") or {}
    data_dir = startup.get("dataDir") or ""
    if not data_dir or startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    try:
        # ── 1) 跨 kind 依赖：命令排在 office 作业之后 ──
        seeded = call("/diag/jobs/seed", {"kind": "office", "state": "running"})
        office_id = seeded.get("id") or ""
        ok("seed office 作业", bool(office_id) and job_row(office_id) is not None, seeded)

        launched = call("/jobs/run", {
            "tool": "python3",
            "args": ["-c", "print('dep-ran')"],
            "title": "dep-command",
            "report": "none",
            "after": [office_id],
            "timeoutMinutes": 1,
        })
        dep_id = launched.get("jobID") or ""
        ok("依赖命令已入队", bool(dep_id), launched)
        time.sleep(0.8)
        row = job_row(dep_id)
        ok("office 未终态时命令不启动", row is not None and row.get("state") == "queued", row)

        call("/diag/jobs/finish", {"id": office_id, "state": "done"})
        completed = None
        for _ in range(60):
            time.sleep(0.3)
            row = job_row(dep_id)
            if row and row.get("state") in ("done", "failed"):
                completed = row
                break
        ok("office 终态触发命令启动", completed is not None and completed.get("state") == "done", completed)
        log = call("/jobs/log?id=" + dep_id + "&lines=40") if dep_id else {}
        text = json.dumps(log, ensure_ascii=False)
        ok("命令确实执行", "dep-ran" in text, text[:200])

        # ── 2) 重启对账：非 command 的运行中作业不再永久 running ──
        seeded2 = call("/diag/jobs/seed", {"kind": "office", "state": "running"})
        office2 = seeded2.get("id") or ""
        ok("seed 第二个 office 作业", bool(office2), seeded2)
        time.sleep(1.5)   # DiskStore 500ms 防抖，确保落盘
        try:
            call("/app/quit", {}, timeout=10)
        except Exception:
            pass
        deadline = time.time() + 30
        while time.time() < deadline:
            try:
                opener.open(BASE + "/state", timeout=1).read()
            except Exception:
                break
            time.sleep(0.3)
        subprocess.run(["bash", os.path.join(ROOT, "tools/launch-hermetic.sh"), data_dir],
                       capture_output=True, timeout=120)
        state = wait_bridge(60)
        ok("实例已重启", state is not None, state is not None)
        if state is None:
            return 1
        row = None
        for _ in range(30):
            row = job_row(office2)
            if row:
                break
            time.sleep(0.3)
        ok("重启后作业行仍在", row is not None, row)
        ok("非 command 作业被标 interrupted",
           row is not None and row.get("state") == "failed"
             and bool(row.get("error")), row)
        ok("interrupted detail 带原 kind",
           row is not None and "office" in (row.get("detail") or ""), row)

        # 清理本脚本创建的行。
        for jid in (office_id, dep_id, office2):
            if jid:
                try:
                    call("/jobs/action", {"action": "delete", "id": jid})
                except Exception:
                    pass
    finally:
        pass

    failed = [name for name, good in checks if not good]
    print(f"\n作业队列恢复 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    if failed:
        for name in failed:
            print("  -", name)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
