#!/usr/bin/env python3
"""子代理 / crew 角色化桥面 E2E（v0.9.24 ②-1）。

校验：未知人设/非法模型/windowMode 角色被拒；crew-dispatch 带 persona+model 后
`/agent/crew` 的任务字段暴露 persona/personaTone/modelOverride；取消后清理名册。

用法：python3 tests/agent-roles-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import json
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    roster = call("GET", "/agent/roster")
    for p in roster.get("personas") or []:
        if p.get("name") in ("E92CrewRole", "E92Other"):
            call("POST", "/agent/roster", {"action": "remove", "id": p.get("id")})
    added = call("POST", "/agent/roster",
                 {"action": "add", "name": "E92CrewRole", "tone": "E92 crew tone"})
    pid = added.get("id")
    ok("名册人设创建", added.get("ok") is True and bool(pid), added)
    try:
        bad = call("POST", "/agent/crew-dispatch", {
            "objective": "E92 bad",
            "tasks": [{"instruction": "x", "persona": "NoSuchE92Role"}]})
        ok("未知人设被拒并列出名单",
           "Unknown persona" in (bad.get("error") or "") and "E92CrewRole" in (bad.get("error") or ""),
           bad)
        bad_model = call("POST", "/agent/crew-dispatch", {
            "objective": "E92 bad model",
            "tasks": [{"instruction": "x", "model": "a\nb"}]})
        ok("非法模型被拒", "Invalid model" in (bad_model.get("error") or ""), bad_model)
        bad_window = call("POST", "/agent/crew-dispatch", {
            "objective": "E92 window",
            "windowMode": True,
            "tasks": [{"instruction": "x", "persona": "E92CrewRole"}]})
        ok("windowMode 带角色被拒",
           "windowMode" in (bad_window.get("error") or "") or "windowMode" in (bad_window.get("result") or ""),
           bad_window)
        dispatched = call("POST", "/agent/crew-dispatch", {
            "objective": "E92 role crew",
            "tasks": [
                {"url": "about:blank", "instruction": "E92 task one",
                 "persona": "E92CrewRole", "model": "cheap-role-model"},
                {"url": "about:blank", "instruction": "E92 task two"},
            ]})
        ok("带角色的 crew 派发成功",
           "Crew dispatched" in (dispatched.get("result") or ""), dispatched)
        crew = (call("GET", "/agent/crew").get("crew") or {})
        rows = crew.get("tasks") or []
        ok("crew 状态暴露角色与模型覆盖字段",
           len(rows) == 2
           and rows[0].get("persona") == "E92CrewRole"
           and rows[0].get("personaTone") == "E92 crew tone"
           and rows[0].get("modelOverride") == "cheap-role-model"
           and rows[1].get("persona") is None and rows[1].get("modelOverride") is None,
           rows)
        call("POST", "/agent/crew/cancel", {})
        time.sleep(0.5)
        crew = (call("GET", "/agent/crew").get("crew") or {})
        ok("取消后 crew 落定", crew.get("settled") is True or crew.get("failed") is not None,
           crew.get("settled"))
    finally:
        call("POST", "/agent/crew/cancel", {})
        if pid:
            call("POST", "/agent/roster", {"action": "remove", "id": pid})
    failed = [label for label, good in checks if not good]
    print(f"\nagent-roles E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
