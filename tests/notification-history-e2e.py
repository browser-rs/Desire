#!/usr/bin/env python3
r"""通知历史中心 E2E（v0.9.26 ④-2）：delivered/held/digest 记录、过滤、脱敏、封顶清空与快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/notification-history-e2e.py（bash tests/run-targeted.sh notification-history）
"""
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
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
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def history(**params):
    query = "&".join(f"{k}={urllib.parse.quote(str(v))}" for k, v in params.items())
    return call("GET", "/notifications/history" + (("?" + query) if query else ""))


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    policy_before = call("GET", "/notifications/policy").get("policy") or {}
    call("POST", "/notifications/policy",
         {"quietHoursEnabled": True, "quietStart": "00:00", "quietEnd": "23:59",
          "dailyRoutineLimit": 12})
    call("POST", "/notifications/test-reset", {})
    try:
        initial = history()
        ok("清空后历史为空", initial.get("ok") is True and initial.get("total") == 0
           and initial.get("records") == [], initial)

        urgent = call("POST", "/notifications/test", {
            "tier": "urgent", "title": "E926 Urgent", "body": "Deploy failed"})
        time.sleep(0.2)
        rows = history().get("records") or []
        ok("urgent 通知记录 outcome=delivered",
           urgent.get("ok") is True and urgent.get("held") is False
           and len(rows) == 1 and rows[0].get("title") == "E926 Urgent"
           and rows[0].get("tier") == "urgent" and rows[0].get("outcome") == "delivered",
           (urgent, rows))

        routine = call("POST", "/notifications/test", {
            "tier": "routine", "title": "E926 Routine", "body": "Quiet task done"})
        time.sleep(0.2)
        rows2 = history().get("records") or []
        ok("免打扰时段内 routine 记录 outcome=held",
           routine.get("held") is True and len(rows2) == 2
           and rows2[0].get("title") == "E926 Routine"
           and rows2[0].get("tier") == "routine" and rows2[0].get("outcome") == "held",
           (routine, rows2[:2]))

        flushed = call("POST", "/notifications/flush", {})
        time.sleep(0.2)
        rows3 = history().get("records") or []
        digests = [r for r in rows3 if r.get("outcome") == "digest"]
        ok("flush 产生 digest 记录且保留 held 历史",
           flushed.get("ok") is True and flushed.get("delivered", 0) >= 1
           and len(digests) == 1 and bool(digests[0].get("title"))
           and any(r.get("outcome") == "held" for r in rows3)
           and "E926 Routine" in (digests[0].get("body") or ""),
           (flushed, rows3[:3]))

        q = history(q="E926 Urgent")
        by_tier = history(tier="routine")
        by_out = history(outcome="delivered")
        by_limit = history(limit=1)
        ok("历史过滤 q/tier/outcome/limit",
           len(q.get("records") or []) == 1 and q["records"][0].get("title") == "E926 Urgent"
           and all(r.get("tier") == "routine" for r in by_tier.get("records") or [])
           and len(by_tier.get("records") or []) >= 2
           and all(r.get("outcome") == "delivered" for r in by_out.get("records") or [])
           and len(by_out.get("records") or []) >= 1
           and len(by_limit.get("records") or []) == 1,
           (q, by_tier, by_out, by_limit))

        secret = "SECRET-BODY-92615"
        call("POST", "/notifications/test", {
            "tier": "urgent", "title": "E926 Secret", "body": secret})
        time.sleep(0.2)
        latest = (history(limit=1).get("records") or [{}])[0]
        ok("脱敏模式下历史正文不泄漏原文",
           latest.get("title") == "E926 Secret" and secret not in json.dumps(latest, ensure_ascii=False)
           and bool((latest.get("body") or "").strip()), latest)

        cleared = call("POST", "/notifications/history/clear", {})
        after_clear = history()
        ok("清空历史后 total=0", cleared.get("ok") is True and after_clear.get("total") == 0,
           (cleared, after_clear))

        # 封顶 200：免打扰下 routine 全部 held（不弹系统通知），灌 205 条只留 200 最新。
        for i in range(205):
            call("POST", "/notifications/test", {
                "tier": "routine", "title": f"E926 cap {i}", "body": "x"})
        time.sleep(0.4)
        capped = history(limit=200)
        ok("超过 200 条只保留最新 200 条",
           capped.get("total") == 200 and len(capped.get("records") or []) == 200
           and capped["records"][0].get("title") == "E926 cap 204"
           and not any(r.get("title") == "E926 cap 0" for r in capped.get("records") or []),
           (capped.get("total"), (capped.get("records") or [{}])[0]))

        aged = call("POST", "/notifications/history/clear", {"olderThanDays": 7})
        ok("olderThanDays 清理接口可用并保留近期记录",
           aged.get("ok") is True and aged.get("remaining") == 200, aged)

        shot = call("GET", "/panel/snapshot?name=notificationhistory", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("通知历史弹层离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("records") == 3,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
        call("POST", "/notifications/history/clear", {})
        ok("收尾清空历史并恢复票据策略", history().get("total") == 0)
    finally:
        call("POST", "/notifications/test-reset", {})
        call("POST", "/notifications/policy", {
            "quietHoursEnabled": policy_before.get("quietHoursEnabled", False),
            "quietStart": policy_before.get("quietStart", "23:00"),
            "quietEnd": policy_before.get("quietEnd", "08:00"),
            "dailyRoutineLimit": policy_before.get("dailyRoutineLimit", 12),
        })
    failed = [label for label, passed in checks if not passed]
    print(f"\n通知历史 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
