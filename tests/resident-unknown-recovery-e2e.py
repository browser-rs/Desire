#!/usr/bin/env python3
"""未知副作用恢复指引 E2E（v0.9.31 W-02）。

DEBUG 种子造 unknown ledger+checkpoint → /resident/status /away-summary 暴露脱敏条目 →
非法动作/未知 call 零写 → completed/retry/cancel 显式动作更新账本与 checkpoint 并持久化、
不自动重放/不泄漏参数原文/重复解决拒绝；离屏 Jobs 快照。
前置：封闭实例。用法：python3 tests/resident-unknown-recovery-e2e.py
"""
import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {str(detail)[:300]}"))


def call(method, path, body=None, timeout=45):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def state():
    return call("GET", "/resident/status")


def items(st=None):
    return (st if st is not None else state()).get("unknownSideEffects") or []


def find_item(call_id, st=None):
    return next((r for r in items(st) if r.get("callID") == call_id), None)


def storage_json(name):
    data_dir = instance_data_dir()
    if not data_dir:
        return None
    root = pathlib.Path(data_dir) / "storage"
    hits = list(root.glob(name)) if root.exists() else []
    if not hits:
        return None
    try:
        return json.loads(hits[0].read_text())
    except Exception:
        return None


def seed(tag, title, tool):
    cid = f"call-{tag}-{int(time.time() * 1000)}"
    res = call("POST", "/resident/unknown/simulate",
               {"callID": cid, "title": title, "tool": tool,
                "argsDigest": "d" * 64})
    return cid, res


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    created_jobs = []
    try:
        c1, s1 = seed("done", "Nightly outbound", "sendOutbound")
        job1 = (s1 or {}).get("id")
        if job1:
            created_jobs.append(job1)
        st = state()
        item = find_item(c1, st)
        ok("种子 unknown 进入 /resident/status 脱敏列表",
           s1.get("ok") is True and item is not None
           and item.get("tool") == "sendOutbound"
           and item.get("jobTitle") == "Nightly outbound"
           and item.get("reason") == "in-flight-at-quit"
           and item.get("guidance") == "verify-external-result"
           and item.get("status") == "unknown", (s1, item))
        raw_status = json.dumps(st, ensure_ascii=False)
        ok("status 不泄漏 prompt 原文或参数 body",
           "e2e-unknown" not in raw_status and "hidden" not in raw_status, raw_status[:200])
        away = call("GET", "/resident/away-summary")
        ok("away-summary 同步暴露未知副作用条目",
           any(r.get("callID") == c1 for r in (away.get("unknownSideEffects") or [])), away.get("unknownSideEffects"))

        # 非法动作/未知 call 零写。
        before_count = len(items())
        bad_action = call("POST", "/resident/unknown/resolve", {"callID": c1, "action": "maybe"})
        bad_call = call("POST", "/resident/unknown/resolve", {"callID": "no-such-call", "action": "completed"})
        ok("非法 action / 未知 call 拒绝且条目不变",
           bad_action.get("ok") is False and bad_action.get("code") == "invalid-action"
           and bad_call.get("ok") is False and bad_call.get("code") == "invalid-call"
           and find_item(c1) is not None and len(items()) == before_count,
           (bad_action, bad_call))

        # completed 人工核对：账本 completed + resolution；checkpoint interrupted/pending 清除。
        res = call("POST", "/resident/unknown/resolve",
                   {"callID": c1, "jobID": job1, "action": "completed", "source": "bridge"})
        ok("completed：返回 changedJobIDs/remaining 并从列表移除",
           res.get("ok") is True and job1 in (res.get("changedJobIDs") or [])
           and res.get("remaining") == before_count - 1 and find_item(c1) is None,
           res)
        ledger = storage_json("jobs.residentLedger.json")
        cp = (storage_json("jobs.residentCheckpoints.json") or {}).get(job1) if job1 else None
        entry = next((e for e in (ledger or []) if e.get("callID") == c1), None)
        ok("completed：账本 status=completed + resolution 审计字段",
           entry is not None and entry.get("status") == "completed"
           and entry.get("resolvedAction") == "completed"
           and entry.get("resolvedBy") == "bridge" and entry.get("resolvedAt") is not None,
           entry)
        ok("completed：checkpoint 脱离 unknown、pendingCall 清空且记 side-effect",
           cp is not None and cp.get("phase") == "interrupted"
           and cp.get("pendingCall") is None
           and c1 in (cp.get("sideEffectCallIDs") or []),
           cp)
        repeat = call("POST", "/resident/unknown/resolve", {"callID": c1, "action": "completed"})
        ok("已解决 call 重复动作被拒 invalid-state",
           repeat.get("ok") is False and repeat.get("code") == "invalid-state", repeat)

        # retry：用户显式允许重试（账本 failed + resolution retry）；不自动启动后台运行。
        c2, s2 = seed("retry", "Retry job", "callWebhook")
        job2 = (s2 or {}).get("id")
        if job2:
            created_jobs.append(job2)
        sid = call("POST", "/resident/unknown/simulate", {
            "callID": f"call-retry2-{int(time.time()*1000)}", "title": "Retry job 2",
            "tool": "callWebhook", "argsDigest": "e" * 64})
        job_extra = sid.get("id")
        call("POST", "/resident/unknown/resolve", {"callID": sid.get("callID"), "action": "cancel"})
        if job_extra:
            created_jobs.append(job_extra)
        time.sleep(0.2)
        before_status = state()
        last_resume_before = before_status.get("lastResumeAt")
        retry = call("POST", "/resident/unknown/resolve", {"callID": c2, "action": "retry", "source": "ui"})
        time.sleep(0.4)
        after_status = state()
        ledger = storage_json("jobs.residentLedger.json")
        entry2 = next((e for e in (ledger or []) if e.get("callID") == c2), None)
        cp2 = (storage_json("jobs.residentCheckpoints.json") or {}).get(job2) if job2 else None
        ok("retry：账本 failed/resolution=retry、checkpoint 中断待续",
           retry.get("ok") is True and entry2 is not None
           and entry2.get("status") == "failed" and entry2.get("resolvedAction") == "retry"
           and entry2.get("resolvedBy") == "ui"
           and cp2 is not None and cp2.get("phase") == "interrupted"
           and cp2.get("pendingCall") is None, (retry, entry2, cp2))
        ok("retry：动作本身不自动启动/重放后台运行",
           after_status.get("lastResumeAt") == last_resume_before
           and after_status.get("running", 0) == before_status.get("running", 0),
           (before_status.get("lastResumeAt"), after_status.get("lastResumeAt"),
            before_status.get("running"), after_status.get("running")))

        # cancel：账本 failed+resolution cancel；checkpoint failed。
        c3, s3 = seed("cancel", "Cancel job", "placeOrder")
        job3 = (s3 or {}).get("id")
        if job3:
            created_jobs.append(job3)
        cancel = call("POST", "/resident/unknown/resolve", {"callID": c3, "action": "cancel"})
        ledger = storage_json("jobs.residentLedger.json")
        entry3 = next((e for e in (ledger or []) if e.get("callID") == c3), None)
        cp3 = (storage_json("jobs.residentCheckpoints.json") or {}).get(job3) if job3 else None
        ok("cancel：账本 failed/resolution=cancel、checkpoint failed",
           cancel.get("ok") is True and entry3 is not None
           and entry3.get("status") == "failed" and entry3.get("resolvedAction") == "cancel"
           and cp3 is not None and cp3.get("phase") == "failed"
           and cp3.get("pendingCall") is None, (cancel, entry3, cp3))
        ok("cancel/retry 后该条目不再出现在待确认列表且无敏感原文",
           find_item(c2) is None and find_item(c3) is None
           and "hidden" not in json.dumps(ledger, ensure_ascii=False),
           items())

        # 离屏 Jobs 面板快照（保留一条未知项供渲染）。
        c4, s4 = seed("snap", "Snapshot job", "sendOutbound")
        job4 = (s4 or {}).get("id")
        if job4:
            created_jobs.append(job4)
        snap = call("GET", "/panel/snapshot?name=residentunknown&width=660&height=580")
        p = pathlib.Path(snap.get("path") or "")
        ok("residentunknown 快照可拍且含待确认条目",
           p.is_file() and p.stat().st_size > 1000
           and snap.get("width", 0) > 0 and snap.get("height", 0) > 0,
           snap)
        call("POST", "/resident/unknown/resolve", {"callID": c4, "action": "completed"})
    finally:
        # 清理本次种子作业（只按本次记录的 job id，不动用户数据）。
        for jid in created_jobs:
            try:
                call("POST", "/resident/clear", {"id": jid})
            except Exception:
                pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n未知副作用恢复 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
