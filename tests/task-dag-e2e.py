#!/usr/bin/env python3
r"""任务 DAG / 多前驱依赖 E2E（v0.9.23 ④-2）。

不调用模型：用 `/agent/tasks/evaluate {now}` 模拟时钟 + `/agent/tasks/runs/seed`
注入前驱运行结果，验证：
- 到点只标记等待（dependencyState=waiting），前驱没齐不投递；
- 前驱齐全（本次周期内成功）才离开等待；
- 一个前驱失败 → `skipped (dependency failed (<task>))`；
- 等过本任务一个周期还没齐 → `skipped (dependency timed out)`；
- 自指 / 未知任务 / 超过 5 个 / 成环（含与 chainTo 混用）被拒；
- pending 随任务落盘，退出重启后仍等待。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/task-dag-e2e.py（bash tests/run-targeted.sh task-dag）
"""

import json
import pathlib
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge_up(timeout=2):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def iso(seconds):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(seconds))


def task_row(name):
    for row in call("GET", "/agent/tasks").get("tasks") or []:
        if row.get("name") == name:
            return row
    return None


def seed(name, success, output="", status=None, at=None):
    body = {"name": name, "success": success, "output": output}
    if status is not None:
        body["status"] = status
    if at is not None:
        body["at"] = iso(at)
    return call("POST", "/agent/tasks/runs/seed", body)


def evaluate(now):
    return call("POST", "/agent/tasks/evaluate", {"now": iso(now)})


