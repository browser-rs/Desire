#!/usr/bin/env python3
"""关闭其他 / 左侧 / 右侧时保留固定标签（v0.9.19 F4）。

回归的缺陷：`TabManager.closeOthers` 与 `closeToTheLeft/Right` 会连固定标签
一起关掉（固定标签是"钉住"的，浏览器惯例是不参与批量关闭）。本用例经桥
构造若干标签并断言固定标签存活、选中项仍落在锚点标签上。

用法：python3 tests/tab-close-pinned-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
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


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def snapshot():
    """按标签顺序合并两份列表：/state 给 selected，/tabs/resources 给 pinned。"""
    state = call("GET", "/state").get("tabs") or []
    resources = call("GET", "/tabs/resources").get("tabs") or []
    rows = []
    for index, item in enumerate(state):
        resource = resources[index] if index < len(resources) else {}
        rows.append({"pinned": bool(resource.get("pinned")),
                     "selected": bool(item.get("selected")),
                     "url": item.get("url") or ""})
    return rows


def reset_to(count):
    while len(call("GET", "/state").get("tabs") or []) > 1:
        call("POST", "/close-tab", {"index": len(call("GET", "/state").get("tabs") or []) - 1})
    # 上一轮钉住的标签会活下来——先复位，否则下一轮基线不干净。
    call("POST", "/tabs/pin", {"index": 0, "pinned": False})
    while len(call("GET", "/state").get("tabs") or []) < count:
        call("POST", "/new-tab", {})


def main() -> int:
    guard_single_dev_instance()
    ok("封闭实例（--data-dir）", bool(instance_data_dir()))
    if not instance_data_dir():
        print("\n✗ 需要封闭实例：tools/launch-hermetic.sh --fresh")
        return 2

    # A. 关闭其他：固定标签必须留下。
    reset_to(4)
    call("POST", "/tabs/pin", {"index": 1, "pinned": True})
    call("POST", "/tabs/resources/action", {"action": "closeOthers", "index": 0})
    rows = snapshot()
    ok("关闭其他后只剩锚点与固定标签", len(rows) == 2, f"{len(rows)} tabs")
    ok("关闭其他保留固定标签，且固定在第二位",
       len(rows) == 2 and rows[0]["pinned"] is False and rows[1]["pinned"] is True,
       str([r["pinned"] for r in rows]))
    ok("关闭其他后选中锚点标签", rows and rows[0]["selected"] is True,
       str([r["selected"] for r in rows]))

    # B. 关闭左侧：左侧的固定标签必须留下。
    reset_to(5)
    call("POST", "/tabs/pin", {"index": 0, "pinned": True})
    call("POST", "/switch-tab", {"index": 3})
    call("POST", "/tabs/resources/action", {"action": "closeLeft", "index": 3})
    rows = snapshot()
    ok("关闭左侧保留固定标签", len(rows) == 3 and rows[0]["pinned"] is True,
       f"{len(rows)} tabs, pinned={[r['pinned'] for r in rows]}")
    ok("关闭左侧后选中项仍在原来的锚点标签",
       len(rows) == 3 and rows[1]["selected"] is True,
       str([r["selected"] for r in rows]))

    # C. 关闭右侧：右侧的固定标签必须留下。
    reset_to(5)
    call("POST", "/tabs/pin", {"index": 4, "pinned": True})
    call("POST", "/switch-tab", {"index": 0})
    call("POST", "/tabs/resources/action", {"action": "closeRight", "index": 0})
    rows = snapshot()
    ok("关闭右侧保留固定标签",
       len(rows) == 2 and rows[0]["pinned"] is False and rows[1]["pinned"] is True,
       str([r["pinned"] for r in rows]))
    ok("关闭右侧后选中首标签", rows and rows[0]["selected"] is True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n批量关闭保留固定标签 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
