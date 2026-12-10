#!/usr/bin/env python3
"""成本预演 E2E（v0.9.10 ②-1）。

新会话 → 当前模型填单价 → `/agent/cost-estimate` 返回 rough 基线/token/输入金额；
移除单价 → 只回 token；空草稿 → null；不发送任何模型请求。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/cost-preflight-e2e.py
（或 bash tests/run-targeted.sh cost-preflight）
"""

import json
import math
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


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def active_model():
    data = call("GET", "/ai/profiles")
    active = data.get("active")
    row = next((p for p in data.get("profiles") or []
                if p.get("id") == active or p.get("active")), None)
    return (row or {}).get("model") or ""


def price_row(model):
    data = call("GET", "/ai/prices")
    return next((p for p in data.get("prices") or []
                 if p.get("model") == model), None)


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    model = active_model()
    previous = price_row(model)
    try:
        ok("当前模型可用", bool(model), model)
        if not model:
            raise SystemExit(1)
        call("POST", "/agent/new", {})
        call("POST", "/ai/prices", {"models": {model: {"input": 2, "output": 8}}})

        text = "hello this is a cost preflight test"
        result = call("POST", "/agent/cost-estimate", {"text": text})
        chars = 24_000 + len(text)
        tokens = math.ceil(chars / 2.5)
        usd = tokens / 1_000_000 * 2
        ok("首轮预演返回 rough 基线",
           result.get("ok") is True and result.get("basis") == "rough"
           and result.get("chars") == chars and result.get("promptTokens") == tokens,
           result)
        ok("输入金额按已填单价计算",
           abs(float(result.get("inputUSD") or 0) - usd) < 1e-9, result)

        call("POST", "/ai/prices", {"models": {model: {"input": 0, "output": 0}}})
        unpriced = call("POST", "/agent/cost-estimate", {"text": text})
        ok("无单价只回 token、不伪造 $0",
           unpriced.get("inputUSD") is None
           and unpriced.get("promptTokens") == tokens, unpriced)

        empty = call("POST", "/agent/cost-estimate", {"text": ""})
        ok("空草稿不显示预演", empty.get("estimate") is None, empty)
    finally:
        if model:
            if previous:
                call("POST", "/ai/prices", {"models": {
                    model: {"input": previous.get("input", 0),
                            "output": previous.get("output", 0)}}})
            else:
                call("POST", "/ai/prices", {"remove": [model]})

    failed = [name for name, good in checks if not good]
    print(f"\n成本预演 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
