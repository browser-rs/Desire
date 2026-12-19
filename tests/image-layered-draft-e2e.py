#!/usr/bin/env python3
r"""ImagePro 分层崩溃草稿与按文档隔离草稿键 E2E（v0.9.45 I-16）。

覆盖：
- 打开 PNG，构造 5 层（像素+蒙版、文字、形状+矢量蒙版+专业滤镜、调整层）+
  非破坏 crop；`action:"draft" op:"save"` 写结构化 `.draft` 目录（draft.json +
  layers/<uuid>.png + masks/<uuid>.png），状态/响应返回旧键与新增
  structured/legacy/layers/kind/bytes/path/structuredPath；无旧像素 .png，
  校验 contentHash/资产 sha256/往返 manifest 字段；
- 重新打开同一文件的新会话自动恢复：层数/ID/文字/形状/调整/滤镜/蒙版/裁切保持，
  导出像素与保存前一致，恢复后 dirty=true 且文字层仍可编辑；
- 源 PNG 的 sha256+mtime 在草稿保存/恢复/回退期间不变；
- revert / save / discard 同时清除结构化与旧像素两代草稿（并清临时/备份目录）；
- 损坏结构化（坏 draft.json / 缺 layer png）+ 旧像素草稿 → 回退单层 + 提示
  draft-fallback-pixel，损坏结构化目录不删除；
- 两个未命名会话 key 为 untitled-<session-id> 互不覆盖；旧全局 untitled 像素
  草稿仅作一次性迁移回退；
- 工程包作为草稿键时工程目录只读不变；
- 快照 imagelayereddraft。

用法：python3 tests/image-layered-draft-e2e.py（run-targeted image-layered-draft）
前置：封闭实例（run-targeted 起）。不占前台、不联网。
"""
import hashlib
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import (call, ok, require_hermetic, finish,  # noqa: E402
                               snapshot_ok)

ROOT = pathlib.Path(__file__).resolve().parents[1]


