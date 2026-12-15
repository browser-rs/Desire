#!/usr/bin/env python3
r"""任务运行历史 2.0 E2E（v0.9.25 ④-1）：分类 / 提示词与上下文 / 重放 / 拒绝路径。"""
import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def runs_of(name, limit=20):
    return call("GET", f"/agent/tasks/runs?name={urllib.parse.quote(name)}&limit={limit}").get("runs") or []


def main() -> int:
    guard_single_dev_instance()
    startup = (call("GET", "/state").get("startup") or {})
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    ts = int(time.time())
    name = f"hist-task-{ts}"
    seed_prompt = f"REPLAY PROMPT {ts}"
    seed_context = f"ctx-{ts}"
    try:
        created = call("POST", "/agent/tasks/create",
                       {"name": name, "prompt": f"current prompt {ts}", "minutes": 30})
        ok("创建任务", created.get("ok") is True or "error" not in created, str(created))

        seeded = call("POST", "/agent/tasks/runs/seed", {
            "name": name, "success": False, "status": "failed",
            "error": "request timed out", "prompt": seed_prompt, "context": seed_context,
            "origin": "manual", "output": "partial"})
        run_id = seeded.get("id")
        ok("种入失败运行记录", bool(run_id), str(seeded))
        runs = runs_of(name)
        row = next((r for r in runs if r.get("id") == run_id), {})
        ok("GET /agent/tasks/runs 返回分类/提示词/上下文/origin",
           row.get("category") == "network" and row.get("prompt") == seed_prompt
           and row.get("context") == seed_context and row.get("origin") == "manual"
           and row.get("error") == "request timed out", str(row))
        ok("limit 生效", len(runs_of(name, limit=1)) == 1)

        # 重放：新记录 origin=rerun，原记录不改
        replay = call("POST", "/agent/tasks/rerun", {"runId": run_id})
        new_id = replay.get("runId")
        ok("重放返回新 runId", replay.get("ok") is True and bool(new_id) and new_id != run_id,
           str(replay))
        time.sleep(0.7)
        runs2 = runs_of(name)
        original = next((r for r in runs2 if r.get("id") == run_id), {})
        fresh = next((r for r in runs2 if r.get("id") == new_id), {})
        ok("重放生成 origin=rerun 新记录并沿用 prompt/context",
           fresh.get("origin") == "rerun" and fresh.get("prompt") == seed_prompt
           and fresh.get("context") == seed_context, str(fresh))
        ok("原记录未被改写", original.get("status") == "failed" and original.get("prompt") == seed_prompt
           and original.get("origin") == "manual", str(original))

        # 冷却期拒绝
        cooled = call("POST", "/agent/tasks/rerun", {"runId": run_id})
        ok("60 秒冷却期重放被拒", cooled.get("ok") is False and "cool" in str(cooled.get("error", "")).lower(),
           str(cooled))

        # 不存在的 runId 拒绝
        missing = call("POST", "/agent/tasks/rerun", {"runId": "00000000-0000-0000-0000-000000000001"})
        ok("不存在的 runId 被拒", missing.get("ok") is False, str(missing))
        bad = call("POST", "/agent/tasks/rerun", {"runId": "not-a-uuid"})
        ok("非法 runId 被拒", bad.get("ok") is False, str(bad))

        # 无 prompt 的记录 fallback 到任务当前 prompt（用新任务避开冷却）
        name2 = f"hist-task-fb-{ts}"
        call("POST", "/agent/tasks/create",
             {"name": name2, "prompt": f"fallback prompt {ts}", "minutes": 30})
        s2 = call("POST", "/agent/tasks/runs/seed", {
            "name": name2, "success": False, "status": "failed", "error": "boom"})
        r2 = call("POST", "/agent/tasks/rerun", {"runId": s2.get("id")})
        time.sleep(0.7)
        fb = next((r for r in runs_of(name2) if r.get("id") == r2.get("runId")), {})
        ok("记录缺 prompt 时 fallback 到任务 prompt",
           r2.get("ok") is True and fb.get("origin") == "rerun"
           and fb.get("prompt") == f"fallback prompt {ts}", str(fb))

        # 任务删除后重放拒绝
        call("POST", "/agent/tasks/remove", {"name": name2})
        gone = call("POST", "/agent/tasks/rerun", {"runId": s2.get("id")})
        ok("任务已删除时重放被拒", gone.get("ok") is False, str(gone))

        # 成功记录没有分类
        s3 = call("POST", "/agent/tasks/runs/seed", {
            "name": name, "success": True, "status": "success", "output": "ok"})
        row3 = next((r for r in runs_of(name) if r.get("id") == s3.get("id")), {})
        ok("成功记录不带失败分类", "category" not in row3, str(row3))
    finally:
        try:
            call("POST", "/agent/tasks/remove", {"name": name})
            call("POST", "/agent/tasks/remove", {"name": f"hist-task-fb-{ts}"})
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("task-run-history OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
