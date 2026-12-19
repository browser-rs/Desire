#!/usr/bin/env python3
"""技能使用效果报告与本地导出 E2E（v0.9.44 A-15）。

封闭实例（--data-dir）：写入临时技能并种子 usage（含 triggers / conversation ID
哨兵）→ GET /skills/effect-report 预览白名单/阈值/排序/summary → 导出
SkillEffectReport-<UTC>/{report.json,report.md,manifest.json} 原子包与脱敏 →
冲突/overwrite/缺父目录/symlink/只读目录错误路径 → verify 正常/额外文件 warning/
篡改/缺文件/坏 JSON/坏 schema/forbidden/count mismatch → 只读零修改 → 拍
skilleffectreport 离屏快照。不联网、不调用模型、不触碰用户真实数据。
用法：python3 tests/skill-effect-report-e2e.py
"""
import hashlib
import json
import os
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (dev_bundle, launch_dev_instance, quit_dev_instance,  # noqa: E402
                       state as bridge_state)
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

PREFS_DOMAIN = "me.siwi.Desire.automation"
USAGE_KEY = "desire.skills.usageMeta"
SCHEMA = "skill-effect-report/1"
MANIFEST_SCHEMA = "skill-effect-report-pack/1"
ALLOWED_ENTRY_KEYS = {
    "name", "count", "observedSamples", "successes", "failures",
    "successRate", "health", "recentFailureStreak", "lastUsedAt",
    "topTools", "sampleWindow",
}
FORBIDDEN_KEYS = {
    "triggers", "trigger", "triggersamples",
    "lastusedconversationid", "conversationid", "lastusedconversation",
    "conversation", "conversations", "content", "contents",
    "message", "messages", "usertext", "rawtext", "prompt",
    "prompttext", "body", "arguments", "args", "result", "response",
}
SENTINEL_TRIGGER = "A15-TRIGGER-SENTINEL-原始提问不得出现"
SENTINEL_USER = "A15-USER-TEXT-SENTINEL-会话正文不得出现"
CONVERSATION_ID = "11111111-2222-3333-4444-555555555555"
LONG_TOOL = "x" * 70


def iso_utc(epoch):
    return time.strftime("%Y-%m-%dT%H:%M:%S.000000", time.gmtime(epoch))


def scan_forbidden_keys(value, path=""):
    found = []
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = f"{path}.{key}" if path else key
            if key.lower() in FORBIDDEN_KEYS:
                found.append(child_path)
            found.extend(scan_forbidden_keys(child, child_path))
    elif isinstance(value, list):
        for index, child in enumerate(value):
            found.extend(scan_forbidden_keys(child, f"{path}[{index}]"))
    return found


def file_sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def dir_snapshot(folder):
    out = {}
    for path in sorted(folder.iterdir()):
        if path.is_file():
            out[path.name] = (path.stat().st_mtime_ns, file_sha(path))
        else:
            out[path.name] = (path.stat().st_mtime_ns, None)
    return out


