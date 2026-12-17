#!/usr/bin/env python3
"""待跑队列可见/可取消/满队列显式拒绝 E2E（v0.9.37 W-09）。

覆盖：GET /resident/queue 列表无 prompt 正文；取消 queued 成功；活跃 claimed 拒绝
claim-active；过期 claimed 允许清理；running 拒绝 entry-running、clear 跳过；
满 50 时新入队 queue-full 且最旧保留；快照 PNG。
用法：python3 tests/resident-queue-control-e2e.py（run-targeted resident-queue-control）
前置：封闭实例。不占前台、不联网、不跑真实 agent 回合。
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = f"w09-{int(time.time())}"
    try:
        call("POST", "/resident/queue/debug", {"action": "clear"})
        sim = call("POST", "/resident/queue/simulate", {"entries": [
            {"title": f"Queue A {tag}", "prompt": f"PROMPT-SECRET-A-{tag}", "priority": 0},
            {"title": f"Queue B {tag}", "prompt": f"PROMPT-SECRET-B-{tag}", "priority": 1},
        ]})
        ids = sim.get("ids") or []
        ok("模拟入队 2 条", sim.get("ok") is True and len(ids) == 2, sim)
        if len(ids) != 2:
            return 1
        listing = call("GET", "/resident/queue")
        items = listing.get("items") or []
        ok("队列桥返回 count/cap/items 且不含 prompt 哨兵值",
           listing.get("ok") is True and listing.get("cap") == 50
           and listing.get("count", 0) >= 2
           and any(i.get("id") == ids[0] for i in items)
           and f"PROMPT-SECRET-A-{tag}" not in json.dumps(listing)
           and "PROMPT-SECRET" not in json.dumps(listing), listing)
        first = next((i for i in items if i.get("id") == ids[0]), {})
        ok("队列行含状态/位置/可取消字段且初始 queued",
           first.get("state") == "queued" and first.get("cancellable") is True
           and first.get("position", 0) >= 1, first)
        ordered_ids = [i.get("id") for i in sorted(items, key=lambda x: x.get("position", 0))
                       if i.get("id") in ids]
        ok("队列按优先级排序（低优先级在前）",
           ordered_ids == ids
           and [i.get("priority") for i in sorted(items, key=lambda x: x.get("position", 0))
                if i.get("id") in ids] == [0, 1], items)

        cancelled = call("POST", "/resident/queue/cancel", {"id": ids[0]})
        after_cancel = call("GET", "/resident/queue")
        ok("取消无 claim queued 条目成功并移除",
           cancelled.get("ok") is True and cancelled.get("state") == "cancelled"
           and all(i.get("id") != ids[0] for i in after_cancel.get("items") or []), cancelled)
        missing = call("POST", "/resident/queue/cancel", {"id": ids[0]})
        bad = call("POST", "/resident/queue/cancel", {"id": "not-a-uuid"})
        ok("不存在条目/非法 id 返回稳定错误码",
           missing.get("code") == "entry-not-found" and bad.get("code") == "invalid-input",
           (missing, bad))

        # 活跃异主 claimed（同一 boot）：拒绝 claim-active
        probe = call("POST", "/resident/queue/debug", {"action": "status"})
        current_boot = probe.get("bootID")
        ok("debug status 回显当前 bootID", bool(current_boot), probe)
        call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": ids[1], "state": "claimed",
            "ownerPID": 77777, "bootID": current_boot, "ageSeconds": 0})
        active = call("POST", "/resident/queue/cancel", {"id": ids[1]})
        ok("活跃 claimed 拒绝 claim-active 且条目保留",
           active.get("ok") is False and active.get("code") == "claim-active"
           and any(i.get("id") == ids[1] for i in call("GET", "/resident/queue").get("items") or []),
           active)

        # 过期 claimed：允许取消并清 claim
        call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": ids[1], "state": "claimed",
            "ownerPID": 77777, "bootID": current_boot, "ageSeconds": 120})
        stale = call("POST", "/resident/queue/cancel", {"id": ids[1]})
        ok("过期 claimed 允许取消并清理 stale claim",
           stale.get("ok") is True and stale.get("claimCleared") is True
           and all(i.get("id") != ids[1] for i in call("GET", "/resident/queue").get("items") or []),
           stale)

        # running：取消拒绝、clear 跳过保留
        running_sim = call("POST", "/resident/queue/simulate", {"entries": [
            {"title": f"Queue Running {tag}", "prompt": f"PROMPT-RUN-{tag}", "priority": 0}]})
        rid = (running_sim.get("ids") or [None])[0]
        call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": rid, "state": "running",
            "ownerPID": 77777, "bootID": "other-boot", "ageSeconds": 0})
        run_cancel = call("POST", "/resident/queue/cancel", {"id": rid})
        ok("running 条目拒绝取消 entry-running",
           run_cancel.get("ok") is False and run_cancel.get("code") == "entry-running",
           run_cancel)
        cleared = call("POST", "/resident/queue/clear", {})
        remaining_ids = {i.get("id") for i in call("GET", "/resident/queue").get("items") or []}
        ok("clear 跳过运行中条目并保留",
           cleared.get("ok") is True and cleared.get("skippedRunning", 0) >= 1
           and rid in remaining_ids, cleared)
        call("POST", "/resident/queue/debug", {"action": "clear"})

        # 满 50 拒绝新入队且保留最旧
        count_before = call("GET", "/resident/queue").get("count", 0)
        need = 50 - count_before
        if need > 0:
            batch = [{"title": f"Fill {i} {tag}", "prompt": f"PROMPT-FILL-{i}-{tag}",
                      "priority": i} for i in range(need)]
            filled = call("POST", "/resident/queue/simulate", {"entries": batch}, timeout=120)
            ok("队列填满到 50", filled.get("ok") is True
               and call("GET", "/resident/queue").get("count") == 50, filled)
        else:
            ok("队列已满（基线 count=50）", count_before == 50)
        full_items = call("GET", "/resident/queue").get("items") or []
        oldest = next((i for i in full_items if i.get("position") == 1), {})
        overflow = call("POST", "/resident/queue/simulate", {"entries": [
            {"title": f"Overflow {tag}", "prompt": f"PROMPT-OVERFLOW-{tag}", "priority": -1}]})
        after_full = call("GET", "/resident/queue")
        ok("满队列新入队 → queue-full，最旧条目仍在且 count 仍 50",
           overflow.get("ok") is False and overflow.get("code") == "queue-full"
           and after_full.get("count") == 50
           and any(i.get("id") == oldest.get("id") for i in after_full.get("items") or []),
           overflow)

        snap = call("GET", "/panel/snapshot?name=residentqueue")
        ok("residentqueue 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            call("POST", "/resident/queue/debug", {"action": "clear"})
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