def relaunch(data_dir):
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(timeout=1):
        time.sleep(0.3)
    subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                   check=True, capture_output=True)
    deadline = time.time() + 40
    while time.time() < deadline:
        if bridge_up(timeout=1):
            break
        time.sleep(0.4)
    time.sleep(1.2)


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    tag = str(int(time.time()))[-6:]
    names = {key: f"dag-{key}-{tag}" for key in
             ("a", "b", "c", "d-bad", "e", "f", "g-self", "r", "h-many",
              "d-fail", "d-timeout", "d-restart")}
    now = time.time()
    try:
        # ---- 校验面 ----
        call("POST", "/agent/tasks/create", {"name": names["a"], "prompt": "A", "minutes": 1440})
        call("POST", "/agent/tasks/create", {"name": names["b"], "prompt": "B", "minutes": 1440})
        call("POST", "/agent/tasks/create", {"name": names["r"], "prompt": "R", "minutes": 1440})
        created = call("POST", "/agent/tasks/create", {
            "name": names["c"], "prompt": "C {{prev.%s.output}} {{prev.%s.output}}"
            % (names["a"], names["b"]), "minutes": 60,
            "dependsOn": [names["a"], names["b"]]})
        row = task_row(names["c"]) or {}
        ok("创建带依赖的任务（dependsOn 落盘）",
           created.get("ok") is True and row.get("dependsOn") == [names["a"], names["b"]]
           and row.get("dependencyState") == "idle", (created, row))

        bad = call("POST", "/agent/tasks/create", {
            "name": names["d-bad"], "prompt": "bad", "minutes": 60,
            "dependsOn": ["no-such-task"]})
        ok("未知依赖被拒且不留下任务",
           bool(bad.get("error")) and task_row(names["d-bad"]) is None, bad)

        self_dep = call("POST", "/agent/tasks/create", {
            "name": names["g-self"], "prompt": "self", "minutes": 60,
            "dependsOn": [names["g-self"]]})
        ok("自指被拒且不留下任务",
           bool(self_dep.get("error")) and task_row(names["g-self"]) is None, self_dep)

        call("POST", "/agent/tasks/create", {"name": names["e"], "prompt": "E", "minutes": 1440})
        call("POST", "/agent/tasks/create", {"name": names["f"], "prompt": "F", "minutes": 1440})
        first = call("POST", "/agent/tasks/dependencies",
                     {"name": names["e"], "dependsOn": [names["f"]]})
        cycle = call("POST", "/agent/tasks/dependencies",
                     {"name": names["f"], "dependsOn": [names["e"]]})
        ok("依赖成环被拒（E→F 后 F→E）",
           first.get("ok") is True and bool(cycle.get("error"))
           and task_row(names["e"]).get("dependsOn") == [names["f"]]
           and not (task_row(names["f"]) or {}).get("dependsOn"), (first, cycle))

        many = call("POST", "/agent/tasks/create", {
            "name": names["h-many"], "prompt": "many", "minutes": 60,
            "dependsOn": [names["a"], names["b"], names["c"], names["e"],
                          names["f"], names["r"]]})
        ok("超过 5 个前驱被拒且不留下任务",
           bool(many.get("error")) and task_row(names["h-many"]) is None, many)

        # ---- 等待 → 满足 ----
        fired = evaluate(now + 7200)
        row = task_row(names["c"]) or {}
        ok("到点只标记等待（不投递）",
           row.get("dependencyState") == "waiting"
           and row.get("lastResult") == "waiting for dependencies"
           and names["c"] not in (fired.get("fired") or []), (row, fired))
        ok("等待不是一次触发（evaluate 不把它算作 fired）",
           names["a"] not in (fired.get("fired") or [])
           and names["b"] not in (fired.get("fired") or []), fired)

        seed(names["a"], True, output="ALPHA")
        evaluate(now + 7210)
        row = task_row(names["c"]) or {}
        ok("只有一个前驱成功时仍等待", row.get("dependencyState") == "waiting", row)

        seed(names["b"], True, output="BETA")
        evaluate(now + 7220)
        row = task_row(names["c"]) or {}
        ok("两个前驱都成功后离开等待",
           row.get("dependencyState") == "idle"
           and row.get("lastResult") != "waiting for dependencies"
           and row.get("pendingSince") is None, row)

        # ---- 失败 → skipped ----
        call("POST", "/agent/tasks/create", {
            "name": names["d-fail"], "prompt": "D fail", "minutes": 60,
            "dependsOn": [names["a"], names["b"]]})
        evaluate(now + 10800)  # now + 3h
        ok("失败路径：先进入等待",
           (task_row(names["d-fail"]) or {}).get("dependencyState") == "waiting",
           task_row(names["d-fail"]))
        seed(names["b"], False, output="", status="failed")
        evaluate(now + 10810)
        row = task_row(names["d-fail"]) or {}
        ok("前驱失败 → skipped（写明哪个前驱）",
           (row.get("lastResult") or "").startswith("skipped (dependency failed (%s))" % names["b"])
           and row.get("dependencyState") == "idle", row)

        # ---- 超时 → skipped ----
        call("POST", "/agent/tasks/create", {
            "name": names["d-timeout"], "prompt": "D timeout", "minutes": 60,
            "dependsOn": [names["a"], names["b"]]})
        evaluate(now + 14400)  # now + 4h
        row = task_row(names["d-timeout"]) or {}
        pending = row.get("pendingSince")
        ok("超时路径：先进入等待", row.get("dependencyState") == "waiting" and pending is not None, row)
        if pending is not None:
            evaluate(float(pending) + 3601)
            row = task_row(names["d-timeout"]) or {}
            ok("等过一个周期还没齐 → skipped（timed out）",
               row.get("lastResult") == "skipped (dependency timed out)"
               and row.get("dependencyState") == "idle", row)
        else:
            ok("等过一个周期还没齐 → skipped（timed out）", False, "没有 pendingSince")

        # ---- 重启后仍等待 ----
        call("POST", "/agent/tasks/create", {
            "name": names["d-restart"], "prompt": "D restart", "minutes": 60,
            "dependsOn": [names["a"], names["b"]]})
        evaluate(now + 18000)  # now + 5h
        row = task_row(names["d-restart"]) or {}
        before_pending = row.get("pendingSince")
        ok("重启前进入等待",
           row.get("dependencyState") == "waiting" and before_pending is not None, row)
        time.sleep(1.2)
        relaunch(data_dir)
        row = task_row(names["d-restart"]) or {}
        ok("重启后 pending 状态仍在",
           row.get("dependencyState") == "waiting"
           and before_pending is not None
           and abs((row.get("pendingSince") or 0) - float(before_pending)) < 0.01, row)
    finally:
        for name in names.values():
            try:
                call("POST", "/agent/tasks/remove", {"name": name})
            except Exception:
                pass

    failed = [label for label, good in checks if not good]
    print(f"\n任务 DAG E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