def rewrite_manifest_digests(folder, *names):
    manifest_path = folder / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for item in manifest.get("files", []):
        path = folder / str(item.get("path", ""))
        if item.get("path") in names and path.is_file():
            data = path.read_bytes()
            item["bytes"] = len(data)
            item["sha256"] = hashlib.sha256(data).hexdigest()
    manifest_path.write_text(
        json.dumps(manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8")


def export_pref_data(key):
    proc = subprocess.run(["defaults", "export", PREFS_DOMAIN, "-"],
                          capture_output=True)
    if proc.returncode != 0 or not proc.stdout:
        return None
    try:
        plist = plistlib.loads(proc.stdout)
    except Exception:
        return None
    value = plist.get(key)
    if isinstance(value, (bytes, bytearray)):
        return bytes(value)
    return None


def write_pref_data(key, data):
    subprocess.run(["defaults", "write", PREFS_DOMAIN, key, "-data", data.hex()],
                   capture_output=True)


def delete_pref(key):
    subprocess.run(["defaults", "delete", PREFS_DOMAIN, key], capture_output=True)


def entry_map(payload):
    return {row.get("name"): row for row in (payload.get("entries") or [])
            if isinstance(row, dict)}


def check_codes(payload, code):
    return any(issue.get("code") == code for issue in (payload.get("issues") or []))


def close_enough(value, want):
    return isinstance(value, (int, float)) and abs(float(value) - want) < 1e-6


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    bundle = dev_bundle()
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-a15-"))
    tag = uuid.uuid4().hex[:8]
    fail_name = f"eff-fail-{tag}"
    healthy_name = f"eff-ok-{tag}"
    few_name = f"eff-few-{tag}"
    empty_name = f"eff-empty-{tag}"
    unused_name = f"eff-unused-{tag}"
    names = [fail_name, healthy_name, few_name, empty_name, unused_name]
    old_usage = None
    seeded = False
    try:
        # 1. 写入临时技能（沿用 /skills/file/write 的 reload 通路）
        write_results = {}
        for name in names:
            content = (f"---\nname: {name}\ndescription: effect report e2e\n---\n"
                       f"Effect report fixture body for {name}.\n")
            write_results[name] = call("POST", "/skills/file/write", {
                "path": f"{name}.md", "content": content})
        ok("A-15 setup: 写入 5 个临时技能",
           all(write_results[n].get("ok") is True for n in names), write_results)
        if not all(write_results[n].get("ok") is True for n in names):
            return finish()

        # 2. 备份旧 usage 偏好，种子（含 triggers/conversation ID 哨兵）后重启加载
        old_usage = export_pref_data(USAGE_KEY)
        merged_usage = {}
        if old_usage:
            try:
                loaded = json.loads(old_usage.decode("utf-8"))
                if isinstance(loaded, dict):
                    merged_usage = loaded
            except Exception:
                merged_usage = {}
        now = int(time.time())
        fail_tools = {
            "readPage": 9, "writeText": 8, "click": 7, "scroll": 6, "fill": 5,
            "navigate": 4, "screenshot": 3, "extract": 2, "obsoleteTool": 1,
        }
        merged_usage.update({
            fail_name: {
                "count": 12,
                "lastUsedAt": iso_utc(now - 1800),
                "lastUsedConversationId": CONVERSATION_ID,
                "triggers": [{"text": SENTINEL_TRIGGER, "count": 2},
                             {"text": SENTINEL_USER, "count": 1}],
                "toolNames": fail_tools,
                "outcomes": [True, True, True, True, True, False, False, False],
            },
            healthy_name: {
                "count": 10,
                "lastUsedAt": iso_utc(now - 3600),
                "toolNames": {"readPage": 6, LONG_TOOL: 4},
                "outcomes": [True, True, True, True, True, True, True, True, False, False],
            },
            few_name: {
                "count": 3,
                "lastUsedAt": iso_utc(now - 7200),
                "toolNames": {"readPage": 3},
                "outcomes": [True, True, False],
            },
            empty_name: {
                "count": 2,
                "outcomes": [],
            },
        })
        ok("A-15 setup: 已退出旧实例", quit_dev_instance(), bundle)
        write_pref_data(USAGE_KEY, json.dumps(
            merged_usage, separators=(",", ":")).encode("utf-8"))
        seeded = True
        relaunched = launch_dev_instance(bundle, data_dir) if bundle else None
        ok("A-15 setup: 带种子 usage 重启封闭实例", bool(relaunched), bundle)
        if not relaunched:
            return finish()
        startup = (bridge_state().get("startup") or {})
        ok("A-15 setup: 仍是同一封闭实例",
           startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated",
           startup)
        skills_list = call("GET", "/skills")
        skill_names = {row.get("name") for row in (skills_list.get("skills") or [])}
        ok("A-15 setup: 重启后技能清单可见", set(names).issubset(skill_names),
           sorted(skill_names)[:10])

        skills_before = call("GET", "/skills")

        # 3. 预览（只读白名单报告）
        preview = call("GET", "/skills/effect-report")
        ok("A-15 preview: ok/schema/threshold/window/redaction",
           preview.get("ok") is True
           and preview.get("schema") == SCHEMA
           and preview.get("sampleThreshold") == 5
           and preview.get("windowSize") == 20
           and bool(preview.get("redaction"))
           and preview.get("entryCount") == len(preview.get("entries") or []),
           preview)
        entries = entry_map(preview)
        fail_row = entries.get(fail_name) or {}
        healthy_row = entries.get(healthy_name) or {}
        few_row = entries.get(few_name) or {}
        empty_row = entries.get(empty_name) or {}
        unused_row = entries.get(unused_name) or {}
        ok("A-15 preview failing: 阈值真值/连败/rate/样本计数",
           fail_row.get("health") == "failing-streak"
           and fail_row.get("count") == 12
           and fail_row.get("observedSamples") == 8
           and fail_row.get("sampleWindow") == 8
           and fail_row.get("successes") == 5
           and fail_row.get("failures") == 3
           and close_enough(fail_row.get("successRate"), 0.625)
           and fail_row.get("recentFailureStreak") == 3
           and fail_row.get("lastUsedAt") is not None, fail_row)
        fail_top = fail_row.get("topTools") or []
        fail_top_names = [row.get("name") for row in fail_top if isinstance(row, dict)]
        ok("A-15 preview topTools: 截断 8 项、count 降序、无最小项",
           len(fail_top) == 8
           and fail_top_names == ["readPage", "writeText", "click", "scroll",
                                  "fill", "navigate", "screenshot", "extract"]
           and [row.get("count") for row in fail_top] == [9, 8, 7, 6, 5, 4, 3, 2]
           and "obsoleteTool" not in fail_top_names, fail_top)
        ok("A-15 preview healthy: 0.8 + streak 2 + 长工具名截断 64",
           healthy_row.get("health") == "healthy"
           and healthy_row.get("observedSamples") == 10
           and healthy_row.get("successes") == 8
           and healthy_row.get("failures") == 2
           and close_enough(healthy_row.get("successRate"), 0.8)
           and healthy_row.get("recentFailureStreak") == 2
           and sorted(r.get("name") for r in healthy_row.get("topTools") or [])
               == sorted(["readPage", "x" * 64])
           and all(len(r.get("name", "")) <= 64
                   for r in healthy_row.get("topTools") or []), healthy_row)
        ok("A-15 preview insufficient: 样本不足不伪造 0%/rate",
           few_row.get("health") == "insufficient-samples"
           and few_row.get("observedSamples") == 3
           and few_row.get("successes") == 2
           and few_row.get("failures") == 1
           and few_row.get("successRate") is None
           and few_row.get("recentFailureStreak") == 1, few_row)
        ok("A-15 preview empty outcomes 与 unused",
           empty_row.get("health") == "insufficient-samples"
           and empty_row.get("observedSamples") == 0
           and empty_row.get("successRate") is None
           and unused_row.get("health") == "unused"
           and unused_row.get("count") == 0
           and unused_row.get("observedSamples") == 0
           and unused_row.get("successRate") is None
           and unused_row.get("lastUsedAt") is None
           and unused_row.get("topTools") == [], (empty_row, unused_row))

        all_entries = [row for row in (preview.get("entries") or [])
                       if isinstance(row, dict)]
        summary = preview.get("summary") or {}
        counts = {"healthy": 0, "failing-streak": 0, "insufficient-samples": 0, "unused": 0}
        for row in all_entries:
            counts[row.get("health")] = counts.get(row.get("health"), 0) + 1
        ok("A-15 preview summary 与条目一致",
           summary.get("totalSkills") == len(all_entries)
           and summary.get("healthy") == counts["healthy"]
           and summary.get("failing") == counts["failing-streak"]
           and summary.get("insufficientSamples") == counts["insufficient-samples"]
           and summary.get("unused") == counts["unused"]
           and summary.get("withSamples")
               == sum(1 for row in all_entries if (row.get("observedSamples") or 0) > 0)
           and sum(counts.values()) == summary.get("totalSkills"), summary)
        ranks = {"failing-streak": 0, "healthy": 1, "insufficient-samples": 2, "unused": 3}
        rank_seq = [ranks.get(row.get("health"), 9) for row in all_entries]
        ordered = rank_seq == sorted(rank_seq)
        for left, right in zip(all_entries, all_entries[1:]):
            if ranks.get(left.get("health")) == ranks.get(right.get("health")):
                if (left.get("count") or 0) < (right.get("count") or 0):
                    ordered = False
                elif (left.get("count") or 0) == (right.get("count") or 0) \
                        and str(left.get("name")) > str(right.get("name")):
                    ordered = False
        ok("A-15 preview 排序：failing → healthy → insufficient → unused，count/name",
           ordered, [(r.get("name"), r.get("health"), r.get("count")) for r in all_entries][:12])

        preview_json = json.dumps(preview, ensure_ascii=False)
        forbidden_preview = scan_forbidden_keys(preview)
        ok("A-15 preview 脱敏：无哨兵 triggers/原话/会话 ID/禁止字段",
           SENTINEL_TRIGGER not in preview_json
           and SENTINEL_USER not in preview_json
           and CONVERSATION_ID.lower() not in preview_json.lower()
           and not forbidden_preview
           and all(set(row.keys()).issubset(ALLOWED_ENTRY_KEYS)
                   for row in all_entries), forbidden_preview)
        ok("A-15 preview 只读：/skills 使用记录未变",
           call("GET", "/skills") == skills_before)

        # 4. 导出三文件包
        export_parent = work / "export-all"
        export_parent.mkdir()
        exported = call("POST", "/skills/effect-report/export",
                        {"directory": str(export_parent)})
        folder = pathlib.Path(exported.get("folderPath") or "")
        ok("A-15 export: 回执字段与三文件摘要",
           exported.get("ok") is True
           and re.fullmatch(r"SkillEffectReport-\d{8}-\d{6}", folder.name) is not None
           and exported.get("manifestPath") == str(folder / "manifest.json")
           and exported.get("reportPath") == str(folder / "report.json")
           and exported.get("markdownPath") == str(folder / "report.md")
           and exported.get("entryCount") == len(all_entries)
           and exported.get("summary") == summary
           and len(exported.get("files") or []) == 3, exported)
        ok("A-15 export: 目录只有三文件且无临时目录",
           folder.is_dir()
           and sorted(p.name for p in folder.iterdir()) ==
               ["manifest.json", "report.json", "report.md"]
           and sorted(p.name for p in export_parent.iterdir()) == [folder.name],
           list(export_parent.iterdir()))
        if not folder.is_dir():
            return finish()
        report_obj = json.loads((folder / "report.json").read_text(encoding="utf-8"))
        manifest_obj = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
        markdown_text = (folder / "report.md").read_text(encoding="utf-8")
        report_entries = entry_map(report_obj)
        ok("A-15 export report.json: schema/threshold/window/摘要/条目",
           report_obj.get("schema") == SCHEMA
           and report_obj.get("sampleThreshold") == 5
           and report_obj.get("windowSize") == 20
           and report_obj.get("generatedAt")
           and report_obj.get("summary") == summary
           and report_obj.get("entries") and len(report_obj.get("entries")) == len(all_entries)
           and report_entries.get(fail_name, {}).get("health") == "failing-streak"
           and report_entries.get(few_name, {}).get("successRate") is None
           and report_entries.get(unused_name, {}).get("health") == "unused",
           report_obj.get("schema"))
        manifest_files = {row.get("path"): row for row in manifest_obj.get("files") or []}
        ok("A-15 export manifest: pack schema/entryCount/两文件 bytes+sha256",
           manifest_obj.get("schema") == MANIFEST_SCHEMA
           and manifest_obj.get("reportSchema") == SCHEMA
           and manifest_obj.get("entryCount") == len(all_entries)
           and set(manifest_files.keys()) == {"report.json", "report.md"}
           and all(manifest_files[name].get("bytes") == (folder / name).stat().st_size
                   and manifest_files[name].get("sha256") == file_sha(folder / name)
                   for name in ("report.json", "report.md")), manifest_obj)
        ok("A-15 export report.md: 表格表头/健康/样本不足/无哨兵",
           "| Skill | Health | Used | Samples | Successes | Failures | Success rate | Recent failures | Last used | Top tools |"
               in markdown_text
           and fail_name in markdown_text and "failing-streak" in markdown_text
           and few_name in markdown_text and "insufficient samples" in markdown_text
           and "63%" in markdown_text and "| 0% |" not in markdown_text
           and SENTINEL_TRIGGER not in markdown_text
           and SENTINEL_USER not in markdown_text
           and CONVERSATION_ID.lower() not in markdown_text.lower(),
           markdown_text[:260])
        exported_blob = (
            (folder / "report.json").read_text(encoding="utf-8")
            + markdown_text
            + (folder / "manifest.json").read_text(encoding="utf-8")
            + json.dumps(exported, ensure_ascii=False))
        ok("A-15 export 脱敏：全包/回执无 triggers/原话/会话 ID/禁止字段",
           SENTINEL_TRIGGER not in exported_blob
           and SENTINEL_USER not in exported_blob
           and CONVERSATION_ID.lower() not in exported_blob.lower()
           and not scan_forbidden_keys(report_obj)
           and not scan_forbidden_keys(manifest_obj)
           and not scan_forbidden_keys(exported)
           and all(set(row.keys()).issubset(ALLOWED_ENTRY_KEYS)
                   for row in report_obj.get("entries") or []),
           scan_forbidden_keys(report_obj))

        # 冲突 / overwrite / 路径守卫 / 失败清理
        conflict_dir = work / "export-conflict"
        conflict_dir.mkdir()
        for offset in range(-1, 4):
            stamp = time.strftime("%Y%m%d-%H%M%S",
                                  time.gmtime(time.time() + offset))
            (conflict_dir / f"SkillEffectReport-{stamp}").mkdir(exist_ok=True)
        before_conflict = sorted(p.name for p in conflict_dir.iterdir())
        conflict = call("POST", "/skills/effect-report/export",
                        {"directory": str(conflict_dir)})
        ok("A-15 export 已有目标：output-exists 且不写临时目录",
           conflict.get("ok") is False and conflict.get("code") == "output-exists"
           and sorted(p.name for p in conflict_dir.iterdir()) == before_conflict
           and not any(p.name.startswith(".") for p in conflict_dir.iterdir()),
           conflict)
        conflict_overwrite = call("POST", "/skills/effect-report/export",
                                  {"directory": str(conflict_dir), "overwrite": True})
        ok("A-15 export overwrite=true 仍拒绝覆盖：output-exists",
           conflict_overwrite.get("ok") is False
           and conflict_overwrite.get("code") == "output-exists"
           and sorted(p.name for p in conflict_dir.iterdir()) == before_conflict,
           conflict_overwrite)

        missing_parent = call("POST", "/skills/effect-report/export", {
            "directory": str(work / "does-not-exist")})
        ok("A-15 export 缺父目录：invalid-input",
           missing_parent.get("ok") is False
           and missing_parent.get("code") == "invalid-input", missing_parent)
        relative_path = call("POST", "/skills/effect-report/export",
                             {"directory": "relative/export"})
        ok("A-15 export 相对路径：invalid-input",
           relative_path.get("ok") is False
           and relative_path.get("code") == "invalid-input", relative_path)
        dotdot_path = call("POST", "/skills/effect-report/export", {
            "directory": str(export_parent / ".." / "escape")})
        ok("A-15 export 含 .. 路径：invalid-input",
           dotdot_path.get("ok") is False and dotdot_path.get("code") == "invalid-input",
           dotdot_path)

        link_target = work / "symlink-target"
        link_target.mkdir()
        link_path = work / "symlink-parent"
        os.symlink(str(link_target), str(link_path))
        symlink_export = call("POST", "/skills/effect-report/export", {
            "directory": str(link_path)})
        ok("A-15 export symlink 父目录：invalid-input 且零写入",
           symlink_export.get("ok") is False
           and symlink_export.get("code") == "invalid-input"
           and list(link_target.iterdir()) == [], symlink_export)

        readonly_parent = work / "export-readonly"
        readonly_parent.mkdir()
        os.chmod(readonly_parent, 0o500)
        try:
            readonly_res = call("POST", "/skills/effect-report/export", {
                "directory": str(readonly_parent)})
        finally:
            os.chmod(readonly_parent, 0o700)
        ok("A-15 export 只读目录：write-failed 且清理临时目录",
           readonly_res.get("ok") is False
           and readonly_res.get("code") == "write-failed"
           and list(readonly_parent.iterdir()) == [], readonly_res)

        # 5. Verify 正常 / 额外文件 / 篡改 / 缺文件 / 坏数据 / 只读
        snapshot_before = dir_snapshot(folder)
        verified = call("POST", "/skills/effect-report/verify", {"path": str(folder)})
        ok("A-15 verify 正常包：ok/entryCount/summary/无 issue",
           verified.get("ok") is True
           and verified.get("entryCount") == len(all_entries)
           and verified.get("summary") == summary
           and verified.get("warnings") == 0
           and (verified.get("issues") or []) == [], verified)
        ok("A-15 verify 只读：包内文件未变",
           dir_snapshot(folder) == snapshot_before)

        def copy_pack(label):
            target = work / label
            shutil.copytree(folder, target)
            return target

        extra_dir = copy_pack("verify-extra")
        (extra_dir / "note.txt").write_text("extra", encoding="utf-8")
        extra = call("POST", "/skills/effect-report/verify", {"path": str(extra_dir)})
        ok("A-15 verify 额外文件：ok + extra-files warning",
           extra.get("ok") is True and extra.get("warnings") == 1
           and check_codes(extra, "extra-files")
           and any(issue.get("severity") == "warning"
                   for issue in (extra.get("issues") or [])), extra)

        tamper_dir = copy_pack("verify-tamper-md")
        with open(tamper_dir / "report.md", "ab") as handle:
            handle.write(b"x")
        tampered = call("POST", "/skills/effect-report/verify", {"path": str(tamper_dir)})
        ok("A-15 verify 篡改 markdown：bytes/sha mismatch",
           tampered.get("ok") is False
           and (check_codes(tampered, "bytes-mismatch")
                or check_codes(tampered, "sha-mismatch")), tampered)

        missing_report_dir = copy_pack("verify-missing-report")
        (missing_report_dir / "report.json").unlink()
        missing_report = call("POST", "/skills/effect-report/verify",
                              {"path": str(missing_report_dir)})
        ok("A-15 verify 缺 report.json：missing-file",
           missing_report.get("ok") is False
           and check_codes(missing_report, "missing-file"), missing_report)

        missing_manifest_dir = copy_pack("verify-missing-manifest")
        (missing_manifest_dir / "manifest.json").unlink()
        missing_manifest = call("POST", "/skills/effect-report/verify",
                                {"path": str(missing_manifest_dir)})
        ok("A-15 verify 缺 manifest.json：missing-file",
           missing_manifest.get("ok") is False
           and check_codes(missing_manifest, "missing-file"), missing_manifest)

        corrupt_dir = copy_pack("verify-corrupt-json")
        (corrupt_dir / "report.json").write_bytes(b"{not valid json")
        rewrite_manifest_digests(corrupt_dir, "report.json")
        corrupt = call("POST", "/skills/effect-report/verify", {"path": str(corrupt_dir)})
        ok("A-15 verify 坏 report JSON：invalid-json",
           corrupt.get("ok") is False and check_codes(corrupt, "invalid-json"), corrupt)

        schema_dir = copy_pack("verify-bad-schema")
        obj = json.loads((schema_dir / "report.json").read_text(encoding="utf-8"))
        obj["schema"] = "skill-effect-report/999"
        (schema_dir / "report.json").write_text(
            json.dumps(obj, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        rewrite_manifest_digests(schema_dir, "report.json")
        bad_schema = call("POST", "/skills/effect-report/verify", {"path": str(schema_dir)})
        ok("A-15 verify 不支持 schema：unsupported-schema",
           bad_schema.get("ok") is False
           and check_codes(bad_schema, "unsupported-schema"), bad_schema)

        forbid_dir = copy_pack("verify-forbidden")
        obj = json.loads((forbid_dir / "report.json").read_text(encoding="utf-8"))
        obj["triggers"] = [{"text": SENTINEL_TRIGGER, "count": 1}]
        (forbid_dir / "report.json").write_text(
            json.dumps(obj, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        rewrite_manifest_digests(forbid_dir, "report.json")
        forbidden_res = call("POST", "/skills/effect-report/verify",
                             {"path": str(forbid_dir)})
        ok("A-15 verify 禁止字段：forbidden-field",
           forbidden_res.get("ok") is False
           and check_codes(forbidden_res, "forbidden-field"), forbidden_res)

        count_dir = copy_pack("verify-bad-count")
        manifest = json.loads((count_dir / "manifest.json").read_text(encoding="utf-8"))
        manifest["entryCount"] = int(manifest.get("entryCount", 0)) + 1
        (count_dir / "manifest.json").write_text(
            json.dumps(manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        bad_count = call("POST", "/skills/effect-report/verify", {"path": str(count_dir)})
        ok("A-15 verify 计数不一致：count-mismatch",
           bad_count.get("ok") is False
           and check_codes(bad_count, "count-mismatch"), bad_count)

        bad_manifest_dir = copy_pack("verify-bad-manifest")
        (bad_manifest_dir / "manifest.json").write_bytes(b"{not manifest")
        bad_manifest = call("POST", "/skills/effect-report/verify",
                            {"path": str(bad_manifest_dir)})
        ok("A-15 verify 坏 manifest：invalid-manifest",
           bad_manifest.get("ok") is False
           and check_codes(bad_manifest, "invalid-manifest"), bad_manifest)

        missing_dir = call("POST", "/skills/effect-report/verify",
                           {"path": str(work / "no-such-pack")})
        ok("A-15 verify 目录不存在：missing-file",
           missing_dir.get("ok") is False
           and check_codes(missing_dir, "missing-file"), missing_dir)
        verify_link = call("POST", "/skills/effect-report/verify",
                           {"path": str(link_path)})
        ok("A-15 verify symlink 目录：missing-file",
           verify_link.get("ok") is False
           and check_codes(verify_link, "missing-file"), verify_link)

        ok("A-15 只读：全部报告/导出/校验操作后 /skills 未变",
           call("GET", "/skills") == skills_before)

        snap, png = snapshot_ok("skilleffectreport")
        ok("A-15 snapshot skilleffectreport PNG", png, snap)
        return finish()
    finally:
        try:
            for name in names:
                call("POST", "/skills/delete", {"name": name})
        except Exception:
            pass
        if seeded:
            try:
                quit_dev_instance()
                if old_usage is None:
                    delete_pref(USAGE_KEY)
                else:
                    write_pref_data(USAGE_KEY, old_usage)
                if bundle:
                    launch_dev_instance(bundle, data_dir)
            except Exception as exc:
                print(f"note: 恢复隔离实例 usage 偏好失败：{exc}")
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
