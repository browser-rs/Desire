#!/usr/bin/env python3
"""Launch Runbook 自定义步骤/备注/手动完成记录 E2E（v0.9.46 P-19）。

覆盖：GET/POST /promotion/runbook*、新增/更新/清除字段/删除/上下移动/手动完成
doneAt/发布帖 autoSatisfied、校验错误码与零修改、进度与 dueAt、快照
promotionrunbookedit；临时战役/帖子清理。不发布/不联网/不占前台。
用法：python3 tests/promotion-runbook-edit-e2e.py（run-targeted promotion-runbook-edit）
前置：封闭实例（run-targeted 起）。
"""
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def runbook(campaign_id):
    return call("GET", f"/promotion/runbook?campaignID={campaign_id}")


def add_step(cid, **fields):
    body = {"campaignID": cid, **fields}
    return call("POST", "/promotion/runbook/step/add", body)


def update_step(cid, sid, **fields):
    body = {"campaignID": cid, "stepID": sid, **fields}
    return call("POST", "/promotion/runbook/step/update", body)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    cid = ""
    post_ids = []
    try:
        gen = call("POST", "/promotion/campaign/generate", {
            "version": f"p19-{tag}", "title": f"P19 Runbook {tag}",
            "highlights": ["发布 Runbook 编辑", "自定义步骤"],
            "platforms": ["X", "V2EX"], "startDate": "2026-12-24"})
        camp = gen.get("campaign") or {}
        cid = camp.get("id") or ""
        post_ids = [p.get("id") for p in (gen.get("posts") or []) if p.get("id")]
        ok("夹具战役生成", gen.get("ok") is True and bool(cid) and len(post_ids) >= 2, gen)
        if not cid:
            return 1
        initial = runbook(cid)
        ok("初始 runbook 空（steps [] progress 0/0）",
           initial.get("ok") is True and initial.get("steps") == []
           and (initial.get("progress") or {}).get("total") == 0, initial)
        ok("runbook 查询错误：非法/不存在",
           runbook("bad").get("code") == "invalid-input"
           and runbook(str(uuid.uuid4())).get("code") == "not-found")

        first = add_step(cid, title="  Confirm cover with design  ", offsetDays=2,
                         kind="followUp", platform="", capability="opsReply",
                         note="  Wait for legal\r\nreview  ")
        step1 = first.get("step") or {}
        sid1 = step1.get("id") or ""
        ok("新增自定义步骤（trim/默认值/备注换行）",
           first.get("ok") is True and bool(sid1)
           and step1.get("title") == "Confirm cover with design"
           and step1.get("offsetDays") == 2 and step1.get("kind") == "followUp"
           and step1.get("platform") == "" and step1.get("capability") == "opsReply"
           and step1.get("note") == "Wait for legal\nreview"
           and step1.get("isDone") is False and step1.get("doneAt") is None
           and step1.get("autoSatisfied") is False and step1.get("complete") is False
           and bool(step1.get("dueAt"))
           and (first.get("progress") or {}).get("total") == 1, first)
        second = add_step(cid, title="Publish on X", offsetDays=0,
                          kind="publish", platform="X", capability="opsPublish")
        step2 = second.get("step") or {}
        sid2 = step2.get("id") or ""
        ok("新增发布步骤", second.get("ok") is True and bool(sid2)
           and (second.get("progress") or {}).get("total") == 2, second)
        current = runbook(cid)
        ok("GET runbook 回读两步与进度",
           len(current.get("steps") or []) == 2
           and (current.get("progress") or {}).get("total") == 2
           and any(s.get("id") == sid1 for s in current.get("steps") or []), current)

        update = update_step(cid, sid1, title="Confirm final cover", offsetDays=3,
                             platform="X", note="Updated note", capability="")
        us = update.get("step") or {}
        ok("更新步骤：只改提供字段并清空 capability",
           update.get("ok") is True and us.get("title") == "Confirm final cover"
           and us.get("offsetDays") == 3 and us.get("platform") == "X"
           and us.get("capability") is None and us.get("note") == "Updated note"
           and us.get("kind") == "followUp" and us.get("isDone") is False, update)
        clear = update_step(cid, sid1, platform="", note="")
        cs = clear.get("step") or {}
        ok("更新空串清除 platform/note",
           clear.get("ok") is True and cs.get("platform") == "" and cs.get("note") == ""
           and cs.get("title") == "Confirm final cover", clear)
        missing_update = update_step(cid, str(uuid.uuid4()), title="X")
        ok("更新不存在步骤 -> step-not-found", missing_update.get("code") == "step-not-found",
           missing_update)

        marked = call("POST", "/promotion/runbook/step/mark", {
            "campaignID": cid, "stepID": sid1, "done": True})
        ms = marked.get("step") or {}
        ok("手动勾选 done=true 写 doneAt",
           marked.get("ok") is True and ms.get("isDone") is True
           and bool(ms.get("doneAt")) and ms.get("complete") is True, marked)
        undone = call("POST", "/promotion/runbook/step/mark", {
            "campaignID": cid, "stepID": sid1, "done": False})
        us2 = undone.get("step") or {}
        ok("取消完成清空 doneAt",
           undone.get("ok") is True and us2.get("isDone") is False
           and us2.get("doneAt") is None and us2.get("complete") is False, undone)

        moved = call("POST", "/promotion/runbook/step/move", {
            "campaignID": cid, "stepID": sid2, "direction": "up"})
        ok("上移步骤改变顺序",
           moved.get("ok") is True
           and [s.get("id") for s in moved.get("steps") or []] == [sid2, sid1], moved)
        moved_down = call("POST", "/promotion/runbook/step/move", {
            "campaignID": cid, "stepID": sid2, "direction": "down"})
        ok("下移步骤还原顺序",
           moved_down.get("ok") is True
           and [s.get("id") for s in moved_down.get("steps") or []] == [sid1, sid2], moved_down)
        boundary_top = call("POST", "/promotion/runbook/step/move", {
            "campaignID": cid, "stepID": sid1, "direction": "up"})
        boundary_bottom = call("POST", "/promotion/runbook/step/move", {
            "campaignID": cid, "stepID": sid2, "direction": "down"})
        ok("移动边界 -> cannot-move",
           boundary_top.get("ok") is False and boundary_top.get("code") == "cannot-move"
           and boundary_bottom.get("ok") is False
           and boundary_bottom.get("code") == "cannot-move"
           and boundary_top.get("error") == "Error: cannot-move",
           (boundary_top, boundary_bottom))

        # 校验错误码 + 零修改
        before_bad = runbook(cid)
        bad_cases = [
            ({"title": "  "}, "invalid-title"),
            ({"title": "A\u0007B"}, "invalid-title"),
            ({"title": "X" * 121}, "invalid-title"),
            ({"title": "T", "offsetDays": -31}, "invalid-offset"),
            ({"title": "T", "offsetDays": 366}, "invalid-offset"),
            ({"title": "T", "kind": "bogus"}, "invalid-kind"),
            ({"title": "T", "platform": "P" * 41}, "invalid-platform"),
            ({"title": "T", "capability": "1bad"}, "invalid-capability"),
            ({"title": "T", "capability": "bad space"}, "invalid-capability"),
            ({"title": "T", "note": "N" * 2001}, "invalid-note"),
        ]
        for body, expected in bad_cases:
            res = add_step(cid, **body)
            ok(f"非法新增拒绝（{expected}）",
               res.get("ok") is False and res.get("code") == expected
               and res.get("error") == f"Error: {expected}", res)
        ok("非法新增不改变 runbook",
           runbook(cid).get("steps") == before_bad.get("steps"), runbook(cid))
        ok("非法更新拒绝且不改变步骤",
           update_step(cid, sid1, offsetDays=999).get("code") == "invalid-offset"
           and next((s for s in runbook(cid).get("steps") or [] if s.get("id") == sid1), {}).get("offsetDays") == 3)
        ok("mark 缺 done/非法 UUID 拒绝",
           call("POST", "/promotion/runbook/step/mark", {
               "campaignID": cid, "stepID": sid1}).get("code") == "invalid-input"
           and call("POST", "/promotion/runbook/step/mark", {
               "campaignID": "bad", "stepID": sid1, "done": True}).get("code") == "invalid-input")

        # 发布帖派生 autoSatisfied
        pub = next((p for p in post_ids if
                    any(x.get("id") == p and x.get("platform") == "X"
                        for x in gen.get("posts") or [])), post_ids[0])
        target_post = next((x for x in gen.get("posts") or [] if x.get("platform") == "X"),
                           {"id": pub})
        upd = call("POST", "/promotion/post", {
            "id": target_post["id"], "status": "published", "url": "https://example.com/x"})
        ok("夹具发布 X 帖", upd.get("ok") is True, upd)
        auto_doc = runbook(cid)
        auto_step = next((s for s in auto_doc.get("steps") or [] if s.get("id") == sid2), {})
        ok("发布步骤 autoSatisfied/complete 派生为 true",
           auto_step.get("autoSatisfied") is True and auto_step.get("complete") is True,
           auto_step)

        removed = call("POST", "/promotion/runbook/step/remove", {
            "campaignID": cid, "stepID": sid1})
        ok("删除步骤返回 removedStepID/剩余 steps",
           removed.get("ok") is True and removed.get("removedStepID") == sid1
           and [s.get("id") for s in removed.get("steps") or []] == [sid2]
           and (removed.get("progress") or {}).get("total") == 1, removed)
        ok("删除不影响帖子",
           any(p.get("id") == target_post["id"]
               for p in call("GET", "/promotion/state").get("posts") or []))

        # 上限 40 步
        extra_ids = []
        for i in range(40 - 1):
            res = add_step(cid, title=f"Step {i}", offsetDays=0, kind="prepare")
            if res.get("ok"):
                extra_ids.append((res.get("step") or {}).get("id"))
        full = runbook(cid)
        overflow = add_step(cid, title="Step 41", offsetDays=0)
        ok("第 41 步被拒 too-many-steps（40 上限）",
           (full.get("progress") or {}).get("total") == 40
           and overflow.get("ok") is False and overflow.get("code") == "too-many-steps",
           (full.get("progress"), overflow))

        shot = call("GET", "/panel/snapshot?name=promotionrunbookedit", timeout=60)
        p = pathlib.Path(shot.get("path") or "")
        ok("快照 promotionrunbookedit PNG",
           p.is_file() and p.stat().st_size > 1000,
           {k: v for k, v in shot.items() if k != "path"})
    finally:
        for pid in post_ids:
            try:
                call("POST", "/promotion/post/remove", {"id": pid})
            except Exception:
                pass
        if cid:
            try:
                call("POST", "/promotion/campaign/remove", {"id": cid})
            except Exception:
                pass
    failed = [label for label, value in checks if not value]
    print(f"\nRunbook 编辑 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
