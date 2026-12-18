#!/usr/bin/env python3
"""待跑队列手动排序 E2E（v0.9.39 W-11）。仅 DEBUG 队列夹具，不启真实回合、不联网。"""
import json
import pathlib
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir, dev_bundle, wait_bridge  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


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


def queue():
    return call("GET", "/resident/queue")


def ordered_rows(payload=None):
    payload = payload or queue()
    return sorted(payload.get("items") or [], key=lambda r: r.get("position", 0))


def titles(payload=None):
    return [r.get("title", "") for r in ordered_rows(payload)]


def priorities(payload=None):
    return [r.get("priority") for r in ordered_rows(payload)]


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:8]
    names = [f"Order A {tag}", f"Order B {tag}", f"Order C {tag}"]
    try:
        ok("四项封闭门", startup.get("dataDir") and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")
        call("POST", "/resident/queue/pause", {"paused": True})
        call("POST", "/resident/queue/debug", {"action": "clear"})
        sim = call("POST", "/resident/queue/simulate", {"entries": [
            {"title": names[0], "prompt": "PROMPT-SECRET-A", "priority": 0, "taskName": "a"},
            {"title": names[1], "prompt": "PROMPT-SECRET-B", "priority": 1, "taskName": "b"},
            {"title": names[2], "prompt": "PROMPT-SECRET-C", "priority": 2, "taskName": "c"},
        ]})
        ids = sim.get("ids") or []
        ok("夹具：3 条待跑条目入队且无 prompt 泄漏",
           sim.get("ok") is True and len(ids) == 3 and "PROMPT-SECRET" not in json.dumps(queue()), sim)
        if len(ids) != 3:
            return 1
        a, b, c = ids
        ok("初始顺序 A,B,C 且 priority 0,1,2",
           titles() == names and priorities() == [0, 1, 2], ordered_rows())

        top = call("POST", "/resident/queue/reorder", {"id": c, "direction": "top"})
        ok("C 置顶 → C,A,B 且 priority 重写 0,1,2",
           top.get("ok") is True and top.get("direction") == "top"
           and titles() == [names[2], names[0], names[1]]
           and priorities() == [0, 1, 2], top)

        down = call("POST", "/resident/queue/reorder", {"id": c, "direction": "down"})
        ok("C 下移 → A,C,B", down.get("ok") is True
           and titles() == [names[0], names[2], names[1]], ordered_rows())
        bottom = call("POST", "/resident/queue/reorder", {"id": a, "direction": "bottom"})
        ok("A 置底 → C,B,A", bottom.get("ok") is True
           and titles() == [names[2], names[1], names[0]], ordered_rows())
        up = call("POST", "/resident/queue/reorder", {"id": a, "direction": "up"})
        ok("A 上移 → C,A,B", up.get("ok") is True
           and titles() == [names[2], names[0], names[1]], ordered_rows())
        noop_top = call("POST", "/resident/queue/reorder", {"id": c, "direction": "top"})
        noop_bottom = call("POST", "/resident/queue/reorder", {"id": b, "direction": "bottom"})
        ok("边界 no-op：首置顶/末置底成功且顺序不变",
           noop_top.get("ok") is True and noop_bottom.get("ok") is True
           and titles() == [names[2], names[0], names[1]], ordered_rows())
        bad_dir = call("POST", "/resident/queue/reorder", {"id": a, "direction": "left"})
        bad_id = call("POST", "/resident/queue/reorder", {"id": "nope", "direction": "up"})
        missing = call("POST", "/resident/queue/reorder",
                       {"id": str(uuid.uuid4()), "direction": "up"})
        missing_arg = call("POST", "/resident/queue/reorder", {"direction": "up"})
        ok("非法方向/坏 UUID/不存在/缺 id 返回稳定错误码",
           bad_dir.get("code") == "invalid-input" and bad_id.get("code") == "invalid-input"
           and missing.get("code") == "entry-not-found"
           and missing_arg.get("code") == "invalid-input",
           (bad_dir, bad_id, missing, missing_arg))

        # persistence across hermetic restart
        time.sleep(1.2)
        state = call("GET", "/state")["startup"]
        bundle = dev_bundle()
        restarted = subprocess.run(["bash", str(pathlib.Path(__file__).resolve().parent.parent / "tools/launch-hermetic.sh"),
                                    state["dataDir"], "--app", bundle], capture_output=True, text=True, timeout=60)
        ok("重启同一封闭数据目录", restarted.returncode == 0 and wait_bridge(20) is not None)
        startup2 = call("GET", "/state").get("startup", {})
        ok("重启后四项封闭门仍成立",
           startup2.get("dataDir") == state["dataDir"] and startup2.get("prefs") == "isolated"
           and startup2.get("secrets") == "file" and startup2.get("windowFrames") == "blocked")
        ok("手动排序与 priority 跨重启持久化且仍暂停",
           titles() == [names[2], names[0], names[1]] and priorities() == [0, 1, 2]
           and queue().get("paused") is True, ordered_rows())

        dbg = call("POST", "/resident/queue/debug", {"action": "status"})
        boot = dbg.get("bootID")
        claimed = call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": a, "state": "queued",
            "ownerPID": 99999, "bootID": boot, "ageSeconds": 0})
        active = call("POST", "/resident/queue/reorder", {"id": a, "direction": "top"})
        ok("有活跃 claim 的条目拒绝移动 → claim-active 且顺序不变",
           claimed.get("ok", True) is not False and active.get("code") == "claim-active"
           and titles() == [names[2], names[0], names[1]], active)
        running = call("POST", "/resident/queue/debug", {
            "action": "writeclaim", "id": b, "state": "running",
            "ownerPID": 99999, "bootID": boot, "ageSeconds": 0})
        denied = call("POST", "/resident/queue/reorder", {"id": b, "direction": "top"})
        ok("running 条目拒绝移动 → entry-running 且顺序不变",
           running.get("ok", True) is not False and denied.get("code") == "entry-running"
           and titles() == [names[2], names[0], names[1]], denied)

        snap = call("GET", "/panel/snapshot?name=residentqueueorder")
        ok("residentqueueorder 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)
    finally:
        try:
            call("POST", "/resident/queue/pause", {"paused": False})
            call("POST", "/resident/queue/debug", {"action": "clear"})
        except Exception:
            pass
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
