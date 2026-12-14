#!/usr/bin/env python3
r"""划词动作自定义 E2E（v0.9.23 ③-1）：桥读写动作配置。

默认 8 条 → 禁用一条 → 改标题/提示词 → 新增自定义动作（带 {selection} 占位符）→
移到最前 → 超过 12 条被拒 → 内置项不可删 → 删自定义 → 非法标题被拒 →
reset 回默认。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/selection-actions-e2e.py
"""

import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def get_actions():
    return call("GET", "/selection/actions")


def post(body):
    return call("POST", "/selection/actions", body)


def by_id(payload, action_id):
    return next((a for a in payload.get("actions") or [] if a.get("id") == action_id), None)


def main() -> int:
    guard_single_dev_instance()
    try:
        post({"action": "reset"})
        initial = get_actions()
        actions = initial.get("actions") or []
        ids = [a.get("id") for a in actions]
        ok("默认 8 条内置动作按顺序返回",
           initial.get("ok") is True
           and ids == ["search", "copy", "excerpt", "explain", "translate",
                       "rewrite", "ask", "highlight"]
           and all(a.get("isBuiltin") is True for a in actions)
           and initial.get("max") == 12, ids)

        disabled = post({"action": "setEnabled", "id": "explain", "enabled": False})
        explained = by_id(disabled, "explain") or {}
        ok("禁用 explain 生效并持久",
           explained.get("enabled") is False
           and (by_id(get_actions(), "explain") or {}).get("enabled") is False,
           explained)

        updated = post({"action": "update", "id": "explain",
                        "title": "Brief", "prompt": "Briefly explain: {selection}"})
        item = by_id(updated, "explain") or {}
        ok("修改内置动作标题与提示词",
           item.get("title") == "Brief"
           and item.get("prompt") == "Briefly explain: {selection}"
           and item.get("isBuiltin") is True, item)

        added = post({"action": "add", "title": "Meeting Notes",
                      "symbol": "list.bullet",
                      "prompt": "Turn into meeting notes:\n{selection}"})
        custom = next((a for a in added.get("actions") or []
                       if a.get("title") == "Meeting Notes"), {})
        custom_id = custom.get("id") or ""
        ok("新增自定义动作（带 {selection} 占位符）",
           bool(custom_id) and custom.get("isBuiltin") is False
           and custom.get("enabled") is True
           and custom.get("symbol") == "list.bullet"
           and "{selection}" in (custom.get("prompt") or ""), custom)
        ok("新增后总数 9", len(added.get("actions") or []) == 9,
           len(added.get("actions") or []))

        moved = post({"action": "move", "id": custom_id, "index": 0})
        order = [a.get("id") for a in moved.get("actions") or []]
        ok("移到最前并重排 order",
           order and order[0] == custom_id
           and [a.get("order") for a in moved.get("actions") or []] == list(range(9)),
           order)

        rejected = post({"action": "update", "id": custom_id,
                         "title": "x" * 21})
        ok("标题超过 20 字被拒", rejected.get("ok") is False, rejected)

        builtin_remove = post({"action": "remove", "id": "copy"})
        ok("内置动作不可删除", builtin_remove.get("ok") is False, builtin_remove)

        removed = post({"action": "remove", "id": custom_id})
        ok("自定义动作可删除", removed.get("ok") is True
           and by_id(removed, custom_id) is None
           and len(removed.get("actions") or []) == 8, str(removed)[:200])

        # 填到 12 条再试第 13 条
        for index in range(4):
            post({"action": "add", "title": f"Extra {index}", "prompt": "{selection}"})
        full = get_actions()
        overflow = post({"action": "add", "title": "Extra 4", "prompt": "{selection}"})
        ok("超过 12 条被拒",
           len(full.get("actions") or []) == 12
           and overflow.get("ok") is False
           and "12" in (overflow.get("error") or ""), overflow)

        # 只剩一条启用时不可再禁
        post({"action": "reset"})
        for action_id in ["copy", "excerpt", "explain", "translate",
                          "rewrite", "ask", "highlight"]:
            post({"action": "setEnabled", "id": action_id, "enabled": False})
        last_off = post({"action": "setEnabled", "id": "search", "enabled": False})
        ok("至少保留一条启用",
           last_off.get("ok") is False
           and (by_id(get_actions(), "search") or {}).get("enabled") is True, last_off)

        reset = post({"action": "reset"})
        ids_after = [a.get("id") for a in reset.get("actions") or []]
        ok("reset 恢复默认 8 条（全部启用）",
           ids_after == ["search", "copy", "excerpt", "explain", "translate",
                         "rewrite", "ask", "highlight"]
           and all(a.get("enabled") for a in reset.get("actions") or [])
           and (by_id(reset, "explain") or {}).get("title") != "Brief", reset)
    finally:
        try:
            post({"action": "reset"})
        except Exception:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\n划词动作自定义 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
