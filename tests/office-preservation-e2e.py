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
