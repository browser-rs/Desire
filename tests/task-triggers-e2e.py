#!/usr/bin/env python3
"""事件触发器 E2E（v0.9.19 ④-1）。

定时任务此前只能按时间触发；这一版加文件夹监控与 `desire://task/<name>` 深链。
用例：创建带触发的任务 → 深链触发 → 节流生效 → 文件夹写入触发（去抖后）。

用法：python3 tests/task-triggers-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import sys
import tempfile
import time
import urllib.request
import uuid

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
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def task_row(name):
    for row in call("GET", "/agent/tasks").get("tasks") or []:
        if row.get("name") == name:
            return row
    return None


def last_triggered(name):
    row = task_row(name) or {}
    value = row.get("lastTriggeredAt")
    return value if isinstance(value, (int, float)) else None


def wait_triggered(name, after, timeout=12):
    deadline = time.time() + timeout
    while time.time() < deadline:
        value = last_triggered(name)
        if value is not None and (after is None or value >= after):
            return value
        time.sleep(0.3)
    return None


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-trigger-"))
    tag = uuid.uuid4().hex[:6]
    deeplink_name = f"trig-deeplink-{tag}"
    throttled_name = f"trig-throttle-{tag}"
    folder_name = f"trig-folder-{tag}"
    trigger_name = f"e2e-fire-{tag}"
    throttle_trigger = f"e2e-throttle-{tag}"
    try:
        created = call("POST", "/agent/tasks/create", {
            "name": deeplink_name, "prompt": "TRIGGER E2E", "minutes": 1440,
            "trigger": {"kind": "deeplink", "value": trigger_name,
                        "minIntervalSeconds": 0},
        })
        ok("创建深链触发任务", created.get("ok") is True, str(created)[:240])
        row = task_row(deeplink_name) or {}
        trigger = row.get("trigger") or {}
        ok("任务行带触发配置",
           trigger.get("kind") == "deeplink" and trigger.get("value") == trigger_name,
           str(trigger))
        triggers = call("GET", "/agent/tasks/triggers").get("triggers") or []
        ok("触发面可查",
           any(t.get("name") == deeplink_name and t.get("kind") == "deeplink"
               for t in triggers), str(triggers)[:300])

        before = last_triggered(deeplink_name)
        fired = call("POST", "/open-url", {"url": f"desire://task/{trigger_name}"})
        ok("desire:// 深链触发", fired.get("ok") is True and fired.get("triggered") is True,
           str(fired))
        ok("触发时间落盘", wait_triggered(deeplink_name, (before or 0) + 0.001) is not None,
           str(task_row(deeplink_name)))

        call("POST", "/agent/tasks/create", {
            "name": throttled_name, "prompt": "THROTTLE E2E", "minutes": 1440,
            "trigger": {"kind": "deeplink", "value": throttle_trigger,
                        "minIntervalSeconds": 600},
        })
        first = call("POST", "/open-url", {"url": f"desire://task/{throttle_trigger}"})
        second = call("POST", "/open-url", {"url": f"desire://task/{throttle_trigger}"})
        ok("节流：首次触发", first.get("triggered") is True, str(first))
        ok("节流：间隔内第二次拒绝", second.get("triggered") is False, str(second))

        folder_task = call("POST", "/agent/tasks/create", {
            "name": folder_name, "prompt": "FOLDER E2E", "minutes": 1440,
            "trigger": {"kind": "folder", "value": str(folder),
                        "debounceSeconds": 0, "minIntervalSeconds": 0},
        })
        ok("创建文件夹触发任务", folder_task.get("ok") is True, str(folder_task)[:240])
        armed = [t for t in call("GET", "/agent/tasks/triggers").get("triggers") or []
                 if t.get("name") == folder_name]
        ok("文件夹监控已武装", bool(armed) and armed[0].get("armed") is True, str(armed))
        (folder / "drop.txt").write_text("hello trigger", encoding="utf-8")
        ok("文件夹写入触发任务",
           wait_triggered(folder_name, None) is not None, str(task_row(folder_name))[:400])

        manual = call("POST", "/agent/tasks/trigger", {"name": deeplink_name})
        ok("手动触发入口", manual.get("ok") is True, str(manual))
    finally:
        for name in (deeplink_name, throttled_name, folder_name):
            call("POST", "/agent/tasks/remove", {"name": name})
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n事件触发器 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
