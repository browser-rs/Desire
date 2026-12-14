#!/usr/bin/env python3
"""DOCX 段落插入/删除 E2E（v0.9.24 ⑦-2）。

桥 `/documents/docx/paragraph-ops` + `/documents/docx/parts` + editDocument docxOps：
插入 after/before（复制 pPr 样式）、删除顶层纯文本段、表格/域/书签段拒绝且文件不变、
批量原子、.bak 与 zip 完整、工具链调用与互斥校验。

用法：python3 tests/docx-paragraph-ops-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import hashlib
import json
import pathlib
import shutil
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


DOC = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body>
<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:rPr><w:b/></w:rPr><w:t>标题</w:t></w:r></w:p>
<w:p><w:r><w:t>正文</w:t></w:r></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r><w:t>表格单元格</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
<w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:t>域</w:t></w:r></w:p>
<w:p><w:bookmarkStart w:id="0" w:name="bm"/><w:r><w:t>书签段</w:t></w:r><w:bookmarkEnd w:id="0"/></w:p>
</w:body></w:document>"""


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
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", DOC)


def doc_hash(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def parts_texts(doc):
    resp = call("GET", "/documents/docx/parts?path=" + urllib.parse.quote(str(doc)))
    body = next((p for p in resp.get("parts") or [] if p.get("part") == "body"), {})
    return [(p.get("index"), p.get("text"), p.get("canInsertDelete")) for p in body.get("paragraphs") or []]


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print("✗ agent workspace 不可用")
        return 2
    folder = workspace / f"docx-para-e2e-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    doc = folder / "report.docx"
    try:
        make_docx(doc)
        listed = parts_texts(doc)
        ok("parts 列出正文段与容器/插删标记",
           len(listed) == 5 and listed[0][2] is True and listed[1][2] is True
           and listed[2][2] is False and listed[3][2] is False and listed[4][2] is False,
           listed)
        orig = doc_hash(doc)
        # 插入 after 第 2 段（正文）：应出现在第 3 位，且复制其段落样式（无 pPr）
        ins = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc),
            "ops": [{"op": "insertAfter", "paragraph": 2, "text": "新<段>"}]})
        ok("insertAfter 成功", ins.get("ok") is True and ins.get("applied") == 1, ins)
        with zipfile.ZipFile(doc) as z:
            xml = z.read("word/document.xml").decode("utf-8")
            ok("docx 压缩包完整", z.testzip() is None)
        ok("插入文本已转义并按位置写入", "新&lt;段&gt;" in xml)
        rows = parts_texts(doc)
        ok("parts 回读新段落顺序", len(rows) == 6 and rows[1][1] == "正文" and rows[2][1] == "新<段>", rows)
        # 在第 1 段（标题）前插入 → 复制 Heading1 pPr
        before = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc),
            "ops": [{"op": "insertBefore", "paragraph": 1, "text": "页首前言"}]})
        ok("insertBefore 成功", before.get("ok") is True and before.get("applied") == 1, before)
        with zipfile.ZipFile(doc) as z:
            xml = z.read("word/document.xml").decode("utf-8")
        ok("前插复制标题段样式", "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t xml:space=\"preserve\">页首前言</w:t></w:r></w:p>" in xml)
        rows = parts_texts(doc)
        ok("前插后顺序", rows[0][1] == "页首前言" and rows[1][1] == "标题", rows[:2])
        backup = doc.with_suffix(".docx.bak")
        ok(".bak 已生成", backup.is_file())
        if backup.is_file():
            old = zipfile.ZipFile(backup).read("word/document.xml").decode("utf-8")
            ok(".bak 是本次操作前内容", "页首前言" not in old and "新&lt;段&gt;" in old)
        # 删除刚插入的新段（现在第 4 段）
        rows = parts_texts(doc)
        target = next(i for i, r in enumerate(rows) if r[1] == "新<段>")
        deleted = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc), "ops": [{"op": "delete", "paragraph": target + 1}]})
        ok("delete 成功", deleted.get("ok") is True and deleted.get("applied") == 1, deleted)
        rows = parts_texts(doc)
        ok("删除后段落消失、其余保留", all(r[1] != "新<段>" for r in rows) and len(rows) == 6, rows)
        # 拒绝路径：表格 / 域 / 书签 / 越界 / 未知 op / 批量含只读（原子）
        before_hash = doc_hash(doc)
        table_index = next(i for i, r in enumerate(parts_texts(doc)) if r[1] == "表格单元格")
        field_index = next(i for i, r in enumerate(parts_texts(doc)) if r[1] == "域")
        bookmark_index = next(i for i, r in enumerate(parts_texts(doc)) if r[1] == "书签段")
        for label, idx in (("表格内", table_index), ("域", field_index), ("书签", bookmark_index)):
            resp = call("POST", "/documents/docx/paragraph-ops", {
                "path": str(doc), "ops": [{"op": "delete", "paragraph": idx + 1}]})
            ok(f"{label}段删除被拒且文件未变",
               resp.get("ok") is False and doc_hash(doc) == before_hash, resp)
        oob = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc), "ops": [{"op": "delete", "paragraph": 99}]})
        ok("越界段落被拒", oob.get("ok") is False and doc_hash(doc) == before_hash, oob)
        unknown = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc), "ops": [{"op": "move", "paragraph": 1}]})
        ok("未知 op 被拒", unknown.get("ok") is False, unknown)
        atomic = call("POST", "/documents/docx/paragraph-ops", {
            "path": str(doc),
            "ops": [{"op": "insertAfter", "paragraph": 1, "text": "不应落盘"},
                    {"op": "delete", "paragraph": field_index + 1}]})
        ok("批量含只读段整批拒绝且不半改",
           atomic.get("ok") is False and doc_hash(doc) == before_hash
           and "不应落盘" not in zipfile.ZipFile(doc).read("word/document.xml").decode("utf-8"),
           atomic)
        # editDocument docxOps（工具链）与互斥校验
        rel = str(doc.relative_to(workspace))
        tool = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel, "docxOps": [{"op": "insertAfter", "paragraph": 2, "text": "工具新增段"}]},
        }]})
        ok("editDocument docxOps 成功", tool.get("ok") is True and "paragraph op" in (tool.get("text") or ""),
           (tool.get("text") or "")[:200])
        ok("工具新增段回读", any(r[1] == "工具新增段" for r in parts_texts(doc)))
        mixed_hash = doc_hash(doc)
        mixed = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel,
                     "edits": [{"paragraph": 1, "value": "x"}],
                     "docxOps": [{"op": "delete", "paragraph": 2}]},
        }]})
        ok("docxOps 与 edits 混用被拒且文件未变",
           "cannot be combined" in (mixed.get("text") or "") and doc_hash(doc) == mixed_hash,
           (mixed.get("text") or "")[:200])
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\ndocx 段落增删 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
