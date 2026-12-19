#!/usr/bin/env python3
"""运营回复模板库、变量预演与本地版本回滚 E2E（v0.9.44 P-16）。

经 /promotion/reply-templates/* 验证：列表（不含正文）、保存/校验真值/重名、
编辑捕获旧版/去重/每模板 5 版上限、detail/history/diff、渲染预演（已知/未知/
缺失/截断、只读）、confirm 恢复（保留 id/createdAt、before-restore）、重名冲突、
清历史/删除模板清历史、模板上限 40/41、重启持久化、坏偏好回退空+警告且不覆盖
旧字节、显式保存恢复；互动回复草稿与状态不变、无平台动作；夹具快照
promotionreplytemplates。只用封闭实例 loopback 桥，不联网、不占前台。
清理只按脚本自己创建的模板 id/名字前缀与互动 id 删除。
"""
import json
import pathlib
import subprocess
import sys
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, wait_bridge  # noqa: E402
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREF_DOMAIN = "me.siwi.Desire.automation"
TEMPLATES_KEY = "promotion.replyTemplates"
HISTORY_KEY = "promotion.replyTemplateHistory"


def bridge_up(timeout=1):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def quit_and_wait():
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(1):
        time.sleep(0.3)
    return not bridge_up(1)


def restart_hermetic(data_dir, app_bundle=None):
    app_path = app_bundle or dev_bundle()
    if not app_path:
        return False, "missing dev app bundle"
    try:
        res = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir, "--app", app_path],
            cwd=ROOT, capture_output=True, text=True, timeout=60)
    except Exception as exc:
        return False, str(exc)
    return res.returncode == 0 and wait_bridge(15) is not None, res.stderr[-300:]


def template_detail(tid):
    return call("GET", f"/promotion/reply-templates/detail?id={tid}")


def template_history(tid):
    return call("GET", f"/promotion/reply-templates/history?id={tid}")


def list_templates():
    return call("GET", "/promotion/reply-templates")


def template_row(tid):
    for row in list_templates().get("templates") or []:
        if row.get("id") == tid:
            return row
    return None


def save_template(payload):
    return call("POST", "/promotion/reply-templates/save", payload)


def delete_template(tid, confirm=None):
    body = {"id": tid}
    if confirm is not None:
        body["confirm"] = confirm
    return call("POST", "/promotion/reply-templates/delete", body)


def render(payload):
    return call("POST", "/promotion/reply-templates/render", payload)


def state_interaction(iid):
    for row in call("GET", "/promotion/state").get("interactions") or []:
        if row.get("id") == iid:
            return row
    return None


