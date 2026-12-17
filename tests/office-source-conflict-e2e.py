#!/usr/bin/env python3
"""DOCX/PPTX 源文件版本冲突保护 E2E（v0.9.32 O-03）。

夹具 DOCX 与导出 PPTX：非法/错误 expectedSha256 → source-changed/invalid 且源与
旧 .bak 逐字节不变；同 size/同 mtime 外部替换仍按摘要判冲突；匹配摘要保存成功、
写后 sourceSha256 可链式核对、.bak/zip/回读一致；缺失/缺文件/二次过期冲突；
`officeconflict` 离屏快照可拍。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/office-source-conflict-e2e.py
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def sha_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha_file(path):
    return sha_bytes(pathlib.Path(path).read_bytes())


def make_docx(path, paragraphs=("第一段", "第二段")):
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
    body = "".join(f"<w:p><w:r><w:t>{text}</w:t></w:r></w:p>" for text in paragraphs)
    doc_xml = ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<w:body>""" + body + "</w:body></w:document>")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("[Content_Types].xml", content_types)
        archive.writestr("_rels/.rels", rels)
        archive.writestr("word/document.xml", doc_xml)


def doc_xml(path):
    with zipfile.ZipFile(path) as archive:
        return archive.read("word/document.xml").decode("utf-8")


