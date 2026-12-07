#!/usr/bin/env python3
"""DPP 适配器自动停用恢复 E2E（v0.9.2 件 5）。

连续 8 次失败 → autoDisabled；拨开关（setEnabled true）或体检成功应清掉
自动停用与失败计数，适配器重新生效。此前 setEnabled 只清手动 disabled，
开关显示"开"但适配器永远不参与匹配。
前置：封闭实例。用法：python3 tests/dpp-adapter-recovery-e2e.py
"""

import json
import os
import sys
import time
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def adapter_row(name):
    for row in call("GET", "/dpp/adapters").get("adapters", []):
        if row.get("name") == name:
            return row
    return None


def main() -> int:
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    tag = str(int(time.time() * 1000) % 1_000_000)
    name = f"recovery-{tag}"
    fixture_path = f"/tmp/dpp-recovery-{tag}.json"
    fixture = {
        "format": "desire/adapter-1",
        "name": name,
        "hosts": ["recovery.example"],
        "protocolBody": {
            "protocolVersion": "desire/1",
            "views": {"list": {"item": ".card"}},
        },
        "notes": "v0.9.2 recovery fixture",
    }
    with open(fixture_path, "w", encoding="utf-8") as fh:
        json.dump(fixture, fh)

    try:
        imported = call("POST", "/dpp/adapters/import", {"path": fixture_path})
        ok("导入夹具适配器", imported.get("ok") is True, imported)
        row = adapter_row(name)
        ok("初始生效", row is not None and row.get("active") is True, row)

        call("POST", "/diag/dpp/adapter-fail", {"name": name, "count": 8})
        row = adapter_row(name)
        ok("连续失败后自动停用", row is not None and row.get("health") == "autoDisabled", row)
        ok("停用时 active=false", row is not None and row.get("active") is False, row)
        ok("失败计数保留", row is not None and (row.get("failureCount") or 0) >= 8, row)

        # 拨开关（bridge toggle 走 setEnabled）→ 清自动停用 + 计数。
        toggled = call("POST", "/dpp/adapters/toggle", {"name": name, "enabled": True})
        ok("toggle 成功", toggled.get("ok") is True, toggled)
        row = adapter_row(name)
        ok("手动开启后恢复生效", row is not None and row.get("active") is True, row)
        ok("手动开启后健康恢复", row is not None and row.get("health") == "ok"
           and (row.get("failureCount") or 0) == 0, row)

        # 再失败一轮 → 再自动停用；体检成功也应清掉（用 toggle 模拟体检入口的
        # 同一 clearAutoDisabled 路径已覆盖，这里只验再次进入停用态）。
        call("POST", "/diag/dpp/adapter-fail", {"name": name, "count": 8})
        row = adapter_row(name)
        ok("再次自动停用", row is not None and row.get("health") == "autoDisabled", row)
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": name})
        except Exception:
            pass
        try:
            os.unlink(fixture_path)
        except Exception:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\nDPP 适配器恢复 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    if failed:
        for label in failed:
            print("  -", label)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
