#!/usr/bin/env python3
r"""任务触发条件表达式 E2E（v0.9.26 ④-1）：webhook 条件过滤 / test 端点 / 非法配置拒绝 / feed 排除词与条件。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/task-conditions-e2e.py（bash tests/run-targeted.sh task-conditions）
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


def post_url(url, body, content_type="application/json"):
    data = body if isinstance(body, bytes) else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, method="POST",
                                 headers={"Content-Type": content_type})
    try:
        with opener.open(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
        try:
            return exc.code, json.loads(raw or "{}")
        except Exception:
            return exc.code, {"raw": raw[:120]}


def triggers():
    return call("GET", "/agent/tasks/triggers")


def trigger_row(name, payload=None):
    data = payload if payload is not None else triggers()
    return next((r for r in data.get("triggers") or [] if r.get("name") == name), None)


def wait_triggers(pred, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        payload = triggers()
        if pred(payload):
            return payload
        time.sleep(0.2)
    return triggers()


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    name = f"E926 conditions {int(time.time())}"
    feed_name = f"E926 feed {int(time.time())}"
    feed_url = f"http://127.0.0.1:9/e926-feed-{int(time.time())}.xml"
    for n in (name, feed_name):
        call("POST", "/agent/tasks/remove", {"name": n})
    try:
        conditions = [
            {"path": "event", "op": "equals", "value": "deploy"},
            {"path": "branch", "op": "equals", "value": "main"},
            {"path": "retries", "op": "gte", "value": "3"},
        ]
        created = call("POST", "/agent/tasks/create", {
            "name": name, "prompt": "deploy hook", "hour": 9, "minute": 0,
            "trigger": {"kind": "webhook", "conditions": conditions}})
        ok("创建带条件的 webhook 任务", created.get("ok") is True, created)
        payload = wait_triggers(lambda p: bool(trigger_row(name, p)))
        row = trigger_row(name, payload) or {}
        url = row.get("webhookURL") or ""
        ok("触发列表回显 conditions",
           row.get("kind") == "webhook" and len(row.get("conditions") or []) == 3
           and row["conditions"][0].get("path") == "event"
           and row["conditions"][2].get("op") == "gte", row)

        t1 = call("POST", "/agent/tasks/conditions/test", {
            "name": name, "payload": {"event": "deploy", "branch": "main", "retries": 5}})
        t2 = call("POST", "/agent/tasks/conditions/test", {
            "name": name, "payload": {"event": "push", "branch": "dev", "retries": 0}})
        t3 = call("POST", "/agent/tasks/conditions/test", {
            "name": name, "payload": json.dumps({"event": "deploy", "branch": "main", "retries": 3})})
        ok("conditions/test 匹配返回 matched=true", t1.get("ok") is True and t1.get("matched") is True,
           t1)
        ok("conditions/test 不匹配返回 failures（路径/操作符）",
           t2.get("ok") is True and t2.get("matched") is False
           and len(t2.get("failures") or []) == 3
           and all("rule" in x and ("event" in x or "branch" in x or "retries" in x)
                   for x in t2.get("failures") or []), t2)
        ok("conditions/test 支持 JSON 字符串 payload",
           t3.get("ok") is True and t3.get("matched") is True, t3)

        before = trigger_row(name) or {}
        status, body = post_url(url, {"event": "deploy", "branch": "main", "retries": 4})
        fired = wait_triggers(lambda p: isinstance((trigger_row(name, p) or {}).get("lastTriggeredAt"), (int, float)))
        fired_row = trigger_row(name, fired) or {}
        ok("匹配条件的 webhook 请求触发任务（200 fired=true）",
           status == 200 and body.get("fired") is True
           and isinstance(fired_row.get("lastTriggeredAt"), (int, float))
           and fired_row.get("lastTriggeredAt") != before.get("lastTriggeredAt"),
           (status, body, fired_row))
        time.sleep(0.4)

        status2, body2 = post_url(url, {"event": "push", "branch": "dev", "retries": 0})
        row2 = trigger_row(name) or {}
        ok("不匹配的 webhook 请求返回 200 fired=false reason=conditions-unmet（不占节流）",
           status2 == 200 and body2.get("ok") is True and body2.get("fired") is False
           and body2.get("reason") == "conditions-unmet", (status2, body2))
        ok("不匹配原因记到任务 lastSkipReason 且不更新 lastTriggeredAt",
           "conditions-unmet" in str(row2.get("lastSkipReason") or "")
           and row2.get("lastTriggeredAt") == fired_row.get("lastTriggeredAt"),
           row2)

        status3, body3 = post_url(url, b"not-json", content_type="text/plain")
        row3 = trigger_row(name) or {}
        ok("非 JSON 请求体不触发且原因可读",
           status3 == 200 and body3.get("fired") is False
           and body3.get("reason") == "conditions-unmet"
           and "JSON" in str(row3.get("lastSkipReason") or ""), (status3, body3, row3))

        # 更新条件：合法生效；非法拒绝且不改
        updated = call("POST", "/agent/tasks/conditions", {
            "name": name,
            "conditions": [
                {"path": "labels[0].name", "op": "equals", "value": "urgent"},
                {"path": "event", "op": "matchesRegex", "value": "^deploy.*$"},
            ]})
        t4 = call("POST", "/agent/tasks/conditions/test", {
            "name": name, "payload": {"labels": [{"name": "URGENT"}], "event": "deploy-prod"}})
        ok("更新条件后新规则生效（数组路径/正则/大小写默认不敏感）",
           updated.get("ok") is True and len(updated.get("conditions") or []) == 2
           and t4.get("ok") is True and t4.get("matched") is True, (updated, t4))

        before_bad = trigger_row(name)
        bad_path = call("POST", "/agent/tasks/conditions", {
            "name": name, "conditions": [{"path": "a..b", "op": "equals", "value": "x"}]})
        bad_op = call("POST", "/agent/tasks/conditions", {
            "name": name, "conditions": [{"path": "event", "op": "bogus", "value": "x"}]})
        bad_regex = call("POST", "/agent/tasks/conditions", {
            "name": name, "conditions": [{"path": "event", "op": "matchesRegex", "value": "(a+)+"}]})
        bad_missing = call("POST", "/agent/tasks/conditions", {
            "name": name, "conditions": [{"path": "event", "op": "equals"}]})
        after_bad = trigger_row(name)
        ok("非法条件更新被拒（路径/操作符/嵌套正则/缺值）且文档不变",
           all("error" in r for r in [bad_path, bad_op, bad_regex, bad_missing])
           and before_bad.get("conditions") == after_bad.get("conditions"),
           [bad_path, bad_op, bad_regex, bad_missing])

        bad_create = call("POST", "/agent/tasks/create", {
            "name": name + " bad", "prompt": "p", "hour": 9, "minute": 0,
            "trigger": {"kind": "webhook",
                        "conditions": [{"path": "x", "op": "nope", "value": "1"}]}})
        ok("创建任务时非法条件被拒", "error" in bad_create, bad_create)

        # feed 任务：排除词 + 条件（用 conditions/test feed 路径验证）
        call("POST", "/feeds/subscribe", {"url": feed_url, "title": "E926 feed"})
        feed_created = call("POST", "/agent/tasks/create", {
            "name": feed_name, "prompt": "feed task", "hour": 9, "minute": 0,
            "trigger": {"kind": "feed", "value": feed_url, "keywords": ["swift"],
                        "keywordMode": "any", "excludeKeywords": ["sponsored"],
                        "conditions": [{"path": "summary", "op": "contains", "value": "release"}]}})
        feed_row = trigger_row(feed_name) or {}
        ok("创建带排除词/条件的 feed 任务并在触发列表回显",
           feed_created.get("ok") is True
           and feed_row.get("excludeKeywords") == ["sponsored"]
           and len(feed_row.get("conditions") or []) == 1, (feed_created, feed_row))
        keep = call("POST", "/agent/tasks/conditions/test", {
            "name": feed_name,
            "feed": {"title": "Swift 6 release", "summary": "Release notes"}})
        drop_ex = call("POST", "/agent/tasks/conditions/test", {
            "name": feed_name,
            "feed": {"title": "Swift release", "summary": "Release notes sponsored"}})
        drop_kw = call("POST", "/agent/tasks/conditions/test", {
            "name": feed_name, "feed": {"title": "Rust release", "summary": "Release notes"}})
        drop_cond = call("POST", "/agent/tasks/conditions/test", {
            "name": feed_name, "feed": {"title": "Swift beta", "summary": "Other"}})
        ok("feed 条件测试：保留命中项、排除词/关键词/条件各自过滤",
           keep.get("matched") is True and keep.get("failures") == []
           and drop_ex.get("matched") is False
           and any("exclude" in f for f in drop_ex.get("failures") or [])
           and drop_kw.get("matched") is False
           and drop_cond.get("matched") is False
           and any("summary" in f for f in drop_cond.get("failures") or []),
           (keep, drop_ex, drop_kw, drop_cond))

        shot = call("GET", "/panel/snapshot?name=agenttasks", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("任务页快照可拍", shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        for n in (name, feed_name, name + " bad"):
            try:
                call("POST", "/agent/tasks/remove", {"name": n})
            except Exception:
                pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n任务触发条件 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
