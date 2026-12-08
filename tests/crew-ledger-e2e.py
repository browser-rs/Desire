#!/usr/bin/env python3
"""Crew 运行账本与续跑 E2E（v0.9.4 件 2-2）：账本落盘跨重启、running→interrupted、
续跑只跑 pending/interrupted（done 永不重跑、failed 后继跳过）、最多保留 5 次。

为确定性不调模型：用 DEBUG 端点注入一条"跑到一半"的账本快照，重启后走
`POST /crew/resume`（worker 无可用模型会快速失败，但选择与状态机可断言）。

前置：封闭实例（run-targeted 起）；本脚本会自己重启它。
用法：python3 tests/crew-ledger-e2e.py
      （或 bash tests/run-targeted.sh crew-ledger）
"""

import glob
import json
import os
import pathlib
import subprocess
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, pids_with_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_bridge(timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            return call("GET", "/state", timeout=3)
        except Exception:
            time.sleep(0.4)
    return None


def app_bundle():
    hits = sorted(glob.glob(os.path.expanduser(
        "~/Library/Developer/Xcode/DerivedData/Desire-*/Build/Products/Debug/Desire.app")))
    return hits[-1] if hits else None


def find_run(objective):
    return next((r for r in call("GET", "/crew/history").get("runs") or []
                 if r.get("objective") == objective), None)


def task_state(crew, index):
    for row in crew.get("workers") or []:
        if row.get("index") == index:
            return row.get("state")
    return None


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if not (startup.get("dataDir") and startup.get("prefs") == "isolated"
            and startup.get("secrets") == "file"):
        print("✗ 需要封闭实例（dataDir / prefs=isolated / secrets=file）")
        return 2
    data_dir = startup["dataDir"]
    app = app_bundle()
    if not app:
        print("✗ 找不到 Debug 构建用于重启")
        return 2
    tag = uuid.uuid4().hex[:6]
    objective = f"CREW-LEDGER-{tag}"

    seeded = call("POST", "/diag/crew/seed", {
        "objective": objective,
        "tasks": [
            {"instruction": "done task", "state": "done", "result": "alpha done"},
            {"instruction": "pending task", "state": "pending"},
            {"instruction": "dependent task", "state": "pending", "dependsOn": 1},
            {"instruction": "failed task", "state": "failed", "result": "boom"},
            {"instruction": "blocked by failed", "state": "pending", "dependsOn": 3},
            {"instruction": "was running", "state": "running"},
            {"instruction": "after interrupted", "state": "pending", "dependsOn": 5},
        ],
    })
    run_id = seeded.get("id") or ""
    ok("账本快照注入", seeded.get("ok") is True and bool(run_id), seeded)
    before = find_run(objective)
    ok("重启前：running 还没算可续跑", before is not None and before.get("runnable") == [1, 2],
       before)
    ok("重启前：failed 后继已跳过",
       before is not None and (before.get("skipped") or {}).get("4") is not None, before)

    # 优雅退出 → 同一 data-dir 重启。
    try:
        call("POST", "/app/quit", timeout=10)
    except Exception:
        pass
    deadline = time.time() + 30
    while time.time() < deadline and pids_with_data_dir(data_dir):
        time.sleep(0.4)
    ok("退出：同数据目录无残留", not pids_with_data_dir(data_dir))
    subprocess.run(["open", "-g", app, "--args", "--automation", f"--data-dir={data_dir}"],
                   check=True)
    state2 = wait_bridge(60)
    ok("重启：桥回来了", state2 is not None)
    if not state2:
        return 2

    after = find_run(objective)
    ok("重启后：账本仍在", after is not None, after)
    ok("重启后：running 标成 interrupted",
       after is not None
       and any(t.get("index") == 5 and t.get("state") == "interrupted"
               for t in after.get("tasks") or []),
       after)
    ok("重启后：可续跑 = 未完成且依赖就绪", after is not None
       and after.get("runnable") == [1, 2, 5, 6], after)
    ok("重启后：候选指向这次", call("GET", "/crew/history").get("candidate") == run_id)
    crew_now = call("GET", "/crew")
    ok("启动不自动重跑", crew_now.get("crew") is False, crew_now)

    resumed = call("POST", "/crew/resume", {"id": run_id})
    ok("续跑已启动", resumed.get("ok") is True and "Resumed" in (resumed.get("message") or ""),
       resumed)
    crew = resumed.get("crew") or {}
    ok("续跑：done 任务保留", task_state(crew, 0) == "done")
    ok("续跑：failed 任务不重跑", task_state(crew, 3) == "cancelled")
    ok("续跑：failed 后继跳过", task_state(crew, 4) == "cancelled")

    # 无模型时 worker 会快速失败；等全组落定后断言"该跑的跑了、done 没变"。
    deadline = time.time() + 90
    settled = None
    while time.time() < deadline:
        current = call("GET", "/crew")
        if current.get("crew") and current.get("settled"):
            settled = current
            break
        time.sleep(0.5)
    ok("续跑后 crew 落定", settled is not None, settled)
    if settled:
        workers = {row.get("index"): row for row in settled.get("workers") or []}
        ok("续跑：已完成任务结果未变", workers.get(0, {}).get("state") == "done"
           and "alpha done" in str(workers.get(0, {}).get("result") or ""), workers.get(0))
        for index in (1, 2, 5, 6):
            state = workers.get(index, {}).get("state")
            ok(f"续跑：任务 {index} 已尝试（{state}）",
               state in ("done", "failed", "cancelled"), workers.get(index))
        ok("续跑：任务 3/4 未重跑",
           workers.get(3, {}).get("state") == "cancelled"
           and workers.get(4, {}).get("state") == "cancelled")

    history = call("GET", "/crew/history").get("runs") or []
    ok("续跑写入新账本条目", any(r.get("id") != run_id and r.get("objective") == objective
                                 for r in history), history[:2])

    # 账本上限：连注入 6 条，只留最近 5 条且最新在前。
    last = ""
    for i in range(6):
        last = f"CREW-CAP-{tag}-{i}"
        call("POST", "/diag/crew/seed", {
            "objective": last,
            "tasks": [{"instruction": "pending", "state": "pending"}],
        })
    history = call("GET", "/crew/history").get("runs") or []
    ok("账本最多保留 5 次", len(history) == 5, len(history))
    ok("账本按新→旧排列", bool(history) and history[0].get("objective") == last, history[:1])

    passed = sum(1 for _, value in checks if value)
    print(f"\nCrew 账本 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
