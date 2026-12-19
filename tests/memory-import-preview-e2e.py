#!/usr/bin/env python3
"""记忆知识库导入预览 / 容量门禁 / 撤销 E2E（v0.9.45 A-16）。

覆盖：Markdown 导出基线 + 追加新/重复/相关冲突/无效范围/pinned 行；
`/memory/import/preview` 分类真值、容量 X/200、行预览界限、只读零写；
`apply` confirm/hash/选择校验、只导入 clean new、origin=import、pinned/scope/
source 保留、既有事实不变且不被淘汰；容量 198+4 默认拒绝/子集 2 条通过、
不淘汰旧事实；过期/未知/重复应用错误码；重启持久化与 undo 记录；undo
confirm、编辑导致 undo-conflict、成功移除并写删除墓碑；`memoryimportpreview`
离屏快照。不联网、不调用模型、不触碰用户真实数据；不占前台。

用法：python3 tests/memory-import-preview-e2e.py
（或 bash tests/run-targeted.sh memory-import-preview）
前置：封闭实例（--data-dir）。
"""
import json
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (dev_bundle, instance_data_dir, launch_dev_instance,  # noqa: E402
                       quit_dev_instance, state as bridge_state)
from v0942_e2e_helpers import (call, finish, ok, require_hermetic,  # noqa: E402
                               snapshot_ok)

TAG = "a16" + uuid.uuid4().hex[:12]
created_ids = []
work = pathlib.Path(tempfile.mkdtemp(prefix="desire-a16-"))


def facts():
    return call("GET", "/memory").get("facts") or []


def default_facts():
    return [f for f in facts() if not f.get("profileID")]


def row_for(content):
    return next((f for f in facts() if f.get("content") == content), None)


def remember(fact_id):
    if fact_id and fact_id not in created_ids:
        created_ids.append(fact_id)


def add_fact(content, category="fact", scope="global", **extra):
    body = {"content": content, "category": category, "scope": scope, "origin": "user"}
    body.update(extra)
    result = call("POST", "/memory/facts/add", body)
    row = row_for(content)
    if row:
        remember(row.get("id"))
    return result, row


def delete_fact(fact_id):
    if not fact_id:
        return {}
    return call("POST", "/memory/facts/delete", {"id": fact_id})


def preview(body):
    return call("POST", "/memory/import/preview", body)


def apply(body):
    return call("POST", "/memory/import/apply", body)


def undo(body):
    return call("POST", "/memory/import/undo", body)


def is_error(payload, code):
    return (isinstance(payload, dict)
            and payload.get("ok") is False
            and payload.get("code") == code
            and payload.get("error") == f"Error: {code}")


def markdown(rows_by_title):
    lines = ["# Desire 记忆知识库", "", "## 事实", ""]
    for title, rows in rows_by_title:
        lines.append(f"### {title}")
        lines.append("")
        lines.extend(rows)
        lines.append("")
    lines.extend(["## 会话摘要", "", "-（暂无）", ""])
    return "\n".join(lines)


def tombstone_file(data_dir):
    return pathlib.Path(data_dir) / "storage" / "agent-memory.deletions.json"


