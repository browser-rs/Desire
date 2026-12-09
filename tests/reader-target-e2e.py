#!/usr/bin/env python3
"""Reader 翻译目标 E2E（v0.9.6 件 ①）：桥设置/回读目标、白名单校验、跟随系统
（空）与非法码拒绝；不改网页/划词/电子书的设置。

前置：封闭实例（run-targeted 会带 --fresh 启动），不需要前台。
用法：python3 tests/reader-target-e2e.py
（或 bash tests/run-targeted.sh reader-target）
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
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=30) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        set_ja = call("POST", "/reader/translate", {"target": "ja"})
        ok("设置日文目标", set_ja.get("ok") is True
           and set_ja.get("target") == "ja"
           and set_ja.get("followSystem") is False, set_ja)
        state = call("GET", "/reader")
        ok("Reader 状态回读", state.get("translationTarget") == "ja", state)
        legacy = call("POST", "/reader/translate", {"target": "system"})
        ok("system 回到跟随系统", legacy.get("ok") is True
           and legacy.get("target") == "" and legacy.get("followSystem") is True, legacy)
        bad = call("POST", "/reader/translate", {"target": "fr"})
        ok("非法目标拒绝", "error" in bad, bad)
        still = call("GET", "/reader")
        ok("拒绝不改偏好", still.get("translationTarget") == "", still)
        zh = call("POST", "/reader/translate", {"target": "zh-Hant"})
        ok("繁体目标", zh.get("ok") is True and zh.get("target") == "zh-Hant", zh)
        reset = call("POST", "/reader/translate", {"target": ""})
        ok("清空目标", reset.get("ok") is True and reset.get("followSystem") is True, reset)
    finally:
        pass

    failed = [name for name, good in checks if not good]
    print(f"\nReader 目标 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
