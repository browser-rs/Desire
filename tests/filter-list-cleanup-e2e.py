#!/usr/bin/env python3
"""过滤订阅规则清洗预览与安全另存 E2E（v0.9.44 B-15）。

封闭实例：建自定义本地列表（raw 落 `<dataDir>/filters/<id>.txt`）→ 只读预览
统计/样本/cleanedText 且零写 → 选项切换/文件源/坏输入 → 另存新 `.txt`（字节
回读、无 confirm 拒绝、已有输出拒绝、overwrite `.bak` 备份、源不可覆盖）→
另存新自定义本地列表（新 id、禁用、不改源 raw/历史、编译失败保留定义）→
文件源 stale-preview → clear-plan → 快照 filterlistcleanup。
不联网、不占前台；临时目录与本次创建的列表在 finally 清理。
用法：python3 tests/filter-list-cleanup-e2e.py（bash tests/run-targeted.sh filter-list-cleanup）
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

RAW_LINES = [
    "! B15 comment one",
    "[Adblock Plus 2.0]",
    "",
    "||ads.example.com^$third-party,script",
    "||ads.example.com^$third-party,script",
    "##.sponsored-box",
    "example.com##.ad-banner",
    "@@||trusted.example.com^",
    "||tracker.example.com^$foo",
    "/banner-[0-9]+/",
]
RAW = "\n".join(RAW_LINES) + "\n"
CLEANED = (
    "||ads.example.com^$third-party,script\n"
    "@@||trusted.example.com^\n"
    "/banner-[0-9]+/\n"
)


def sha_file(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def mtime_ns(path):
    return pathlib.Path(path).stat().st_mtime_ns


def list_row(list_id):
    data = call("GET", "/filters")
    return next((row for row in (data.get("lists") or []) if row.get("id") == list_id), None)


def wait_idle(list_id, timeout=15):
    deadline = time.time() + timeout
    while time.time() < deadline:
        row = list_row(list_id)
        if row is not None and not row.get("updating"):
            return row
        time.sleep(0.2)
    return None


def history_entries(list_id):
    data = call("GET", "/filters/history?id=" + urllib.parse.quote(list_id))
    if not data.get("ok"):
        return None
    return data.get("entries")


def dir_entries(path):
    p = pathlib.Path(path)
    return {x.name for x in p.iterdir()} if p.is_dir() else set()


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    data_path = pathlib.Path(data_dir)
    filters_dir = data_path / "filters"
    downloads_dir = data_path / "Downloads"
    temp_dir = pathlib.Path(tempfile.mkdtemp(prefix="desire-b15-cleanup-"))
    created_lists = []
    source_id = None
    try:
        source_file = temp_dir / "b15-source.txt"
        source_file.write_bytes(RAW.encode("utf-8"))
        baseline_ids = {row.get("id") for row in (call("GET", "/filters").get("lists") or [])}
        added = call("POST", "/filters/custom", {
            "name": "B15 Cleanup Source", "path": str(source_file),
        })
        source_id = added.get("id")
        ok("B-15 setup: custom local list created and compiled",
           added.get("ok") is True and source_id and added.get("compiled") is True,
           added)
        if not source_id:
            return finish()
        created_lists.append(source_id)
        row = wait_idle(source_id)
        source_raw = filters_dir / f"{source_id}.txt"
        ok("B-15 setup: raw stored under <dataDir>/filters with original bytes",
           row is not None and source_raw.is_file()
           and source_raw.read_bytes() == RAW.encode("utf-8"), source_raw)
        source_sha = sha_file(source_raw)
        source_mtime = mtime_ns(source_raw)
        ok("B-15 setup: new list starts with empty history",
           history_entries(source_id) == [], history_entries(source_id))

        # ---- read-only preview by list id ----
        downloads_before = dir_entries(downloads_dir)
        ids_before = {x.get("id") for x in (call("GET", "/filters").get("lists") or [])}
        preview = call("POST", "/filters/cleanup/preview", {"id": source_id})
        stats = preview.get("stats") or {}
        plan_id = preview.get("planID")
        ok("B-15 preview: list source returns plan, stats and cleanedText",
           preview.get("ok") is True and isinstance(plan_id, str) and plan_id
           and (preview.get("source") or {}).get("kind") == "list"
           and (preview.get("source") or {}).get("id") == source_id
           and (preview.get("source") or {}).get("lineCount") == 10
           and (preview.get("source") or {}).get("bytes") == len(RAW.encode()),
           preview)
        ok("B-15 preview: stats truth for mixed ABP sample",
           stats.get("inputLines") == 10 and stats.get("kept") == 3
           and stats.get("comments") == 2 and stats.get("blank") == 1
           and stats.get("duplicates") == 1 and stats.get("unsupported") == 1
           and stats.get("customCosmetic") == 2 and stats.get("unknown") == 0,
           stats)
        ok("B-15 preview: cleanedText keeps valid/exception/regex in order",
           preview.get("cleanedText") == CLEANED, preview.get("cleanedText"))
        samples = preview.get("samples") or []
        dup_sample = next((s for s in samples if s.get("line") == 5), None)
        unsupported_sample = next((s for s in samples if s.get("line") == 9), None)
        ok("B-15 preview: samples have line/reason/duplicateOf",
           [s.get("line") for s in samples] == [1, 2, 3, 5, 6, 7, 9]
           and dup_sample is not None and dup_sample.get("reason") == "duplicate"
           and dup_sample.get("duplicateOf") == 4
           and unsupported_sample is not None
           and unsupported_sample.get("reason") == "unsupported-option",
           samples)
        blob = json.dumps(preview)
        ok("B-15 preview: dropped source raw text is not echoed",
           "B15 comment one" not in blob and "sponsored-box" not in blob
           and "tracker.example.com" not in blob, blob[:800])
        ok("B-15 preview: warnings include high-drop-ratio",
           "high-drop-ratio" in (preview.get("warnings") or []),
           preview.get("warnings"))
        ok("B-15 preview: zero writes (source bytes/mtime, lists, history, Downloads)",
           sha_file(source_raw) == source_sha
           and mtime_ns(source_raw) == source_mtime
           and {x.get("id") for x in (call("GET", "/filters").get("lists") or [])} == ids_before
           and history_entries(source_id) == []
           and dir_entries(downloads_dir) == downloads_before)

        # ---- text source + options + file source ----
        text_raw = "! c\n\n||a.com^\n||a.com^\n@@||b.com^\n##.ad\n"
        text_preview = call("POST", "/filters/cleanup/preview", {"text": text_raw})
        text_stats = text_preview.get("stats") or {}
        ok("B-15 preview: text source counts comments/blank/duplicate/cosmetic",
           text_preview.get("ok") is True
           and (text_preview.get("source") or {}).get("kind") == "text"
           and text_stats.get("inputLines") == 6 and text_stats.get("kept") == 2
           and text_stats.get("comments") == 1 and text_stats.get("blank") == 1
           and text_stats.get("duplicates") == 1 and text_stats.get("customCosmetic") == 1
           and text_preview.get("cleanedText") == "||a.com^\n@@||b.com^\n",
           text_preview)

        keep_preview = call("POST", "/filters/cleanup/preview", {
            "text": "! keep me\n||a.com^\n##.ad\n",
            "options": {"removeComments": False, "dropCosmetic": False},
        })
        ok("B-15 preview: options keep comments and element-hiding rules",
           keep_preview.get("ok") is True
           and keep_preview.get("cleanedText") == "! keep me\n||a.com^\n##.ad\n"
           and (keep_preview.get("stats") or {}).get("kept") == 3
           and (keep_preview.get("options") or {}).get("removeComments") is False
           and (keep_preview.get("options") or {}).get("dropCosmetic") is False,
           keep_preview)

        crlf_file = temp_dir / "crlf-list.txt"
        crlf_file.write_bytes(b"\xef\xbb\xbf||file.example^\r\n||file.example^\r\n! note\r\n")
        crlf_sha, crlf_mtime = sha_file(crlf_file), mtime_ns(crlf_file)
        file_preview = call("POST", "/filters/cleanup/preview", {"path": str(crlf_file)})
        ok("B-15 preview: local file source handles BOM/CRLF and stays read-only",
           file_preview.get("ok") is True
           and (file_preview.get("source") or {}).get("kind") == "file"
           and (file_preview.get("stats") or {}).get("inputLines") == 3
           and (file_preview.get("stats") or {}).get("kept") == 1
           and (file_preview.get("stats") or {}).get("duplicates") == 1
           and file_preview.get("cleanedText") == "||file.example^\n"
           and sha_file(crlf_file) == crlf_sha and mtime_ns(crlf_file) == crlf_mtime,
           file_preview)

        bad_dir = temp_dir / "a-directory"
        bad_dir.mkdir()
        bad_cases = {
            "empty-input": ("empty-input", call("POST", "/filters/cleanup/preview", {"text": ""})),
            "invalid-input-empty": ("invalid-input", call("POST", "/filters/cleanup/preview", {})),
            "invalid-input-multi": ("invalid-input", call("POST", "/filters/cleanup/preview",
                                        {"text": "||a.com^\n", "path": str(crlf_file)})),
            "invalid-input-remote": ("invalid-input", call("POST", "/filters/cleanup/preview",
                                         {"path": "https://example.com/rules.txt"})),
            "invalid-input-dir": ("invalid-input", call("POST", "/filters/cleanup/preview",
                                      {"path": str(bad_dir)})),
            "invalid-input-missing": ("invalid-input", call("POST", "/filters/cleanup/preview",
                                          {"path": str(temp_dir / "missing.txt")})),
            "invalid-input-option-type": ("invalid-input", call("POST", "/filters/cleanup/preview",
                                              {"text": "||a.com^\n",
                                               "options": {"removeComments": "no"}})),
            "list-not-found": ("list-not-found", call("POST", "/filters/cleanup/preview",
                                   {"id": "custom-" + "0" * 32})),
        }
        ok("B-15 preview: bad inputs use consistent ok/code/error shape",
           all(r.get("ok") is False and r.get("code") == code
               and r.get("error") == f"Error: {code}"
               for code, r in bad_cases.values()), bad_cases)
        ok("B-15 preview: no-rules-kept for all-dropped input",
           call("POST", "/filters/cleanup/preview",
                {"text": "! only\n##.ad\n"}).get("code") == "no-rules-kept")

        # ---- apply file ----
        out = temp_dir / "cleaned-output.txt"
        no_confirm = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(out)})
        ok("B-15 apply file: confirm required, no file written",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required"
           and not out.exists(), no_confirm)
        applied = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(out), "confirm": True})
        ok("B-15 apply file: writes new .txt with exact cleaned bytes",
           applied.get("ok") is True
           and applied.get("outputPath") == str(out)
           and applied.get("bytes") == len(CLEANED.encode())
           and applied.get("lineCount") == 3
           and applied.get("overwritten") is False
           and applied.get("sourceUnchanged") is True
           and out.is_file() and out.read_bytes() == CLEANED.encode(),
           applied)
        ok("B-15 apply file: source raw/list/history unchanged",
           sha_file(source_raw) == source_sha
           and mtime_ns(source_raw) == source_mtime
           and history_entries(source_id) == []
           and (list_row(source_id) or {}).get("enabled") is True)

        existing_bytes = b"OLD OUTPUT SENTINEL\n"
        out.write_bytes(existing_bytes)
        refused = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(out), "confirm": True})
        ok("B-15 apply file: existing target refused without overwrite",
           refused.get("ok") is False and refused.get("code") == "output-exists"
           and out.read_bytes() == existing_bytes
           and not pathlib.Path(str(out) + ".bak").exists(), refused)
        overwritten = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(out), "overwrite": True, "confirm": True})
        backup = pathlib.Path(str(out) + ".bak")
        ok("B-15 apply file: overwrite backs up old bytes to .bak and writes new",
           overwritten.get("ok") is True and overwritten.get("overwritten") is True
           and overwritten.get("backupPath") == str(backup)
           and out.read_bytes() == CLEANED.encode()
           and backup.is_file() and backup.read_bytes() == existing_bytes,
           overwritten)

        # Overwriting whose .bak step fails must leave the original target intact.
        guarded = temp_dir / "guarded-output.txt"
        guarded.write_bytes(b"KEEP ORIGINAL\n")
        guarded_bak = pathlib.Path(str(guarded) + ".bak")
        guarded_bak.mkdir()
        backup_failed = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(guarded), "overwrite": True,
            "confirm": True})
        leftovers = [x.name for x in temp_dir.iterdir() if ".tmp-" in x.name]
        ok("B-15 apply file: failed backup leaves original target untouched",
           backup_failed.get("ok") is False
           and backup_failed.get("code") == "write-failed"
           and guarded.read_bytes() == b"KEEP ORIGINAL\n" and not leftovers,
           (backup_failed, leftovers))
        shutil.rmtree(guarded_bak, ignore_errors=True)

        link_target = temp_dir / "link-target.txt"
        link_target.write_bytes(b"LINK TARGET KEEP\n")
        link_out = temp_dir / "link-output.txt"
        os.symlink(str(link_target), str(link_out))
        symlink_out = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(link_out), "overwrite": True,
            "confirm": True})
        ok("B-15 apply file: symlink output rejected, target untouched",
           symlink_out.get("ok") is False
           and symlink_out.get("code") == "invalid-input"
           and link_target.read_bytes() == b"LINK TARGET KEEP\n",
           symlink_out)

        source_before_guard = source_raw.read_bytes()
        self_output = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(source_raw), "overwrite": True,
            "confirm": True})
        ok("B-15 apply file: refuses to overwrite source raw file",
           self_output.get("ok") is False and self_output.get("code") == "invalid-input"
           and source_raw.read_bytes() == source_before_guard, self_output)
        bad_ext = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "outputPath": str(temp_dir / "cleaned.log"),
            "confirm": True})
        ok("B-15 apply file: non-.txt output rejected",
           bad_ext.get("ok") is False and bad_ext.get("code") == "invalid-input"
           and not (temp_dir / "cleaned.log").exists(), bad_ext)

        # ---- apply as new custom local list ----
        list_no_confirm = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "saveAsCustomList": {"name": "B15 No Confirm"}})
        ok("B-15 apply list: confirm required and no list created",
           list_no_confirm.get("ok") is False
           and list_no_confirm.get("code") == "confirm-required"
           and list_row(list_no_confirm.get("listID") or "") is None,
           list_no_confirm)
        saved_list = call("POST", "/filters/cleanup/apply", {
            "planID": plan_id, "saveAsCustomList": {"name": "B15 Cleaned List"},
            "confirm": True})
        new_id = saved_list.get("listID") or saved_list.get("savedListID")
        if new_id:
            created_lists.append(new_id)
        new_raw = filters_dir / f"{new_id}.txt" if new_id else None
        new_row = list_row(new_id) if new_id else None
        ok("B-15 apply list: creates a new disabled compiled local list",
           saved_list.get("ok") is True and new_id and new_id != source_id
           and saved_list.get("listName") == "B15 Cleaned List"
           and saved_list.get("compiled") is True
           and saved_list.get("enabled") is False
           and (saved_list.get("ruleCount") or 0) > 0
           and new_row is not None and new_row.get("custom") is True
           and new_row.get("kind") == "local" and new_row.get("enabled") is False,
           saved_list)
        ok("B-15 apply list: new raw equals cleaned text; original raw/history/list intact",
           new_raw is not None and new_raw.is_file()
           and new_raw.read_bytes() == CLEANED.encode()
           and sha_file(source_raw) == source_sha and mtime_ns(source_raw) == source_mtime
           and history_entries(source_id) == []
           and (list_row(source_id) or {}).get("enabled") is True
           and (list_row(source_id) or {}).get("name") == "B15 Cleanup Source")

        broken_preview = call("POST", "/filters/cleanup/preview", {"text": "/[/\n"})
        broken_plan = broken_preview.get("planID")
        ok("B-15 compile-fail setup: malformed regex passes cleanup preview",
           broken_preview.get("ok") is True and broken_plan
           and broken_preview.get("cleanedText") == "/[/\n", broken_preview)
        broken_saved = call("POST", "/filters/cleanup/apply", {
            "planID": broken_plan, "saveAsCustomList": {"name": "B15 Broken Regex"},
            "confirm": True})
        broken_id = broken_saved.get("listID") or broken_saved.get("savedListID")
        if broken_id:
            created_lists.append(broken_id)
        broken_raw = filters_dir / f"{broken_id}.txt" if broken_id else None
        ok("B-15 apply list: compile failure keeps definition/raw and returns warning",
           broken_saved.get("ok") is True and broken_id and broken_id != source_id
           and broken_saved.get("compiled") is False
           and broken_saved.get("warning") == "compile-failed"
           and "compile-failed" in (broken_saved.get("warnings") or [])
           and list_row(broken_id) is not None
           and broken_raw is not None and broken_raw.is_file()
           and broken_raw.read_bytes() == b"/[/\n",
           broken_saved)
        ok("B-15 apply list: compile failure did not touch original source",
           sha_file(source_raw) == source_sha and mtime_ns(source_raw) == source_mtime
           and history_entries(source_id) == [])

        # ---- stale preview (file source changed after preview) ----
        stale_file = temp_dir / "stale-source.txt"
        stale_file.write_text("||stale.example^\n")
        stale_preview = call("POST", "/filters/cleanup/preview", {"path": str(stale_file)})
        stale_plan = stale_preview.get("planID")
        stale_file.write_text("||changed.example^\n")
        stale_out = temp_dir / "stale-output.txt"
        stale_apply = call("POST", "/filters/cleanup/apply", {
            "planID": stale_plan, "outputPath": str(stale_out), "confirm": True})
        ok("B-15 stale preview: changed source rejected, no output written",
           stale_apply.get("ok") is False and stale_apply.get("code") == "stale-preview"
           and not stale_out.exists(), stale_apply)

        # ---- clear-plan ----
        clear_preview = call("POST", "/filters/cleanup/preview",
                             {"text": "||clear.example^\n"})
        clear_plan_id = clear_preview.get("planID")
        cleared = call("POST", "/filters/cleanup/clear-plan", {"planID": clear_plan_id})
        after_clear = call("POST", "/filters/cleanup/apply", {
            "planID": clear_plan_id, "outputPath": str(temp_dir / "after-clear.txt"),
            "confirm": True})
        ok("B-15 clear-plan: removes plan and subsequent apply is plan-not-found",
           cleared.get("ok") is True and cleared.get("cleared") is True
           and after_clear.get("ok") is False
           and after_clear.get("code") == "plan-not-found"
           and not (temp_dir / "after-clear.txt").exists(),
           (cleared, after_clear))
        unknown_clear = call("POST", "/filters/cleanup/clear-plan", {"planID": "cleanup-missing"})
        bad_clear = call("POST", "/filters/cleanup/clear-plan", {})
        ok("B-15 clear-plan: unknown plan -> plan-not-found, missing planID -> invalid-input",
           unknown_clear.get("ok") is False and unknown_clear.get("code") == "plan-not-found"
           and bad_clear.get("ok") is False and bad_clear.get("code") == "invalid-input",
           (unknown_clear, bad_clear))

        # ---- snapshot ----
        snap_res, snap_ok = snapshot_ok("filterlistcleanup")
        ok("B-15 snapshot: filterlistcleanup PNG rendered", snap_ok, snap_res)
    finally:
        for list_id in reversed(created_lists):
            try:
                call("POST", "/filters/custom/remove", {"id": list_id})
            except Exception:
                pass
        shutil.rmtree(temp_dir, ignore_errors=True)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
