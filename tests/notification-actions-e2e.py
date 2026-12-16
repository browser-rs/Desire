#!/usr/bin/env python3
r"""通知动作自定义 E2E（v0.9.29 ④-1）。

桥：GET/POST /notifications/actions 的默认配置、隐藏/恢复/重置/非法输入拒绝；
/notifications/simulate 的 actions 随配置变化；隐藏动作路由仍合法；
SHOW_IN_FINDER 按类别隔离；notificationsactions 离屏快照；/notifications/policy 不受影响。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/notification-actions-e2e.py（bash tests/run-targeted.sh notification-actions）
"""
import json
import pathlib
import sys
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

EXPECTED = [
    ("DOWNLOAD_COMPLETE", ["OPEN_DOWNLOAD", "SHOW_IN_FINDER"]),
    ("JOB_COMPLETE", ["OPEN_JOB_RESULT", "SHOW_JOBS"]),
    ("SCHEDULED_TASK_FAILED", ["RETRY_TASK", "IGNORE_TASK"]),
    ("EXPLAINER_BATCH_COMPLETE", ["OPEN_FOLDER", "SHOW_IN_FINDER"]),
]


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def categories():
    return call("GET", "/notifications/actions").get("categories") or []


def state(cat, action_id):
    for group in categories():
        if group.get("category") == cat:
            for entry in group.get("actions") or []:
                if entry.get("id") == action_id:
                    return entry.get("enabled")
    return None


def set_action(cat, action_id, enabled):
    return call("POST", "/notifications/actions",
                {"category": cat, "action": action_id, "enabled": enabled})


def reset():
    return call("POST", "/notifications/actions", {"reset": True})


def simulate():
    return call("POST", "/notifications/simulate", {"taskName": "eval"})


def all_enabled():
    groups = categories()
    return ([(g.get("category"), [a.get("id") for a in g.get("actions") or []])
             for g in groups],
            all(a.get("enabled") is True
                for g in groups for a in g.get("actions") or []))


def main() -> int:
    guard_single_dev_instance()
    state_info = call("GET", "/state")
    startup = state_info.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    try:
        reset()
        shape, enabled = all_enabled()
        ok("E1 默认 4 类 8 动作顺序固定且全开",
           shape == EXPECTED and enabled, (shape, enabled))

        before = categories()
        bads = [
            call("POST", "/notifications/actions",
                 {"category": "NOPE", "action": "RETRY_TASK", "enabled": False}),
            call("POST", "/notifications/actions",
                 {"category": "SCHEDULED_TASK_FAILED", "action": "NOPE", "enabled": False}),
            call("POST", "/notifications/actions",
                 {"category": "JOB_COMPLETE", "action": "RETRY_TASK", "enabled": False}),
            call("POST", "/notifications/actions",
                 {"category": "SCHEDULED_TASK_FAILED", "action": "RETRY_TASK"}),
        ]
        ok("E5 非法 category/action/跨类动作/缺 enabled 均拒绝且配置不变",
           all(r.get("ok") is False and r.get("error") for r in bads)
           and categories() == before, [r.get("error") for r in bads])

        hidden = set_action("SCHEDULED_TASK_FAILED", "RETRY_TASK", False)
        ok("E2 隐藏 RETRY_TASK 成功且只影响该项",
           hidden.get("ok") is True and hidden.get("changed") is True
           and state("SCHEDULED_TASK_FAILED", "RETRY_TASK") is False
           and state("SCHEDULED_TASK_FAILED", "IGNORE_TASK") is True
           and state("DOWNLOAD_COMPLETE", "OPEN_DOWNLOAD") is True,
           hidden)
        same = set_action("SCHEDULED_TASK_FAILED", "RETRY_TASK", False)
        ok("E2 重复隐藏幂等（changed=false）",
           same.get("ok") is True and same.get("changed") is False, same)

        sim = simulate()
        ok("E3 simulate actions 只返回未隐藏的 IGNORE_TASK",
           sim.get("ok") is True and sim.get("actions") == ["IGNORE_TASK"]
           and sim.get("category") == "SCHEDULED_TASK_FAILED"
           and (sim.get("userInfo") or {}).get("taskName") == "eval", sim)

        set_action("SCHEDULED_TASK_FAILED", "IGNORE_TASK", False)
        sim_empty = simulate()
        ok("E4 全部隐藏后 simulate actions 为空",
           sim_empty.get("ok") is True and sim_empty.get("actions") == [], sim_empty)
        restored = reset()
        shape2, enabled2 = all_enabled()
        sim_reset = simulate()
        ok("E4 reset 恢复全部动作与 simulate 输出",
           restored.get("ok") is True and restored.get("changed") is True
           and shape2 == EXPECTED and enabled2
           and sim_reset.get("actions") == ["RETRY_TASK", "IGNORE_TASK"],
           (restored.get("ok"), shape2, enabled2, sim_reset.get("actions")))
        reset_again = reset()
        ok("E4 无改动时 reset 幂等", reset_again.get("ok") is True
           and reset_again.get("changed") is False, reset_again)

        set_action("DOWNLOAD_COMPLETE", "SHOW_IN_FINDER", False)
        ok("E7 隐藏 DOWNLOAD 的 SHOW_IN_FINDER 不影响其他类别同 ID 动作",
           state("DOWNLOAD_COMPLETE", "SHOW_IN_FINDER") is False
           and state("JOB_COMPLETE", "SHOW_IN_FINDER") is None
           and state("EXPLAINER_BATCH_COMPLETE", "SHOW_IN_FINDER") is True
           and state("JOB_COMPLETE", "OPEN_JOB_RESULT") is True)
        routed = call("POST", "/notifications/action", {
            "category": "DOWNLOAD_COMPLETE", "action": "SHOW_IN_FINDER",
            "identifier": "desire.download.e2e", "userInfo": {"filePath": "/tmp/desire-missing"},
        })
        ok("E6 隐藏动作的路由仍返回 ok（路由合法性不变）",
           routed.get("ok") is True, routed)
        reset()

        shot = call("GET", "/panel/snapshot?name=notificationsactions", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("E8 notificationsactions 离屏快照可拍（4 类、1 项隐藏夹具）",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("categories") == 4 and shot.get("hidden") == 1,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))

        policy = call("GET", "/notifications/policy")
        current = policy.get("policy") or {}
        ok("E8 /notifications/policy 读取正常", policy.get("ok") is True
           and "quietHoursEnabled" in current and "dailyRoutineLimit" in current, policy)
        updated = call("POST", "/notifications/policy", {
            "quietHoursEnabled": current.get("quietHoursEnabled"),
            "quietStart": current.get("quietStart"),
            "quietEnd": current.get("quietEnd"),
            "dailyRoutineLimit": current.get("dailyRoutineLimit"),
        })
        ok("E8 /notifications/policy 写入回显正常",
           updated.get("ok") is True
           and (updated.get("policy") or {}).get("quietHoursEnabled")
           == current.get("quietHoursEnabled"), updated)
    finally:
        try:
            reset()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n通知动作自定义 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
