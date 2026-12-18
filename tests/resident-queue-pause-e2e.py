#!/usr/bin/env python3
"""待跑队列暂停/恢复 E2E（v0.9.38 W-10）。

覆盖：默认 paused=false；POST pause true 持久化到状态；暂停时 simulate 条目保留
且可取消；debug status 反映 paused；恢复 false；invalid-input；暂停态快照 PNG。
用法：python3 tests/resident-queue-pause-e2e.py（run-targeted resident-queue-pause）
前置：封闭实例。不占前台、不联网、不跑真实回合。
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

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


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = f"w10-{int(time.time())}"
    try:
        call("POST", "/resident/queue/pause", {"paused": False})
        call("POST", "/resident/queue/debug", {"action": "clear"})
        initial = call("GET", "/resident/queue")
        ok("默认/归一 paused=false 且字段存在",
           initial.get("ok") is True and initial.get("paused") is False, initial)

        paused = call("POST", "/resident/queue/pause", {"paused": True})
        got = call("GET", "/resident/queue")
        ok("暂停：POST 返回 paused=true 且 GET 反映",
           paused.get("ok") is True and paused.get("paused") is True
           and got.get("paused") is True, (paused, got))
        dbg = call("POST", "/resident/queue/debug", {"action": "status"})
        ok("debug status 反映 paused=true", dbg.get("paused") is True, dbg)

        sim = call("POST", "/resident/queue/simulate", {"entries": [
            {"title": f"Paused A {tag}", "prompt": f"PROMPT-SECRET-A-{tag}", "priority": 0},
            {"title": f"Paused B {tag}", "prompt": f"PROMPT-SECRET-B-{tag}", "priority": 1},
        ]})
        ids = sim.get("ids") or []
        after_sim = call("GET", "/resident/queue")
        ok("暂停期间新排队条目保留且不丢（无 prompt 泄露）",
           sim.get("ok") is True and len(ids) == 2
           and after_sim.get("paused") is True
           and after_sim.get("count", 0) >= 2
           and all(any(i.get("id") == rid for i in after_sim.get("items") or []) for rid in ids)
           and "PROMPT-SECRET" not in json.dumps(after_sim), after_sim)
        if len(ids) != 2:
            return 1
        cancelled = call("POST", "/resident/queue/cancel", {"id": ids[0]})
        after_cancel = call("GET", "/resident/queue")
        ok("暂停期间仍可取消单条 queued",
           cancelled.get("ok") is True
           and all(i.get("id") != ids[0] for i in after_cancel.get("items") or [])
           and after_cancel.get("paused") is True, cancelled)

        resumed = call("POST", "/resident/queue/pause", {"paused": False})
        after_resume = call("GET", "/resident/queue")
        ok("恢复队列：paused=false 且剩余排队条目仍在",
           resumed.get("ok") is True and resumed.get("paused") is False
           and after_resume.get("paused") is False
           and any(i.get("id") == ids[1] for i in after_resume.get("items") or []),
           (resumed, after_resume))

        missing = call("POST", "/resident/queue/pause", {})
        bad = call("POST", "/resident/queue/pause", {"paused": "yes"})
        ok("缺 paused/非 bool → invalid-input",
           missing.get("ok") is False and missing.get("code") == "invalid-input"
           and bad.get("code") == "invalid-input", (missing, bad))

        snap = call("GET", "/panel/snapshot?name=residentqueuepaused")
        ok("residentqueuepaused 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            call("POST", "/resident/queue/pause", {"paused": False})
            call("POST", "/resident/queue/debug", {"action": "clear"})
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
