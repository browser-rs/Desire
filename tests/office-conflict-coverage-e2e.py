#!/usr/bin/env python3
"""办公源版本冲突保护全入口覆盖 E2E（v0.9.38 O-11）。

覆盖此前未接入资源的写入端点：DOCX revisions / comment / comment reply /
comment delete、PPTX crop-image / comments(delete)。过期 expectedSha256 全部
返回 source-changed，源文件与既有 .bak 字节不变；匹配摘要可正常写入并回
sourceSha256；officeconflict 离屏快照仍可拍。
用法：python3 tests/office-conflict-coverage-e2e.py（run-targeted office-conflict-coverage）
前置：封闭实例 + ffmpeg。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def make_docx(path):
    content_types = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"""
    doc = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:r><w:t>First paragraph</w:t></w:r></w:p>
<w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p>
</w:body></w:document>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", doc)


def zip_ok(path):
    try:
        with zipfile.ZipFile(path) as z:
            return z.testzip() is None
    except Exception:
        return False


def snapshot_files(folder, stem):
    result = {}
    for p in sorted(folder.glob(f"{stem}*")):
        if p.is_file():
            result[p.name] = sha(p)
    return result


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o11-conflict-"))
    doc = work / "coverage.docx"
    deck = work / "coverage.pptx"
    still = work / "photo.png"
    wrong = "f" * 64
    try:
        make_docx(doc)
        # 夹具：用旧无 expectedSha 路径建出修订 + 批注 + 回复
        edited = call("POST", "/documents/docx/edit", {
            "path": str(doc), "paragraph": 1, "value": "Revised text",
            "trackChanges": True, "author": "O11 Writer"})
        comment = call("POST", "/documents/docx/comment", {
            "path": str(doc), "paragraph": 0, "text": "Fixture comment", "author": "O11"})
        comment_id = comment.get("id")
        reply = call("POST", "/documents/docx/comment/reply", {
            "path": str(doc), "commentID": comment_id, "text": "Fixture reply", "author": "O11"})
        ok("DOCX 夹具含修订/批注/回复",
           edited.get("ok") is True and comment.get("ok") is True and reply.get("ok") is True
           and zip_ok(doc), (edited, comment, reply))
        if not comment_id:
            return 1
        doc_sha = sha(doc)
        doc_before = snapshot_files(work, "coverage.docx")

        doc_cases = [
            ("revisions", "/documents/docx/revisions",
             {"path": str(doc), "action": "accept", "expectedSha256": wrong}),
            ("comment-add", "/documents/docx/comment",
             {"path": str(doc), "paragraph": 0, "text": "SHOULD-NOT-WRITE",
              "author": "O11", "expectedSha256": wrong}),
            ("comment-reply", "/documents/docx/comment/reply",
             {"path": str(doc), "commentID": comment_id, "text": "SHOULD-NOT-WRITE",
              "author": "O11", "expectedSha256": wrong}),
            ("comment-delete", "/documents/docx/comment/delete",
             {"path": str(doc), "id": comment_id, "expectedSha256": wrong}),
        ]
        for label, path, body in doc_cases:
            res = call("POST", path, body)
            ok(f"DOCX {label} 过期 expectedSha256 → source-changed 且文件/备份不变",
               res.get("ok") is False and res.get("code") == "source-changed"
               and res.get("currentSha256") == doc_sha
               and sha(doc) == doc_sha
               and snapshot_files(work, "coverage.docx") == doc_before, res)

        # 匹配摘要仍可写入（缩窄到只接受修订）
        accepted = call("POST", "/documents/docx/revisions", {
            "path": str(doc), "action": "accept", "expectedSha256": doc_sha})
        ok("DOCX revisions 匹配摘要成功写入并回 sourceSha256",
           accepted.get("ok") is True and accepted.get("sourceSha256") == sha(doc)
           and accepted.get("sourceSha256") != doc_sha and zip_ok(doc), accepted)

        # PPTX 夹具：导出一页 + 图片页
        made_png = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=red:s=320x180", "-frames:v", "1", str(still),
        ], capture_output=True, text=True, timeout=60)
        exported = call("POST", "/documents/presentation/export", {
            "outline": "# O11 Deck\n## First\n- one", "path": str(work / "base.pptx")})
        added = call("POST", "/documents/presentation/image-slide", {
            "path": str(work / "base.pptx"), "imagePath": str(still), "output": str(deck)})
        ok("生成 PPTX 夹具（含图片页）",
           made_png.returncode == 0 and exported.get("ok") is True
           and added.get("ok") is True and deck.is_file(), (made_png.stderr[-120:], added))
        if not deck.is_file():
            return 1
        deck_sha = sha(deck)
        deck_before = snapshot_files(work, "coverage.pptx")
        pptx_cases = [
            ("crop-image", "/documents/pptx/crop-image",
             {"path": str(deck), "slide": 2, "imageIndex": 0,
              "crop": {"l": 0.1, "t": 0.05, "r": 0.2, "b": 0.15}, "inPlace": True,
              "expectedSha256": wrong}),
            ("comments-delete", "/documents/pptx/comments",
             {"path": str(deck), "slide": 1, "op": "delete", "idx": 1,
              "expectedSha256": wrong}),
        ]
        for label, path, body in pptx_cases:
            res = call("POST", path, body)
            ok(f"PPTX {label} 过期 expectedSha256 → source-changed 且文件/备份不变",
               res.get("ok") is False and res.get("code") == "source-changed"
               and res.get("currentSha256") == deck_sha
               and sha(deck) == deck_sha
               and snapshot_files(work, "coverage.pptx") == deck_before, res)

        cropped = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": 0.1, "t": 0.05, "r": 0.2, "b": 0.15}, "inPlace": True,
            "expectedSha256": deck_sha})
        ok("PPTX crop-image 匹配摘要成功写入并回 sourceSha256",
           cropped.get("ok") is True and cropped.get("sourceSha256") == sha(deck)
           and cropped.get("sourceSha256") != deck_sha and zip_ok(deck), cropped)

        snap = call("GET", "/panel/snapshot?name=officeconflict&width=480&height=340")
        snap_path = pathlib.Path(snap.get("path") or "")
        ok("officeconflict 离屏快照可拍（冲突 Sheet 视觉基线）",
           snap_path.is_file() and snap_path.stat().st_size > 100
           and snap.get("title") == "This file changed outside Desire", snap)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
