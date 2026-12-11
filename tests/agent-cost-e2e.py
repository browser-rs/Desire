#!/usr/bin/env python3
"""内置价目与成本解析 E2E（v0.9.16 ②-1）。

覆盖：日期后缀模型名命中内置价目；用户自定义价目优先；清除后回内置；
最后恢复原模型名。

用法：python3 tests/agent-cost-e2e.py
"""
import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
MODEL = "gpt-4o-2024-08-06"
checks = []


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


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    original = call("GET", "/ai/prices").get("resolvedModel") or ""
    try:
        call("POST", "/ai/model", {"model": MODEL})
        resolved = call("GET", "/ai/prices")
        ok("日期后缀命中内置价目", resolved.get("resolvedSource") == "builtIn",
           resolved)
        price = resolved.get("resolved") or {}
        ok("内置输入价", abs((price.get("input") or 0) - 2.5) < 1e-9, price)
        ok("内置输出价", abs((price.get("output") or 0) - 10.0) < 1e-9, price)

        call("POST", "/ai/prices", {"models": {MODEL: {"input": 1, "output": 2}}})
        custom = call("GET", "/ai/prices")
        ok("自定义价目优先", custom.get("resolvedSource") == "custom", custom)
        custom_price = custom.get("resolved") or {}
        ok("自定义价格生效", custom_price.get("input") == 1, custom_price)
    finally:
        call("POST", "/ai/prices", {"remove": [MODEL]})
        if original:
            call("POST", "/ai/model", {"model": original})

    failed = [label for label, passed in checks if not passed]
    print(f"\nAgent cost E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
