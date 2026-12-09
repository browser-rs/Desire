#!/usr/bin/env python3
"""启动健康 E2E（v0.9.8 R1）：连续异常计数/提示资格，自动化实例不真提示。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/launch-health-e2e.py
（或 bash tests/run-targeted.sh launch-health）
"""

import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=30) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        initial = call("GET", "/update/launch-health")
        ok("初始计数为零", initial.get("consecutiveUnclean") == 0
           and initial.get("threshold") == 2, initial)
        simulated = call("POST", "/update/launch-health/simulate",
                         {"count": 2, "hasBackup": True})
        ok("连续 2 次 + 备份 = 资格成立",
           simulated.get("hasBackup") is True
           and simulated.get("wouldOffer") is True, simulated)
        ok("自动化实例不真正弹提示",
           simulated.get("automation") is True
           and simulated.get("offerRestore") is False, simulated)
        update = call("GET", "/update")
        ok("GET /update 带 launchHealth",
           (update.get("launchHealth") or {}).get("consecutiveUnclean") == 2,
           update.get("launchHealth"))
        low = call("POST", "/update/launch-health/simulate",
                   {"count": 1, "hasBackup": True})
        ok("只异常 1 次不提示", low.get("wouldOffer") is False, low)
        no_backup = call("POST", "/update/launch-health/simulate",
                         {"count": 3, "hasBackup": False})
        ok("没有备份不提示", no_backup.get("wouldOffer") is False, no_backup)
    finally:
        try:
            call("POST", "/update/launch-health/simulate",
                 {"count": 0, "hasBackup": False})
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\n启动健康 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
