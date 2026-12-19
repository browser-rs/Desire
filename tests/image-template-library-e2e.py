#!/usr/bin/env python3
"""自定义图像模板库与 desire-image-templates/1 迁移包 E2E（v0.9.43 I-14）。

覆盖：打开图像编辑器新建文档/加文字/形状/调整层 → 从当前文档捕获模板（跳过像素层）
→ 桥保存/校验失败码/50 上限 → 应用自定义模板建新文档（canvas/层数/规格）→
导出 pack（hash/≤1MB/覆盖保护/无位图/路径）→ 导入预览 rename/skip/replace →
replace 缺 confirm 拒绝/保留 existing id+createdAt → skip/rename 应用 →
pack-changed/坏包/超大/schema/非法模板/重复名/零写 → 删除不影响已建文档 →
持久化与快照 imagetemplatelibrary。封闭实例，不占前台、不联网。
"""
import hashlib
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import uuid
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok


def png_bytes(width, height, rgb):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def sha256_file(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i14-", dir=data_dir))
    tag = f"I14-{int(time.time())}"
    source = work / "seed.png"
    created_ids = []
    session = None
    try:
        source.write_bytes(png_bytes(64, 48, (40, 90, 180)))
        source_hash = sha256_file(source)
        opened = call("POST", "/open-file", {"path": str(source)})
        deadline = time.time() + 25
        while time.time() < deadline:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if pathlib.Path(entry.get("file") or "").resolve() == source.resolve():
                    session = entry.get("id")
                    break
            if session:
                break
            time.sleep(0.3)
        ok("I-14 打开图像编辑器取得会话",
           opened.get("error") is None and bool(session), opened)
        if not session:
            return 1

        def edit(**body):
            return call("POST", "/image/edit", {"session": session, **body})

        def state():
            return call("GET", f"/image/state?session={session}")

        def template_list():
            return call("GET", "/image/templates")

        def ids_by_name():
            return {t.get("name"): t.get("id")
                    for t in (template_list().get("templates") or [])}

        # ---------- 捕获：仅画布模板（无支持层） ----------
        fresh = edit(action="newdoc", width=640, height=480, name="I14 Empty Doc")
        empty_capture = edit(action="savetemplate", name=f"{tag} Empty")
        empty_id = empty_capture.get("id")
        if empty_id:
            created_ids.append(empty_id)
        ok("I-14 新建 640×480 文档并捕获仅画布模板（跳过基底像素层）",
           fresh.get("ok") is True and fresh.get("width") == 640
           and fresh.get("height") == 480
           and empty_capture.get("ok") is True
           and (empty_capture.get("template") or {}).get("starterLayerCount") == 0
           and empty_capture.get("starterLayers") == 0
           and len(empty_capture.get("skippedLayers") or []) >= 1
           and bool(empty_id), (fresh, empty_capture))

        # ---------- 新建文档 + 文字/形状/调整层 + 捕获 ----------
        made = edit(action="newdoc", width=800, height=600, name="I14 Base Doc")
        text_added = edit(action="text", text="I14 Headline", at=[80, 100],
                          size=48, color="#FFFFFF", weight="bold")
        shape_added = edit(action="shape", kind="rectangle",
                           **{"from": [40, 180]}, to=[760, 300],
                           stroke="#FFAA00", fill="#223344",
                           width=4, cornerRadius=10)
        adjust_added = edit(action="adjust", asLayer=True, name="Warm Grade",
                            brightness=0.12, contrast=1.15)
        st_before = state()
        layers_before = st_before.get("layers") or []
        ok("I-14 新建文档并添加文字/形状/调整层",
           made.get("ok") is True and text_added.get("ok") is True
           and shape_added.get("ok") is True and adjust_added.get("ok") is True
           and st_before.get("width") == 800 and st_before.get("height") == 600
           and sum(1 for l in layers_before if l.get("text")) == 1
           and sum(1 for l in layers_before if l.get("shape")) == 1
           and sum(1 for l in layers_before if l.get("adjustment")) == 1,
           (made, text_added, shape_added, adjust_added))

        captured = edit(action="savetemplate", name=f"{tag} Captured")
        captured_id = captured.get("id")
        if captured_id:
            created_ids.append(captured_id)
        ok("I-14 Save Current as Template 捕获 3 个可编辑层并跳过基底像素层",
           captured.get("ok") is True and bool(captured_id)
           and captured.get("starterLayers") == 3
           and (captured.get("template") or {}).get("starterLayerCount") == 3
           and len(captured.get("skippedLayers") or []) >= 1
           and bool(captured.get("warning")), captured)

        listing = template_list()
        rows = listing.get("templates") or []
        row = next((r for r in rows if r.get("id") == captured_id), None)
        ok("I-14 /image/templates 返回摘要（builtinCount=8、无层规格/正文）",
           listing.get("ok") is True and listing.get("builtinCount") == 8
           and listing.get("count") == len(rows) and row is not None
           and row.get("name") == f"{tag} Captured"
           and row.get("width") == 800 and row.get("height") == 600
           and row.get("starterLayerCount") == 3
           and bool(row.get("createdAt")) and bool(row.get("updatedAt"))
           and "starterLayers" not in row and "textSpec" not in json.dumps(row),
           (listing, row))

        # ---------- 桥保存完整模板 ----------
        studio_name = f"{tag} Studio"
        starter_layers = [
            {"kind": "text", "name": "Headline",
             "textSpec": {"text": "Launch Day", "anchorX": 120, "anchorY": 140,
                          "fontSize": 64, "weight": "bold", "colorHex": "#FFFFFF",
                          "strokeColorHex": "#000000", "alignment": "center",
                          "lineSpacing": 1.1, "strokeWidth": 0, "shadow": False,
                          "maxWidth": 0, "tracking": 0, "vertical": False}},
            {"kind": "shape", "name": "Badge",
             "shapeSpec": {"kind": "rectangle", "fromX": 40, "fromY": 260,
                           "toX": 520, "toY": 380, "strokeHex": "#FF8800",
                           "fillHex": "#112233", "lineWidth": 4,
                           "cornerRadius": 12, "dashed": False}},
            {"kind": "adjust", "name": "Warm Grade",
             "adjust": {"brightness": 0.2, "contrast": 1.2, "saturation": 1.1},
             "filterRaw": "vivid"},
        ]
        saved = call("POST", "/image/templates/save", {
            "name": studio_name, "width": 1280, "height": 720,
            "backgroundHex": "#10a0b0", "starterLayers": starter_layers})
        studio_id = saved.get("id")
        if studio_id:
            created_ids.append(studio_id)
        summary = saved.get("template") or {}
        ok("I-14 桥保存模板：背景归一化大写/层数/摘要与计数",
           saved.get("ok") is True and bool(studio_id)
           and summary.get("name") == studio_name
           and summary.get("width") == 1280 and summary.get("height") == 720
           and summary.get("backgroundHex") == "#10A0B0"
           and summary.get("starterLayerCount") == 3
           and saved.get("count") == len((template_list().get("templates") or [])),
           saved)

        before_bad_count = template_list().get("count")
        bad_cases = [
            ("重复名", {"name": studio_name, "width": 320, "height": 320},
             "invalid-name"),
            ("空名", {"name": "   ", "width": 320, "height": 320}, "invalid-name"),
            ("0 宽", {"name": f"{tag} W0", "width": 0, "height": 320},
             "canvas-too-large"),
            ("超 32768", {"name": f"{tag} Wbig", "width": 40000, "height": 100},
             "canvas-too-large"),
            ("超 12 层", {"name": f"{tag} Layers", "width": 320, "height": 320,
                        "starterLayers": [{"kind": "adjust",
                                           "adjust": {"brightness": 0.1}}] * 13},
             "too-many-layers"),
            ("坏背景色", {"name": f"{tag} BadBg", "width": 320, "height": 320,
                        "backgroundHex": "red"}, "invalid-template"),
            ("空文字规格", {"name": f"{tag} BadText", "width": 320, "height": 320,
                         "starterLayers": [{"kind": "text",
                                            "textSpec": {"text": "   ",
                                                         "anchorX": 0, "anchorY": 0}}]},
             "invalid-template"),
            ("非法 filter", {"name": f"{tag} BadFilter", "width": 320,
                           "height": 320,
                           "starterLayers": [{"kind": "adjust",
                                              "filterRaw": "not-a-filter"}]},
             "invalid-template"),
            ("非法 shape kind", {"name": f"{tag} BadShape", "width": 320,
                               "height": 320,
                               "starterLayers": [{"kind": "shape",
                                                  "shapeSpec": {
                                                      "kind": "star", "fromX": 0,
                                                      "fromY": 0, "toX": 10,
                                                      "toY": 10,
                                                      "strokeHex": "#FFFFFF",
                                                      "lineWidth": 4,
                                                      "cornerRadius": 0,
                                                      "dashed": False}}]},
             "invalid-template"),
        ]
        bad_results = []
        for _, body, _ in bad_cases:
            bad_results.append(call("POST", "/image/templates/save", body))
        ok("I-14 保存坏值全部拒绝且 Store 零写",
           all(r.get("code") == expected and r.get("ok") is False
               and r.get("error") == f"Error: {expected}"
               for r, (_, _, expected) in zip(bad_results, bad_cases))
           and template_list().get("count") == before_bad_count,
           [(r.get("code"), e) for r, (_, _, e) in zip(bad_results, bad_cases)])

        # ---------- 50 条上限 ----------
        current_rows = template_list().get("templates") or []
        filler_ids = []
        for index in range(max(0, 50 - len(current_rows))):
            filler = call("POST", "/image/templates/save", {
                "name": f"{tag} Filler {index}", "width": 64, "height": 64})
            if filler.get("ok") is True and filler.get("id"):
                filler_ids.append(filler["id"])
                created_ids.append(filler["id"])
        overflow = call("POST", "/image/templates/save", {
            "name": f"{tag} Overflow", "width": 64, "height": 64})
        ok("I-14 自定义模板到 50 条上限后再保存 → too-many-templates",
           len(filler_ids) == max(0, 50 - len(current_rows))
           and overflow.get("code") == "too-many-templates"
           and template_list().get("count") == 50, overflow)
        for filler_id in filler_ids:
            call("POST", "/image/templates/delete", {"id": filler_id})
            if filler_id in created_ids:
                created_ids.remove(filler_id)
        ok("I-14 删除填充模板后计数回落",
           template_list().get("count") == len(current_rows),
           template_list().get("count"))

        # ---------- 应用自定义模板 ----------
        applied = call("POST", "/image/templates/apply", {
            "id": studio_id, "session": session})
        st_applied = state()
        layers_applied = st_applied.get("layers") or []
        text_layer = next((l for l in layers_applied if l.get("text")), {})
        shape_layer = next((l for l in layers_applied if l.get("shape")), {})
        adjust_layer = next((l for l in layers_applied if l.get("adjustment")), {})
        ok("I-14 应用自定义模板新建 1280×720 文档并加载 3 个可编辑层",
           applied.get("ok") is True
           and applied.get("templateID") == studio_id
           and applied.get("name") == studio_name
           and applied.get("width") == 1280 and applied.get("height") == 720
           and applied.get("starterLayers") == 3
           and st_applied.get("width") == 1280
           and st_applied.get("height") == 720
           and len(layers_applied) == 4
           and text_layer.get("text") is True
           and (text_layer.get("textStyle") or {}).get("fontSize") == 64
           and shape_layer.get("shape") is True
           and (shape_layer.get("shapeGeometry") or {}).get("kind") == "rectangle"
           and adjust_layer.get("adjustment") is True
           and adjust_layer.get("filter") == "vivid"
           and adjust_layer.get("adjust") is True, (applied, st_applied))

        via_command = edit(action="template", name=studio_id)
        ok("I-14 /image/edit template 可按 UUID 应用自定义模板",
           via_command.get("ok") is True
           and via_command.get("width") == 1280
           and via_command.get("height") == 720
           and state().get("width") == 1280, via_command)

        # ---------- 导出 pack ----------
        pack = work / "templates-pack.json"
        exported = call("POST", "/image/templates/export", {
            "path": str(pack), "ids": [studio_id, captured_id]})
        blob = pack.read_bytes() if pack.is_file() else b""
        pack_json = json.loads(blob.decode("utf-8")) if blob else {}
        pack_text = blob.decode("utf-8", "replace")
        ok("I-14 导出 pack：schema/计数/字节/hash/文件内容一致且 ≤1MB",
           exported.get("ok") is True and pack.is_file()
           and exported.get("count") == 2
           and exported.get("bytes") == len(blob) <= 1_000_000
           and exported.get("packHash") == hashlib.sha256(blob).hexdigest()
           and len(str(exported.get("packHash"))) == 64
           and pack_json.get("schema") == "desire-image-templates/1"
           and len(pack_json.get("templates") or []) == 2
           and bool(pack_json.get("exportedAt")), (exported, pack_json))
        ok("I-14 pack 只含尺寸/规格，不含位图、源路径或文件 URL",
           "base64" not in pack_text and "bitmap" not in pack_text
           and "data:image" not in pack_text and "file://" not in pack_text
           and str(source) not in pack_text
           and "I14 Base Doc" not in pack_text)

        pack_hash_before = sha256_file(pack)
        no_overwrite = call("POST", "/image/templates/export", {"path": str(pack)})
        ok("I-14 导出已存在文件未 overwrite → output-exists 且原文件不变",
           no_overwrite.get("code") == "output-exists"
           and sha256_file(pack) == pack_hash_before, no_overwrite)
        overwritten = call("POST", "/image/templates/export", {
            "path": str(pack), "ids": [studio_id, captured_id],
            "overwrite": True})
        ok("I-14 导出 overwrite=true 覆盖成功且 hash 匹配磁盘",
           overwritten.get("ok") is True
           and overwritten.get("packHash") == sha256_file(pack)
           and not any(n.startswith(f".{pack.name}.") for n in [
               p.name for p in work.iterdir()]), overwritten)
        bad_export_ids = call("POST", "/image/templates/export", {
            "path": str(work / "unknown.json"),
            "ids": [str(uuid.uuid4())]})
        empty_export_ids = call("POST", "/image/templates/export", {
            "path": str(work / "empty.json"), "ids": []})
        ok("I-14 导出未知/空 ids 错误码",
           bad_export_ids.get("code") == "invalid-input"
           and empty_export_ids.get("code") == "no-templates",
           (bad_export_ids, empty_export_ids))

        # ---------- 导入预览 ----------
        pack_hash = overwritten.get("packHash")
        count_before = template_list().get("count")
        ids_before = ids_by_name()
        preview = call("POST", "/image/templates/import/preview", {"path": str(pack)})
        plan = preview.get("plan") or {}
        items = plan.get("items") or []
        ok("I-14 preview 默认 rename：冲突计划/摘要与 hash，Store 零写",
           preview.get("ok") is True and preview.get("packHash") == pack_hash
           and preview.get("count") == 2
           and len(preview.get("templates") or []) == 2
           and plan.get("requiresConfirm") is False
           and plan.get("renameCount") == 2 and plan.get("addCount") == 0
           and len(items) == 2
           and all(i.get("action") == "rename"
                   and str(i.get("resultName") or "").endswith(" (2)")
                   and i.get("existingID") for i in items)
           and template_list().get("count") == count_before
           and ids_by_name() == ids_before, preview)
        preview_skip = call("POST", "/image/templates/import/preview", {
            "path": str(pack), "conflictPolicy": "skip"})
        preview_replace = call("POST", "/image/templates/import/preview", {
            "path": str(pack), "conflictPolicy": "replace"})
        ok("I-14 preview skip/replace 策略反映在 plan 且 requiresConfirm 正确",
           preview_skip.get("ok") is True
           and (preview_skip.get("plan") or {}).get("skipCount") == 2
           and all(i.get("action") == "skip" for i in
                   ((preview_skip.get("plan") or {}).get("items") or []))
           and preview_replace.get("ok") is True
           and (preview_replace.get("plan") or {}).get("replaceCount") == 2
           and (preview_replace.get("plan") or {}).get("requiresConfirm") is True
           and all(i.get("action") == "replace" for i in
                   ((preview_replace.get("plan") or {}).get("items") or []))
           and template_list().get("count") == count_before, (preview_skip, preview_replace))
        bad_policy = call("POST", "/image/templates/import/preview", {
            "path": str(pack), "conflictPolicy": "merge"})
        ok("I-14 preview 非法策略 → invalid-input",
           bad_policy.get("code") == "invalid-input", bad_policy)

        # ---------- 导入应用：replace / skip / rename ----------
        created_before = {r.get("id"): r.get("createdAt")
                          for r in (template_list().get("templates") or [])
                          if r.get("id") in (studio_id, captured_id)}
        replace_blocked = call("POST", "/image/templates/import/apply", {
            "path": str(pack), "conflictPolicy": "replace",
            "expectedPackHash": pack_hash})
        ok("I-14 replace 缺 confirmReplace → confirm-required 且 Store 不变",
           replace_blocked.get("code") == "confirm-required"
           and template_list().get("count") == count_before
           and ids_by_name() == ids_before, replace_blocked)
        replace_ok = call("POST", "/image/templates/import/apply", {
            "path": str(pack), "conflictPolicy": "replace",
            "confirmReplace": True, "expectedPackHash": pack_hash})
        after_replace_rows = {t.get("name"): t
                              for t in (template_list().get("templates") or [])}
        ok("I-14 replace 确认后原地更新并保留 existing id/createdAt",
           replace_ok.get("ok") is True
           and replace_ok.get("replaced") == 2
           and replace_ok.get("added") == 0
           and replace_ok.get("total") == count_before
           and after_replace_rows.get(studio_name, {}).get("id") == studio_id
           and after_replace_rows.get(f"{tag} Captured", {}).get("id") == captured_id
           and after_replace_rows.get(studio_name, {}).get("createdAt")
               == (created_before.get(studio_id) or "")
           and after_replace_rows.get(f"{tag} Captured", {}).get("createdAt")
               == (created_before.get(captured_id) or "")
           and after_replace_rows.get(studio_name, {}).get("starterLayerCount") == 3,
           (replace_ok, after_replace_rows))

        skip_applied = call("POST", "/image/templates/import/apply", {
            "path": str(pack), "conflictPolicy": "skip",
            "expectedPackHash": pack_hash})
        ok("I-14 skip 应用跳过全部冲突且 Store 不变",
           skip_applied.get("ok") is True and skip_applied.get("skipped") == 2
           and skip_applied.get("added") == 0 and skip_applied.get("renamed") == 0
           and template_list().get("count") == count_before
           and ids_by_name() == ids_before, skip_applied)

        rename_applied = call("POST", "/image/templates/import/apply", {
            "path": str(pack), "conflictPolicy": "rename",
            "expectedPackHash": pack_hash})
        after_rename_rows = template_list().get("templates") or []
        after_rename_ids = {r.get("id") for r in after_rename_rows}
        new_ids = after_rename_ids - set(ids_before.values())
        created_ids.extend(sorted(new_ids))
        new_names = sorted(r.get("name") for r in after_rename_rows
                           if r.get("id") in new_ids)
        ok("I-14 rename 应用新增 (2) 唯一名条目与新 UUID",
           rename_applied.get("ok") is True and rename_applied.get("renamed") == 2
           and rename_applied.get("total") == count_before + 2
           and len(new_ids) == 2
           and new_names == sorted([f"{studio_name} (2)", f"{tag} Captured (2)"])
           and all(r.get("starterLayerCount") == 3 for r in after_rename_rows
                   if r.get("id") in new_ids),
           (rename_applied, new_names))

        # pack-changed：预览后文件变化再应用旧 hash
        changed_pack = work / "templates-pack-changed.json"
        shutil.copyfile(pack, changed_pack)
        preview_changed = call("POST", "/image/templates/import/preview", {
            "path": str(changed_pack)})
        changed_pack.write_bytes(changed_pack.read_bytes() + b"\n")
        count_before_changed = template_list().get("count")
        changed = call("POST", "/image/templates/import/apply", {
            "path": str(changed_pack), "conflictPolicy": "rename",
            "expectedPackHash": preview_changed.get("packHash")})
        ok("I-14 preview 后包变化 → pack-changed 且 Store 零写",
           changed.get("code") == "pack-changed"
           and template_list().get("count") == count_before_changed, changed)

        # ---------- 坏包 / 守卫 ----------
        bad_json = work / "bad.json"
        bad_json.write_text("{not-json")
        wrong_schema = work / "wrong-schema.json"
        wrong_schema.write_text(json.dumps({
            "schema": "desire-image-templates/99",
            "exportedAt": "2026-12-19T00:00:00Z", "templates": []}))
        big_file = work / "big.json"
        big_file.write_bytes(b" " * 1_000_001)
        invalid_template = work / "invalid-template.json"
        invalid_template.write_text(json.dumps({
            "schema": "desire-image-templates/1",
            "exportedAt": "2026-12-19T00:00:00Z",
            "templates": [{"id": str(uuid.uuid4()), "name": "",
                           "width": 100, "height": 100, "starterLayers": [],
                           "createdAt": "2026-12-19T00:00:00Z",
                           "updatedAt": "2026-12-19T00:00:00Z"}]}))
        duplicate_names = work / "duplicate-names.json"
        duplicate_names.write_text(json.dumps({
            "schema": "desire-image-templates/1",
            "exportedAt": "2026-12-19T00:00:00Z",
            "templates": [
                {"id": str(uuid.uuid4()), "name": "Same", "width": 100,
                 "height": 100, "starterLayers": []},
                {"id": str(uuid.uuid4()), "name": "same", "width": 100,
                 "height": 100, "starterLayers": []}]}))
        empty_pack = work / "empty-pack.json"
        empty_pack.write_text(json.dumps({
            "schema": "desire-image-templates/1",
            "exportedAt": "2026-12-19T00:00:00Z", "templates": []}))
        symlink = work / "symlink-pack.json"
        symlink.symlink_to(pack)
        count_before_bad = template_list().get("count")
        bad_codes = [
            call("POST", "/image/templates/import/preview",
                 {"path": str(bad_json)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(wrong_schema)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(big_file)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(invalid_template)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(duplicate_names)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(empty_pack)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(work / "missing.json")}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(work)}).get("code"),
            call("POST", "/image/templates/import/preview",
                 {"path": str(symlink)}).get("code"),
        ]
        ok("I-14 坏 JSON/schema/超大/非法模板/重复名/空包/缺失/目录/symlink 错误码",
           bad_codes == ["invalid-pack", "unsupported-schema", "file-too-large",
                         "invalid-template", "invalid-pack", "invalid-pack",
                         "invalid-input", "invalid-input", "invalid-input"],
           bad_codes)
        ok("I-14 坏包全部零写（Store 计数不变）",
           template_list().get("count") == count_before_bad, template_list().get("count"))

        # ---------- 删除不影响已建文档 ----------
        state_before_delete = state()
        deleted = call("POST", "/image/templates/delete", {"id": captured_id})
        state_after_delete = state()
        deleted_again = call("POST", "/image/templates/delete", {"id": captured_id})
        ok("I-14 删除模板只改 Store；已建文档/层/画布不变",
           deleted.get("ok") is True and deleted.get("removed") is True
           and deleted_again.get("ok") is True
           and deleted_again.get("removed") is False
           and state_after_delete.get("width") == state_before_delete.get("width")
           and state_after_delete.get("height") == state_before_delete.get("height")
           and [(l.get("id"), l.get("name"), l.get("text"), l.get("shape"),
                 l.get("adjustment"))
                for l in (state_after_delete.get("layers") or [])]
               == [(l.get("id"), l.get("name"), l.get("text"), l.get("shape"),
                    l.get("adjustment"))
                   for l in (state_before_delete.get("layers") or [])],
           (deleted, deleted_again, state_after_delete.get("layers")))
        if captured_id in created_ids:
            created_ids.remove(captured_id)

        # ---------- 持久化 + 快照 + 源文件不污染 ----------
        storage = pathlib.Path(data_dir) / "storage" / "image.documentTemplates.json"
        deadline = time.time() + 5
        persisted = ""
        while time.time() < deadline:
            if storage.is_file():
                persisted = storage.read_text(errors="replace")
                if tag in persisted:
                    break
            time.sleep(0.2)
        ok("I-14 模板写入 image.documentTemplates.json",
           storage.is_file() and studio_name in persisted and tag in persisted,
           str(storage))

        snap, snap_png_ok = snapshot_ok("imagetemplatelibrary")
        ok("I-14 imagetemplatelibrary 快照产出 PNG",
           snap_png_ok and snap.get("width", 0) > 100
           and snap.get("height", 0) > 100, snap)
        ok("I-14 源图片字节未被修改",
           source.is_file() and sha256_file(source) == source_hash)
    finally:
        for template_id in dict.fromkeys(created_ids):
            try:
                call("POST", "/image/templates/delete", {"id": template_id})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
