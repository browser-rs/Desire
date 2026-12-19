#!/usr/bin/env python3
"""混音方案跨项目迁移包 E2E（v0.9.42 V-14）。

源工程 A 保存混音方案 → 导出 JSON 包（无媒体路径/UUID/片段）→ 新工程 B 预览
matched-name 映射 → 应用/一次 undo/应用导入方案到 B → 名称冲突
rename/skip/replace(confirm) → 计划过期?/stale/mapping-required/mapping-conflict
→ 坏包/超大/schema 错误 → 快照 videomixpack。封闭实例，不占前台。
"""
import copy
import json
import pathlib
import shutil
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok


def video_edit(body):
    return call("POST", "/video/edit", body, timeout=60)


def state():
    return video_edit({"action": "state"})


def tracks_by_name(st):
    return {t.get("name"): t for t in (st.get("tracks") or [])}


def snapshot_list():
    r = video_edit({"action": "mixsnapshot", "op": "list"})
    return r.get("snapshots") or []


def add_audio(name):
    r = video_edit({"action": "track", "op": "add", "kind": "audio", "name": name})
    return r.get("id")


def set_track(tid, **extra):
    return video_edit({"action": "track", "op": "gain", "id": tid,
                       "gainDB": extra.get("gainDB", 0)})


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v14-"))
    try:
        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        deadline = time.time() + 20
        ready = False
        while time.time() < deadline:
            st = state()
            if isinstance(st, dict) and not st.get("error"):
                ready = True
                break
            time.sleep(0.3)
        ok("V-14 setup: VideoPro editor open", ready, str(st)[:200])
        if not ready:
            return finish()
        video_edit({"action": "new"})
        voice_a = add_audio("Voice Lead")
        music_a = add_audio("Music Focus")
        st_a = state()
        ta = tracks_by_name(st_a)
        ok("V-14 setup: source project has named audio/video tracks",
           bool(voice_a and music_a) and "主视频" in ta
           and "Voice Lead" in ta and "Music Focus" in ta, list(ta.keys()))
        video_edit({"action": "track", "op": "mute", "id": voice_a})
        video_edit({"action": "track", "op": "solo", "id": voice_a})
        set_track(voice_a, gainDB=-4.5)
        saved = video_edit({"action": "mixsnapshot", "op": "save",
                            "name": "Mix A14"})
        snap = saved.get("snapshot") or {}
        ok("V-14 setup: source snapshot saved with tracks",
           saved.get("ok") is True and snap.get("name") == "Mix A14"
           and len(snap.get("tracks") or []) >= 4, saved)
        source_track_ids = [t.get("id") for t in (st_a.get("tracks") or [])
                            if t.get("kind") in ("audio", "video")]
        pack_path = work / "VoicePresets.json"
        exported = call("POST", "/video/project/mix/export", {"path": str(pack_path)})
        ok("V-14 export: receipt counts and file created",
           exported.get("ok") is True and exported.get("snapshotCount") == 1
           and exported.get("trackCount", 0) >= 4 and pack_path.is_file()
           and exported.get("bytes") == pack_path.stat().st_size, exported)
        pack = json.loads(pack_path.read_text())
        pack_text = pack_path.read_text()
        ok("V-14 pack: schema and portable fields only",
           pack.get("schema") == "desire-video-mix/1"
           and len(pack.get("snapshots") or []) == 1
           and all(set(t.keys()) == {"name", "kind", "order", "muted", "solo", "gainDB"}
                   for t in pack["snapshots"][0].get("tracks", [])), pack)
        ok("V-14 pack: excludes text tracks and media/path/UUID sentinels",
           "Text" not in {t.get("kind") for t in pack["snapshots"][0]["tracks"]}
           and "/tmp" not in pack_text and "file://" not in pack_text
           and "SECRET" not in pack_text
           and all(tid not in pack_text for tid in source_track_ids if tid)
           and snap.get("id") not in pack_text, pack_text[:300])
        voice_pack = next(t for t in pack["snapshots"][0]["tracks"]
                          if t.get("name") == "Voice Lead")
        ok("V-14 pack: captures muted/solo/gain settings",
           voice_pack == {"name": "Voice Lead", "kind": "audio", "order": 1,
                          "muted": True, "solo": True, "gainDB": -4.5}, voice_pack)

        # Target project B: fresh project, same track names, different UUIDs.
        video_edit({"action": "new"})
        voice_b = add_audio("Voice Lead")
        music_b = add_audio("Music Focus")
        st_b = state()
        tb = tracks_by_name(st_b)
        b_ids = {t.get("id") for t in (st_b.get("tracks") or [])}
        ok("V-14 setup: target project B same names different track ids",
           bool(voice_b and music_b) and not (b_ids & set(source_track_ids))
           and {"Voice Lead", "Music Focus", "主视频"} <= set(tb.keys()), (voice_b, music_b))
        before_b = state()

        preview = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        plan_id = preview.get("planID")
        snapshots = preview.get("snapshots") or []
        preview_tracks = snapshots[0].get("tracks") if snapshots else []
        ok("V-14 preview: plan/expiry/status ready with matched-name proposals",
           preview.get("ok") is True and bool(plan_id) and preview.get("expiresAt")
           and len(snapshots) == 1 and snapshots[0].get("status") == "ready"
           and all(t.get("state") == "matched-name" and t.get("proposedTrackID")
                   and t.get("proposedTrackID") in b_ids for t in preview_tracks),
           preview)
        ok("V-14 preview: targetTracks listed for mapping UI",
           len(preview.get("targetTracks") or []) >= 4
           and any(t.get("id") == voice_b and t.get("kind") == "audio"
                   for t in preview.get("targetTracks") or []), preview.get("targetTracks"))
        ok("V-14 preview: read-only leaves target snapshots unchanged",
           snapshot_list() == [] and state() == before_b)

        applied = call("POST", "/video/project/mix/import/apply", {
            "planID": plan_id, "selectedIndices": [0], "policy": "rename"})
        after = snapshot_list()
        applied_ids = {t.get("trackID") for t in (after[0].get("tracks") or [])} if after else set()
        ok("V-14 apply: adds snapshot mapped to target track IDs, one undo",
           applied.get("ok") is True and applied.get("changed") is True
           and applied.get("addedNames") == ["Mix A14"]
           and applied.get("undoSteps") == 1
           and len(after) == 1 and after[0].get("name") == "Mix A14"
           and applied_ids == {t.get("proposedTrackID") for t in preview_tracks},
           applied)
        ok("V-14 apply: current track mix untouched",
           all(tracks_by_name(state())[name].get("gainDB") == tb[name].get("gainDB")
               and tracks_by_name(state())[name].get("muted") == tb[name].get("muted")
               for name in tb), state())
        video_edit({"action": "undo"})
        ok("V-14 apply: one undo removes imported snapshot", snapshot_list() == [],
           snapshot_list())

        # Apply again and use imported snapshot on B (proof mapped IDs work).
        preview2 = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        applied2 = call("POST", "/video/project/mix/import/apply", {
            "planID": preview2.get("planID"), "selectedIndices": [0], "policy": "rename"})
        snaps2 = snapshot_list()
        imported_id = snaps2[0].get("id") if snaps2 else ""
        used = video_edit({"action": "mixsnapshot", "op": "apply", "id": imported_id})
        after_apply = state()
        tb2 = tracks_by_name(after_apply)
        ok("V-14 imported snapshot applies to target mix",
           applied2.get("ok") is True and bool(imported_id)
           and used.get("ok") is True
           and tb2["Voice Lead"].get("muted") is True
           and tb2["Voice Lead"].get("solo") is True
           and abs(tb2["Voice Lead"].get("gainDB", 0) + 4.5) < 0.001,
           (used, tb2.get("Voice Lead")))

        # Name conflict: rename, skip, replace confirm.
        conflict_preview = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        cs = (conflict_preview.get("snapshots") or [{}])[0]
        ok("V-14 conflict: preview marks name-conflict with existing id",
           conflict_preview.get("ok") is True and cs.get("status") == "name-conflict"
           and cs.get("conflictExistingID") == imported_id, conflict_preview)
        renamed = call("POST", "/video/project/mix/import/apply", {
            "planID": conflict_preview.get("planID"), "selectedIndices": [0],
            "policy": "rename"})
        ok("V-14 conflict: rename creates unique name",
           renamed.get("ok") is True and renamed.get("renamedNames") == ["Mix A14 Imported"]
           and len(snapshot_list()) == 2, renamed)
        skip_preview = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        skipped = call("POST", "/video/project/mix/import/apply", {
            "planID": skip_preview.get("planID"), "selectedIndices": [0], "policy": "skip"})
        ok("V-14 conflict: skip leaves snapshots unchanged",
           skipped.get("ok") is True and skipped.get("changed") is False
           and skipped.get("skippedNames") == ["Mix A14"] and len(snapshot_list()) == 2,
           skipped)
        replace_preview = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        unconfirmed = call("POST", "/video/project/mix/import/apply", {
            "planID": replace_preview.get("planID"), "selectedIndices": [0],
            "policy": "replace"})
        ok("V-14 conflict: replace requires confirmReplace",
           unconfirmed.get("ok") is False and unconfirmed.get("code") == "confirm-required",
           unconfirmed)
        replace_preview = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        replaced = call("POST", "/video/project/mix/import/apply", {
            "planID": replace_preview.get("planID"), "selectedIndices": [0],
            "policy": "replace", "confirmReplace": True})
        snaps_after_replace = snapshot_list()
        ok("V-14 conflict: confirmed replace keeps existing snapshot id/count",
           replaced.get("ok") is True and replaced.get("replacedNames") == ["Mix A14"]
           and len(snaps_after_replace) == 2
           and any(s.get("id") == imported_id for s in snaps_after_replace), replaced)

        # Mapping required/conflict via handcrafted unmatched pack.
        ghost = {
            "schema": "desire-video-mix/1", "exportedAt": "2026-12-19T00:00:00Z",
            "snapshots": [{"name": "Ghost Mix", "tracks": [
                {"name": "Ghost Track", "kind": "audio", "order": 0,
                 "muted": False, "solo": False, "gainDB": 0}]}],
        }
        ghost_path = work / "ghost.json"
        ghost_path.write_text(json.dumps(ghost))
        gp = call("POST", "/video/project/mix/import/preview", {"path": str(ghost_path)})
        gt = ((gp.get("snapshots") or [{}])[0].get("tracks") or [{}])[0]
        ok("V-14 mapping: unmatched track marks mapping-required",
           gp.get("ok") is True and gt.get("state") == "unmatched"
           and (gp.get("snapshots") or [{}])[0].get("status") == "mapping-required", gp)
        need_map = call("POST", "/video/project/mix/import/apply", {
            "planID": gp.get("planID"), "selectedIndices": [0], "policy": "rename"})
        ok("V-14 mapping: apply without mapping rejected mapping-required",
           need_map.get("ok") is False and need_map.get("code") == "mapping-required", need_map)
        gp2 = call("POST", "/video/project/mix/import/preview", {"path": str(ghost_path)})
        wrong_target = next(t.get("id") for t in (state().get("tracks") or [])
                            if t.get("kind") == "video")
        conflict_map = call("POST", "/video/project/mix/import/apply", {
            "planID": gp2.get("planID"), "selectedIndices": [0], "policy": "rename",
            "mappings": [{"snapshotIndex": 0, "trackIndex": 0,
                          "targetTrackID": wrong_target}]})
        ok("V-14 mapping: wrong-kind mapping rejected mapping-conflict",
           conflict_map.get("ok") is False and conflict_map.get("code") == "mapping-conflict",
           conflict_map)

        # Plan stale: add a track after preview, then apply.
        stale_preview = call("POST", "/video/project/mix/import/preview", {"path": str(pack_path)})
        added_extra = add_audio("Extra After Preview")
        stale_apply = call("POST", "/video/project/mix/import/apply", {
            "planID": stale_preview.get("planID"), "selectedIndices": [0],
            "policy": "rename"})
        ok("V-14 plan: target project change makes plan stale",
           bool(added_extra) and stale_apply.get("ok") is False
           and stale_apply.get("code") == "plan-stale", stale_apply)

        # Errors: missing file, bad schema, oversized pack, bad plan id.
        missing = call("POST", "/video/project/mix/import/preview", {
            "path": str(work / "missing.json")})
        ok("V-14 error: missing pack invalid-input",
           missing.get("ok") is False and missing.get("code") == "invalid-input", missing)
        bad_schema = work / "bad-schema.json"
        bad_schema.write_text(json.dumps({"schema": "desire-video-mix/99", "exportedAt": "2026-12-19T00:00:00Z", "snapshots": []}))
        bs = call("POST", "/video/project/mix/import/preview", {"path": str(bad_schema)})
        ok("V-14 error: unsupported schema rejected",
           bs.get("ok") is False and bs.get("code") == "unsupported-schema", bs)
        too_big = work / "too-big.json"
        too_big.write_bytes(b'{"x":"' + b"a" * (1024 * 1024 + 10) + b'"}')
        tbres = call("POST", "/video/project/mix/import/preview", {"path": str(too_big)})
        ok("V-14 error: over 1MB rejected file-too-large",
           tbres.get("ok") is False and tbres.get("code") == "file-too-large", tbres)
        bad_plan = call("POST", "/video/project/mix/import/apply", {
            "planID": str(uuid.uuid4()), "selectedIndices": [0], "policy": "rename"})
        ok("V-14 error: unknown plan plan-not-found",
           bad_plan.get("ok") is False and bad_plan.get("code") == "plan-not-found", bad_plan)
        export_exists = call("POST", "/video/project/mix/export", {"path": str(pack_path)})
        ok("V-14 error: export existing output output-exists",
           export_exists.get("ok") is False and export_exists.get("code") == "output-exists",
           export_exists)

        snap, png = snapshot_ok("videomixpack")
        ok("V-14 snapshot videomixpack PNG", png, snap)
        return finish()
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
