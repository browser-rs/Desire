#!/usr/bin/env python3
"""后台作业时限设置 E2E（v0.9.24 ④-2）：GET 默认/范围、POST 写入并回读、
越界/关系非法被拒、恢复默认。

用法：python3 tests/background-limits-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import json
import pathlib
import sys
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    got = call("GET", "/settings/background-limits")
    d = got.get("defaults") or {}
    ok("GET 返回值与范围",
       got.get("inactivitySeconds") == 300 and got.get("hardMaxSeconds") == 7200
       and got.get("approvalSeconds") == 120
       and d.get("inactivitySeconds") == 300
       and (got.get("ranges") or {}).get("inactivitySeconds") == [60, 3600],
       got)
    try:
        updated = call("POST", "/settings/background-limits",
                       {"inactivitySeconds": 600, "hardMaxSeconds": 14400, "approvalSeconds": 300})
        ok("POST 合法值成功",
           updated.get("ok") is True and updated.get("inactivitySeconds") == 600
           and updated.get("hardMaxSeconds") == 14400 and updated.get("approvalSeconds") == 300,
           updated)
        got2 = call("GET", "/settings/background-limits")
        ok("GET 回读已更新", got2.get("inactivitySeconds") == 600
           and got2.get("hardMaxSeconds") == 14400 and got2.get("approvalSeconds") == 300, got2)
        partial = call("POST", "/settings/background-limits", {"approvalSeconds": 60})
        ok("部分更新保留其他项",
           partial.get("ok") is True and partial.get("inactivitySeconds") == 600
           and partial.get("approvalSeconds") == 60, partial)
        low = call("POST", "/settings/background-limits", {"inactivitySeconds": 30})
        high = call("POST", "/settings/background-limits", {"hardMaxSeconds": 999999})
        bad_approval = call("POST", "/settings/background-limits", {"approvalSeconds": 1000})
        ok("越界值被拒",
           low.get("ok") is False and "inactivitySeconds" in (low.get("error") or "")
           and high.get("ok") is False and bad_approval.get("ok") is False,
           (low, high, bad_approval))
        relation = call("POST", "/settings/background-limits",
                        {"inactivitySeconds": 1800, "hardMaxSeconds": 600})
        ok("总墙钟 < 无进展被拒",
           relation.get("ok") is False and ">=" in (relation.get("error") or ""), relation)
        unchanged = call("GET", "/settings/background-limits")
        ok("被拒写入不改生效值",
           unchanged.get("inactivitySeconds") == 600 and unchanged.get("hardMaxSeconds") == 14400
           and unchanged.get("approvalSeconds") == 60, unchanged)
    finally:
        restored = call("POST", "/settings/background-limits", {
            "inactivitySeconds": d.get("inactivitySeconds", 300),
            "hardMaxSeconds": d.get("hardMaxSeconds", 7200),
            "approvalSeconds": d.get("approvalSeconds", 120)})
    ok("恢复默认成功", restored.get("ok") is True and restored.get("inactivitySeconds") == 300
       and restored.get("hardMaxSeconds") == 7200 and restored.get("approvalSeconds") == 120,
       restored)
    failed = [label for label, good in checks if not good]
    print(f"\n后台时限 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
