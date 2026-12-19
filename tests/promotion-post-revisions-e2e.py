#!/usr/bin/env python3
"""运营帖文案修订历史与安全恢复 E2E（v0.9.43 P-15）。

经 /promotion/post 创建/多次编辑/发布，验证修订时间线/去重/diff/确认恢复/
已发布只读/错误码/每帖 10 版上限/删除清历史/重启持久化与夹具快照
promotionpostrevisions。只使用封闭实例 loopback 桥；不联网、不占前台。
清理只按脚本自己创建的帖子 id 删除。
"""
import pathlib
import subprocess
import sys
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, wait_bridge
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

ROOT = pathlib.Path(__file__).resolve().parent.parent
TITLE0 = "P15 draft title 0"
BODY0 = "P15 body 0"
TITLE1 = "P15 draft title 1"
BODY1 = "P15 body 1 longer"
URL_SENTINEL = "https://example.com/p15-sentinel"


def state_post(post_id):
    state = call("GET", "/promotion/state")
    for post in state.get("posts") or []:
        if post.get("id") == post_id:
            return post
    return None


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    created_ids = []
    try:
        # 1-2: create draft + capture sentinel metrics so restore preservation is checkable.
        created = call("POST", "/promotion/post", {
            "platform": "X", "title": TITLE0, "body": BODY0, "status": "draft",
            "url": URL_SENTINEL, "plannedFor": "2026-12-20", "variant": "A",
            "evidenceRefs": ["https://example.com/a"],
        })
        draft_id = created.get("id") if created.get("ok") is True else None
        if draft_id:
            created_ids.append(draft_id)
        ok("P-15 create draft post", bool(draft_id) and created.get("status") == "draft",
           created)
        if not draft_id:
            return finish()
        original_post = created.get("post") or {}
        metrics = call("POST", "/promotion/metrics", {
            "idOrURL": draft_id, "views": 111, "likes": 7, "comments": 3})
        ok("P-15 seed metrics sentinel", metrics.get("ok") is True, metrics)

        # 3: initial create revision.
        listed = call("GET", f"/promotion/post/revisions?id={draft_id}")
        entries = listed.get("entries") or []
        ok("P-15 create revision listed",
           listed.get("ok") is True and listed.get("editable") is True
           and listed.get("postID") == draft_id and len(entries) == 1
           and entries[0].get("reason") == "create"
           and entries[0].get("title") == TITLE0
           and entries[0].get("bodyBytes") == len(BODY0.encode())
           and entries[0].get("isCurrent") is True
           and (listed.get("current") or {}).get("title") == TITLE0
           and (listed.get("current") or {}).get("bodyLength") == len(BODY0)
           and (listed.get("current") or {}).get("variantLabel") == "A"
           and (listed.get("current") or {}).get("evidenceRefsCount") == 1,
           listed)
        v0_rev = entries[0].get("revisionID") if entries else None
        v0_hash = entries[0].get("contentHash") if entries else None

        # 4-5: list input guards.
        bad_id = call("GET", "/promotion/post/revisions?id=not-a-uuid")
        ok("P-15 list invalid id",
           bad_id.get("ok") is False and bad_id.get("code") == "invalid-input", bad_id)
        unknown_id = call("GET", f"/promotion/post/revisions?id={uuid.uuid4()}")
        ok("P-15 list unknown post post-not-found",
           unknown_id.get("ok") is False and unknown_id.get("code") == "post-not-found",
           unknown_id)

        # 6: edit once (title/body/plannedFor/variant/evidence all change).
        updated = call("POST", "/promotion/post", {
            "id": draft_id, "title": TITLE1, "body": BODY1, "status": "draft",
            "url": URL_SENTINEL, "plannedFor": "2026-12-21", "variant": "B",
            "evidenceRefs": ["https://example.com/a", "https://example.com/b"],
        })
        ok("P-15 edit post ok", updated.get("ok") is True, updated)
        listed2 = call("GET", f"/promotion/post/revisions?id={draft_id}")
        entries2 = listed2.get("entries") or []
        ok("P-15 edit captures before/after with dedupe",
           len(entries2) == 2
           and [e.get("reason") for e in entries2] == ["edit", "create"]
           and entries2[0].get("title") == TITLE1
           and entries2[0].get("isCurrent") is True
           and entries2[1].get("title") == TITLE0
           and entries2[1].get("isCurrent") is False
           and entries2[1].get("contentHash") == v0_hash,
           listed2)
        v1_rev = entries2[0].get("revisionID") if entries2 else None
        v1_hash = entries2[0].get("contentHash") if entries2 else None

        # 7-8: no-op update adds no revision.
        noop = call("POST", "/promotion/post", {
            "id": draft_id, "title": TITLE1, "body": BODY1, "status": "draft",
            "url": URL_SENTINEL, "plannedFor": "2026-12-21", "variant": "B",
            "evidenceRefs": ["https://example.com/a", "https://example.com/b"],
        })
        ok("P-15 no-op update accepted", noop.get("ok") is True, noop)
        listed3 = call("GET", f"/promotion/post/revisions?id={draft_id}")
        ok("P-15 no-op update adds no revision",
           len(listed3.get("entries") or []) == 2, listed3)

        # 9-11: detail + diff + error codes.
        detail0 = call("GET",
                       f"/promotion/post/revisions/detail?id={draft_id}&revisionID={v0_rev}")
        diff0 = detail0.get("diff") or {}
        ok("P-15 detail returns edit fields, diff and restoreAllowed",
           detail0.get("ok") is True and detail0.get("title") == TITLE0
           and detail0.get("body") == BODY0
           and detail0.get("variantLabel") == "A"
           and detail0.get("evidenceRefs") == ["https://example.com/a"]
           and isinstance(detail0.get("plannedFor"), (int, float))
           and detail0.get("restoreAllowed") is True
           and diff0.get("changedFields") == ["title", "body", "plannedFor",
                                              "variantLabel", "evidenceRefs"]
           and diff0.get("titleChanged") is True and diff0.get("bodyChanged") is True
           and diff0.get("plannedForChanged") is True
           and diff0.get("variantLabelChanged") is True
           and diff0.get("evidenceChanged") is True
           and diff0.get("bodyCharDelta") == len(BODY1) - len(BODY0)
           and diff0.get("evidenceAdded") == 1 and diff0.get("evidenceRemoved") == 0
           and diff0.get("identical") is False,
           detail0)
        detail_unknown = call(
            "GET", f"/promotion/post/revisions/detail?id={draft_id}&revisionID={uuid.uuid4()}")
        ok("P-15 detail unknown revision revision-not-found",
           detail_unknown.get("ok") is False
           and detail_unknown.get("code") == "revision-not-found", detail_unknown)
        detail_bad = call(
            "GET", f"/promotion/post/revisions/detail?id={draft_id}&revisionID=bad")
        ok("P-15 detail invalid revision id invalid-input",
           detail_bad.get("ok") is False
           and detail_bad.get("code") == "invalid-input", detail_bad)

        # 12-14: published post (read-only) + foreign revision checks.
        published = call("POST", "/promotion/post", {
            "platform": "X", "title": "P15 published title",
            "body": "P15 published body", "status": "published",
            "url": "https://example.com/p15-published",
        })
        pub_id = published.get("id") if published.get("ok") is True else None
        if pub_id:
            created_ids.append(pub_id)
        ok("P-15 create published post",
           bool(pub_id) and (published.get("post") or {}).get("status") == "published",
           published)
        if not pub_id:
            return finish()
        pub_list = call("GET", f"/promotion/post/revisions?id={pub_id}")
        pub_entries = pub_list.get("entries") or []
        pub_rev = pub_entries[0].get("revisionID") if pub_entries else None
        ok("P-15 published list editable false with revision",
           pub_list.get("ok") is True and pub_list.get("editable") is False
           and len(pub_entries) == 1 and pub_entries[0].get("reason") == "create",
           pub_list)
        pub_detail = call("GET",
                          f"/promotion/post/revisions/detail?id={pub_id}&revisionID={pub_rev}")
        ok("P-15 published detail restoreAllowed false",
           pub_detail.get("ok") is True and pub_detail.get("restoreAllowed") is False,
           pub_detail)
        cross_detail = call(
            "GET", f"/promotion/post/revisions/detail?id={pub_id}&revisionID={v0_rev}")
        ok("P-15 detail rejects foreign revision invalid-revision",
           cross_detail.get("ok") is False
           and cross_detail.get("code") == "invalid-revision", cross_detail)

        # 15-20: restore error paths.
        no_confirm = call("POST", "/promotion/post/revisions/restore", {
            "id": draft_id, "revisionID": v0_rev, "confirm": False})
        ok("P-15 restore requires confirm",
           no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        unknown_post = call("POST", "/promotion/post/revisions/restore", {
            "id": str(uuid.uuid4()).upper(), "revisionID": v0_rev, "confirm": True})
        ok("P-15 restore unknown post post-not-found",
           unknown_post.get("ok") is False
           and unknown_post.get("code") == "post-not-found", unknown_post)
        unknown_rev = call("POST", "/promotion/post/revisions/restore", {
            "id": draft_id, "revisionID": str(uuid.uuid4()).upper(), "confirm": True})
        ok("P-15 restore unknown revision revision-not-found",
           unknown_rev.get("ok") is False
           and unknown_rev.get("code") == "revision-not-found", unknown_rev)
        cross_restore = call("POST", "/promotion/post/revisions/restore", {
            "id": pub_id, "revisionID": v0_rev, "confirm": True})
        ok("P-15 restore rejects foreign revision invalid-revision",
           cross_restore.get("ok") is False
           and cross_restore.get("code") == "invalid-revision", cross_restore)
        published_restore = call("POST", "/promotion/post/revisions/restore", {
            "id": pub_id, "revisionID": pub_rev, "confirm": True})
        ok("P-15 restore published post published-read-only",
           published_restore.get("ok") is False
           and published_restore.get("code") == "published-read-only", published_restore)
        pub_state = state_post(pub_id) or {}
        ok("P-15 published post unchanged after rejected restore",
           pub_state.get("title") == "P15 published title"
           and pub_state.get("status") == "published"
           and pub_state.get("url") == "https://example.com/p15-published",
           pub_state)

        # 21-25: successful restore to v0 preserves non-editorial state and adds history.
        pre_state = state_post(draft_id) or {}
        restore = call("POST", "/promotion/post/revisions/restore", {
            "id": draft_id, "revisionID": v0_rev, "confirm": True})
        ok("P-15 restore succeeds with fields and timestamp",
           restore.get("ok") is True and restore.get("postID") == draft_id
           and restore.get("revisionID") == v0_rev
           and isinstance(restore.get("restoredAt"), (int, float))
           and {"title", "body", "plannedFor", "variantLabel", "evidenceRefs"}
               .issubset(set(restore.get("fields") or [])),
           restore)
        restored = state_post(draft_id) or {}
        planned0 = original_post.get("plannedFor")
        planned_restored = restored.get("plannedFor")
        ok("P-15 restore restores five editorial fields",
           restored.get("title") == TITLE0 and restored.get("body") == BODY0
           and restored.get("variant") == "A"
           and restored.get("evidenceRefs") == ["https://example.com/a"]
           and isinstance(planned_restored, (int, float))
           and isinstance(planned0, (int, float))
           and abs(planned_restored - planned0) < 1.0,
           restored)
        ok("P-15 restore preserves status/url/metrics/createdAt",
           restored.get("status") == "draft"
           and restored.get("url") == URL_SENTINEL
           and "publishedAt" not in restored
           and restored.get("createdAt") == pre_state.get("createdAt")
           and restored.get("metrics") == pre_state.get("metrics")
           and restored.get("metricHistory") == pre_state.get("metricHistory")
           and (restored.get("metrics") or {}).get("views") == 111,
           restored)
        listed_after = call("GET", f"/promotion/post/revisions?id={draft_id}")
        entries_after = listed_after.get("entries") or []
        ok("P-15 restore adds restore and before-restore revisions",
           len(entries_after) == 4
           and [e.get("reason") for e in entries_after]
               == ["restore", "before-restore", "edit", "create"]
           and entries_after[0].get("contentHash") == v0_hash
           and entries_after[0].get("isCurrent") is True
           and entries_after[1].get("contentHash") == v1_hash
           and entries_after[1].get("title") == TITLE1
           and entries_after[1].get("isCurrent") is False,
           listed_after)
        ok("P-15 restored list current reflects editorial state",
           (listed_after.get("current") or {}).get("title") == TITLE0
           and (listed_after.get("current") or {}).get("bodyLength") == len(BODY0)
           and (listed_after.get("current") or {}).get("status") == "draft",
           listed_after.get("current"))

        # 26: per-post cap 10 (oldest revisions evicted).
        for index in range(11):
            edit = call("POST", "/promotion/post", {
                "id": draft_id, "title": f"P15 cap title {index}",
                "body": f"P15 cap body {index}", "status": "draft",
                "evidenceRefs": ["https://example.com/cap"],
            })
            if edit.get("ok") is not True:
                break
        capped = call("GET", f"/promotion/post/revisions?id={draft_id}")
        capped_entries = capped.get("entries") or []
        ok("P-15 per-post history capped at 10 newest",
           len(capped_entries) == 10
           and capped_entries[0].get("title") == "P15 cap title 10"
           and capped_entries[0].get("isCurrent") is True
           and all(e.get("reason") == "edit" for e in capped_entries)
           and capped_entries[-1].get("title") == "P15 cap title 1",
           capped)

        # 27: over-limit title skips capture without blocking edit.
        long_title = "P15-" + ("x" * 320)
        long_edit = call("POST", "/promotion/post", {
            "id": draft_id, "title": long_title, "body": "P15 cap body 10",
            "status": "draft", "evidenceRefs": ["https://example.com/cap"],
        })
        after_long = call("GET", f"/promotion/post/revisions?id={draft_id}")
        long_entries = after_long.get("entries") or []
        ok("P-15 oversized title skips history without blocking edit",
           long_edit.get("ok") is True
           and (long_edit.get("post") or {}).get("title") == long_title
           and len(long_entries) == 10
           and long_entries[0].get("title") == "P15 cap title 10",
           long_edit)

        # 28-29: restart persistence (posts + revision history).
        call("GET", "/state")
        time.sleep(0.8)
        restart = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir,
             "--app", dev_bundle()], cwd=ROOT, capture_output=True, text=True, timeout=60)
        ok("P-15 hermetic restart brings bridge back",
           restart.returncode == 0 and wait_bridge(15) is not None, restart.stderr[-300:])
        persisted = call("GET", f"/promotion/post/revisions?id={draft_id}")
        persisted_entries = persisted.get("entries") or []
        ok("P-15 revisions persist across restart",
           persisted.get("ok") is True and len(persisted_entries) == 10
           and persisted_entries[0].get("title") == "P15 cap title 10"
           and (persisted.get("current") or {}).get("title") == long_title,
           persisted)
        persisted_pub = call("GET", f"/promotion/post/revisions?id={pub_id}")
        ok("P-15 published post history persists across restart",
           persisted_pub.get("ok") is True
           and persisted_pub.get("editable") is False
           and len(persisted_pub.get("entries") or []) == 1,
           persisted_pub)

        # 30-33: clear + delete cleanup semantics.
        clear_no_confirm = call("POST", "/promotion/post/revisions/clear", {
            "id": draft_id, "confirm": False})
        ok("P-15 clear requires confirm",
           clear_no_confirm.get("ok") is False
           and clear_no_confirm.get("code") == "confirm-required", clear_no_confirm)
        capped_rev = persisted_entries[0].get("revisionID") if persisted_entries else None
        cleared = call("POST", "/promotion/post/revisions/clear", {
            "id": draft_id, "confirm": True})
        cleared_list = call("GET", f"/promotion/post/revisions?id={draft_id}")
        ok("P-15 clear removes only this post's history",
           cleared.get("ok") is True and cleared.get("removed") == 10
           and (cleared_list.get("entries") or []) == []
           and state_post(draft_id) is not None,
           cleared)
        stale_restore = call("POST", "/promotion/post/revisions/restore", {
            "id": draft_id, "revisionID": capped_rev, "confirm": True})
        ok("P-15 cleared history cannot be restored",
           stale_restore.get("ok") is False
           and stale_restore.get("code") == "revision-not-found", stale_restore)
        removed = call("POST", "/promotion/post/remove", {"id": draft_id})
        removed_list = call("GET", f"/promotion/post/revisions?id={draft_id}")
        ok("P-15 removing post clears its revision history",
           removed.get("ok") is True and state_post(draft_id) is None
           and removed_list.get("ok") is False
           and removed_list.get("code") == "post-not-found",
           removed_list)

        # 34: fixture snapshot.
        snap, png = snapshot_ok("promotionpostrevisions")
        ok("P-15 snapshot promotionpostrevisions PNG", png, snap)
        return finish()
    finally:
        for post_id in created_ids:
            try:
                call("POST", "/promotion/post/revisions/clear",
                     {"id": post_id, "confirm": True}, timeout=10)
            except Exception:
                pass
            try:
                call("POST", "/promotion/post/remove", {"id": post_id}, timeout=10)
            except Exception:
                pass


if __name__ == "__main__":
    sys.exit(main())
