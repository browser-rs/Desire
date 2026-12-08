#!/usr/bin/env python3
"""分屏配对跨重启 E2E（v0.9.4 件 1-2）：分屏 → 退出 → 同 dataDir 重启 → 配对仍在。

旧会话（无 splitPartnerTabID）必须解码安全；配对标签缺失时静默降级单栏。

前置：封闭实例在跑（run-targeted 起；脚本中途优雅重启同一实例）。
用法：python3 tests/split-pair-restore-e2e.py
      （或 bash tests/run-targeted.sh split-pair）
"""

import json
import sys
import time
import urllib.request
import pathlib  # noqa: E402
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (dev_bundle, instance_data_dir, launch_dev_instance,  # noqa: E402
                       quit_dev_instance)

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


def tab_urls():
    return [t.get("url") or "" for t in call("GET", "/state").get("tabs") or []]


def restart(bundle, data_dir):
    quit_ok = quit_dev_instance()
    print(f"  · restart: quit={quit_ok} bundle={bundle} data={data_dir}", flush=True)
    if not quit_ok:
        return False
    launched = launch_dev_instance(bundle, data_dir, wait=60)
    print(f"  · restart: launch={'ok' if launched else 'timeout'}", flush=True)
    if launched is None:
        return False
    time.sleep(2)
    return True


def main() -> int:
    data_dir = instance_data_dir()
    bundle = dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例与开发 bundle")
        return 2

    # 两个可区分标签：about:blank#A / #B；当前选中 A，分屏 B。
    call("POST", "/new-tab", {"url": "about:blank#splitA"})
    call("POST", "/new-tab", {"url": "about:blank#splitB"})
    time.sleep(1.2)
    urls = tab_urls()
    try:
        a_index = next(i for i, u in enumerate(urls) if u.endswith("splitA"))
        b_index = next(i for i, u in enumerate(urls) if u.endswith("splitB"))
    except StopIteration:
        print(f"✗ 找不到测试标签：{urls}")
        return 1
    selected = call("POST", "/command", {"name": "selectTab", "index": a_index})
    ok("选中左侧标签", call("GET", "/state").get("selected") == a_index, selected)
    split = call("POST", "/split", {"index": b_index})
    ok("分屏建立", split.get("ok") is True and split.get("partner") == b_index, split)

    if not restart(bundle, data_dir):
        print("✗ 重启失败")
        return 1
    urls2 = tab_urls()
    got = call("GET", "/split")
    partner = got.get("partner")
    partner_url = urls2[partner] if isinstance(partner, int) and 0 <= partner < len(urls2) else ""
    ok("重启后配对仍在", isinstance(partner, int), got)
    ok("配对指向原右侧标签", partner_url.endswith("splitB"), (partner, partner_url, urls2))
    ok("标签全部恢复", any(u.endswith("splitA") for u in urls2)
       and any(u.endswith("splitB") for u in urls2), urls2)

    # 配对标签被关掉 → 重启后不恢复半对（静默单栏）。
    call("POST", "/close-tab", {"index": partner})
    time.sleep(0.8)
    if not restart(bundle, data_dir):
        print("✗ 第二次重启失败")
        return 1
    stale = call("GET", "/split")
    ok("配对缺失时降级单栏", stale.get("partner") in (None, "null") or stale.get("partner") is None,
       stale)

    passed = sum(1 for _, value in checks if value)
    print(f"\n分屏配对 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
