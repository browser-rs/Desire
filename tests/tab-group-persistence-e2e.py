#!/usr/bin/env python3
"""标签组跨重启持久化 + 关标签清成员 E2E（v0.9.2 件 2）。

建组并加入两个标签 → 退出 → 同 dataDir 重启 → 组内成员仍在（稳定 tabID）；
再关掉一个标签 → 组计数减一。
前置：封闭实例；脚本会经桥退出并重启同一个 dataDir。
用法：python3 tests/tab-group-persistence-e2e.py
"""

import json
import os
import subprocess
import sys
import time
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as resp:
        return json.load(resp)


def wait_bridge(timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with opener.open(BASE + "/state", timeout=2) as resp:
                state = json.load(resp)
            if state.get("tabs") is not None:
                return state
        except Exception:
            pass
        time.sleep(0.5)
    return None


def group_row(name):
    for row in call("/tab-groups").get("groups", []):
        if row.get("name") == name:
            return row
    return None


def main() -> int:
    state = wait_bridge(10)
    if state is None:
        print("✗ 应用未以 --automation 运行")
        return 2
    startup = state.get("startup") or {}
    data_dir = startup.get("dataDir") or ""
    if not data_dir or startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    name = f"group-persist-{int(time.time()) % 100000}"
    try:
        call("/new-tab", {})
        call("/new-tab", {})
        created = call("/tabgroups/create", {"name": name})
        ok("建组", created.get("ok") is True, created)
        call("/tabgroups/add", {"name": name, "index": 0})
        call("/tabgroups/add", {"name": name, "index": 1})
        row = group_row(name)
        ok("组内两个标签", row is not None and row.get("tabCount") == 2, row)

        time.sleep(1.5)   # 会话/组的 500ms 防抖落盘
        try:
            call("/app/quit", {}, timeout=10)
        except Exception:
            pass
        deadline = time.time() + 30
        while time.time() < deadline:
            try:
                opener.open(BASE + "/state", timeout=1).read()
            except Exception:
                break
            time.sleep(0.3)
        subprocess.run(["bash", os.path.join(ROOT, "tools/launch-hermetic.sh"), data_dir],
                       capture_output=True, timeout=120)
        state = wait_bridge(60)
        ok("实例已重启", state is not None, state is not None)
        if state is None:
            return 1
        row = group_row(name)
        ok("重启后组成员仍在", row is not None and row.get("tabCount") == 2, row)

        call("/close-tab", {"index": 1})
        time.sleep(0.5)
        row = group_row(name)
        ok("关标签后成员减少", row is not None and row.get("tabCount") == 1, row)
    finally:
        try:
            call("/tab-groups/delete", {"name": name})
        except Exception:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\n标签组持久化 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
