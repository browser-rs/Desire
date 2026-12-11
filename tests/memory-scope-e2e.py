#!/usr/bin/env python3
"""站点记忆遗忘 E2E（v0.9.16 ②-2）。

覆盖：forget-site 预览/确认；只删 host 与子域 scoped facts，global/无关域保留；
桥写记忆回显档案。

用法：python3 tests/memory-scope-e2e.py
"""
import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
created = []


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


def add(content, scope, profile=None):
    body = {"content": content, "category": "fact", "scope": scope}
    if profile:
        body["profileID"] = profile
    result = call("POST", "/memory/facts/add", body)
    facts = call("GET", "/memory").get("facts", [])
    row = next((f for f in facts if f.get("content") == content), None)
    if row:
        created.append(row.get("id"))
    return result, row


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    profile = "00000000-0000-4000-8000-000000000016"
    try:
        _, global_row = add("memory scope e2e global fact", "global")
        _, exact = add("memory scope e2e exact fact", "example.com")
        _, sub = add("memory scope e2e sub fact", "sub.example.com")
        _, other = add("memory scope e2e other fact", "myexample.com")
        added, profiled = add("memory scope e2e profile fact", "global", profile)
        ok("桥写记忆回显档案", profiled is not None
           and profiled.get("profileID", "").lower() == profile.lower(),
           profiled or added)

        preview = call("POST", "/memory/forget-site",
                       {"host": "example.com", "confirm": False})
        ok("预览命中精确+子域", preview.get("matched") == 2, preview)
        ok("预览不删 global", (preview.get("global") or 0) >= 2, preview)
        ok("预览不删无关域", preview.get("samples") is not None)
        still = call("GET", "/memory").get("facts", [])
        ok("未确认不删除",
           any(f.get("id") == exact.get("id") for f in still), still)

        confirmed = call("POST", "/memory/forget-site",
                         {"host": "example.com", "confirm": True})
        ok("确认后删除", confirmed.get("matched") == 2, confirmed)
        remaining = call("GET", "/memory").get("facts", [])
        ids = {f.get("id") for f in remaining}
        ok("精确/子域已删",
           exact.get("id") not in ids and sub.get("id") not in ids, remaining)
        ok("global 保留", global_row.get("id") in ids, remaining)
        ok("无关域保留", other.get("id") in ids, remaining)
    finally:
        for fact_id in created:
            if fact_id:
                call("POST", "/memory/facts/delete", {"id": fact_id})

    failed = [label for label, passed in checks if not passed]
    print(f"\nMemory scope E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
