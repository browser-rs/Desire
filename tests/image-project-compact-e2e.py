#!/usr/bin/env python3
""".desimage 工程整理副本 E2E（v0.9.42 I-13）。

构造带孤儿文件的 .desimage → preview 只读统计 → apply 生成只含 manifest/期望层与蒙版
的新包并 exact 校验、源不变、覆盖/守卫/缺失/符号链接/坏 manifest/超限拒绝、快照
imageprojectcompact。封闭实例。
"""
import hashlib
import json
import os
import pathlib
import shutil
import struct
import sys
import tempfile
import uuid
import zipfile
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


def tree(root):
    root = pathlib.Path(root)
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(root.rglob("*")) if p.is_file()}


def make_project(root, layer_id, orphan=True):
    root.mkdir(parents=True)
    (root / "layers").mkdir()
    (root / "masks").mkdir()
    manifest = {
        "version": 1, "canvasWidth": 64, "canvasHeight": 48,
        "workingSpace": "sRGB", "bitDepth": 8,
        "activeLayerID": str(layer_id).upper(),
        "layers": [{"id": str(layer_id).upper(), "name": "Hero",
                    "hasBitmap": True, "hasMask": True}],
        "groups": [],
    }
    (root / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (root / "layers" / f"{layer_id.upper()}.png").write_bytes(png_bytes(8, 8, (20, 100, 220)))
    (root / "masks" / f"{layer_id.upper()}.png").write_bytes(png_bytes(8, 8, (240, 240, 240)))
    if orphan:
        (root / "layers" / "old-uuid.png").write_bytes(png_bytes(16, 16, (10, 20, 30)))
        (root / "junk.tmp").write_bytes(b"JUNK-TEMP-DATA" * 10)
        (root / "old").mkdir()
        (root / "old" / "leftover.bin").write_bytes(b"LEFT" * 25)


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i13-"))
    try:
        layer_id = str(uuid.uuid4()).upper()
        source = work / "Poster.desimage"
        make_project(source, layer_id, orphan=True)
        before_tree = tree(source)
        before_mtime = (source / "manifest.json").stat().st_mtime_ns
        expected_files = {"manifest.json", f"layers/{layer_id.upper()}.png",
                          f"masks/{layer_id.upper()}.png"}

        prev = call("POST", "/image/project/compact/preview", {"path": str(source)})
        orphan_names = {o.get("path") for o in prev.get("orphanFiles", [])}
        orphan_bytes = sum(o.get("bytes", 0) for o in prev.get("orphanFiles", []))
        ok("I-13 preview: counts/orphans/bytes/alreadyCompact",
           prev.get("ok") is True and prev.get("layerCount") == 1
           and prev.get("expectedCount") == 3 and prev.get("keptCount") == 3
           and prev.get("orphanCount") == 3
           and orphan_names == {"junk.tmp", "layers/old-uuid.png", "old/leftover.bin"}
           and prev.get("orphanBytes") == orphan_bytes
           and prev.get("totalBytes", 0) > prev.get("orphanBytes", 0)
           and prev.get("alreadyCompact") is False
           and prev.get("truncated") is False, prev)
        ok("I-13 preview: read-only source unchanged", tree(source) == before_tree)

        out = work / "Poster-compact.desimage"
        applied = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(out)})
        ok("I-13 apply: receipt counts/output",
           applied.get("ok") is True and applied.get("output") == str(out)
           and applied.get("keptFiles") == 3 and applied.get("removedFiles") == 3
           and applied.get("removedBytes") == prev.get("orphanBytes")
           and applied.get("alreadyCompact") is False
           and sorted(applied.get("files", [])) == sorted(expected_files), applied)
        out_tree = tree(out)
        ok("I-13 apply: output exact expected files only",
           set(out_tree.keys()) == expected_files, sorted(out_tree.keys()))
        src_tree = tree(source)
        ok("I-13 apply: referenced files byte-equal and manifest preserved",
           all(out_tree[k] == src_tree[k] for k in expected_files))
        ok("I-13 apply: source unchanged after apply",
           tree(source) == before_tree
           and (source / "manifest.json").stat().st_mtime_ns == before_mtime)
        ok("I-13 apply: temp/backup dirs cleaned from parent",
           not any(n.startswith(".Poster-compact.desimage") for n in os.listdir(work)),
           os.listdir(work))

        compact_prev = call("POST", "/image/project/compact/preview", {"path": str(out)})
        ok("I-13 compact source preview alreadyCompact",
           compact_prev.get("ok") is True and compact_prev.get("orphanCount") == 0
           and compact_prev.get("alreadyCompact") is True
           and compact_prev.get("orphanBytes") == 0, compact_prev)
        out2 = work / "Poster-compact2.desimage"
        compact_apply = call("POST", "/image/project/compact/apply", {
            "path": str(out), "output": str(out2)})
        ok("I-13 already-compact apply writes copy with removed 0",
           compact_apply.get("ok") is True and compact_apply.get("removedFiles") == 0
           and compact_apply.get("alreadyCompact") is True
           and set(tree(out2)) == expected_files, compact_apply)

        # Overwrite existing output directory atomically, old content gone.
        stale = work / "overwrite.desimage"
        stale.mkdir()
        (stale / "OLD-MARKER.txt").write_text("old")
        exist_res = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(stale)})
        ok("I-13 guard: existing output without overwrite output-exists",
           exist_res.get("ok") is False and exist_res.get("code") == "output-exists", exist_res)
        overwritten = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(stale), "overwrite": True})
        ok("I-13 overwrite: replaces existing dir cleanly",
           overwritten.get("ok") is True and set(tree(stale)) == expected_files
           and not (stale / "OLD-MARKER.txt").exists(), overwritten)
        ok("I-13 overwrite: no hidden temp/backup remains",
           not any(n.startswith(".overwrite.desimage") for n in os.listdir(work)),
           os.listdir(work))

        # Output path guards.
        same = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(source), "overwrite": True})
        ok("I-13 guard: output=source invalid-output",
           same.get("ok") is False and same.get("code") == "invalid-output", same)
        inside = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(source / "inner.desimage")})
        ok("I-13 guard: output inside source invalid-output",
           inside.get("ok") is False and inside.get("code") == "invalid-output", inside)
        wrong = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(work / "x.zip")})
        ok("I-13 guard: wrong extension invalid-output",
           wrong.get("ok") is False and wrong.get("code") == "invalid-output", wrong)
        noparent = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(work / "missing/x.desimage")})
        ok("I-13 guard: missing parent invalid-output",
           noparent.get("ok") is False and noparent.get("code") == "invalid-output", noparent)
        file_out = work / "file.desimage"
        file_out.write_text("not a dir")
        fileres = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(file_out), "overwrite": True})
        ok("I-13 guard: existing file invalid-output",
           fileres.get("ok") is False and fileres.get("code") == "invalid-output", fileres)
        link_out = work / "link.desimage"
        os.symlink(str(out), str(link_out))
        linkres = call("POST", "/image/project/compact/apply", {
            "path": str(source), "output": str(link_out), "overwrite": True})
        ok("I-13 guard: symlink output invalid-output",
           linkres.get("ok") is False and linkres.get("code") == "invalid-output", linkres)

        # Missing source/bad manifest/missing layer/symlink inside.
        missing = call("POST", "/image/project/compact/preview", {
            "path": str(work / "missing.desimage")})
        ok("I-13 guard: missing source project-not-found",
           missing.get("ok") is False and missing.get("code") == "project-not-found", missing)
        bad_manifest = work / "bad.desimage"
        shutil.copytree(source, bad_manifest)
        (bad_manifest / "manifest.json").write_text("{broken")
        badres = call("POST", "/image/project/compact/preview", {"path": str(bad_manifest)})
        ok("I-13 guard: bad manifest invalid-package",
           badres.get("ok") is False and badres.get("code") == "invalid-package", badres)
        missing_layer = work / "missing-layer.desimage"
        shutil.copytree(source, missing_layer)
        (missing_layer / "layers" / f"{layer_id.upper()}.png").unlink()
        mlres = call("POST", "/image/project/compact/preview", {"path": str(missing_layer)})
        ok("I-13 guard: missing referenced layer missing-files",
           mlres.get("ok") is False and mlres.get("code") == "missing-files", mlres)
        sym = work / "symlink-source.desimage"
        shutil.copytree(source, sym)
        os.symlink(str(out / "manifest.json"), str(sym / "linked"))
        symres = call("POST", "/image/project/compact/preview", {"path": str(sym)})
        ok("I-13 guard: symlink inside package symlink-rejected",
           symres.get("ok") is False and symres.get("code") == "symlink-rejected", symres)
        huge = work / "huge.desimage"
        shutil.copytree(source, huge)
        with open(huge / "huge.bin", "wb") as f:
            f.truncate(2 * 1024 * 1024 * 1024 + 1)
        huge_res = call("POST", "/image/project/compact/preview", {"path": str(huge)})
        ok("I-13 guard: over 2GB too-large",
           huge_res.get("ok") is False and huge_res.get("code") == "too-large", huge_res)

        snap, png = snapshot_ok("imageprojectcompact")
        ok("I-13 snapshot imageprojectcompact PNG", png, snap)
        return finish()
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
