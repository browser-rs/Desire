#!/usr/bin/env python3
"""运营日历冲突体检与批量改期 E2E（v0.9.40 P-12）。

覆盖：同平台同日 / 同战役同日 / 战役开始日撞车 / 过期草稿 / 未排期草稿；
只读报告与预览；改期建议；apply 无 confirm / 重复 / 过去日期 / 仍冲突拒绝且零修改；
合法 confirm 后仅改 plannedFor/updatedAt、状态/正文不变；快照。
用法：python3 tests/promotion-calendar-conflicts-e2e.py（run-targeted promotion-calendar-conflicts）
前置：封闭实例；不触真实平台/不发文；不占前台。
"""
import datetime
import json
import pathlib
import sys
import time
import urllib.error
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


def state_posts():
    return {p["id"]: p for p in (call("GET", "/promotion/state").get("posts") or [])}


def planned_day(row):
    raw = row.get("plannedFor")
    if raw is None:
        return None
    return datetime.datetime.fromtimestamp(raw).date().isoformat()


def issue_codes(report):
    return {i.get("code") for i in (report.get("issues") or [])}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    suffix = uuid.uuid4().hex[:6]
    today = datetime.date.today()
    day0 = today + datetime.timedelta(days=4)
    day1 = today + datetime.timedelta(days=5)
    day2 = today + datetime.timedelta(days=6)
    past = today - datetime.timedelta(days=2)
    iso = lambda d: d.isoformat()
    created_posts = []
    created_campaigns = []
    try:
        # 战役 1 + 两条草稿（X / V2EX），把两条都改到 day1。
        gen1 = call("POST", "/promotion/campaign/generate", {
            "version": f"p12-{suffix}",
            "title": f"P12 战役 {suffix}",
            "highlights": ["日历冲突预检", "批量改期"],
            "platforms": ["X", "V2EX"],
            "startDate": iso(day0),
        })
        ok("夹具：生成战役1及两条草稿",
           gen1.get("ok") is True and len(gen1.get("posts") or []) == 2, gen1)
        camp1 = gen1.get("campaign") or {}
        c1_id = camp1.get("id")
        if c1_id:
            created_campaigns.append(c1_id)
        p1 = gen1.get("posts") or []
        if len(p1) != 2:
            return 1
        x1 = next(p for p in p1 if p.get("platform") == "X")
        v1 = next(p for p in p1 if p.get("platform") == "V2EX")
        created_posts.extend([x1["id"], v1["id"]])
        for pid in (x1["id"], v1["id"]):
            upd = call("POST", "/promotion/post", {
                "id": pid, "status": "draft", "plannedFor": iso(day1)})
            ok(f"夹具：战役1草稿改到 day1（{pid[:8]}）", upd.get("ok") is True, upd)

        # 战役 2 同日 startsAt（撞车）。
        gen2 = call("POST", "/promotion/campaign/generate", {
            "version": f"p12b-{suffix}",
            "title": f"P12 战役2 {suffix}",
            "highlights": ["另一个同日战役"],
            "platforms": ["X"],
            "startDate": iso(day0),
        })
        ok("夹具：生成战役2（同日开始）", gen2.get("ok") is True, gen2)
        camp2 = gen2.get("campaign") or {}
        c2_id = camp2.get("id")
        if c2_id:
            created_campaigns.append(c2_id)
        p2 = gen2.get("posts") or []
        if p2:
            created_posts.append(p2[0]["id"])
            # 把战役2草稿挪到 day2，避免干扰同平台/同战役 day1 冲突。
            call("POST", "/promotion/post", {
                "id": p2[0]["id"], "status": "draft", "plannedFor": iso(day2)})

        # 额外草稿：E1 与 x1 同平台同日；过期；未排期。
        e1 = call("POST", "/promotion/post", {
            "platform": "X", "title": f"P12 同平台 {suffix}",
            "body": "日历冲突排查测试正文，不会发布。", "status": "draft",
            "plannedFor": iso(day1)})
        ok("夹具：创建同平台同日草稿", e1.get("ok") is True, e1)
        e1_id = (e1.get("post") or {}).get("id")
        if e1_id:
            created_posts.append(e1_id)
        overdue = call("POST", "/promotion/post", {
            "platform": f"P12-OVER-{suffix}", "title": f"P12 过期 {suffix}",
            "body": "过期草稿测试正文。", "status": "draft",
            "plannedFor": iso(past)})
        ok("夹具：创建过期草稿", overdue.get("ok") is True, overdue)
        overdue_id = (overdue.get("post") or {}).get("id")
        if overdue_id:
            created_posts.append(overdue_id)
        unsched = call("POST", "/promotion/post", {
            "platform": f"P12-NODATE-{suffix}", "title": f"P12 未排期 {suffix}",
            "body": "未排期草稿测试正文。", "status": "draft"})
        ok("夹具：创建未排期草稿", unsched.get("ok") is True, unsched)
        unsched_id = (unsched.get("post") or {}).get("id")
        if unsched_id:
            created_posts.append(unsched_id)

        before_state = state_posts()
        before_x1 = before_state.get(x1["id"], {})
        before_v1 = before_state.get(v1["id"], {})
        ok("夹具：改期前状态读取完整",
           planned_day(before_x1) == iso(day1) and planned_day(before_v1) == iso(day1),
           (planned_day(before_x1), planned_day(before_v1)))

        # 只读报告。
        report = call("GET", "/promotion/calendar/conflicts")
        ok("冲突报告返回 ok/generatedAt/counts/issues",
           report.get("ok") is True and "generatedAt" in report
           and isinstance(report.get("counts"), dict)
           and isinstance(report.get("issues"), list), report)
        codes = issue_codes(report)
        ok("报告包含同平台同日、同战役同日、战役开始撞车、过期草稿、未排期",
           {"same-platform-day", "same-campaign-day", "campaign-start-collision",
            "overdue-draft", "unscheduled-draft"}.issubset(codes), codes)
        same_platform = next((i for i in report["issues"]
                              if i.get("code") == "same-platform-day"
                              and set(i.get("postIDs") or []) == {x1["id"], e1_id}), None)
        ok("同平台同日 issue 关联 x1/e1", same_platform is not None, same_platform)
        same_campaign = next((i for i in report["issues"]
                              if i.get("code") == "same-campaign-day"
                              and set(i.get("postIDs") or []) == {x1["id"], v1["id"]}), None)
        ok("同战役同日 issue 关联 x1/v1 且带 campaignID",
           same_campaign is not None and same_campaign.get("campaignID") == c1_id,
           same_campaign)
        collide = next((i for i in report["issues"]
                        if i.get("code") == "campaign-start-collision"
                        and c1_id in (i.get("params") or {}).get("campaignIDs", "")
                        and c2_id in (i.get("params") or {}).get("campaignIDs", "")), None)
        ok("战役开始日撞车 issue 含两战役", collide is not None, collide)
        ok("过期草稿/未排期 issue 正确",
           any(i.get("code") == "overdue-draft" and overdue_id in (i.get("postIDs") or [])
               for i in report["issues"])
           and any(i.get("code") == "unscheduled-draft" and i.get("severity") == "info"
                   and unsched_id in (i.get("postIDs") or []) for i in report["issues"]))
        after_report_state = state_posts()
        ok("报告/预览只读：post 状态未变",
           all(after_report_state.get(pid) == before_state.get(pid)
               for pid in (x1["id"], v1["id"], e1_id, overdue_id, unsched_id)))

        # 改期预览：选择 x1/e1；应至少给出可应用提案且不修改状态。
        preview = call("POST", "/promotion/calendar/reschedule/preview", {
            "postIDs": [x1["id"], e1_id], "maxShiftDays": 14})
        ok("改期预览返回 proposals 列表",
           preview.get("ok") is True and isinstance(preview.get("proposals"), list)
           and len(preview["proposals"]) >= 1 and isinstance(preview.get("unresolved"), list),
           preview)
        prop_x1 = next((p for p in preview.get("proposals") or []
                        if p.get("postID") == x1["id"]), None)
        ok("x1 获得合法顺延提案（不早于今天）",
           prop_x1 is not None and prop_x1.get("toDateISO") is not None
           and prop_x1.get("toDateISO") >= iso(today), prop_x1)
        ok("预览只读：post 状态未变",
           all(state_posts().get(pid) == before_state.get(pid)
               for pid in (x1["id"], v1["id"], e1_id)))
        bad_shift = call("POST", "/promotion/calendar/reschedule/preview", {
            "postIDs": [x1["id"]], "maxShiftDays": 0})
        ok("maxShiftDays=0 → invalid-input", bad_shift.get("code") == "invalid-input", bad_shift)
        bad_ids = call("POST", "/promotion/calendar/reschedule/preview", {"postIDs": []})
        ok("空 postIDs → invalid-input", bad_ids.get("code") == "invalid-input", bad_ids)
        missing_id = str(uuid.uuid4())
        missing_prev = call("POST", "/promotion/calendar/reschedule/preview", {
            "postIDs": [missing_id]})
        ok("未知草稿 → post-not-found", missing_prev.get("code") == "post-not-found",
           missing_prev)

        # apply 失败路径零修改。
        no_confirm = call("POST", "/promotion/calendar/reschedule/apply", {
            "proposals": [{"postID": x1["id"], "plannedFor": iso(day2)}]})
        ok("apply 缺 confirm → confirm-required", no_confirm.get("code") == "confirm-required",
           no_confirm)
        conflict_apply = call("POST", "/promotion/calendar/reschedule/apply", {
            "proposals": [{"postID": x1["id"], "plannedFor": iso(day1)}], "confirm": True})
        ok("apply 仍冲突 → conflict-remaining 且列出 issue",
           conflict_apply.get("ok") is False
           and conflict_apply.get("code") == "conflict-remaining"
           and len(conflict_apply.get("remainingIssueIDs") or []) >= 1, conflict_apply)
        dup_apply = call("POST", "/promotion/calendar/reschedule/apply", {
            "proposals": [
                {"postID": x1["id"], "plannedFor": iso(day2)},
                {"postID": x1["id"], "plannedFor": iso(day2)},
            ], "confirm": True})
        ok("apply 重复 postID → duplicate-post", dup_apply.get("code") == "duplicate-post",
           dup_apply)
        past_apply = call("POST", "/promotion/calendar/reschedule/apply", {
            "proposals": [{"postID": x1["id"], "plannedFor": iso(past)}], "confirm": True})
        ok("apply 过去日期 → past-date", past_apply.get("code") == "past-date", past_apply)
        not_draft_id = str(uuid.uuid4())
        published = call("POST", "/promotion/post", {
            "platform": "X", "title": f"P12 已发 {suffix}",
            "body": "已发布，不改期。", "status": "published",
            "url": "https://example.com/p12", "plannedFor": iso(day2)})
        pub_id = (published.get("post") or {}).get("id")
        if pub_id:
            created_posts.append(pub_id)
        not_draft = call("POST", "/promotion/calendar/reschedule/apply", {
            "proposals": [{"postID": pub_id, "plannedFor": iso(day2)}], "confirm": True})
        ok("apply 已发布 → not-draft", not_draft.get("code") == "not-draft", not_draft)
        ok("失败 apply 后 x1/e1 计划日未变",
           planned_day(state_posts().get(x1["id"], {})) == iso(day1)
           and planned_day(state_posts().get(e1_id, {})) == iso(day1))

        # 合法 apply：用预览的 x1 提案（若 e1 也需移则逐个应用）。
        proposals = []
        for pid in (x1["id"], e1_id):
            prop = next((p for p in preview.get("proposals") or []
                         if p.get("postID") == pid), None)
            if prop:
                proposals.append({"postID": pid, "plannedFor": prop.get("toDateISO")})
        ok("预览给出可应用提案", len(proposals) >= 1, proposals)
        applied = call("POST", "/promotion/calendar/reschedule/apply", {
            "proposals": proposals, "confirm": True})
        ok("合法 apply 成功并返回 updated/前后计数",
           applied.get("ok") is True and applied.get("count") == len(proposals)
           and len(applied.get("updated") or []) == len(proposals)
           and isinstance(applied.get("conflictsBefore"), dict)
           and isinstance(applied.get("conflictsAfter"), dict), applied)
        after_state = state_posts()
        after_x1 = after_state.get(x1["id"], {})
        after_v1 = after_state.get(v1["id"], {})
        new_x1_day = next((p.get("plannedFor") for p in applied.get("updated") or []
                           if p.get("postID") == x1["id"]), None)
        if new_x1_day:
            ok("x1 仅 plannedFor/updatedAt 变化，状态与正文不变",
               planned_day(after_x1) == new_x1_day
               and after_x1.get("status") == before_x1.get("status")
               and after_x1.get("body") == before_x1.get("body")
               and after_x1.get("title") == before_x1.get("title"), after_x1)
        ok("未选中的 v1 计划日未变",
           planned_day(after_v1) == planned_day(before_v1), after_v1)
        report2 = call("GET", "/promotion/calendar/conflicts")
        still_same = next((i for i in report2.get("issues") or []
                           if i.get("code") == "same-platform-day"
                           and set(i.get("postIDs") or []) == {x1["id"], e1_id}), None)
        still_campaign = next((i for i in report2.get("issues") or []
                               if i.get("code") == "same-campaign-day"
                               and set(i.get("postIDs") or []) == {x1["id"], v1["id"]}), None)
        ok("改期后对应同平台/同战役冲突消失或减少",
           (still_same is None or still_campaign is None), (still_same, still_campaign))

        snap = call("GET", "/panel/snapshot?name=promotioncalendarconflicts")
        ok("promotioncalendarconflicts 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)
    finally:
        for pid in created_posts:
            try:
                call("POST", "/promotion/post/remove", {"id": pid})
            except Exception:
                pass
        for cid in created_campaigns:
            try:
                call("POST", "/promotion/campaign/remove", {"id": cid})
            except Exception:
                pass

    failed = [label for label, good in checks if not good]
    print(f"\n运营日历冲突与改期 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
