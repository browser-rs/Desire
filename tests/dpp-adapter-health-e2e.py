#!/usr/bin/env python3
"""DPP 适配器健康原因与恢复指引 E2E（v0.9.33 F-03）。

覆盖：
- 旧调用默认 site-layout：3 suspect / 8 autoDisabled（阈值不变）；
- login-required/page-error 记录原因与计数但不计入连续失败、不自动停用；
- 分类计数/reason/guidance/autoDisabledAt 字段；
- 手动启用清自动停用/原因/计数；
- DEBUG reset 与快照 dppadapterhealth。

用法：python3 tests/dpp-adapter-health-e2e.py（bash tests/run-targeted.sh dpp-adapter-health）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def row(name):
    return next((a for a in call("GET", "/dpp/adapters").get("adapters") or []
                 if a.get("name") == name), None)


def main() -> int:
    startup = (call("GET", "/state").get("startup") or {})
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = str(int(time.time() * 1000) % 1_000_000)
    name = f"health-{tag}"
    fixture_path = f"/tmp/dpp-health-{tag}.json"
    fixture = {
        "format": "desire/adapter-1",
        "name": name,
        "hosts": ["health.example"],
        "protocolBody": {"protocolVersion": "desire/1", "views": {"list": {"item": ".card"}}},
        "notes": "v0.9.33 health fixture",
    }
    try:
        with open(fixture_path, "w", encoding="utf-8") as fh:
            json.dump(fixture, fh)
        imported = call("POST", "/dpp/adapters/import", {"path": fixture_path})
        r = row(name)
        ok("导入夹具适配器", imported.get("ok") is True and r is not None, imported)
        ok("初始健康字段齐全",
           r is not None and r.get("health") == "ok" and r.get("healthReason") == ""
           and r.get("guidance") == "" and r.get("consecutiveFailures") == 0
           and r.get("active") is True, r)

        login = call("POST", "/diag/dpp/adapter-fail",
                     {"name": name, "kind": "login-required", "count": 8})
        r = row(name)
        ok("登录墙 8 次：记录原因但不自动停用",
           login.get("ok") is True and r is not None and r.get("health") == "ok"
           and r.get("active") is True and r.get("healthReason") == "login-required"
           and r.get("guidance") == "sign-in-then-retry"
           and r.get("consecutiveFailures") == 0
           and (r.get("failureKinds") or {}).get("login-required") == 8
           and (r.get("autoDisabledAt") or 0) == 0, (login, r))
        page = call("POST", "/diag/dpp/adapter-fail",
                    {"name": name, "kind": "page-error", "count": 8})
        r = row(name)
        ok("页面执行错误 8 次：只记录不计停用",
           page.get("ok") is True and r is not None and r.get("health") == "ok"
           and r.get("active") is True and r.get("healthReason") == "page-error"
           and r.get("guidance") == "reload-or-check-connection"
           and r.get("consecutiveFailures") == 0
           and (r.get("failureKinds") or {}).get("page-error") == 8, (page, r))

        call("POST", "/diag/dpp/adapter-fail",
             {"name": name, "kind": "site-layout", "count": 2})
        r = row(name)
        ok("site-layout 2 次仍 ok 但带原因",
           r is not None and r.get("health") == "ok"
           and r.get("healthReason") == "site-layout"
           and r.get("guidance") == "check-site-changes"
           and r.get("consecutiveFailures") == 2, r)
        call("POST", "/diag/dpp/adapter-fail",
             {"name": name, "kind": "site-layout", "count": 1})
        r = row(name)
        ok("site-layout 第 3 次 suspect（阈值 3 不变）",
           r is not None and r.get("health") == "suspect"
           and r.get("consecutiveFailures") == 3
           and r.get("active") is True, r)
        call("POST", "/diag/dpp/adapter-fail",
             {"name": name, "kind": "site-layout", "count": 5})
        r = row(name)
        ok("site-layout 第 8 次 autoDisabled（阈值 8 不变）",
           r is not None and r.get("health") == "autoDisabled"
           and r.get("active") is False
           and r.get("consecutiveFailures") == 8
           and (r.get("autoDisabledAt") or 0) > 0
           and r.get("guidance") == "verify-then-reenable"
           and (r.get("failureKinds") or {}).get("site-layout") == 8, r)
        kinds = (r or {}).get("failureKinds") or {}
        ok("累计 failureKinds 保留各类历史计数",
           kinds.get("site-layout") == 8 and kinds.get("login-required") == 8
           and kinds.get("page-error") == 8, kinds)

        toggled = call("POST", "/dpp/adapters/toggle", {"name": name, "enabled": True})
        r = row(name)
        ok("手动启用清除停用/原因/连续计数",
           toggled.get("ok") is True and r is not None and r.get("health") == "ok"
           and r.get("active") is True and r.get("consecutiveFailures") == 0
           and r.get("healthReason") == "" and (r.get("autoDisabledAt") or 0) == 0,
           (toggled, r))

        default_fail = call("POST", "/diag/dpp/adapter-fail", {"name": name, "count": 8})
        r = row(name)
        ok("旧调用默认 site-layout 仍在第 8 次停用",
           default_fail.get("ok") is True and r is not None
           and r.get("health") == "autoDisabled"
           and r.get("healthReason") == "site-layout", (default_fail, r))
        reset = call("POST", "/diag/dpp/adapter-fail", {"name": name, "reset": True})
        r = row(name)
        ok("DEBUG reset 清自动停用",
           reset.get("ok") is True and r is not None
           and r.get("health") == "ok" and r.get("active") is True, (reset, r))

        unknown_kind = call("POST", "/diag/dpp/adapter-fail",
                            {"name": name, "kind": "weird-kind", "count": 1})
        r = row(name)
        ok("未知 kind 安全回落 site-layout",
           unknown_kind.get("healthReason") == "site-layout"
           and r is not None and r.get("consecutiveFailures") == 1, (unknown_kind, r))

        snap = call("GET", "/panel/snapshot?name=dppadapterhealth&width=420&height=130")
        ok("dppadapterhealth 快照可拍且含原因/指引",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("status") == "autoDisabled"
           and snap.get("reason") == "site-layout"
           and snap.get("guidance") == "verify-then-reenable", snap)
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": name})
        except Exception:
            pass
        try:
            os.unlink(fixture_path)
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\nDPP 健康原因 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
