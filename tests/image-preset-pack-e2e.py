#!/usr/bin/env python3
"""ImagePro 统一预设迁移包 E2E（v0.9.40 I-11）。

覆盖四类预设导出/回读/哨兵不泄漏、sections 选择与覆盖保护、preview 只读与
rename/skip/replace 策略、confirm/pack-changed/schema/大小/无效条目/重复名/
上限校验、apply 后 Store 持久化与原 ID 保留、文档/图层不变、快照与清理。
前置：封闭实例，不占前台。
"""
import hashlib
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def png_bytes(width, height, rgb):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i11-pack-", dir=data_dir))
    tag = f"I11-{int(time.time())}"
    names = [tag + " Adjust", tag + " Export", tag + " Text", tag + " Brush"]
    imported_names = [n + " (Imported)" for n in names]
    source_img = work / "placeholder_IMAGE_xyz.png"
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    session = None
    created_ids = []
    try:
        source_img.write_bytes(png_bytes(24, 24, (30, 120, 220)))
        source_hash = sha(source_img)
        opened = call("POST", "/open-file", {"path": str(source_img)})
        deadline = time.time() + 25
        while time.time() < deadline:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if pathlib.Path(entry.get("file") or "").resolve() == source_img.resolve():
                    session = entry["id"]
                    break
            if session:
                break
            time.sleep(.3)
        ok("打开图片进入 ImagePro 会话", opened.get("error") is None and bool(session), opened)
        if not session:
            return 1

        def edit(**body):
            return call("POST", "/image/edit", {"session": session, **body})

        edit(action="layer", op="add", name="SENTINEL_LAYER_OFFLINE")
        doc_before = edit(action="state")
        layers_before = [(l.get("id"), l.get("name")) for l in doc_before.get("layers") or []]
        dims_before = (doc_before.get("width"), doc_before.get("height"))

        saved_adjust = edit(action="preset", op="save", name=names[0],
                            brightness=0.125, contrast=1.15, filter="noir")
        saved_export = edit(action="exportpreset", op="save", name=names[1],
                            format="webp", quality=0.82, scale=0.5, profile="srgb",
                            depth=8, dpi=144, sharpen=0.2)
        saved_text = edit(action="textstyle", op="save", name=names[2])
        saved_brush = edit(action="brushpreset", op="save", name=names[3],
                           size=42, opacity=0.9, hardness=0.7, spacing=0.3,
                           flow=0.8, roundness=0.8, angle=10)
        ok("四类预置通过现有命令保存成功",
           all(r.get("ok") is True for r in (saved_adjust, saved_export, saved_text, saved_brush))
           and bool((saved_brush.get("preset") or {}).get("id")), (saved_adjust, saved_export, saved_text, saved_brush))
        for r in (saved_adjust, saved_export, saved_text):
            if r.get("id"):
                created_ids.append(r["id"])
        text_preset_id = (saved_text.get("preset") or {}).get("id")
        brush_preset_id = (saved_brush.get("preset") or {}).get("id")
        if text_preset_id:
            created_ids.append(text_preset_id)
        if brush_preset_id:
            created_ids.append(brush_preset_id)

        def list_map():
            a = edit(action="preset", op="list").get("presets") or []
            e = edit(action="exportpreset", op="list").get("presets") or []
            t = edit(action="textstyle", op="list").get("presets") or []
            b = edit(action="brushpreset", op="list").get("presets") or []
            return {
                "adjust": {p.get("name"): p.get("id") for p in a},
                "export": {p.get("name"): p.get("id") for p in e},
                "text": {p.get("name"): p.get("id") for p in t},
                "brush": {p.get("name"): p.get("id") for p in b},
            }

        before_lists = list_map()
        ok("四类列表包含刚保存的预置",
           all(names[i] in list(before_lists[sec].keys())
               for i, sec in enumerate(["adjust", "export", "text", "brush"])), before_lists)

        # ---------- Export ----------
        pack = work / "presets.json"
        exported = call("POST", "/image/presets/export", {"path": str(pack)})
        counts = exported.get("counts") or {}
        pack_bytes = pack.read_bytes() if pack.is_file() else b""
        ok("export 四类成功写文件且返回 hash/bytes/counts",
           exported.get("ok") is True and pack.is_file()
           and exported.get("bytes") == len(pack_bytes)
           and len(exported.get("packHash") or "") == 64
           and counts.get("adjust", 0) >= 1 and counts.get("export", 0) >= 1
           and counts.get("text", 0) >= 1 and counts.get("brush", 0) >= 1
           and counts.get("total", 0) == sum(counts.get(k, 0) for k in ("adjust", "export", "text", "brush")),
           exported)
        pack_text = pack_bytes.decode("utf-8", "replace")
        pack_json = json.loads(pack_text) if pack_text else {}
        presets = pack_json.get("presets") or {}
        exported_adjust = next((p for p in presets.get("adjust") or [] if p.get("name") == names[0]), {})
        exported_brush = next((p for p in presets.get("brush") or [] if p.get("name") == names[3]), {})
        ok("包 schema/四类字段/规范化数值原样保留",
           pack_json.get("schema") == "desire-image-presets/1"
           and bool(pack_json.get("exportedAt"))
           and abs((exported_adjust.get("params") or {}).get("brightness", 0) - 0.125) < 0.001
           and exported_adjust.get("filterRaw") == "noir"
           and abs((exported_brush.get("settings") or {}).get("size", 0) - 42) < 0.001,
           pack_json)
        ok("包不含哨兵图片/图层/路径/文本内容",
           "placeholder_IMAGE_xyz" not in pack_text
           and "SENTINEL_LAYER_OFFLINE" not in pack_text
           and str(source_img) not in pack_text
           and '"layers"' not in pack_text and '"bitmap"' not in pack_text
           and '"sourcePath"' not in pack_text)

        pack_hash_before = sha(pack)
        no_overwrite = call("POST", "/image/presets/export", {"path": str(pack)})
        ok("export 已存在未 overwrite → output-exists 且文件不变",
           no_overwrite.get("code") == "output-exists" and sha(pack) == pack_hash_before,
           no_overwrite)
        overwritten = call("POST", "/image/presets/export", {"path": str(pack), "overwrite": True})
        pack_hash_after = sha(pack) if pack.is_file() else ""
        ok("export overwrite=true 允许覆盖并返回新 hash",
           overwritten.get("ok") is True and overwritten.get("packHash") == pack_hash_after,
           overwritten)

        adjust_only = work / "adjust-only.json"
        partial = call("POST", "/image/presets/export",
                       {"path": str(adjust_only), "sections": ["adjust"]})
        partial_json = json.loads(adjust_only.read_text()) if adjust_only.is_file() else {}
        pps = partial_json.get("presets") or {}
        ok("export 可选 sections 仅导出调整预设",
           partial.get("ok") is True and (partial.get("counts") or {}).get("export") == 0
           and len(pps.get("adjust") or []) >= 1
           and (pps.get("export") or []) == [] and (pps.get("text") or []) == []
           and (pps.get("brush") or []) == [], partial)

        empty_sections = call("POST", "/image/presets/export",
                              {"path": str(work / "empty.json"), "sections": []})
        bad_sections = call("POST", "/image/presets/export",
                            {"path": str(work / "x.json"), "sections": ["bogus"]})
        missing_parent = call("POST", "/image/presets/export",
                              {"path": str(work / "nope" / "x.json")})
        empty_path = call("POST", "/image/presets/export", {"path": ""})
        ok("export 空 sections → no-presets；未知 section/缺父目录/空路径 → invalid-input",
           empty_sections.get("code") == "no-presets"
           and bad_sections.get("code") == "invalid-input"
           and missing_parent.get("code") == "invalid-input"
           and empty_path.get("code") == "invalid-input",
           (empty_sections, bad_sections, missing_parent, empty_path))

        # ---------- Preview ----------
        preview_rename = call("POST", "/image/presets/import/preview", {"path": str(pack)})
        conflicts_rename = preview_rename.get("conflicts") or []
        ok("preview 默认 rename 只读并给出冲突/新名",
           preview_rename.get("ok") is True
           and preview_rename.get("conflictPolicy") == "rename"
           and preview_rename.get("packHash") == overwritten.get("packHash")
           and len(conflicts_rename) >= 4
           and all(c.get("action") == "rename" and str(c.get("finalName", "")).endswith(" (Imported)")
                   for c in conflicts_rename)
           and preview_rename.get("invalid") == []
           and list_map() == before_lists, preview_rename)
        preview_skip = call("POST", "/image/presets/import/preview",
                            {"path": str(pack), "conflictPolicy": "skip"})
        preview_replace = call("POST", "/image/presets/import/preview",
                               {"path": str(pack), "conflictPolicy": "replace"})
        ok("preview skip/replace 反映策略且不改 Store",
           preview_skip.get("ok") is True
           and all(c.get("action") == "skip" for c in preview_skip.get("conflicts") or [])
           and preview_replace.get("ok") is True
           and all(c.get("action") == "replace" for c in preview_replace.get("conflicts") or [])
           and list_map() == before_lists,
           (preview_skip, preview_replace))
        bad_policy = call("POST", "/image/presets/import/preview",
                          {"path": str(pack), "conflictPolicy": "merge"})
        ok("preview 非法 conflictPolicy → invalid-input", bad_policy.get("code") == "invalid-input", bad_policy)

        # ---------- Apply guards ----------
        no_confirm = call("POST", "/image/presets/import/apply", {
            "path": str(pack), "conflictPolicy": "replace", "confirm": False,
            "expectedSHA256": overwritten.get("packHash")})
        stale_hash = call("POST", "/image/presets/import/apply", {
            "path": str(pack), "conflictPolicy": "rename", "expectedSHA256": "deadbeef"})
        ok("apply replace 缺 confirm → confirm-required；hash 不符 → pack-changed",
           no_confirm.get("code") == "confirm-required" and stale_hash.get("code") == "pack-changed"
           and list_map() == before_lists, (no_confirm, stale_hash))

        bad_json = work / "bad.json"
        bad_json.write_text("{not-json")
        wrong_schema = work / "wrong-schema.json"
        wrong_schema.write_text(json.dumps({"schema": "desire-image-presets/99",
                                            "exportedAt": "2026-01-01T00:00:00Z", "presets": {}}))
        big_file = work / "big.json"
        big_file.write_bytes(b" " * 1_000_001)
        errors = [
            call("POST", "/image/presets/import/preview", {"path": str(bad_json)}).get("code"),
            call("POST", "/image/presets/import/preview", {"path": str(wrong_schema)}).get("code"),
            call("POST", "/image/presets/import/preview", {"path": str(big_file)}).get("code"),
            call("POST", "/image/presets/import/preview", {"path": str(work / "missing.json")}).get("code"),
        ]
        ok("坏 JSON/未知 schema/超 1MB/缺文件错误码",
           errors == ["invalid-pack", "unsupported-schema", "file-too-large", "invalid-input"], errors)

        # ---------- Apply replace preserves IDs ----------
        applied_replace = call("POST", "/image/presets/import/apply", {
            "path": str(pack), "conflictPolicy": "replace", "confirm": True,
            "expectedSHA256": overwritten.get("packHash")})
        after_replace = list_map()
        ok("apply replace 保留四类现有 ID 且原地更新",
           applied_replace.get("ok") is True
           and sum((v or {}).get("replaced", 0) for v in (applied_replace.get("applied") or {}).values()) >= 4
           and all(after_replace[sec].get(names[i]) == before_lists[sec].get(names[i])
                   for i, sec in enumerate(["adjust", "export", "text", "brush"])),
           (applied_replace, after_replace))

        # ---------- Apply skip ----------
        applied_skip = call("POST", "/image/presets/import/apply", {
            "path": str(pack), "conflictPolicy": "skip",
            "expectedSHA256": overwritten.get("packHash")})
        skipped = sum((v or {}).get("skipped", 0)
                      for v in (applied_skip.get("applied") or {}).values())
        ok("apply skip 跳过冲突且 Store 不变",
           applied_skip.get("ok") is True and skipped >= 4
           and list_map() == after_replace, applied_skip)

        # ---------- Apply rename ----------
        applied_rename = call("POST", "/image/presets/import/apply", {
            "path": str(pack), "conflictPolicy": "rename",
            "expectedSHA256": overwritten.get("packHash")})
        after_rename = list_map()
        ok("apply rename 新增 (Imported) 条目且为四类新 UUID",
           applied_rename.get("ok") is True
           and sum((v or {}).get("added", 0)
                   for v in (applied_rename.get("applied") or {}).values()) >= 4
           and all(imported_names[i] in after_rename[sec]
                   for i, sec in enumerate(["adjust", "export", "text", "brush"]))
           and all(after_rename[sec][imported_names[i]] != after_replace[sec][names[i]]
                   for i, sec in enumerate(["adjust", "export", "text", "brush"])),
           (applied_rename, after_rename))

        # 失效/无效条目包
        empty_params = {}
        invalid_pack = {
            "schema": "desire-image-presets/1",
            "exportedAt": "2026-12-19T00:00:00Z",
            "presets": {
                "adjust": [
                    {"name": "Bad Filter", "params": empty_params, "filterRaw": "nope"},
                    {"name": "Curves Over", "params": {
                        "curvePoints": [{"x": 0.1, "y": 0.2}] * 17}, "filterRaw": None},
                    {"name": "Good Adjust", "params": {"brightness": 9}, "filterRaw": "vivid"},
                ],
                "export": [
                    {"name": "Bad Export", "format": "gif", "quality": 2, "scale": 0.5,
                     "profile": "srgb", "bitDepth": 8, "dpi": 0, "outputSharpen": 0},
                    {"name": "Clamped Export", "format": "webp", "quality": 9, "scale": 9,
                     "profile": "srgb", "bitDepth": 8, "dpi": 9999, "outputSharpen": 9},
                ],
                "text": [
                    {"name": "Bad Text", "colorHex": "red"},
                    {"name": "Dup Text", "colorHex": "#FFFFFF"},
                    {"name": "dup text", "colorHex": "#FFFFFF"},
                ],
                "brush": [
                    {"name": "Soft Round", "settings": {"size": 30, "opacity": 1, "hardness": 0.8, "spacing": 0.25, "flow": 1, "roundness": 1, "angle": 0, "smoothing": 0, "pressureSize": True, "pressureFlow": False}},
                    {"name": "Good Brush", "settings": {"size": 999, "opacity": 1, "hardness": 0.8, "spacing": 0.25, "flow": 1, "roundness": 1, "angle": 0, "smoothing": 0, "pressureSize": True, "pressureFlow": False}},
                ],
            },
        }
        invalid_path = work / "invalid-pack.json"
        invalid_path.write_text(json.dumps(invalid_pack))
        invalid_preview = call("POST", "/image/presets/import/preview",
                               {"path": str(invalid_path), "conflictPolicy": "rename"})
        reasons = {row.get("reason") for row in invalid_preview.get("invalid") or []}
        ok("preview 无效条目逐项列原因并计 normalized",
           invalid_preview.get("ok") is True
           and {"invalid-filter", "invalid-value", "invalid-color",
                "reserved-name", "duplicate-name"} <= reasons
           and (invalid_preview.get("normalizedCount") or 0) >= 2,
           invalid_preview)
        invalid_applied = call("POST", "/image/presets/import/apply", {
            "path": str(invalid_path), "conflictPolicy": "rename"})
        after_invalid = list_map()
        ok("apply 无效包跳过无效项、导入合法项并规范化",
           invalid_applied.get("ok") is True
           and "Good Adjust" in after_invalid["adjust"]
           and "Clamped Export" in after_invalid["export"]
           and "Good Brush" in after_invalid["brush"]
           and "Bad Filter" not in after_invalid["adjust"]
           and "Bad Export" not in after_invalid["export"]
           and "Bad Text" not in after_invalid["text"]
           and "Soft Round" not in after_invalid["brush"]
           and "Dup Text" in after_invalid["text"]
           and "dup text" not in after_invalid["text"],
           (invalid_applied, after_invalid))

        # packChanged: 预览后修改文件再用旧 hash apply
        mutable = work / "mutable.json"
        shutil.copyfile(pack, mutable)
        p1 = call("POST", "/image/presets/import/preview", {"path": str(mutable)})
        mutable.write_text(mutable.read_text() + "\n")
        changed = call("POST", "/image/presets/import/apply", {
            "path": str(mutable), "conflictPolicy": "rename",
            "expectedSHA256": p1.get("packHash")})
        ok("preview 后文件变化 → pack-changed 且不改 Store",
           changed.get("code") == "pack-changed" and list_map() == after_invalid, changed)

        # 旧命令 apply/delete 仍工作
        export_apply = edit(action="exportpreset", op="apply", name=names[1])
        brush_apply = edit(action="brushpreset", op="apply", name=names[3])
        deleted = edit(action="preset", op="delete", name=imported_names[0])
        after_delete = list_map()
        ok("导入后旧命令 apply/delete 仍工作",
           export_apply.get("ok") is True and brush_apply.get("ok") is True
           and deleted.get("ok") is True and imported_names[0] not in after_delete["adjust"]
           and names[0] in after_delete["adjust"], (export_apply, brush_apply, deleted))

        # 文档/图层状态不变
        doc_after = edit(action="state")
        layers_after = [(l.get("id"), l.get("name")) for l in doc_after.get("layers") or []]
        dims_after = (doc_after.get("width"), doc_after.get("height"))
        ok("所有导入不改当前文档/图层/尺寸",
           layers_after == layers_before and dims_after == dims_before
           and source_img.is_file() and sha(source_img) == source_hash,
           (layers_before, layers_after))

        # 持久化文件包含命名项（DiskStore 500ms 防抖异步写，等待落盘）
        storage = pathlib.Path(data_dir) / "storage"
        expected_persisted = (imported_names[1], imported_names[2],
                              imported_names[3], names[0])
        deadline = time.time() + 5
        persisted = ""
        while time.time() < deadline:
            persisted = ""
            for fname in ("imagepro.adjustPresets.json", "imagepro.exportPresets.json",
                          "imagepro.textPresets.json", "imagepro.brushPresets.json"):
                fp = storage / fname
                if fp.is_file():
                    persisted += fp.read_text(errors="replace")
            if all(n in persisted for n in expected_persisted):
                break
            time.sleep(.2)
        ok("四类预置写入既有持久化键（新名可见）",
           all(n in persisted for n in expected_persisted), persisted[:240])

        snap = call("GET", "/panel/snapshot?name=imagepresetpack")
        ok("imagepresetpack 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)
    finally:
        try:
            cleanup = set(imported_names + names + ["Good Adjust", "Clamped Export", "Dup Text", "Good Brush"])
            for name in cleanup:
                call("POST", "/image/edit", {"action": "preset", "op": "delete", "name": name})
                call("POST", "/image/edit", {"action": "textstyle", "op": "delete", "name": name})
                call("POST", "/image/edit", {"action": "brushpreset", "op": "delete", "name": name})
            export_rows = call("POST", "/image/edit", {"action": "exportpreset", "op": "list"}).get("presets") or []
            for row in export_rows:
                if row.get("name") in cleanup and row.get("id"):
                    call("POST", "/image/edit", {"action": "exportpreset", "op": "delete", "id": row.get("id")})
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                tab = (st.get("tabs") or [])[i]
                if tab.get("id") not in tabs_before and (
                        str(work) in (tab.get("url") or "")
                        or (tab.get("title") or "") == source_img.name):
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