def zip_ok(path):
    try:
        with zipfile.ZipFile(path) as archive:
            return archive.testzip() is None
    except Exception:
        return False


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-office-version-"))
    doc = folder / "report.docx"
    backup = folder / "report.docx.bak"
    deck = folder / "deck.pptx"
    try:
        make_docx(doc)
        original_bytes = doc.read_bytes()
        original_sha = sha_bytes(original_bytes)
        ok("生成 DOCX 夹具", doc.is_file() and zip_ok(doc), str(doc))
        backup.write_bytes(b"old-backup-must-survive")

        # 1) 错误摘要 → 冲突且源/旧 .bak 不动
        wrong = "f" * 64
        r1 = call("POST", "/documents/docx/edit", {
            "path": str(doc), "expectedSha256": wrong,
            "edits": [{"paragraph": 1, "value": "不应写入"}]})
        ok("错误 expectedSha256 返回 source-changed 且不写源",
           r1.get("ok") is False and r1.get("code") == "source-changed"
           and r1.get("currentSha256") == original_sha
           and doc.read_bytes() == original_bytes,
           r1)
        ok("冲突时旧 .bak 逐字节保留、不新增写入",
           backup.read_bytes() == b"old-backup-must-survive"
           and "不应写入" not in doc_xml(doc), backup.read_bytes()[:40])

        # 2) 非法摘要格式
        bad = call("POST", "/documents/docx/edit", {
            "path": str(doc), "expectedSha256": "not-a-digest",
            "edits": [{"paragraph": 1, "value": "x"}]})
        ok("非法 expectedSha256 返回 invalid-source-sha256",
           bad.get("ok") is False and bad.get("code") == "invalid-source-sha256"
           and doc.read_bytes() == original_bytes, bad)

        # 3) 同 size / 同 mtime 替换内容 → 摘要不同仍冲突
        stat = os.stat(doc)
        same_size_different = b"X" * len(original_bytes)
        doc.write_bytes(same_size_different)
        os.utime(doc, ns=(stat.st_atime_ns, stat.st_mtime_ns))
        stat2 = os.stat(doc)
        same_meta = stat2.st_size == stat.st_size and stat2.st_mtime_ns == stat.st_mtime_ns
        r2 = call("POST", "/documents/docx/edit", {
            "path": str(doc), "expectedSha256": original_sha,
            "edits": [{"paragraph": 1, "value": "不应覆盖外部"}]})
        ok("同 size 同 mtime 外部替换仍被摘要冲突拦截",
           same_meta and r2.get("ok") is False and r2.get("code") == "source-changed"
           and r2.get("currentSha256") == sha_bytes(same_size_different)
           and doc.read_bytes() == same_size_different
           and backup.read_bytes() == b"old-backup-must-survive",
           (same_meta, r2))

        # 恢复原始 DOCX，匹配摘要保存成功（同时验证旧 .bak 被真正的备份覆盖）
        doc.write_bytes(original_bytes)
        os.utime(doc, ns=(stat.st_atime_ns, stat.st_mtime_ns))
        r3 = call("POST", "/documents/docx/edit", {
            "path": str(doc), "expectedSha256": original_sha,
            "edits": [{"paragraph": 1, "value": "已更新第一段"}]})
        new_sha = sha_file(doc)
        ok("匹配 expectedSha256 保存成功并返回新 sourceSha256",
           r3.get("ok") is True and r3.get("applied", 0) >= 1
           and r3.get("sourceSha256") == new_sha and new_sha != original_sha,
           r3)
        ok("成功保存后 .bak 为改动前源、zip 完整、独立 XML 回读命中",
           backup.read_bytes() == original_bytes and zip_ok(doc)
           and "已更新第一段" in doc_xml(doc) and "第一段" not in doc_xml(doc).replace("已更新第一段", ""),
           doc_xml(doc)[:200])

        # 4) 链式保存后用旧摘要 → 冲突且源/备份不动
        current_bytes = doc.read_bytes()
        external = b"Z" * len(current_bytes)
        doc.write_bytes(external)
        r4 = call("POST", "/documents/docx/edit", {
            "path": str(doc), "expectedSha256": original_sha,
            "edits": [{"paragraph": 2, "value": "不应覆盖"}]})
        ok("过期 expectedSha256 链式冲突且不碰源/备份",
           r4.get("ok") is False and r4.get("code") == "source-changed"
           and r4.get("currentSha256") == sha_bytes(external)
           and doc.read_bytes() == external
           and backup.read_bytes() == original_bytes, r4)
        doc.write_bytes(current_bytes)  # 恢复有效 DOCX

        # 5) paragraph-ops 同守护 + 缺失源/不存在路径
        ops = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc), "expectedSha256": new_sha,
            "ops": [{"op": "insertAfter", "paragraph": 1, "text": "新增段落"}]})
        ok("paragraph-ops 匹配摘要保存并更新 sourceSha256",
           ops.get("ok") is True and ops.get("sourceSha256") == sha_file(doc)
           and "新增段落" in doc_xml(doc), ops)
        newest_sha = sha_file(doc)
        missing_path = folder / "missing.docx"
        missing = call("POST", "/documents/docx/edit", {
            "path": str(missing_path), "expectedSha256": "a" * 64,
            "edits": [{"paragraph": 1, "value": "x"}]})
        ok("缺失源文件返回 source-missing 且不创建文件",
           missing.get("ok") is False and missing.get("code") == "source-missing"
           and not missing_path.exists(), missing)
        bad_path = call("POST", "/documents/docx/edit", {
            "path": str(doc), "expectedSha256": newest_sha.upper(),
            "edits": [{"paragraph": 1, "value": "大写摘要也应可用"}]})
        ok("expectedSha256 大小写归一化可用",
           bad_path.get("ok") is True and bad_path.get("sourceSha256") == sha_file(doc),
           bad_path)

        # 6) PPTX：生成 deck → 错误摘要拒绝 → 匹配摘要新增批注 → 旧摘要冲突
        made = call("POST", "/documents/presentation/export", {
            "outline": "# Conflict Deck\n## First\n- one\n## Second\n- two",
            "path": str(deck)})
        ok("生成 PPTX 夹具", made.get("ok") is True and deck.is_file(), made)
        deck_sha = sha_file(deck)
        deck_bytes = deck.read_bytes()
        bad_pptx = call("POST", "/documents/pptx/comments", {
            "path": str(deck), "slide": 1, "op": "add", "text": "不应写入",
            "author": "Rev", "expectedSha256": "1" * 64})
        ok("PPTX 批注过期摘要拒绝且不留 .bak/不改源",
           bad_pptx.get("ok") is False and bad_pptx.get("code") == "source-changed"
           and deck.read_bytes() == deck_bytes
           and not (folder / "deck.pptx.bak").exists(), bad_pptx)
        good_pptx = call("POST", "/documents/pptx/comments", {
            "path": str(deck), "slide": 1, "op": "add", "text": "Review note",
            "author": "Rev", "expectedSha256": deck_sha})
        ok("PPTX 批注匹配摘要保存成功并回 sourceSha256",
           good_pptx.get("ok") is True and good_pptx.get("sourceSha256") == sha_file(deck)
           and good_pptx.get("sourceSha256") != deck_sha and zip_ok(deck),
           good_pptx)
        read_back = call("POST", "/documents/presentation", {"path": str(deck)})
        ok("PPTX 独立回读含新批注且 .bak 为原 deck",
           "Review note" in json.dumps(read_back, ensure_ascii=False)
           and (folder / "deck.pptx.bak").read_bytes() == deck_bytes,
           read_back)
        stale_pptx = call("POST", "/documents/pptx/comments", {
            "path": str(deck), "slide": 1, "op": "delete", "idx": 1,
            "expectedSha256": deck_sha})
        ok("PPTX 链式旧摘要删除冲突且源不变",
           stale_pptx.get("ok") is False and stale_pptx.get("code") == "source-changed"
           and sha_file(deck) == good_pptx.get("sourceSha256"), stale_pptx)

        # 7) 离屏冲突 Sheet 快照
        snap = call("GET", "/panel/snapshot?name=officeconflict&width=480&height=340")
        snap_ok = bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file() \
            and pathlib.Path(snap.get("path", "")).stat().st_size > 100
        ok("officeconflict 离屏快照可拍",
           snap_ok and snap.get("code") == "source-changed"
           and snap.get("title") == "This file changed outside Desire", snap)
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n办公源文件版本冲突 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
