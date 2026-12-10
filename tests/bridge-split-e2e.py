#!/usr/bin/env python3
"""AutomationServer 拆域后的代表端点冒烟（v0.9.10 ⑧-1）。

不校验业务语义（编辑器未开/文件不存在是合理的 business error），只断言
`/state`、`/update`、`/video/state`、`/image/state`、`/dpp/adapters`、
`/agent/messages`、`/jobs`、`/presentation/tables` 仍由路由接管，没有落入
`unknown route`。

前置：封闭实例。
用法：python3 tests/bridge-split-e2e.py
（或 bash tests/run-targeted.sh bridge-split）
"""

import json
import pathlib
import sys
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path):
    req = urllib.request.Request(BASE + path)
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=30) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    paths = ["/state", "/update", "/video/state", "/image/state",
             "/dpp/adapters", "/agent/messages", "/jobs",
             "/presentation/tables?path=" + urllib.parse.quote("/tmp/nope.pptx")]
    for path in paths:
        value = call(path)
        ok(f"{path} 由路由接管",
           "unknown route" not in json.dumps(value, ensure_ascii=False), value)
    failed = [name for name, good in checks if not good]
    print(f"\nAutomationServer 拆域冒烟：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