def draft_hash(key: str) -> str:
    value = 1469598103934665603
    for byte in key.encode("utf-8"):
        value ^= byte
        value = (value * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    return f"{value:016x}"


def png_chunk(tag: bytes, data: bytes) -> bytes:
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def make_png(width: int, height: int, seed: int = 0) -> bytes:
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            r = (x * 3 + seed * 17) % 256
            g = (y * 4 + seed * 11) % 256
            b = ((x ^ y) * 2 + seed * 7) % 256
            row += bytes((r, g, b))
        rows.append(bytes(row))
    return (b"\x89PNG\r\n\x1a\n"
            + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + png_chunk(b"IDAT", zlib.compress(b"".join(rows)))
            + png_chunk(b"IEND", b""))


def decode_png_rgba(path: pathlib.Path):
    data = pathlib.Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, width, height, depth, ctype, interlace = 8, 0, 0, 0, 0, 0
    idat = b""
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        tag = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if tag == b"IHDR":
            width, height, depth, ctype, _, _, interlace = struct.unpack(
                ">IIBBBBB", body)
        elif tag == b"IDAT":
            idat += body
        elif tag == b"IEND":
            break
    if depth != 8 or interlace != 0 or ctype not in (0, 2, 4, 6):
        raise ValueError(f"unsupported PNG depth={depth} ctype={ctype} interlace={interlace}")
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[ctype]
    raw = zlib.decompress(idat)
    stride = width * channels
    rows, prev, off = [], bytearray(stride), 0
    for _ in range(height):
        filt = raw[off]
        off += 1
        line = bytearray(raw[off:off + stride])
        off += stride
        for i in range(stride):
            left = line[i - channels] if i >= channels else 0
            up = prev[i]
            up_left = prev[i - channels] if i >= channels else 0
            if filt == 1:
                line[i] = (line[i] + left) & 0xFF
            elif filt == 2:
                line[i] = (line[i] + up) & 0xFF
            elif filt == 3:
                line[i] = (line[i] + ((left + up) // 2)) & 0xFF
            elif filt == 4:
                p = left + up - up_left
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - up_left)
                pred = left if (pa <= pb and pa <= pc) else (up if pb <= pc else up_left)
                line[i] = (line[i] + pred) & 0xFF
        rows.append(bytes(line))
        prev = line
    rgba = bytearray()
    for row in rows:
        for x in range(width):
            if ctype == 6:
                rgba += row[x * 4:x * 4 + 4]
            elif ctype == 2:
                rgba += row[x * 3:x * 3 + 3] + b"\xff"
            elif ctype == 0:
                value = row[x]
                rgba += bytes((value, value, value, 255))
            else:
                value, alpha = row[x * 2], row[x * 2 + 1]
                rgba += bytes((value, value, value, alpha))
    return width, height, bytes(rgba)


def sha(path: pathlib.Path) -> str:
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def file_state(path: pathlib.Path):
    p = pathlib.Path(path)
    return (sha(p), p.stat().st_mtime_ns)


def tree_hash(root: pathlib.Path) -> str:
    parts = []
    if not root.exists():
        return ""
    for item in sorted(root.rglob("*")):
        if item.is_file():
            parts.append(f"{item.relative_to(root)}:{sha(item)}")
    return "|".join(parts)


def raw_pixel_hash(path: pathlib.Path):
    width, height, rgba = decode_png_rgba(path)
    return width, height, hashlib.sha256(rgba).hexdigest()


def get_state(session=None):
    query = f"?session={session}" if session else ""
    return call("GET", f"/image/state{query}")


def open_file(path: pathlib.Path, exclude=()):
    before = set(exclude)
    res = call("POST", "/open-file", {"path": str(path)})
    deadline = time.time() + 30
    sid = None
    while time.time() < deadline:
        st = get_state()
        for entry in st.get("sessions") or []:
            raw = entry.get("file") or ""
            if not raw:
                continue
            try:
                same = pathlib.Path(raw).resolve() == path.resolve()
            except OSError:
                same = False
            if same and entry.get("id") not in before:
                sid = entry.get("id")
                break
        if sid:
            break
        time.sleep(.25)
    return res, sid


def main() -> int:
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    data_root = pathlib.Path(data_dir)
    drafts_dir = data_root / "ImageEditorDrafts"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i16-draft-"))
    created_keys = set()

    def edit(session, **body):
        return call("POST", "/image/edit", {"session": session, **body})

    def draft(session, op="status"):
        return edit(session, action="draft", op=op)

    def export_png(session, name):
        target = work / name
        if target.exists():
            target.unlink()
        res = edit(session, action="export", path=str(target), format="png")
        return target, res

    def remove_draft(key):
        h = draft_hash(key)
        for path in (drafts_dir / f"{h}.draft", drafts_dir / f"{h}.png"):
            try:
                if path.is_dir() and not path.is_symlink():
                    shutil.rmtree(path, ignore_errors=True)
                elif path.exists() or path.is_symlink():
                    path.unlink()
            except OSError:
                pass
        for pattern in (f".{h}.draft.tmp-*", f".{h}.draft.old-*"):
            for child in drafts_dir.glob(pattern):
                shutil.rmtree(child, ignore_errors=True)

    def cleanup():
        try:
            st = call("GET", "/state")
            tabs = st.get("tabs") or []
            for index in range(len(tabs) - 1, -1, -1):
                url = tabs[index].get("url") or ""
                if "imageEditor" in url:
                    call("POST", "/close-tab", {"index": index})
        except Exception:
            pass
        for key in list(created_keys) + ["untitled"]:
            remove_draft(key)
        shutil.rmtree(work, ignore_errors=True)

    try:
        # ---------- 1) 主场景：5 层 + 蒙版/文字/形状/调整/滤镜/crop 草稿保存 ----------
        fixture = work / "main-draft.png"
        fixture.write_bytes(make_png(120, 80, seed=1))
        created_keys.add(str(fixture))
        source_before = file_state(fixture)
        opened, sid = open_file(fixture)
        ok("I-16 打开主测试图并拿到会话",
           opened.get("error") is None and bool(sid), opened)
        if not sid:
            return 1
        base_state = get_state(sid)
        base_layer = next((l for l in base_state.get("layers") or []
                           if l.get("active")), None)
        ok("I-16 初始单层 base", base_layer is not None
           and len(base_state.get("layers") or []) == 1, base_state.get("layers"))
        base_id = base_layer["id"]

        filtered = edit(sid, action="filter", name="mono")
        added = edit(sid, action="layer", op="add", name="Overlay")
        overlay_state = get_state(sid)
        overlay = next((l for l in overlay_state.get("layers") or []
                        if l.get("active")), None)
        overlay_id = overlay["id"] if overlay else ""
        filled = edit(sid, action="fill", color="#CC3366FF")
        selected = edit(sid, action="select", kind="rect", rect=[10, 8, 70, 48])
        masked = edit(sid, action="mask", source="selection", target="layerMask")
        edit(sid, action="select", kind="clear")
        text_res = edit(sid, action="text", text="Crash Draft", at=[12, 20],
                        size=16, color="#FFFFFFFF", weight="bold")
        text_id = text_res.get("layer") or ""
        shape_res = edit(sid, action="shape", kind="rectangle",
                         **{"from": [8, 8], "to": [60, 44]},
                         stroke="#00FF00FF", width=2, fill="#112233FF")
        shape_id = shape_res.get("layer") or ""
        pro_added = edit(sid, action="profilter", op="add",
                         kind="gaussianBlur", radius=2)
        vector = edit(sid, action="vectormask", points=[
            {"x": 0.2, "y": 0.2}, {"x": 0.8, "y": 0.2}, {"x": 0.5, "y": 0.8}])
        adjust_res = edit(sid, action="adjust", asLayer=True, name="Warm Grade",
                          exposure=-0.5, temperature=20)
        adjust_id = adjust_res.get("adjustmentLayer") or ""
        crop = edit(sid, action="setcrop", rect=[4, 4, 100, 64])
        ok("I-16 构造像素/蒙版/文字/形状/矢量蒙版/专业滤镜/调整层/crop 成功",
           filtered.get("ok") is True and added.get("ok") is True
           and filled.get("ok") is True and selected.get("ok") is True
           and masked.get("ok") is True and text_res.get("ok") is True
           and shape_res.get("ok") is True and pro_added.get("count") == 1
           and vector.get("ok") is True and adjust_res.get("ok") is True
           and crop.get("ok") is True and crop.get("cropWidth") == 100
           and crop.get("cropHeight") == 64,
           (filtered, added, filled, masked, text_res, shape_res, pro_added,
            vector, adjust_res, crop))
        pre = get_state(sid)
        pre_layers = pre.get("layers") or []
        pre_by_id = {l.get("id"): l for l in pre_layers}
        pre_base = pre_by_id.get(base_id, {})
        pre_overlay = pre_by_id.get(overlay_id, {})
        pre_text = pre_by_id.get(text_id, {})
        pre_shape = pre_by_id.get(shape_id, {})
        pre_adjust = pre_by_id.get(adjust_id, {})
        pre_shape_points = len((pre_shape.get("vectorMask") or {}).get("points") or [])
        ok("I-16 保存前 5 层状态可读（filter/mask/text/shape/adjust/vectorMask）",
           len(pre_layers) == 5 and bool(base_id) and bool(overlay_id)
           and bool(text_id) and bool(shape_id) and bool(adjust_id)
           and pre_base.get("filter") == "mono"
           and pre_overlay.get("mask") is True
           and pre_text.get("text") is True
           and pre_shape.get("shape") is True
           and pre_shape.get("shapeKind") == "rectangle"
           and pre_shape_points == 3
           and pre_adjust.get("adjustment") is True
           and pre_adjust.get("adjust") is True,
           pre_layers)
        before_png, before_export = export_png(sid, "before-draft.png")
        ok("I-16 草稿保存前导出成功（裁切 100×64）",
           before_export.get("ok") is True and before_png.is_file()
           and raw_pixel_hash(before_png)[:2] == (100, 64), before_export)
        before_dims = raw_pixel_hash(before_png)
        before_state = get_state(sid)

        saved = draft(sid, "save")
        ok("I-16 draft save 返回结构化结果（旧键 ok + 新增 structured/layers/kind/bytes）",
           saved.get("ok") is True and saved.get("structured") is True
           and saved.get("legacy") is False and saved.get("layers") == 5
           and saved.get("kind") == "structured" and saved.get("bytes", 0) > 0
           and bool(saved.get("path")) and bool(saved.get("structuredPath")),
           saved)
        status = draft(sid, "status")
        ok("I-16 status 兼容旧键 exists/modified/path 并追加结构化字段",
           status.get("ok") is True and status.get("exists") is True
           and status.get("structured") is True and status.get("legacy") is False
           and status.get("layers") == 5 and status.get("kind") == "structured"
           and status.get("bytes", 0) > 0 and status.get("modified", 0) > 0
           and bool(status.get("path")) and bool(status.get("structuredPath"))
           and bool(status.get("legacyPath")),
           status)

        structured_dir = pathlib.Path(status.get("structuredPath") or "")
        legacy_path = pathlib.Path(status.get("legacyPath") or "")
        ok("I-16 结构化草稿目录存在，旧像素 .png 已移除且无 temp/old 残留",
           structured_dir.is_dir() and (structured_dir / "draft.json").is_file()
           and not legacy_path.exists()
           and not list(drafts_dir.glob(f".{draft_hash(str(fixture))}.draft.tmp-*"))
           and not list(drafts_dir.glob(f".{draft_hash(str(fixture))}.draft.old-*")),
           (structured_dir, legacy_path))
        envelope = {}
        if (structured_dir / "draft.json").is_file():
            envelope = json.loads((structured_dir / "draft.json").read_text(encoding="utf-8"))
        manifest = envelope.get("manifest") or {}
        layer_by_id = {layer.get("id"): layer for layer in manifest.get("layers") or []}
        expected_bitmaps = {l["id"]: f"layers/{l['id']}.png"
                            for l in manifest.get("layers") or []
                            if l.get("hasBitmap") and not l.get("isAdjustment")}
        expected_masks = {l["id"]: f"masks/{l['id']}.png"
                          for l in manifest.get("layers") or []
                          if l.get("hasMask")}
        ok("I-16 draft.json schema/version/sourceKey/contentHash 与 manifest 字段完整",
           envelope.get("version") == 1
           and envelope.get("sourceKey") == str(fixture)
           and len(envelope.get("contentHash") or "") == 64
           and len(manifest.get("layers") or []) == 5
           and manifest.get("cropX") == 4 and manifest.get("cropY") == 4
           and manifest.get("cropWidth") == 100 and manifest.get("cropHeight") == 64
           and layer_by_id.get(base_id, {}).get("filter") == "mono"
           and layer_by_id.get(overlay_id, {}).get("hasMask") is True
           and (layer_by_id.get(text_id, {}).get("textSpec") or {}).get("text") == "Crash Draft"
           and (layer_by_id.get(text_id, {}).get("textSpec") or {}).get("fontSize") == 16
           and (layer_by_id.get(shape_id, {}).get("shapeSpec") or {}).get("kind") == "rectangle"
           and len(layer_by_id.get(shape_id, {}).get("proFilters") or []) == 1
           and len((layer_by_id.get(shape_id, {}).get("vectorMask") or {}).get("points") or []) == 3
           and layer_by_id.get(adjust_id, {}).get("isAdjustment") is True
           and layer_by_id.get(adjust_id, {}).get("hasBitmap") is False
           and abs(((layer_by_id.get(adjust_id, {}).get("adjust") or {}).get("exposure") or 0) + 0.5) < 1e-6,
           (envelope.get("version"), envelope.get("sourceKey"),
            manifest.get("cropWidth"), list(layer_by_id)))
        assets_ok = True
        asset_detail = []
        expected_files = {"draft.json"}
        for row in (envelope.get("bitmaps") or []):
            lid = row.get("layerID")
            asset_path = structured_dir / str(row.get("fileName") or "")
            expected_files.add(str(row.get("fileName") or ""))
            data = asset_path.read_bytes() if asset_path.is_file() else b""
            if (lid not in expected_bitmaps
                    or row.get("fileName") != expected_bitmaps.get(lid)
                    or len(data) != row.get("bytes")
                    or hashlib.sha256(data).hexdigest() != row.get("sha256")):
                assets_ok = False
                asset_detail.append(("bitmap", lid, row.get("fileName")))
        for row in (envelope.get("masks") or []):
            lid = row.get("layerID")
            asset_path = structured_dir / str(row.get("fileName") or "")
            expected_files.add(str(row.get("fileName") or ""))
            data = asset_path.read_bytes() if asset_path.is_file() else b""
            if (lid not in expected_masks
                    or row.get("fileName") != expected_masks.get(lid)
                    or len(data) != row.get("bytes")
                    or hashlib.sha256(data).hexdigest() != row.get("sha256")):
                assets_ok = False
                asset_detail.append(("mask", lid, row.get("fileName")))
        present_files = {str(p.relative_to(structured_dir))
                         for p in structured_dir.rglob("*") if p.is_file()}
        ok("I-16 bitmaps/masks 资产与 hasBitmap/hasMask 一一对应且 sha256 校验通过",
           assets_ok and present_files == expected_files
           and len(envelope.get("bitmaps") or []) == len(expected_bitmaps)
           and len(envelope.get("masks") or []) == len(expected_masks)
           and len(envelope.get("masks") or []) == 1,
           (asset_detail, present_files, expected_files))
        ok("I-16 草稿保存后源 PNG 只读（sha256+mtime 不变）",
           file_state(fixture) == source_before)

        # ---------- 2) 新会话自动恢复：层/文字/形状/调整/滤镜/蒙版/裁切 + 像素一致 ----------
        opened2, sid2 = open_file(fixture, exclude={sid})
        restored = get_state(sid2) if sid2 else {}
        restored_layers = restored.get("layers") or []
        restored_by_id = {l.get("id"): l for l in restored_layers}
        ok("I-16 新会话自动恢复 5 层且 dirty=true",
           opened2.get("error") is None and bool(sid2)
           and len(restored_layers) == 5 and restored.get("dirty") is True,
           (opened2, sid2, len(restored_layers), restored.get("dirty")))
        if not sid2:
            return 1
        ok("I-16 恢复保留文字/形状/调整/滤镜/蒙版/矢量蒙版规格与层 ID",
           restored_by_id.get(base_id, {}).get("filter") == "mono"
           and restored_by_id.get(overlay_id, {}).get("mask") is True
           and (restored_by_id.get(text_id, {}).get("text") is True)
           and (restored_by_id.get(text_id, {}).get("textStyle") or {}).get("weight") == "bold"
           and (restored_by_id.get(text_id, {}).get("textStyle") or {}).get("fontSize") == 16
           and restored_by_id.get(shape_id, {}).get("shape") is True
           and restored_by_id.get(shape_id, {}).get("shapeKind") == "rectangle"
           and ((restored_by_id.get(shape_id, {}).get("vectorMask") or {}).get("points") == 3)
           and restored_by_id.get(adjust_id, {}).get("adjustment") is True
           and restored_by_id.get(adjust_id, {}).get("adjust") is True,
           restored_layers)
        restored_png, restored_export = export_png(sid2, "after-restore.png")
        ok("I-16 恢复后导出尺寸/像素与草稿保存前完全一致",
           restored_export.get("ok") is True and restored_png.is_file()
           and raw_pixel_hash(restored_png) == before_dims,
           (restored_export, raw_pixel_hash(restored_png) if restored_png.is_file() else None,
            before_dims))
        ok("I-16 恢复后源 PNG 仍只读不变", file_state(fixture) == source_before)
        edited_text = edit(sid2, action="text", layer=text_id, text="Edited Draft")
        ok("I-16 恢复后的文字层仍可编辑（textSpec 真正还原而非拍平）",
           edited_text.get("ok") is True and edited_text.get("edited") is True,
           edited_text)

        # ---------- 3) revert 清两代草稿（人为补一个旧像素 .png 同时清） ----------
        legacy_path.write_bytes(fixture.read_bytes())
        reverted = edit(sid2, action="revert")
        revert_status = draft(sid2, "status")
        ok("I-16 revert 清结构化+旧像素两代草稿并回到单层",
           reverted.get("ok") is True
           and revert_status.get("exists") is False
           and revert_status.get("structured") is False
           and revert_status.get("legacy") is False
           and not structured_dir.exists() and not legacy_path.exists()
           and len(get_state(sid2).get("layers") or []) == 1,
           (reverted, revert_status))
        ok("I-16 revert 不改源 PNG",
           file_state(fixture) == source_before)

        # ---------- 4) 损坏结构化（bad draft.json）+ 旧像素 → 回退单层 + 提示 ----------
        bad_fixture = work / "fallback-json.png"
        bad_fixture.write_bytes(make_png(120, 80, seed=2))
        created_keys.add(str(bad_fixture))
        bad_source = file_state(bad_fixture)
        _, bad_sid = open_file(bad_fixture)
        edit(bad_sid, action="layer", op="add", name="Second")
        edit(bad_sid, action="fill", color="#00AAFFFF")
        bad_saved = draft(bad_sid, "save")
        bad_status = draft(bad_sid, "status")
        bad_dir = pathlib.Path(bad_status.get("structuredPath") or "")
        bad_legacy = pathlib.Path(bad_status.get("legacyPath") or "")
        (bad_dir / "draft.json").write_text("{broken", encoding="utf-8")
        bad_legacy.write_bytes(bad_fixture.read_bytes())
        corrupt_status = draft(bad_sid, "status")
        ok("I-16 坏 draft.json + 旧像素：status structured=false/legacy=true/code=draft-invalid",
           bad_saved.get("ok") is True
           and corrupt_status.get("structured") is False
           and corrupt_status.get("legacy") is True
           and corrupt_status.get("kind") == "pixel"
           and corrupt_status.get("layers") == 1
           and corrupt_status.get("code") == "draft-invalid"
           and corrupt_status.get("notice") == "draft-fallback-pixel"
           and corrupt_status.get("structuredExists") is True,
           (bad_saved, corrupt_status))
        bad_restore = draft(bad_sid, "restore")
        bad_state = get_state(bad_sid)
        ok("I-16 坏结构化→restore 回退旧像素单层并提示 draft-fallback-pixel",
           bad_restore.get("ok") is True
           and bad_restore.get("structured") is False
           and bad_restore.get("legacy") is True
           and bad_restore.get("layers") == 1
           and bad_restore.get("kind") == "pixel"
           and bad_restore.get("code") == "draft-fallback-pixel"
           and len(bad_state.get("layers") or []) == 1
           and (bad_state.get("width"), bad_state.get("height")) == (120, 80),
           (bad_restore, len(bad_state.get("layers") or [])))
        ok("I-16 损坏结构化目录未被删除（保留 draft.json 原样）且源只读",
           bad_dir.is_dir()
           and (bad_dir / "draft.json").read_text(encoding="utf-8") == "{broken"
           and file_state(bad_fixture) == bad_source)

        # ---------- 5) 结构化缺 layer png → 回退旧像素 ----------
        miss_fixture = work / "fallback-missing.png"
        miss_fixture.write_bytes(make_png(96, 64, seed=3))
        created_keys.add(str(miss_fixture))
        _, miss_sid = open_file(miss_fixture)
        edit(miss_sid, action="layer", op="add", name="Second")
        edit(miss_sid, action="fill", color="#FFAA00FF")
        miss_saved = draft(miss_sid, "save")
        miss_status = draft(miss_sid, "status")
        miss_dir = pathlib.Path(miss_status.get("structuredPath") or "")
        miss_legacy = pathlib.Path(miss_status.get("legacyPath") or "")
        layer_files = sorted((miss_dir / "layers").glob("*.png"))
        if layer_files:
            layer_files[0].unlink()
        miss_legacy.write_bytes(miss_fixture.read_bytes())
        miss_corrupt = draft(miss_sid, "status")
        ok("I-16 缺 layer png → status 识别 draft-invalid 并给出像素回退",
           miss_saved.get("ok") is True and bool(layer_files)
           and miss_corrupt.get("structured") is False
           and miss_corrupt.get("legacy") is True
           and miss_corrupt.get("code") == "draft-invalid"
           and miss_corrupt.get("notice") == "draft-fallback-pixel",
           (miss_saved, miss_corrupt, len(layer_files)))
        miss_restore = draft(miss_sid, "restore")
        ok("I-16 缺 layer png→restore 回退旧像素单层并提示",
           miss_restore.get("ok") is True
           and miss_restore.get("structured") is False
           and miss_restore.get("layers") == 1
           and miss_restore.get("code") == "draft-fallback-pixel"
           and len(get_state(miss_sid).get("layers") or []) == 1,
           miss_restore)

        # ---------- 6) save 清两代草稿 ----------
        save_fixture = work / "save-clears.png"
        save_fixture.write_bytes(make_png(80, 60, seed=4))
        created_keys.add(str(save_fixture))
        save_source_before = sha(save_fixture)
        _, save_sid = open_file(save_fixture)
        edit(save_sid, action="layer", op="add", name="Second")
        edit(save_sid, action="fill", color="#44CC88FF")
        save_draft = draft(save_sid, "save")
        save_status = draft(save_sid, "status")
        save_dir = pathlib.Path(save_status.get("structuredPath") or "")
        save_legacy = pathlib.Path(save_status.get("legacyPath") or "")
        save_legacy.write_bytes(save_fixture.read_bytes())
        saved_file = edit(save_sid, action="save")
        save_after = draft(save_sid, "status")
        ok("I-16 正式 save 清除结构化+旧像素两代草稿",
           save_draft.get("ok") is True and save_draft.get("structured") is True
           and saved_file.get("ok") is True
           and save_after.get("exists") is False
           and save_after.get("structured") is False
           and save_after.get("legacy") is False
           and not save_dir.exists() and not save_legacy.exists(),
           (save_draft, saved_file, save_after))
        ok("I-16 save 后源文件确实已写入新像素（不再是原图）",
           save_fixture.is_file() and sha(save_fixture) != save_source_before
           and get_state(save_sid).get("dirty") is False,
           get_state(save_sid).get("dirty"))

        # ---------- 7) discard 清两代草稿且不改文档 ----------
        discard_fixture = work / "discard.png"
        discard_fixture.write_bytes(make_png(80, 60, seed=5))
        created_keys.add(str(discard_fixture))
        _, discard_sid = open_file(discard_fixture)
        edit(discard_sid, action="layer", op="add", name="Keep Me")
        discard_save = draft(discard_sid, "save")
        discard_status = draft(discard_sid, "status")
        discard_dir = pathlib.Path(discard_status.get("structuredPath") or "")
        discard_legacy = pathlib.Path(discard_status.get("legacyPath") or "")
        discard_legacy.write_bytes(discard_fixture.read_bytes())
        discarded = draft(discard_sid, "discard")
        ok("I-16 discard 清除两代草稿、返回状态且保持当前文档内容",
           discard_save.get("ok") is True and discarded.get("ok") is True
           and discarded.get("exists") is False
           and discarded.get("structured") is False
           and discarded.get("legacy") is False
           and not discard_dir.exists() and not discard_legacy.exists()
           and len(get_state(discard_sid).get("layers") or []) == 2,
           (discard_save, discarded))

        # ---------- 8) 两个未命名会话互不覆盖 + 旧全局 untitled 一次性迁移 ----------
        u1_fixture = work / "untitled-seed-a.png"
        u2_fixture = work / "untitled-seed-b.png"
        u1_fixture.write_bytes(make_png(64, 48, seed=6))
        u2_fixture.write_bytes(make_png(64, 48, seed=7))
        created_keys.update([str(u1_fixture), str(u2_fixture)])
        _, u1_sid = open_file(u1_fixture)
        _, u2_sid = open_file(u2_fixture)
        new1 = edit(u1_sid, action="newdoc", width=64, height=48, name="Untitled A")
        new2 = edit(u2_sid, action="newdoc", width=64, height=48, name="Untitled B")
        created_keys.update([f"untitled-{u1_sid}", f"untitled-{u2_sid}"])
        edit(u1_sid, action="layer", op="add", name="A-second")
        edit(u1_sid, action="fill", color="#FF0000FF")
        edit(u2_sid, action="layer", op="add", name="B-second")
        edit(u2_sid, action="layer", op="add", name="B-third")
        edit(u2_sid, action="fill", color="#00FF00FF")
        u1_save = draft(u1_sid, "save")
        u2_save = draft(u2_sid, "save")
        u1_status = draft(u1_sid, "status")
        u2_status = draft(u2_sid, "status")
        ok("I-16 两个未命名会话 key 为 untitled-<id>，草稿互不覆盖",
           new1.get("ok") is True and new2.get("ok") is True
           and u1_save.get("ok") is True and u2_save.get("ok") is True
           and u1_status.get("structured") is True and u2_status.get("structured") is True
           and u1_status.get("layers") == 2 and u2_status.get("layers") == 3
           and u1_status.get("structuredPath") != u2_status.get("structuredPath")
           and (json.loads((pathlib.Path(u1_status["structuredPath"]) / "draft.json").read_text())
                .get("sourceKey") == f"untitled-{u1_sid}")
           and (json.loads((pathlib.Path(u2_status["structuredPath"]) / "draft.json").read_text())
                .get("sourceKey") == f"untitled-{u2_sid}"),
           (u1_save, u2_save, u1_status, u2_status))
        u1_discard = draft(u1_sid, "discard")
        u2_after = draft(u2_sid, "status")
        ok("I-16 丢弃未命名 A 不影响未命名 B 的结构化草稿",
           u1_discard.get("exists") is False
           and u2_after.get("structured") is True and u2_after.get("layers") == 3,
           (u1_discard, u2_after))
        # 旧全局 untitled 像素草稿作为一次性迁移回退
        global_legacy = drafts_dir / f"{draft_hash('untitled')}.png"
        global_legacy.write_bytes(u1_fixture.read_bytes())
        u2_discard = draft(u2_sid, "discard")
        legacy_restore = draft(u2_sid, "restore")
        u2_legacy_status = draft(u2_sid, "status")
        ok("I-16 旧全局 untitled 像素草稿仅作一次性迁移回退",
           u2_discard.get("exists") is False
           and legacy_restore.get("ok") is True
           and legacy_restore.get("kind") == "pixel"
           and legacy_restore.get("code") == "draft-fallback-pixel"
           and not global_legacy.exists()
           and u2_legacy_status.get("legacy") is True
           and len(get_state(u2_sid).get("layers") or []) == 1,
           (legacy_restore, u2_legacy_status))

        # ---------- 9) 工程路径为草稿键：工程包只读不变 ----------
        proj_fixture = work / "project-seed.png"
        proj_fixture.write_bytes(make_png(90, 70, seed=8))
        created_keys.add(str(proj_fixture))
        proj_dir = work / "draft-key.desimage"
        _, proj_sid = open_file(proj_fixture)
        edit(proj_sid, action="layer", op="add", name="Top")
        edit(proj_sid, action="fill", color="#0088FFFF")
        proj_saved = edit(proj_sid, action="project", op="save", path=str(proj_dir))
        proj_open = edit(proj_sid, action="project", op="open", path=str(proj_dir))
        created_keys.add(str(proj_dir))
        proj_tree = tree_hash(proj_dir)
        edit(proj_sid, action="layer", op="add", name="Unsaved")
        edit(proj_sid, action="fill", color="#FF00FFFF")
        proj_draft = draft(proj_sid, "save")
        proj_status = draft(proj_sid, "status")
        proj_unchanged = tree_hash(proj_dir) == proj_tree and proj_tree != ""
        proj_restore = draft(proj_sid, "restore")
        ok("I-16 工程文件只读：草稿按工程路径键保存/恢复，工程目录树不变",
           proj_saved.get("ok") is True and proj_open.get("ok") is True
           and proj_draft.get("ok") is True and proj_draft.get("structured") is True
           and proj_status.get("layers") == 3
           and pathlib.Path(proj_status.get("structuredPath") or "").parent == drafts_dir
           and (pathlib.Path(proj_status.get("structuredPath") or "") / "draft.json").is_file()
           and json.loads((pathlib.Path(proj_status.get("structuredPath") or "")
                           / "draft.json").read_text()).get("sourceKey") == str(proj_dir)
           and proj_unchanged and tree_hash(proj_dir) == proj_tree
           and proj_restore.get("ok") is True
           and len(get_state(proj_sid).get("layers") or []) == 3,
           (proj_saved, proj_open, proj_draft, proj_status, proj_unchanged, proj_restore))

        # ---------- 10) 快照 ----------
        snap_res, snap_ok = snapshot_ok("imagelayereddraft")
        ok("I-16 离屏快照 imagelayereddraft 可渲染为 PNG",
           snap_ok and snap_res.get("width", 0) >= 360
           and snap_res.get("height", 0) >= 320, snap_res)
    finally:
        cleanup()

    return finish()


if __name__ == "__main__":
    sys.exit(main())
