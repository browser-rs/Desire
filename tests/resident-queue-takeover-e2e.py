#!/usr/bin/env python3
"""常驻待跑队列跨进程接管 E2E（v0.9.36 W-04）。

覆盖：条目级 claim（续约/异主 busy/过期或 boot 变化 takeover/running 永不接管）、
markRunning/complete/release 所有权、complete 移除条目、桥不泄露 prompt、快照/清理。
用法：python3 tests/resident-queue-takeover-e2e.py（run-targeted resident-queue-takeover）
前置：封闭实例。不占前台、不联网、不跑真实 agent 回合。
"""
import json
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


def row_for(status, ident):
    return next((r for r in status.get("queue") or [] if r.get("id") == ident), None)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = f"takeover-{int(time.time())}"
    entry_id = None
    try:
        sim = call("POST", "/resident/queue/simulate", {"entries": [{
            "title": f"Takeover Fixture {tag}",
            "prompt": f"TakeoverSecret-{tag}",
            "priority": 0,
        }]})
        ids = sim.get("ids") or []
        entry_id = ids[0] if ids else None
        ok("入队一条待跑回合", bool(entry_id), sim)
        if not entry_id:
            return 1
        status = call("POST", "/resident/queue/debug", {"action": "status"})
        row0 = row_for(status, entry_id)
        ok("状态初始 queued、无 owner、响应不含 prompt 正文",
           row0 and row0.get("state") == "queued" and row0.get("stale") is False
           and "ownerPID" not in row0
           and f"TakeoverSecret-{tag}" not in json.dumps(status), row0)

        bad = call("POST", "/resident/queue/debug",
                   {"action": "writeclaim", "id": "not-a-uuid", "state": "queued"})
        ok("非法 id 返回 invalid-input",
           bad.get("ok") is False and bad.get("code") == "invalid-input", bad)

        # 旧主 running claim 已过期/boot 变化：绝不自动接管
        call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": entry_id, "state": "running",
            "ownerPID": 99999, "bootID": "old-boot", "ageSeconds": 120})
        busy = call("POST", "/resident/queue/debug", {"action": "claim", "id": entry_id})
        row_busy = row_for(busy, entry_id)
        ok("running claim 即使过期/boot 变化也不接管（claim-busy）",
           busy.get("ok") is False and busy.get("code") == "claim-busy"
           and row_busy and row_busy.get("state") == "running"
           and row_busy.get("ownerPID") == 99999 and row_busy.get("stale") is True,
           (busy.get("code"), row_busy))

        # 过期 claimed claim：新 boot 可 takeover
        call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": entry_id, "state": "claimed",
            "ownerPID": 88888, "bootID": "old-boot", "ageSeconds": 120})
        taken = call("POST", "/resident/queue/debug", {"action": "claim", "id": entry_id})
        row_taken = row_for(taken, entry_id)
        ok("过期 claimed claim 被当前 owner takeover，state=claimed、stale=false",
           taken.get("ok") is True and bool((taken.get("claim") or {}).get("ownerPID"))
           and row_taken and row_taken.get("state") == "claimed"
           and row_taken.get("ownerPID") != 88888 and row_taken.get("stale") is False
           and row_taken.get("claimToken")
           and bool((taken.get("claim") or {}).get("bootID")),
           (taken.get("claim"), row_taken))

        renewed = call("POST", "/resident/queue/debug", {"action": "claim", "id": entry_id})
        ok("同一 owner 再次 claim 续约成功",
           renewed.get("ok") is True
           and (renewed.get("claim") or {}).get("state") == "claimed", renewed)

        run = call("POST", "/resident/queue/debug", {"action": "markrunning", "id": entry_id})
        row_run = row_for(run, entry_id)
        ok("markRunning 进入 running；异主 claim/释放被拒",
           run.get("ok") is True and row_run and row_run.get("state") == "running"
           and row_run.get("stale") is False, row_run)
        other_busy = call("POST", "/resident/queue/debug", {
            "action": "claim", "id": entry_id, "ownerPID": 77777, "bootID": "other-boot"})
        ok("running 条目被异主 claim 拒绝 claim-busy",
           other_busy.get("ok") is False and other_busy.get("code") == "claim-busy",
           other_busy)
        wrong_release = call("POST", "/resident/queue/debug", {
            "action": "release", "id": entry_id, "ownerPID": 77777, "bootID": "other-boot"})
        row_wrong = row_for(wrong_release, entry_id)
        ok("异主 release 不清除 claim",
           row_wrong and row_wrong.get("state") == "running"
           and row_wrong.get("claimToken"), row_wrong)

        released = call("POST", "/resident/queue/debug", {"action": "release", "id": entry_id})
        row_rel = row_for(released, entry_id)
        ok("当前 owner release 后条目保留 queued、claim 清除",
           row_rel and row_rel.get("state") == "queued"
           and "claimToken" not in row_rel and "ownerPID" not in row_rel
           and released.get("ok") is True, row_rel)

        # 再次 claim + markRunning + complete → 移除条目
        again = call("POST", "/resident/queue/debug", {"action": "claim", "id": entry_id})
        run2 = call("POST", "/resident/queue/debug", {"action": "markrunning", "id": entry_id})
        done = call("POST", "/resident/queue/debug", {"action": "complete", "id": entry_id})
        ok("runner 落盘后 complete 移除队列条目与 claim",
           again.get("ok") is True and run2.get("ok") is True and done.get("ok") is True
           and row_for(done, entry_id) is None, done)
        entry_id = None

        ok("队列调试桥健康（status）",
           call("POST", "/resident/queue/debug", {"action": "status"}).get("ok") is True)
    finally:
        if entry_id:
            try:
                st = call("POST", "/resident/queue/debug", {"action": "status"})
                if row_for(st, entry_id) is not None:
                    if len(st.get("queue") or []) == 1:
                        call("POST", "/resident/queue/clear", {})
                    else:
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
