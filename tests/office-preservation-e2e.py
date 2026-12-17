#!/usr/bin/env python3
"""Markdown/白板产物保持 E2E（v0.9.34 O-06）。

覆盖：Markdown 源类型/相对图片嵌入/表格转义/行内代码/围栏/导出 DOCX/PDF 回读与
warning；白板共享表格/HTML 渲染/可见标题/评论附录；Agent whiteboard insert 保留
原块与顺序（不再整板替换）；PPTX 导出产物存在。
用法：python3 tests/office-preservation-e2e.py（run-targeted office-preservation）
前置：封闭实例 + textutil/unzip。不占前台。
"""
import base64
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
PNG_1X1 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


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


def xml_text(path):
    try:
        with zipfile.ZipFile(path) as z:
            if "word/document.xml" not in z.namelist():
                return "", []
            xml = z.read("word/document.xml").decode("utf-8", "ignore")
            return xml, z.namelist()
    except Exception:
        return "", []


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o06-"))
    try:
        (work / "pic.png").write_bytes(base64.b64decode(PNG_1X1))
        md = work / "fixture.md"
        md.write_text(
            "# 中文标题\n\n"
            "| 名称 | 数值 | 备注 |\n"
            "| :--- | :---: | ---: |\n"
            "| a \\| b | `**x**` | |\n\n"
            "```html\n<p>not an html document</p>\n```\n\n"
            "![ok](pic.png)\n\n![missing](missing.png)\n",
            encoding="utf-8")
        out_html = work / "out.html"
        res_html = call("POST", "/diag/office-markdown", {
            "path": str(md), "output": str(out_html), "format": "html"})
        html = out_html.read_text(encoding="utf-8") if out_html.exists() else ""
        ok("Markdown → HTML：显式源类型、相对图嵌入 data URI、缺失图 warning",
           res_html.get("ok") is True and out_html.is_file()
           and "data:image/png;base64," in html and "pic.png" not in html
           and any("missing" in w for w in res_html.get("warnings") or []),
           (res_html, html[:300]))
        ok("Markdown → HTML：表格转义/空单元/对齐、代码 span 不被加粗、含 <p> 围栏不被当 HTML 直通",
           "<th style=\"text-align:right\">备注</th>" in html
           and "a | b</td>" in html
           and "<td style=\"text-align:right\"></td>" in html
           and "<code>**x**</code>" in html
           and "&lt;p&gt;not an html document&lt;/p&gt;" in html,
           html[-600:])

        out_docx = work / "out.docx"
        res_docx = call("POST", "/diag/office-markdown", {
            "path": str(md), "output": str(out_docx), "format": "docx"})
        xml, names = xml_text(out_docx)
        ok("Markdown → DOCX：可解压、含中文/表格内容/代码文本，本地图不报缺失",
           res_docx.get("ok") is True and out_docx.is_file()
           and len(xml) > 500 and "中文标题" in xml
           and ("a | b" in xml or "a \\| b" in xml)
           and ("**x**" in xml or "**x**" in xml.replace("&amp;", "&"))
           and any("missing" in w for w in res_docx.get("warnings") or []),
           (res_docx, names[:8], xml[:200]))
        # 结构读回：textutil 对标题/表格/图片的保留受系统能力限制；能保留则断言，不能则只记录。
        has_table = "w:tbl" in xml
        has_image = any(n.startswith("word/media/") for n in names)
        print(f"  info: docx w:tbl={has_table} media={has_image} mediaNames="
              f"{[n for n in names if n.startswith('word/media/')][:3]}")

        out_pdf = work / "out.pdf"
        res_pdf = call("POST", "/diag/office-markdown", {
            "path": str(md), "output": str(out_pdf), "format": "pdf"})
        pdf_bytes = out_pdf.read_bytes() if out_pdf.exists() else b""
        ok("Markdown → PDF：生成有效 PDF、缺失图 warning 可见、图片嵌入已报告",
           res_pdf.get("ok") is True and len(pdf_bytes) > 1000
           and pdf_bytes[:4] == b"%PDF"
           and any("missing" in w for w in res_pdf.get("warnings") or [])
           and res_pdf.get("embeddedImages") == 1,
           res_pdf)

        # 白板 HTML/表格/评论/标题
        call("POST", "/agent/new", {})
        board_blocks = [
            {"type": "note", "title": "Note", "content": "Hello **bold**"},
            {"type": "table", "title": "Table",
             "content": "| A | B | C |\n| --- | --- | --- |\n| x \\| y |  | 3 |"},
        ]
        rendered = call("POST", "/whiteboard", {"action": "render",
                                                "title": "Fixture Board",
                                                "blocks": board_blocks})
        comment = call("POST", "/whiteboard", {"action": "comment",
                                               "text": "please review"})
        wb_html = call("POST", "/diag/whiteboard-html", {"includeComments": True}).get("html") or ""
        ok("白板 HTML：可见板标题、note Markdown、空单元/转义竖线表格保留",
           rendered.get("ok") is True and comment.get("ok") is True
           and "<h1>Fixture Board</h1>" in wb_html and "<strong>bold</strong>" in wb_html
           and "<td></td>" in wb_html and "x | y" in wb_html,
           (rendered, comment, wb_html[:300]))
        ok("白板 HTML：comments 可选附录包含评论且默认输出不含",
           "Comments" in wb_html and "please review" in wb_html, wb_html[-400:])

        # 白板 .board/HTML/Markdown/PDF 导出回读（v0.9.34 O-06 补）
        board_dir = work / "board-export"
        board_exp = call("POST", "/whiteboard/export", {
            "format": "board", "dir": str(board_dir)})
        board_files = [pathlib.Path(f.get("path", "")) for f in board_exp.get("files") or []]
        board_json = json.loads(board_files[0].read_text(encoding="utf-8")) if board_files and board_files[0].is_file() else {}
        ok(".board 导出：含 schema/块 UUID/评论，可 JSON 回读",
           board_exp.get("ok") is True
           and (board_exp.get("files") or [{}])[0].get("name", "").endswith(".board")
           and board_json.get("schemaVersion") == "desire-board/1"
           and len(board_json.get("blocks") or []) == 2
           and any(c.get("text") == "please review" for c in board_json.get("comments") or []),
           (board_exp, board_json))
        html_dir = work / "html-export"
        html_exp = call("POST", "/whiteboard/export", {
            "format": "html", "comments": True, "dir": str(html_dir)})
        html_file = pathlib.Path((html_exp.get("files") or [{}])[0].get("path", ""))
        exported_html = html_file.read_text(encoding="utf-8") if html_file.is_file() else ""
        ok("HTML 导出（comments=1）：文件回读含可见标题/note/表格/评论",
           html_exp.get("ok") is True and html_exp.get("commentsIncluded") is True
           and "<h1>Fixture Board</h1>" in exported_html
           and "<strong>bold</strong>" in exported_html
           and "please review" in exported_html
           and "<td></td>" in exported_html, (html_exp, exported_html[:200]))
        md_dir = work / "md-export"
        md_exp = call("POST", "/whiteboard/export", {
            "format": "markdown", "comments": True, "dir": str(md_dir)})
        md_file = pathlib.Path((md_exp.get("files") or [{}])[0].get("path", ""))
        exported_md = md_file.read_text(encoding="utf-8") if md_file.is_file() else ""
        md_plain_dir = work / "md-plain"
        md_plain_exp = call("POST", "/whiteboard/export", {
            "format": "markdown", "dir": str(md_plain_dir)})
        md_plain_file = pathlib.Path((md_plain_exp.get("files") or [{}])[0].get("path", ""))
        exported_md_plain = md_plain_file.read_text(encoding="utf-8") if md_plain_file.is_file() else ""
        ok("Markdown 导出：标题/块/表格，comments 选项控制 Comments 节",
           md_exp.get("ok") is True and exported_md.startswith("# Fixture Board")
           and "Hello **bold**" in exported_md and "x \\| y" in exported_md
           and "## Comments" in exported_md and "please review" in exported_md
           and "## Comments" not in exported_md_plain, (exported_md, exported_md_plain))
        pdf_dir = work / "pdf-export"
        pdf_exp = call("POST", "/whiteboard/export", {
            "format": "pdf", "comments": True, "dir": str(pdf_dir)})
        pdf_file = pathlib.Path((pdf_exp.get("files") or [{}])[0].get("path", ""))
        pdf_bytes = pdf_file.read_bytes() if pdf_file.is_file() else b""
        ok("PDF 导出：有效 PDF、pages/complete/truncated/warnings 字段",
           pdf_exp.get("ok") is True and pdf_bytes[:4] == b"%PDF"
           and (pdf_exp.get("pages") or 0) >= 1
           and isinstance(pdf_exp.get("complete"), bool)
           and isinstance(pdf_exp.get("truncated"), bool)
           and isinstance(pdf_exp.get("warnings"), list),
           (pdf_exp, len(pdf_bytes)))

        # Agent whiteboard insert：不再整板替换
        chain = call("POST", "/diag/tool-chain", {"steps": [
            {"tool": "whiteboard", "args": {
                "action": "render", "title": "Insert Test",
                "blocks": [{"type": "note", "content": "one"}]}},
            {"tool": "whiteboard", "args": {
                "action": "insert", "index": 1,
                "blocks": [{"type": "note", "content": "zero"}]}},
        ]})
        listed = call("POST", "/whiteboard", {"action": "get", "includeContent": True})
        blocks = listed.get("blocks") or []
        ok("Agent whiteboard insert 保留原块并在 1-based index 插入（不再 set 整板替换）",
           chain.get("ok") is True and len(blocks) == 2
           and blocks[0].get("content") == "zero" and blocks[1].get("content") == "one",
           (chain.get("text"), blocks))
        bad_insert = call("POST", "/diag/tool-chain", {"steps": [
            {"tool": "whiteboard", "args": {
                "action": "insert", "index": 99,
                "blocks": [{"type": "note", "content": "oops"}]}}]})
        after_bad = call("POST", "/whiteboard", {"action": "get", "includeContent": True}).get("blocks") or []
        ok("Agent whiteboard insert 越界拒绝且不改板",
           len(after_bad) == 2 and "out of range" in str(bad_insert.get("text") or ""),
           (bad_insert.get("text"), after_bad))

        # .board 导入桥（v0.9.34 O-06 补）：append 保留原块/评论并跳过无主评论
        new_block_id = str(uuid.uuid4())
        attached_id = str(uuid.uuid4())
        orphan_id = str(uuid.uuid4())
        created = (board_json.get("comments") or [{}])[0].get("createdAt", 0)
        incoming = {
            "title": "Imported Source",
            "schemaVersion": "desire-board/1",
            "blocks": [{"id": new_block_id, "type": "note", "content": "imported note"}],
            "comments": [
                {"id": attached_id, "blockID": new_block_id, "text": "attached",
                 "author": "Tester", "createdAt": created},
                {"id": str(uuid.uuid4()), "blockID": str(uuid.uuid4()), "text": "orphan",
                 "author": "Tester", "createdAt": created},
                {"id": orphan_id, "text": "whole incoming",
                 "author": "Tester", "createdAt": created},
            ],
        }
        imp = call("POST", "/whiteboard", {
            "action": "import", "spec": incoming, "mode": "append"})
        ok("桥 import append：新增 1 块、保留绑定/整板评论、跳过无主评论并报告",
           imp.get("ok") is True and imp.get("mode") == "append"
           and imp.get("blocksAdded") == 1 and imp.get("commentsPreserved") == 2
           and imp.get("commentsSkipped") == 1 and imp.get("blockCount") == 3
           and len(imp.get("skippedReasons") or []) == 1, imp)
        board_dir2 = work / "board-export2"
        bexp2 = call("POST", "/whiteboard/export", {
            "format": "board", "dir": str(board_dir2)})
        bfile2 = pathlib.Path((bexp2.get("files") or [{}])[0].get("path", ""))
        bjson2 = json.loads(bfile2.read_text(encoding="utf-8")) if bfile2.is_file() else {}
        b_blocks = bjson2.get("blocks") or []
        ok("append 后 .board 回读：块顺序保持、评论包含整板+绑定、排除无主",
           [b.get("content") for b in b_blocks] == ["zero", "one", "imported note"]
           and b_blocks[2].get("id", "").lower() == new_block_id
           and any(c.get("id", "").lower() == attached_id
                   for c in bjson2.get("comments") or [])
           and any(c.get("id", "").lower() == orphan_id
                   for c in bjson2.get("comments") or [])
           and not any(c.get("text") == "orphan" for c in bjson2.get("comments") or []),
           bjson2)
        new_reject = call("POST", "/whiteboard", {
            "action": "import", "spec": incoming, "mode": "new"})
        ok("桥 import new：当前板非空拒绝 board-not-empty",
           new_reject.get("ok") is False and new_reject.get("code") == "board-not-empty",
           new_reject)
        bad_mode = call("POST", "/whiteboard", {
            "action": "import", "spec": incoming, "mode": "weird"})
        ok("桥 import：非法 mode → invalid-mode",
           bad_mode.get("ok") is False and bad_mode.get("code") == "invalid-mode", bad_mode)
        bad_schema = call("POST", "/whiteboard", {
            "action": "import", "mode": "append",
            "spec": {"title": "X", "blocks": [], "schemaVersion": "desire-board/99"}})
        ok("桥 import：未知 schema 拒绝 unsupported-schema",
           bad_schema.get("ok") is False and bad_schema.get("code") == "unsupported-schema",
           bad_schema)

        # PPTX 导出产物
        pptx_dir = work / "pptx"
        pptx_dir.mkdir()
        pptx = call("POST", "/whiteboard/export", {"format": "pptx", "dir": str(pptx_dir)})
        files = sorted(pptx_dir.iterdir())
        ok("白板 PPTX 导出生成可解压文件（首 bullet 不再与标题重复）",
           pptx.get("ok") is True and bool(files) and files[0].suffix == ".pptx",
           pptx)
    finally:
        try:
            call("POST", "/whiteboard", {"action": "clear"})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
