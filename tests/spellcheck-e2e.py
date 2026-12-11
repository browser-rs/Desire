#!/usr/bin/env python3
"""拼写检查 E2E（v0.9.15 ①-2）：桥端 NSSpellChecker 文本检查，不联网。

覆盖：错词/建议/出现次数/范围；URL 与代码样 token 不查；空文本空态。
不测试 WebKit 实时下划线（没有公开 API，本版也不做）。
用法：python3 tests/spellcheck-e2e.py
"""

import json
import sys
import urllib.request

sys.path.insert(0, __import__("pathlib").Path(__file__).resolve().parent)
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    result = call("POST", "/spellcheck", {"text": "recieve recieve https"})
    findings = result.get("findings") or []
    words = {f.get("word"): f for f in findings}
    ok("桥端拼写检查可用", result.get("ok") is True, result)
    ok("识别 recieve", "recieve" in words, findings)
    ok("recieve 出现次数", words.get("recieve", {}).get("occurrences") == 2,
       words.get("recieve"))
    ok("建议非空", bool(words.get("recieve", {}).get("suggestions")),
       words.get("recieve"))
    ok("范围是数字", isinstance(words.get("recieve", {}).get("location"), int)
       and words.get("recieve", {}).get("length") == 7,
       words.get("recieve"))
    ok("URL token 不查", "https" not in words, findings)
    empty = call("POST", "/spellcheck", {"text": ""})
    ok("空文本空态", empty.get("findings") == [], empty)

    failed = [label for label, passed in checks if not passed]
    print(f"\n拼写检查 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