def publication_attempts():
    return len(call("GET", "/promotion/publications").get("attempts") or [])


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    app_bundle = dev_bundle()
    tag = uuid.uuid4().hex[:8]
    prefix = f"P16-{tag}-"
    created_template_ids = set()
    baseline_interactions = {
        row.get("id") for row in (call("GET", "/promotion/state").get("interactions") or [])
    }
    created_interaction_ids = set()
    corrupt_used = False
    try:
        # 1. Initial list shape.
        initial = list_templates()
        ok("P-16 list responds ok with array/count/max",
           initial.get("ok") is True and isinstance(initial.get("templates"), list)
           and isinstance(initial.get("count"), int)
           and initial.get("maxTemplates") == 40,
           initial)

        # 2. Validation errors through the bridge.
        bad_missing = save_template({"name": prefix + "missing-body"})
        bad_blank = save_template({"name": "   ", "body": "hello"})
        bad_kind = save_template({"name": prefix + "bad-kind", "body": "hello", "kind": "bogus"})
        ok("P-16 save rejects missing/bad name/kind with invalid-input and error text",
           bad_missing.get("ok") is False and bad_missing.get("code") == "invalid-input"
           and bad_missing.get("error") == "Error: invalid-input"
           and bad_blank.get("code") == "invalid-input"
           and bad_kind.get("code") == "invalid-input",
           [bad_missing, bad_blank, bad_kind])
        too_long = save_template({"name": prefix + "long", "body": "b" * 4001})
        too_many = save_template({
            "name": prefix + "placeholders",
            "body": "{{author}} " * 13})
        long_channel = save_template({
            "name": prefix + "channel", "body": "hello", "channel": "c" * 41})
        ok("P-16 save rejects 4001 chars/13 placeholders/41-char channel",
           too_long.get("code") == "body-too-large"
           and too_many.get("code") == "placeholder-too-many"
           and long_channel.get("code") == "invalid-input",
           [too_long, too_many, long_channel])

        # 3. Create template A.
        name_a = prefix + "apology"
        body_a0 = "Hi {{author}}, thanks for your patience on {{topic}}."
        created_a = save_template({
            "name": name_a, "body": body_a0, "kind": "comment", "channel": "X"})
        template_a = (created_a.get("template") or {})
        id_a = template_a.get("id")
        if id_a:
            created_template_ids.add(id_a)
        ok("P-16 save creates template with id/fields/hash/versionCount",
           created_a.get("ok") is True and created_a.get("created") is True
           and bool(id_a) and template_a.get("name") == name_a
           and template_a.get("kind") == "comment"
           and template_a.get("channel") == "X"
           and template_a.get("body") == body_a0
           and template_a.get("bodyBytes") == len(body_a0.encode())
           and isinstance(template_a.get("createdAt"), (int, float))
           and isinstance(template_a.get("updatedAt"), (int, float))
           and len(template_a.get("contentHash") or "") == 64
           and template_a.get("versionCount") == 0,
           created_a)
        if not id_a:
            return finish()
        created_at_a = template_a.get("createdAt")

        # 4. List row excludes full body and includes counts.
        list_after_create = list_templates()
        row_a = template_row(id_a) or {}
        ok("P-16 list row has summary keys and no body",
           row_a.get("id") == id_a and row_a.get("name") == name_a
           and row_a.get("kind") == "comment" and row_a.get("channel") == "X"
           and row_a.get("bodyBytes") == len(body_a0.encode())
           and isinstance(row_a.get("updatedAt"), (int, float))
           and row_a.get("versionCount") == 0
           and "body" not in row_a,
           row_a)

        # 5. Detail returns body + empty versions; invalid/unknown ids guarded.
        detail_a = template_detail(id_a)
        ok("P-16 detail returns body and empty versions",
           detail_a.get("ok") is True
           and (detail_a.get("template") or {}).get("body") == body_a0
           and (detail_a.get("versions") or []) == []
           and detail_a.get("versionCount") == 0,
           detail_a)
        bad_detail = call("GET", "/promotion/reply-templates/detail?id=bad")
        unknown_detail = template_detail(str(uuid.uuid4()))
        bad_history = call("GET", "/promotion/reply-templates/history?id=bad")
        ok("P-16 detail/history reject invalid or unknown ids",
           bad_detail.get("code") == "invalid-input"
           and bad_history.get("code") == "invalid-input"
           and unknown_detail.get("code") == "template-not-found",
           [bad_detail, bad_history, unknown_detail])

        # 6. Case-insensitive name conflict is rejected with zero writes.
        count_before_conflict = list_after_create.get("count")
        conflict = save_template({
            "name": (name_a.upper()), "body": "Different body"})
        count_after_conflict = list_templates().get("count")
        ok("P-16 duplicate name (case-insensitive) rejected with zero writes",
           conflict.get("ok") is False and conflict.get("code") == "name-conflict"
           and conflict.get("error") == "Error: name-conflict"
           and count_before_conflict == count_after_conflict,
           [conflict, count_before_conflict, count_after_conflict])

        # 7. Edit captures old version with hash/diff; history endpoint reflects it.
        body_a1 = "Hi {{author}}, we are checking {{topic}} at {{platform}}."
        edited = save_template({
            "id": id_a, "name": name_a, "body": body_a1,
            "kind": "comment", "channel": "X"})
        ok("P-16 edit updates template and captures previous version",
           edited.get("ok") is True and edited.get("created") is False
           and (edited.get("template") or {}).get("body") == body_a1
           and edited.get("versionCount") == 1,
           edited)
        hist_a = template_history(id_a)
        entries_a = hist_a.get("entries") or []
        ok("P-16 history shows edit version with diff and old body hash",
           hist_a.get("ok") is True and hist_a.get("templateID") == id_a
           and len(entries_a) == 1
           and entries_a[0].get("reason") == "edit"
           and entries_a[0].get("name") == name_a
           and entries_a[0].get("bodyBytes") == len(body_a0.encode())
           and entries_a[0].get("isCurrent") is False
           and (entries_a[0].get("diff") or {}).get("changedFields") == ["body"]
           and (entries_a[0].get("diff") or {}).get("bodyChanged") is True
           and (entries_a[0].get("diff") or {}).get("bodyCharDelta")
               == len(body_a1) - len(body_a0)
           and (entries_a[0].get("diff") or {}).get("placeholderAdded")
               == ["platform"]
           and (entries_a[0].get("diff") or {}).get("bodyPreview") == body_a1,
           hist_a)
        version_a0 = entries_a[0] if entries_a else {}
        version_a0_id = version_a0.get("versionID")
        hash_a0 = version_a0.get("contentHash")

        # 8. No-op update does not add a version.
        noop = save_template({
            "id": id_a, "name": name_a, "body": body_a1,
            "kind": "comment", "channel": "X"})
        ok("P-16 no-op update adds no version",
           noop.get("ok") is True and noop.get("versionCount") == 1
           and len(template_history(id_a).get("entries") or []) == 1,
           noop)

        # 9. Template B: render preview with truncation/unknown/missing, read-only.
        body_b = "{{author}} | {{topic}} | {{platform}} | {{account}} | {{channel}} | {{mystery}}"
        name_b = prefix + "dm"
        created_b = save_template({
            "name": name_b, "body": body_b, "kind": "dm", "channel": "Discord"})
        template_b = (created_b.get("template") or {})
        id_b = template_b.get("id")
        if id_b:
            created_template_ids.add(id_b)
        ok("P-16 create second template (DM/Discord)",
           created_b.get("ok") is True and bool(id_b)
           and template_b.get("kind") == "dm"
           and template_b.get("channel") == "Discord",
           created_b)
        detail_b_before = template_detail(id_b)
        rendered = render({
            "id": id_b,
            "context": {
                "author": "Mia",
                "topic": "T" * 130,
                "platform": "X",
                "account": "brand",
            },
        })
        expected_text = ("Mia | " + "T" * 120 + "…"
                         + " | X | brand | {{channel}} | {{mystery}}")
        placeholders = rendered.get("placeholders") or []
        ok("P-16 render by id replaces/truncates/keeps unknown and missing",
           rendered.get("ok") is True and rendered.get("templateID") == id_b
           and rendered.get("text") == expected_text
           and rendered.get("unknown") == ["mystery"]
           and rendered.get("missing") == ["channel", "mystery"]
           and rendered.get("truncated") == ["topic"]
           and len(placeholders) == 6
           and placeholders[0].get("value") == "Mia"
           and placeholders[1].get("value") == "T" * 120 + "…"
           and placeholders[4].get("known") is True
           and placeholders[4].get("value") is None
           and placeholders[5].get("known") is False
           and placeholders[5].get("raw") == "{{mystery}}",
           rendered)
        ok("P-16 render is read-only (template body/history unchanged)",
           (template_detail(id_b).get("template") or {}).get("body") == body_b
           and (template_detail(id_b).get("versions") or []) == []
           and (detail_b_before.get("template") or {}).get("contentHash")
               == (template_detail(id_b).get("template") or {}).get("contentHash"),
           template_detail(id_b))

        # 10. Render by body, case-sensitive unknown, input guards.
        by_body = render({
            "body": "Hello {{author}}! {{Author}}",
            "context": {"author": "Mia", "channel": "support"},
        })
        ok("P-16 render by body handles case-sensitive unknown and no id",
           by_body.get("ok") is True
           and by_body.get("text") == "Hello Mia! {{Author}}"
           and by_body.get("unknown") == ["Author"]
           and by_body.get("missing") == ["Author"],
           by_body)
        empty_body = render({"body": "   ", "context": {}})
        huge_body = render({"body": "b" * 4001, "context": {}})
        missing_input = render({"context": {}})
        unknown_id = render({"id": str(uuid.uuid4()), "context": {}})
        invalid_id = render({"id": "bad", "context": {}})
        ok("P-16 render rejects empty/oversize/missing/unknown/bad id",
           empty_body.get("code") == "invalid-input"
           and huge_body.get("code") == "body-too-large"
           and missing_input.get("code") == "invalid-input"
           and unknown_id.get("code") == "template-not-found"
           and invalid_id.get("code") == "invalid-input",
           [empty_body, huge_body, missing_input, unknown_id, invalid_id])

        # 11. Interaction draft + no-send boundary while template ops run.
        text_sentinel = f"P16-INTERACTION-TEXT-{tag}"
        draft_sentinel = f"P16-DRAFT-{tag}"
        logged = call("POST", "/promotion/interaction", {
            "platform": "X", "author": "Mia",
            "postTitle": f"P16 topic {tag}", "text": text_sentinel,
            "kind": "comment", "url": f"https://example.com/p16/{tag}"})
        interaction_id = None
        for row in call("GET", "/promotion/state").get("interactions") or []:
            if row.get("url") == f"https://example.com/p16/{tag}":
                interaction_id = row.get("id")
                break
        if interaction_id and interaction_id not in baseline_interactions:
            created_interaction_ids.add(interaction_id)
        ok("P-16 create interaction fixture for draft boundary",
           logged.get("ok") is True and bool(interaction_id), logged)
        draft_res = call("POST", "/promotion/interaction/reply", {
            "id": interaction_id, "reply": draft_sentinel})
        interaction_before = state_interaction(interaction_id)
        attempts_before = publication_attempts()
        ok("P-16 interaction draft seeded and pending",
           draft_res.get("ok") is True
           and (interaction_before or {}).get("reply") == draft_sentinel
           and (interaction_before or {}).get("status") == "pending",
           [draft_res, interaction_before])

        # 12. Restore error paths.
        no_confirm = call("POST", "/promotion/reply-templates/restore", {
            "id": id_a, "versionID": version_a0_id, "confirm": False})
        missing_confirm = call("POST", "/promotion/reply-templates/restore", {
            "id": id_a, "versionID": version_a0_id})
        unknown_version = call("POST", "/promotion/reply-templates/restore", {
            "id": id_a, "versionID": str(uuid.uuid4()), "confirm": True})
        unknown_template = call("POST", "/promotion/reply-templates/restore", {
            "id": str(uuid.uuid4()), "versionID": version_a0_id, "confirm": True})
        ok("P-16 restore requires confirm and validates ids",
           no_confirm.get("code") == "confirm-required"
           and no_confirm.get("error") == "Error: confirm-required"
           and missing_confirm.get("code") == "confirm-required"
           and unknown_version.get("code") == "history-not-found"
           and unknown_template.get("code") == "template-not-found",
           [no_confirm, missing_confirm, unknown_version, unknown_template])

        # 13. Restore success preserves id/createdAt, adds before-restore, fields.
        detail_a_before_restore = template_detail(id_a)
        hash_a1 = (detail_a_before_restore.get("template") or {}).get("contentHash")
        restored = call("POST", "/promotion/reply-templates/restore", {
            "id": id_a, "versionID": version_a0_id, "confirm": True})
        restored_template = restored.get("template") or {}
        ok("P-16 restore succeeds with fields and preserves id/createdAt",
           restored.get("ok") is True and restored.get("id") == id_a
           and restored.get("versionID") == version_a0_id
           and isinstance(restored.get("restoredAt"), (int, float))
           and restored.get("fields") == ["body"]
           and restored_template.get("id") == id_a
           and restored_template.get("body") == body_a0
           and restored_template.get("name") == name_a
           and restored_template.get("createdAt") == created_at_a,
           restored)
        hist_after_restore = template_history(id_a)
        entries_after = hist_after_restore.get("entries") or []
        ok("P-16 restore records before-restore first and marks restored current",
           len(entries_after) == 2
           and [e.get("reason") for e in entries_after] == ["before-restore", "edit"]
           and entries_after[0].get("contentHash") == hash_a1
           and entries_after[0].get("isCurrent") is False
           and entries_after[1].get("contentHash") == hash_a0
           and entries_after[1].get("isCurrent") is True,
           hist_after_restore)

        # 14. Restore name conflict is rejected with zero changes.
        name_c1 = prefix + "rename"
        name_c1_new = prefix + "renamed"
        created_c1 = save_template({"name": name_c1, "body": "c0 {{author}}"})
        id_c1 = (created_c1.get("template") or {}).get("id")
        if id_c1:
            created_template_ids.add(id_c1)
        save_template({"id": id_c1, "name": name_c1_new, "body": "c1 {{author}}"})
        hist_c1 = template_history(id_c1)
        old_name_version = next(
            (e for e in hist_c1.get("entries") or [] if e.get("name") == name_c1), None)
        created_c2 = save_template({"name": name_c1, "body": "c2 other"})
        id_c2 = (created_c2.get("template") or {}).get("id")
        if id_c2:
            created_template_ids.add(id_c2)
        conflict_restore = call("POST", "/promotion/reply-templates/restore", {
            "id": id_c1,
            "versionID": (old_name_version or {}).get("versionID"),
            "confirm": True})
        c1_after = template_detail(id_c1)
        ok("P-16 restore name conflict rejected with zero changes",
           created_c1.get("ok") is True and created_c2.get("ok") is True
           and bool(old_name_version)
           and conflict_restore.get("ok") is False
           and conflict_restore.get("code") == "name-conflict"
           and (c1_after.get("template") or {}).get("name") == name_c1_new
           and (c1_after.get("template") or {}).get("body") == "c1 {{author}}"
           and len(c1_after.get("versions") or []) == 1,
           [conflict_restore, c1_after])

        # 15. Per-template cap: at most 5 versions.
        for index in range(6):
            save_template({
                "id": id_a, "name": name_a, "body": f"cap {index} {{{{author}}}}",
                "kind": "comment", "channel": "X"})
        hist_cap = template_history(id_a)
        entries_cap = hist_cap.get("entries") or []
        detail_cap = template_detail(id_a)
        ok("P-16 history capped at 5 newest versions",
           len(entries_cap) == 5
           and list_templates_row_count(id_a) == 5
           and all(e.get("reason") == "edit" for e in entries_cap)
           and (detail_cap.get("template") or {}).get("body") == "cap 5 {{author}}"
           and hist_cap.get("maxPerTemplate") == 5
           and hist_cap.get("maxTotal") == 200,
           [hist_cap, detail_cap])
        ok("P-16 history current entry diff reflects latest edit",
           bool(entries_cap)
           and (hist_cap.get("current") or {}).get("contentHash")
               == (detail_cap.get("template") or {}).get("contentHash")
           and (entries_cap[0].get("diff") or {}).get("changedFields") == ["body"]
           and (entries_cap[0].get("diff") or {}).get("bodyPreview") == "cap 5 {{author}}",
           entries_cap[0] if entries_cap else {})

        # 16. Clear history semantics.
        clear_no = call("POST", "/promotion/reply-templates/clear-history", {
            "id": id_a, "confirm": False})
        clear_unknown = call("POST", "/promotion/reply-templates/clear-history", {
            "id": str(uuid.uuid4()), "confirm": True})
        cleared = call("POST", "/promotion/reply-templates/clear-history", {
            "id": id_a, "confirm": True})
        clear_again = call("POST", "/promotion/reply-templates/clear-history", {
            "id": id_a, "confirm": True})
        ok("P-16 clear-history checks confirm/unknown/removes/empty error",
           clear_no.get("code") == "confirm-required"
           and clear_unknown.get("code") == "template-not-found"
           and cleared.get("ok") is True and cleared.get("removed") == 5
           and (template_history(id_a).get("entries") or []) == []
           and clear_again.get("ok") is False
           and clear_again.get("code") == "history-empty",
           [clear_no, clear_unknown, cleared, clear_again])

        # 17. Delete template A (clears its history) + delete error paths.
        del_unknown = delete_template(str(uuid.uuid4()), confirm=True)
        del_no_confirm = delete_template(id_a, confirm=False)
        deleted_a = delete_template(id_a, confirm=True)
        ok("P-16 delete validates confirm/unknown and removes template",
           del_unknown.get("code") == "template-not-found"
           and del_no_confirm.get("code") == "confirm-required"
           and deleted_a.get("ok") is True
           and deleted_a.get("removedVersions") == 0
           and template_row(id_a) is None
           and template_detail(id_a).get("code") == "template-not-found"
           and render({"id": id_a, "context": {}}).get("code") == "template-not-found",
           [del_unknown, del_no_confirm, deleted_a])

        # 18. Delete template B removes its history; delete confirm is optional.
        save_template({"id": id_b, "name": name_b, "body": "edited {{author}}",
                       "kind": "dm", "channel": "Discord"})
        deleted_b = delete_template(id_b)
        ok("P-16 delete removes template history and defaults confirm to true",
           deleted_b.get("ok") is True
           and deleted_b.get("removedVersions") == 1
           and template_history(id_b).get("code") == "template-not-found"
           and template_row(id_b) is None,
           deleted_b)
        delete_template(id_c1, confirm=True)
        delete_template(id_c2, confirm=True)
        if id_c1:
            created_template_ids.discard(id_c1)
        if id_c2:
            created_template_ids.discard(id_c2)

        # 19. Persistent template for restart + template limit 40/41.
        name_p = prefix + "persist"
        created_p = save_template({
            "name": name_p, "body": "Persist {{author}} v1",
            "kind": "mention", "channel": "X"})
        id_p = (created_p.get("template") or {}).get("id")
        if id_p:
            created_template_ids.add(id_p)
        save_template({"id": id_p, "name": name_p, "body": "Persist {{author}} v2",
                       "kind": "mention", "channel": "X"})
        ok("P-16 create persistent template with one version",
           created_p.get("ok") is True and bool(id_p)
           and template_detail(id_p).get("versionCount") == 1,
           created_p)
        fill_ids = []
        current_count = list_templates().get("count", 0)
        for index in range(45):
            if current_count >= 40:
                break
            filled = save_template({"name": f"{prefix}fill-{index}", "body": "fill"})
            if filled.get("ok") is True:
                fill_id = (filled.get("template") or {}).get("id")
                if fill_id:
                    fill_ids.append(fill_id)
                    created_template_ids.add(fill_id)
                current_count += 1
        over_limit = save_template({"name": f"{prefix}over-limit", "body": "over"})
        ok("P-16 template limit 40 rejects the 41st template-limit",
           current_count == 40 and over_limit.get("ok") is False
           and over_limit.get("code") == "template-limit"
           and over_limit.get("error") == "Error: template-limit"
           and list_templates().get("count") == 40,
           [current_count, over_limit])
        for fill_id in fill_ids:
            delete_template(fill_id, confirm=True)
            created_template_ids.discard(fill_id)
        ok("P-16 fill templates cleaned; persistent template remains",
           template_row(id_p) is not None
           and template_row(id_p).get("versionCount") == 1,
           template_row(id_p))

        # 20. Snapshot fixture.
        snap, png = snapshot_ok("promotionreplytemplates")
        ok("P-16 snapshot promotionreplytemplates PNG", png, snap)

        # 21. Interaction draft/status unchanged + no platform attempts after ops.
        interaction_after = state_interaction(interaction_id)
        ok("P-16 reply draft/status unchanged and no platform attempts",
           interaction_after == interaction_before
           and (interaction_after or {}).get("reply") == draft_sentinel
           and (interaction_after or {}).get("status") == "pending"
           and (interaction_after or {}).get("replyEvidence") is None
           and publication_attempts() == attempts_before,
           {"before": interaction_before, "after": interaction_after})
        render_check = render({"id": id_p, "context": {
            "author": "Mia", "topic": f"P16 topic {tag}"}})
        ok("P-16 render never leaks interaction body sentinel",
           text_sentinel not in json.dumps(render_check)
           and text_sentinel not in json.dumps(list_templates())
           and text_sentinel not in json.dumps(template_detail(id_p)),
           render_check)

        # 22. Restart persists templates + version history.
        time.sleep(0.8)
        restarted, detail_err = restart_hermetic(data_dir, app_bundle)
        ok("P-16 hermetic restart brings bridge back",
           restarted, detail_err)
        persisted_p = template_detail(id_p)
        persisted_hist = template_history(id_p)
        ok("P-16 templates and history persist across restart",
           persisted_p.get("ok") is True
           and (persisted_p.get("template") or {}).get("name") == name_p
           and (persisted_p.get("template") or {}).get("body") == "Persist {{author}} v2"
           and len(persisted_p.get("versions") or []) == 1
           and (persisted_p.get("versions") or [{}])[0].get("reason") == "edit"
           and (persisted_hist.get("entries") or [{}])[0].get("reason") == "edit",
           [persisted_p, persisted_hist])
        restarted_interaction = state_interaction(interaction_id)
        ok("P-16 interaction draft remains unchanged after restart",
           restarted_interaction == interaction_before,
           restarted_interaction)

        # 23. Corrupt templates pref falls back empty + warning without overwrite.
        ok("P-16 quit before corrupt pref fixture", quit_and_wait())
        corrupt_used = True
        subprocess.run(
            ["defaults", "write", PREF_DOMAIN, TEMPLATES_KEY, "-string",
             "{not-valid-json"],
            check=False, capture_output=True)
        corrupt_read = subprocess.run(
            ["defaults", "read", PREF_DOMAIN, TEMPLATES_KEY],
            check=False, capture_output=True, text=True).stdout.strip()
        restarted_corrupt, corrupt_err = restart_hermetic(data_dir, app_bundle)
        ok("P-16 hermetic restart after corrupt templates pref",
           restarted_corrupt and corrupt_read == "{not-valid-json",
           [corrupt_read, corrupt_err])
        corrupt_list = list_templates()
        preserved = subprocess.run(
            ["defaults", "read", PREF_DOMAIN, TEMPLATES_KEY],
            check=False, capture_output=True, text=True).stdout.strip()
        ok("P-16 corrupt templates fall back empty with loadWarning",
           corrupt_list.get("ok") is True
           and (corrupt_list.get("templates") or []) == []
           and corrupt_list.get("count") == 0
           and corrupt_list.get("loadWarning") == "corrupt-templates"
           and preserved == "{not-valid-json",
           {"list": corrupt_list, "preserved": preserved})

        # 24. Explicit save overwrites corrupt bytes and clears warning.
        recovered = save_template({
            "name": prefix + "recovered", "body": "Recovered {{author}}"})
        recovered_id = (recovered.get("template") or {}).get("id")
        if recovered_id:
            created_template_ids.add(recovered_id)
        recovered_list = list_templates()
        ok("P-16 explicit save recovers from corrupt pref and clears warning",
           recovered.get("ok") is True and bool(recovered_id)
           and recovered_list.get("ok") is True
           and recovered_list.get("count") == 1
           and "loadWarning" not in recovered_list
           and (recovered_list.get("templates") or [{}])[0].get("id") == recovered_id,
           recovered_list)
        delete_recovered = delete_template(recovered_id, confirm=True)
        ok("P-16 recovered template delete leaves empty library",
           delete_recovered.get("ok") is True
           and list_templates().get("count") == 0,
           delete_recovered)
        if recovered_id:
            created_template_ids.discard(recovered_id)
        return finish()
    finally:
        try:
            for row in list_templates().get("templates") or []:
                name = row.get("name") or ""
                tid = row.get("id")
                if tid in created_template_ids or name.startswith(prefix):
                    try:
                        delete_template(tid, confirm=True)
                    except Exception:
                        pass
        except Exception:
            pass
        try:
            state = call("GET", "/promotion/state")
            for row in state.get("interactions") or []:
                iid = row.get("id")
                if iid in baseline_interactions:
                    continue
                if iid in created_interaction_ids or text_sentinel_in(row, tag):
                    try:
                        call("POST", "/promotion/interaction/remove", {"id": iid})
                    except Exception:
                        pass
        except Exception:
            pass
        if corrupt_used:
            for key in (TEMPLATES_KEY, HISTORY_KEY):
                try:
                    subprocess.run(["defaults", "delete", PREF_DOMAIN, key],
                                   check=False, capture_output=True)
                except Exception:
                    pass


def list_templates_row_count(tid):
    row = template_row(tid)
    return (row or {}).get("versionCount")


def text_sentinel_in(row, tag):
    blob = json.dumps(row)
    return f"P16-INTERACTION-TEXT-{tag}" in blob or f"https://example.com/p16/{tag}" in blob


if __name__ == "__main__":
    sys.exit(main())
