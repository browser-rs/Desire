#!/usr/bin/env python3
"""作业面板搜索与批量取消 E2E（v0.9.4 件 4-1）：/jobs?q= 过滤、/jobs/cancel ids[]
逐条回执。暂停/恢复不在本轮（sidecar 无暂停协议，UI 不放假按钮）。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/jobs-panel-e2e.py
      （或 bash tests/run-targeted.sh jobs-panel）
"""

import json
import pathlib
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def job(id_):
    rows = call("GET", "/jobs?limit=300").get("jobs") or []
    return next((j for j in rows if str(j.get("id", "")).lower() == id_.lower()), {})


def ensure_full_access():
    """确认档下 /jobs/run 会弹命令行白名单审批卡（run_case 不等回复），
    用例自己把访问档设成完全访问；封闭实例的偏好是隔离域，不影响用户。"""
    if call("GET", "/agent/messages").get("accessLevel") == 2:
        return
    call("POST", "/agent/send", {"text": "/access full"})
    deadline = time.time() + 3
    while time.time() < deadline:
        if call("GET", "/agent/messages").get("accessLevel") == 2:
            return
        time.sleep(0.1)
    raise SystemExit("✗ 无法把访问档切到完全访问")


def main() -> int:
    guard_single_dev_instance()
    ensure_full_access()
    tag = uuid.uuid4().hex[:6]
    starts = []
    try:
        for suffix in ("alpha", "beta"):
            started = call("POST", "/jobs/run", {
                "tool": "sleep", "args": ["90"],
                "title": f"JOBS-TEST-{suffix}-{tag}", "report": "none",
            })
            ok(f"{suffix} 作业已启动", bool(started.get("jobID")), started)
            starts.append(str(started.get("jobID") or ""))
        time.sleep(1.2)

        alpha = job(starts[0])
        ok("作业进入 running", alpha.get("state") == "running", alpha)

        found = call("GET", f"/jobs?q=JOBS-TEST-alpha-{tag}").get("jobs") or []
        ok("搜索命中单条", len(found) == 1 and found[0].get("id") == starts[0], found)
        none = call("GET", f"/jobs?q=NO-SUCH-{tag}").get("jobs") or []
        ok("搜索无命中为空", none == [], none)

        cancelled = call("POST", "/jobs/cancel", {"ids": starts})
        results = cancelled.get("results") or []
        ok("批量取消返回逐条回执",
           cancelled.get("ok") is True and len(results) == 2
           and cancelled.get("cancelled") == 2, cancelled)
        time.sleep(0.8)
        states = [job(id_).get("state") for id_ in starts]
        ok("两条作业都进入 cancelled", states == ["cancelled", "cancelled"], states)

        # 已完成/不存在 id 不崩：回执 ok=false 并说明。
        mixed = call("POST", "/jobs/cancel", {"ids": [starts[0], str(uuid.uuid4())]})
        rows = mixed.get("results") or []
        ok("不可取消项逐条报错",
           mixed.get("ok") is True and any(r.get("ok") is False for r in rows), mixed)
    finally:
        try:
            call("POST", "/jobs/cancel", {"ids": starts})
        except Exception:
            pass

    passed = sum(1 for _, value in checks if value)
    print(f"\n作业面板 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
