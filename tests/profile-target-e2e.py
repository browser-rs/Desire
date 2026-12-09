#!/usr/bin/env python3
"""Agent 档案定向 E2E（v0.9.9 ②-1）：listProfiles / newTab profile / newWindow
profile / switchProfile；新窗使用目标档案，原窗口档案不被改。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/profile-target-e2e.py
（或 bash tests/run-targeted.sh profile-target）
"""

import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
TAG = f"PT{int(time.time())}"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def windows():
    return call("GET", "/diag/windows").get("windows") or []


def wait_until(fn, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def chain(steps):
    return call("POST", "/diag/tool-chain", {"steps": steps})


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    work = f"{TAG}-Work"
    personal = f"{TAG}-Personal"
    try:
        call("POST", "/profiles/active", {"name": ""})
        call("POST", "/profiles/add", {"name": work})
        call("POST", "/profiles/add", {"name": personal})
        original = next((w for w in windows() if w.get("tabs") and not w.get("isKey")), None) \
            or next((w for w in windows() if w.get("tabs")), None)
        ok("原窗口存在且为 Default", bool(original) and original.get("profileName") == "Default",
           original)
        original_key = (original or {}).get("sessionKey")

        response = chain([
            {"tool": "listProfiles"},
            {"tool": "newTab", "args": {"profile": work, "url": "about:blank"}},
            {"tool": "newWindow", "args": {"profile": personal, "url": "about:blank"}},
        ])
        text = response.get("text") or ""
        ok("listProfiles 列出档案", work in text and personal in text, text[:300])
        ok("newTab 跨档案开新窗", "profile " + work in text, text[:400])

        work_row = wait_until(lambda: next(
            (w for w in windows() if w.get("profileName") == work and w.get("tabs")), None))
        personal_row = wait_until(lambda: next(
            (w for w in windows() if w.get("profileName") == personal and w.get("tabs")), None))
        ok("Work 窗口使用目标档案", bool(work_row), windows())
        ok("Personal 窗口使用目标档案", bool(personal_row), windows())
        ok("原窗口档案未被改",
           bool(original_key) and any(w.get("sessionKey") == original_key
                                     and w.get("profileName") == "Default" for w in windows()),
           windows())

        switched = chain([{"tool": "switchProfile", "args": {"profile": work}}])
        switched_text = switched.get("text") or ""
        ok("switchProfile 回执", "Switched this window to " + work in switched_text, switched)
        marker = "session "
        switched_key = switched_text.split(marker, 1)[1].split(")", 1)[0].strip()             if marker in switched_text else ""
        switched_row = wait_until(lambda: next(
            (w for w in windows() if w.get("sessionKey") == switched_key
             and w.get("profileName") == work), None))
        ok("执行窗口切到 Work", bool(switched_row), (switched_key, windows()))
    finally:
        for name in (work, personal):
            try:
                call("POST", "/profiles/remove", {"name": name})
            except Exception:
                pass

    failed = [name for name, good in checks if not good]
    print(f"\n档案定向 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