def read_deletions(data_dir):
    path = tombstone_file(data_dir)
    if not path.is_file():
        return {}
    try:
        loaded = json.loads(path.read_text(encoding="utf-8"))
        return loaded if isinstance(loaded, dict) else {}
    except Exception:
        return {}


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3

    existing_plain = f"{TAG} existing ordinary memory about quarterly planning"
    near_target = f"{TAG} weekly release checklist requires staging verification before production deploy"
    conflict_target = f"{TAG} deploy rollback plan uses canary metrics and on-call owner signoff"
    existing_extra = f"{TAG} existing extra memory about camera lens cleaning"
    near_variant = f"{TAG} weekly release checklist requires staging verification before production deployment"
    conflict_candidate = f"{TAG} incident runbook rollback plan uses canary metrics and escalation contacts"
    new_plain_1 = f"{TAG} newly imported leaf alpha on espresso grind settings"
    new_plain_2 = f"{TAG} newly imported leaf beta on walnut desk lighting"
    pinned_content = f"{TAG} pinned scoped note about ceramic grinder burr alignment"
    invalid_content = f"{TAG} legacy entry with broken scope token"
    stale_content = f"{TAG} stale plan candidate before archive change"
    stale_extra = f"{TAG} archive change sentinel added after preview"

    try:
        # 1. Seed existing facts (ordinary / near-dup target / related target / extra).
        seeded = []
        for content, category in [
            (existing_plain, "fact"), (near_target, "fact"),
            (conflict_target, "fact"), (existing_extra, "fact"),
        ]:
            res, row = add_fact(content, category=category)
            seeded.append((res, row))
        existing_ids = [row.get("id") for _, row in seeded if row]
        ok("A-16 setup: 4 existing facts seeded with IDs",
           all(res.get("ok") is True for res, _ in seeded) and len(existing_ids) == 4,
           (seeded, existing_ids))
        if len(existing_ids) != 4:
            return finish()

        failures_before = read_deletions(data_dir)
        seeded_snapshot = default_facts()

        # 2. Preview input / size / path guards (all read-only).
        ok("A-16 preview rejects both markdown and path",
           is_error(preview({"markdown": "### 事实\n\n- x", "path": str(work / "a.md")}),
                    "invalid-input"))
        ok("A-16 preview rejects neither markdown nor path",
           is_error(preview({}), "invalid-input"))
        ok("A-16 preview empty markdown -> empty-facts",
           is_error(preview({"markdown": ""}), "empty-facts"))
        ok("A-16 preview markdown with no recognisable facts -> empty-facts",
           is_error(preview({"markdown": "nothing parseable here"}), "empty-facts"))
        ok("A-16 preview missing path -> not-found",
           is_error(preview({"path": str(work / "missing.md")}), "not-found"))
        ok("A-16 preview directory path -> invalid-input",
           is_error(preview({"path": str(work)}), "invalid-input"))

        huge_markdown = "### 事实\n\n- " + ("x" * (1024 * 1024 + 64))
        ok("A-16 preview markdown > 1MB -> too-large",
           is_error(preview({"markdown": huge_markdown}), "too-large"))
        big_file = work / "too-large.md"
        big_file.write_text("### 事实\n\n- " + ("y" * (1024 * 1024 + 64)), encoding="utf-8")
        ok("A-16 preview file > 1MB -> too-large",
           is_error(preview({"path": str(big_file)}), "too-large"))

        small_file = work / "small.md"
        small_file.write_text(markdown([("事实", [f"- {stale_content}"])]), encoding="utf-8")
        link_file = work / "link.md"
        link_file.symlink_to(small_file)
        ok("A-16 preview symlink path -> invalid-input",
           is_error(preview({"path": str(link_file)}), "invalid-input"))

        many_facts_md = markdown([("事实", [f"- unique fact number {i} token {i * 97}"
                                              for i in range(501)])])
        ok("A-16 preview > 500 parsed facts -> too-large",
           is_error(preview({"markdown": many_facts_md}), "too-large"))

        # Profile isolation: other profile sees zero existing facts and no duplicates.
        other_profile = str(uuid.uuid4())
        isolated_preview = preview({
            "markdown": markdown([("事实", [f"- {existing_plain}"])]),
            "profileID": other_profile,
        })
        ok("A-16 preview profile isolation: other profile current=0 duplicate=0 new=1",
           isolated_preview.get("ok") is True
           and (isolated_preview.get("counts") or {}).get("new") == 1
           and (isolated_preview.get("counts") or {}).get("duplicate") == 0
           and (isolated_preview.get("capacity") or {}).get("current") == 0
           and (isolated_preview.get("capacity") or {}).get("available") == 200
           and isolated_preview.get("profileID", "").lower() == other_profile.lower(),
           isolated_preview)

        # Preview zero writes and no undo record.
        after_preview_errors = default_facts()
        ok("A-16 preview errors/read-only: /memory unchanged",
           [(f.get("id"), f.get("content"), f.get("updatedAt")) for f in after_preview_errors]
           == [(f.get("id"), f.get("content"), f.get("updatedAt")) for f in seeded_snapshot]
           and len(after_preview_errors) == 4, after_preview_errors)
        no_undo = undo({"confirm": True})
        ok("A-16 preview writes no undo record (undo-unavailable)",
           is_error(no_undo, "undo-unavailable"), no_undo)
        ok("A-16 preview writes no deletion tombstones",
           read_deletions(data_dir) == failures_before,
           (failures_before, read_deletions(data_dir)))

        # 3. Stale plan: archive changes after preview -> stale-plan zero writes.
        stale_md = markdown([("事实", [f"- {stale_content}"])])
        stale_preview = preview({"markdown": stale_md})
        ok("A-16 stale setup: markdown preview ok (new=1)",
           stale_preview.get("ok") is True
           and (stale_preview.get("counts") or {}).get("new") == 1
           and len(stale_preview.get("planHash", "")) == 64,
           stale_preview)
        _, stale_row = add_fact(stale_extra, category="fact")
        stale_id = (stale_row or {}).get("id")
        stale_apply = apply({
            "planID": stale_preview.get("planID"),
            "planHash": stale_preview.get("planHash"),
            "confirm": True,
        })
        ok("A-16 apply after archive change -> stale-plan, candidate not inserted",
           is_error(stale_apply, "stale-plan") and row_for(stale_content) is None,
           stale_apply)
        delete_fact(stale_id)
        if stale_id in created_ids:
            created_ids.remove(stale_id)

        # 4. Main preview from exported Markdown base + appended rows (path input).
        base_export = call("GET", "/memory/export?format=markdown")
        base_md = base_export.get("markdown") or ""
        ok("A-16 base export markdown contains seeded facts",
           base_export.get("ok") is True and "## 会话摘要" in base_md
           and existing_plain in base_md and near_target in base_md
           and conflict_target in base_md and existing_extra in base_md,
           base_export)
        appended_block = (
            "### 事实\n\n"
            f"- {existing_plain}\n"
            f"- {near_variant}\n"
            f"- {conflict_candidate}\n"
            f"- {invalid_content}（范围 bad_host!）\n"
            f"- {new_plain_1}\n"
            f"- {new_plain_2}\n\n"
            "### 偏好\n\n"
            f"- ★{pinned_content}（范围 docs.example.com · Weekly notes）\n\n"
        )
        main_md = base_md.replace("## 会话摘要", appended_block + "## 会话摘要", 1)
        main_file = work / "import-base.md"
        main_file.write_text(main_md, encoding="utf-8")
        main_preview = preview({"path": str(main_file)})
        main_counts = main_preview.get("counts") or {}
        main_capacity = main_preview.get("capacity") or {}
        main_rows = main_preview.get("rows") or []
        ok("A-16 main preview ok: planID/planHash/expiry/source/parsed",
           main_preview.get("ok") is True
           and _valid_uuid(main_preview.get("planID"))
           and len(main_preview.get("planHash", "")) == 64
           and main_preview.get("createdAt") and main_preview.get("expiresAt")
           and main_preview.get("expiresAtEpoch", 0) > main_preview.get("createdAtEpoch", 0)
           and main_preview.get("source") == "import-base.md"
           and main_preview.get("bytes", 0) > 0
           and main_preview.get("parsedCount") == len(main_rows)
           and main_preview.get("truncated") is False,
           main_preview)
        ok("A-16 main preview counts: new=3 dup=6 review=1 invalid=1 pinnedNew=1",
           [main_counts.get(k) for k in ("new", "duplicate", "needsReview",
                                         "invalidScope", "pinnedNew")]
           == [3, 6, 1, 1, 1], main_counts)
        ok("A-16 main preview capacity: current 4 available 196 overflow 0 default 3",
           [main_capacity.get(k) for k in ("limit", "current", "available",
                                           "overflow", "selectedNewDefault")]
           == [200, 4, 196, 0, 3], main_capacity)
        ok("A-16 main preview rows bounded previews and classification counts",
           len(main_rows) == 11
           and all(len(r.get("contentPreview", "")) <= 160
                   and "\n" not in (r.get("contentPreview") or "")
                   for r in main_rows)
           and sum(1 for r in main_rows if r.get("classification") == "new") == 3
           and sum(1 for r in main_rows if r.get("classification") == "duplicate") == 6
           and sum(1 for r in main_rows if r.get("classification") == "needsReview") == 1
           and sum(1 for r in main_rows if r.get("classification") == "invalidScope") == 1,
           main_rows)
        pinned_row = next((r for r in main_rows if r.get("contentPreview") == pinned_content), None)
        invalid_row = next((r for r in main_rows if r.get("classification") == "invalidScope"), None)
        review_row = next((r for r in main_rows if r.get("classification") == "needsReview"), None)
        exact_row = next((r for r in main_rows
                          if r.get("classification") == "duplicate"
                          and r.get("duplicateKind") == "exact"
                          and r.get("contentPreview") == existing_plain), None)
        ok("A-16 main preview pinned row keeps pinned/host/source/category",
           pinned_row is not None and pinned_row.get("pinned") is True
           and pinned_row.get("scope") == "docs.example.com"
           and pinned_row.get("category") == "preference"
           and pinned_row.get("source") == "Weekly notes"
           and pinned_row.get("classification") == "new", pinned_row)
        ok("A-16 main preview invalidScope raw preserved (not global)",
           invalid_row is not None and invalid_row.get("classification") == "invalidScope"
           and "bad_host!" in (invalid_row.get("scopeRaw") or "")
           and invalid_row.get("scope") != "global", invalid_row)
        conflict_target_id = next((f.get("id") for f in default_facts()
                                   if f.get("content") == conflict_target), None)
        ok("A-16 main preview needsReview carries related target ID (bounded)",
           review_row is not None and conflict_target_id in (review_row.get("relatedIDs") or [])
           and len(review_row.get("relatedIDs") or []) <= 5
           and (review_row.get("relatedCount") or 0) >= 1,
           review_row)
        ok("A-16 main preview exact duplicate carries existingID",
           exact_row is not None and exact_row.get("existingID") ==
           next((f.get("id") for f in default_facts() if f.get("content") == existing_plain), None),
           exact_row)
        ok("A-16 main preview warnings include duplicate/review/invalid",
           {"duplicates-skipped", "needs-review-skipped", "invalid-scope-skipped"}
           .issubset(set(main_preview.get("warnings") or [])),
           main_preview.get("warnings"))
        before_main_facts = default_facts()
        ok("A-16 main preview zero writes (/memory unchanged, no undo record)",
           [(f.get("id"), f.get("content"), f.get("updatedAt")) for f in default_facts()]
           == [(f.get("id"), f.get("content"), f.get("updatedAt")) for f in before_main_facts]
           and is_error(undo({"confirm": True}), "undo-unavailable"),
           before_main_facts)

        plan_id = main_preview.get("planID")
        plan_hash = main_preview.get("planHash")
        dup_index = next(r.get("index") for r in main_rows
                         if r.get("classification") == "duplicate")
        new_indexes = [r.get("index") for r in main_rows
                       if r.get("classification") == "new"]

        # 5. Apply guards: confirm / hash / selection / unknown plan.
        ok("A-16 apply without confirm -> confirm-required",
           is_error(apply({"planID": plan_id, "planHash": plan_hash}), "confirm-required")
           and len(default_facts()) == 4)
        ok("A-16 apply confirm=false -> confirm-required",
           is_error(apply({"planID": plan_id, "planHash": plan_hash, "confirm": False}),
                    "confirm-required"))
        ok("A-16 apply wrong planHash -> stale-plan",
           is_error(apply({"planID": plan_id, "planHash": "0" * 64, "confirm": True}),
                    "stale-plan") and len(default_facts()) == 4)
        ok("A-16 apply non-new selected index -> not-importable",
           is_error(apply({"planID": plan_id, "planHash": plan_hash,
                           "confirm": True, "selectedIndices": [dup_index]}),
                    "not-importable") and len(default_facts()) == 4)
        ok("A-16 apply empty selection -> empty-selection",
           is_error(apply({"planID": plan_id, "planHash": plan_hash,
                           "confirm": True, "selectedIndices": []}),
                    "empty-selection") and len(default_facts()) == 4)
        ok("A-16 apply unknown planID -> invalid-plan",
           is_error(apply({"planID": str(uuid.uuid4()), "planHash": plan_hash,
                           "confirm": True}), "invalid-plan") and len(default_facts()) == 4)

        # 6. Apply success (default selects all 3 clean new rows).
        applied = apply({"planID": plan_id, "planHash": plan_hash, "confirm": True})
        skipped = applied.get("skippedCounts") or {}
        import_id = applied.get("importID")
        ok("A-16 apply success receipt: added 3, skipped counts, undo available",
           applied.get("ok") is True and _valid_uuid(import_id)
           and applied.get("addedCount") == 3 and applied.get("selectedNew") == 3
           and skipped.get("duplicate") == 6 and skipped.get("needsReview") == 1
           and skipped.get("invalidScope") == 1 and skipped.get("unselected") == 0
           and applied.get("capacityRemaining") == 193
           and applied.get("undoAvailable") is True, applied)
        ok("A-16 re-apply same plan -> invalid-plan (plan consumed)",
           is_error(apply({"planID": plan_id, "planHash": plan_hash, "confirm": True}),
                    "invalid-plan"))
        after_apply = default_facts()
        after_ids = {f.get("id") for f in after_apply}
        existing_by_id = {f.get("id"): f for f in before_main_facts}
        after_apply_by_id = {f.get("id"): f for f in after_apply}
        ok("A-16 apply inserts only clean new; existing 4 unchanged; not 200 eviction",
           len(after_apply) == 7 and set(existing_by_id).issubset(after_ids)
           and all(after_apply_by_id.get(f.get("id"), {}).get("content") == f.get("content")
                   and after_apply_by_id.get(f.get("id"), {}).get("origin") == f.get("origin")
                   and after_apply_by_id.get(f.get("id"), {}).get("pinned") == f.get("pinned")
                   for f in before_main_facts)
           and row_for(near_variant) is None and row_for(conflict_candidate) is None
           and row_for(invalid_content) is None, after_apply)
        imported_1 = row_for(new_plain_1)
        imported_2 = row_for(new_plain_2)
        imported_pin = row_for(pinned_content)
        imported_ids = [f.get("id") for f in (imported_1, imported_2, imported_pin) if f]
        for fact_id in imported_ids:
            remember(fact_id)
        if not imported_1 or not imported_2 or not imported_pin or not import_id:
            return finish()
        ok("A-16 imported fields: origin=import, pinned/scope/source/category preserved",
           imported_1 is not None and imported_2 is not None and imported_pin is not None
           and imported_1.get("origin") == "import" and imported_1.get("pinned") is False
           and imported_1.get("scope") == "global"
           and imported_2.get("origin") == "import" and imported_2.get("pinned") is False
           and imported_pin.get("origin") == "import" and imported_pin.get("pinned") is True
           and imported_pin.get("scope") == "docs.example.com"
           and imported_pin.get("category") == "preference"
           and imported_pin.get("source") == "Weekly notes",
           (imported_1, imported_2, imported_pin))
        ok("A-16 apply writes no deletion tombstones for imported IDs",
           not (set(imported_ids) & set(read_deletions(data_dir).keys())),
           read_deletions(data_dir))

        # 7. Restart persistence: facts and undo record survive graceful relaunch.
        bundle = dev_bundle()
        quit_ok = quit_dev_instance() if bundle else False
        ok("A-16 restart: graceful quit", bool(bundle) and quit_ok, bundle)
        if not bundle or not quit_ok:
            return finish()
        relaunched = launch_dev_instance(bundle, data_dir)
        ok("A-16 restart: hermetic instance back on same dataDir",
           relaunched is not None
           and (bridge_state().get("startup") or {}).get("dataDir") == data_dir
           and (bridge_state().get("startup") or {}).get("prefs") == "isolated",
           bridge_state().get("startup"))
        if relaunched is None:
            return finish()
        persisted = default_facts()
        ok("A-16 restart: imported facts persisted with origin/pinned",
           len(persisted) == 7
           and row_for(new_plain_1) is not None
           and (row_for(new_plain_1) or {}).get("origin") == "import"
           and (row_for(pinned_content) or {}).get("pinned") is True
           and (row_for(pinned_content) or {}).get("scope") == "docs.example.com",
           persisted)

        # 8. Undo conflict (edit) -> zero removal; revert -> confirm -> success + tombstones.
        edited = call("POST", "/memory/facts/update", {
            "id": imported_1.get("id"),
            "content": new_plain_1 + " edited",
        })
        conflict_undo = undo({"confirm": True, "importID": import_id})
        ok("A-16 undo after edit -> undo-conflict zero removal",
           edited.get("ok") is True and is_error(conflict_undo, "undo-conflict")
           and len(default_facts()) == 7
           and row_for(new_plain_1 + " edited") is not None, conflict_undo)
        reverted = call("POST", "/memory/facts/update", {
            "id": imported_1.get("id"),
            "content": new_plain_1,
        })
        ok("A-16 undo without confirm -> confirm-required zero change",
           reverted.get("ok") is True
           and is_error(undo({"importID": import_id}), "confirm-required")
           and len(default_facts()) == 7)
        undone = undo({"confirm": True, "importID": import_id})
        ok("A-16 undo success: removed 3 facts, importID matches",
           undone.get("ok") is True and undone.get("removed") == 3
           and (undone.get("importID") or "").lower() == str(import_id).lower(),
           undone)
        after_undo = default_facts()
        remaining_ids = {f.get("id") for f in after_undo}
        after_undo_by_id = {f.get("id"): f for f in after_undo}
        ok("A-16 undo removes only imported IDs; existing 4 remain",
           len(after_undo) == 4
           and set(existing_by_id).issubset(remaining_ids)
           and not (set(imported_ids) & remaining_ids)
           and all(after_undo_by_id.get(f.get("id"), {}).get("content") == f.get("content")
                   for f in before_main_facts),
           after_undo)
        tomb = {}
        deadline = time.time() + 5
        while time.time() < deadline:
            tomb = read_deletions(data_dir)
            if all(fid in tomb for fid in imported_ids):
                break
            time.sleep(0.2)
        ok("A-16 undo writes deletion tombstones for all imported IDs",
           all(fid in tomb for fid in imported_ids), tomb)
        ok("A-16 undo again -> undo-unavailable",
           is_error(undo({"confirm": True, "importID": import_id}), "undo-unavailable"))

        # 9. Capacity 198 + 4 new: default cap-exceeded; explicit subset of 2 works;
        #    no existing fact evicted; undo restores.
        current_count = len(default_facts())
        missing_seeds = 198 - current_count
        for index in range(max(0, missing_seeds)):
            # Distinct random tokens keep bigram similarity below the 0.8 near-dup gate.
            content = (f"{TAG} capacity seed {index} "
                       f"{uuid.uuid4().hex} {uuid.uuid4().hex}")
            res, _ = add_fact(content, category="archived",
                              scope=f"seed{index}.example.com")
            if res.get("ok") is not True:
                break
        seeded_facts = default_facts()
        ok("A-16 capacity setup: 198 facts seeded",
           len(seeded_facts) == 198, len(seeded_facts))
        if len(seeded_facts) != 198:
            return finish()
        seeded_ids = {f.get("id") for f in seeded_facts}
        cap_phrases = [
            "aquarium maintenance schedule for planted freshwater tanks",
            "sourdough starter feeding ratios for weekend bakers",
            "bicycle derailleur cable tension adjustment checklist",
            "summer balcony herb garden watering rotation plan",
        ]
        cap_rows = [
            f"- {TAG} capacity import leaf {i} {cap_phrases[i]}"
            f"（范围 capacity-{TAG.lower()}-{i}.example.com）"
            for i in range(4)
        ]
        cap_contents = [
            f"{TAG} capacity import leaf {i} {cap_phrases[i]}" for i in range(4)
        ]
        cap_md = markdown([("习惯", cap_rows)])
        cap_preview = preview({"markdown": cap_md})
        cap_counts = cap_preview.get("counts") or {}
        cap_capacity = cap_preview.get("capacity") or {}
        ok("A-16 capacity preview: new=4, current=198, available=2, overflow=2",
           cap_preview.get("ok") is True and cap_counts.get("new") == 4
           and cap_counts.get("duplicate") == 0 and cap_counts.get("needsReview") == 0
           and cap_counts.get("invalidScope") == 0
           and cap_capacity.get("current") == 198
           and cap_capacity.get("available") == 2
           and cap_capacity.get("overflow") == 2
           and cap_capacity.get("selectedNewDefault") == 4
           and "capacity-overflow" in (cap_preview.get("warnings") or []),
           cap_preview)
        cap_plan_id = cap_preview.get("planID")
        cap_plan_hash = cap_preview.get("planHash")
        cap_default_apply = apply({
            "planID": cap_plan_id, "planHash": cap_plan_hash, "confirm": True})
        ok("A-16 capacity default selection over slots -> cap-exceeded zero writes",
           is_error(cap_default_apply, "cap-exceeded")
           and len(default_facts()) == 198, cap_default_apply)
        cap_subset = apply({
            "planID": cap_plan_id, "planHash": cap_plan_hash,
            "confirm": True, "selectedIndices": [0, 1],
        })
        cap_skipped = cap_subset.get("skippedCounts") or {}
        cap_import_id = cap_subset.get("importID")
        ok("A-16 capacity subset apply: added 2, unselected 2, remaining 0",
           cap_subset.get("ok") is True and cap_subset.get("addedCount") == 2
           and cap_subset.get("selectedNew") == 2
           and cap_skipped.get("unselected") == 2
           and cap_skipped.get("duplicate") == 0
           and cap_subset.get("capacityRemaining") == 0
           and cap_subset.get("undoAvailable") is True, cap_subset)
        capped_facts = default_facts()
        cap_ids = {f.get("id") for f in capped_facts}
        cap_imported = [row_for(cap_contents[i]) for i in (0, 1)]
        cap_imported_ids = [f.get("id") for f in cap_imported if f]
        for fact_id in cap_imported_ids:
            remember(fact_id)
        if not cap_import_id or len(cap_imported_ids) != 2:
            return finish()
        ok("A-16 capacity apply: 200 total, all 198 prior IDs preserved (no eviction)",
           len(capped_facts) == 200 and seeded_ids.issubset(cap_ids)
           and len(cap_imported_ids) == 2
           and row_for(cap_contents[2]) is None
           and row_for(cap_contents[3]) is None,
           (len(capped_facts), len(seeded_ids & cap_ids)))
        cap_undo = undo({"confirm": True, "importID": cap_import_id})
        ok("A-16 capacity undo restores 198 facts and removes only subset",
           cap_undo.get("ok") is True and cap_undo.get("removed") == 2
           and len(default_facts()) == 198
           and not (set(cap_imported_ids) & {f.get("id") for f in default_facts()}),
           cap_undo)

        # 10. Fixed offscreen fixture snapshot.
        snap, valid_png = snapshot_ok("memoryimportpreview")
        ok("A-16 snapshot memoryimportpreview renders PNG",
           valid_png and snap.get("width", 0) >= 360 and snap.get("height", 0) >= 320,
           snap)
    finally:
        try:
            live_ids = {f.get("id") for f in facts()}
            for fact_id in created_ids:
                if fact_id in live_ids:
                    delete_fact(fact_id)
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)

    return finish()


def _valid_uuid(value):
    try:
        uuid.UUID(str(value))
        return True
    except Exception:
        return False


if __name__ == "__main__":
    sys.exit(main())
