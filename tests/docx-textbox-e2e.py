#!/usr/bin/env python3
"""DOCX 文本框编辑与域指令只读检视 E2E（v0.9.29 ⑦-1）。

生成含外层 drawing anchor、两个纯文本文本框段、文本框内域/修订段、正文域段的
.docx；经 /documents/docx/parts 与 /documents/docx/edit 验证：
textBox 可编辑（不可插入/删除）、域/anchor/修订只读（fieldInstruction 展示）、
.bak/zip/转义/drawing 保留、trackChanges 跳过文本框、readDocument listing 与快照。

用法：python3 tests/docx-textbox-e2e.py（bash tests/run-targeted.sh docx-textbox）
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

DOCUMENT_XML = """<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"><w:body>\
<w:p><w:r><w:t>Body Lead</w:t></w:r></w:p>\
<w:p><w:r><w:drawing><wps:txbx><w:txbxContent>\
<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Old Label</w:t></w:r></w:p>\
<w:p><w:r><w:t>Second Label</w:t></w:r></w:p>\
<w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>3</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>\
<w:p><w:ins w:id="7"><w:r><w:t>Tracked</w:t></w:r></w:ins></w:p>\
</w:txbxContent></wps:txbx></w:drawing></w:r></w:p>\
<w:p><w:r><w:instrText xml:space="preserve"> TOC \\o "1-3" </w:instrText></w:r><w:r><w:t>Contents</w:t></w:r></w:p>\
<w:p><w:r><w:t>Tail</w:t></w:r></w:p>\
</w:body></w:document>"""

CONTENT_TYPES = """<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"""

RELS = """<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def make_docx(path):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", CONTENT_TYPES)
        zf.writestr("_rels/.rels", RELS)
        zf.writestr("word/document.xml", DOCUMENT_XML)
    return path


def parts(path):
    res = call("GET", "/documents/docx/parts?" + urllib.parse.urlencode({"path": str(path)}))
    return res


def body_paragraphs(path):
    res = parts(path)
    for part in res.get("parts") or []:
        if part.get("part") == "body":
            return part.get("paragraphs") or []
    return []


def doc_xml(path):
    with zipfile.ZipFile(path) as zf:
        return zf.read("word/document.xml").decode("utf-8")


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def edit(path, **body):
    payload = {"path": str(path)}
    payload.update(body)
    return call("POST", "/documents/docx/edit", payload)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-docx-textbox-"))
    try:
        fixture = make_docx(folder / "textbox.docx")
        res = parts(fixture)
        ps = body_paragraphs(fixture)
        ok("E1/2 parts 返回 8 段（正文/anchor/两个文本域/域/修订/正文域/尾段）",
           res.get("ok") is True and len(ps) == 8,
           [(p.get("index"), p.get("text"), p.get("kind"), p.get("reason")) for p in ps])
        if len(ps) == 8:
            lead, anchor, label, second, field, tracked, toc, tail = ps
            ok("E2 外层 anchor 只读 text box anchor，文本框内纯文本段可编辑",
               anchor.get("editable") is False and anchor.get("reason") == "text box anchor"
               and anchor.get("kind") == "body" and anchor.get("canInsertDelete") is False
               and label.get("editable") is True and label.get("kind") == "textBox"
               and label.get("isTextBox") is True and label.get("textBoxDepth") == 1
               and label.get("canInsertDelete") is False and label.get("text") == "Old Label"
               and second.get("text") == "Second Label" and second.get("editable") is True,
               (anchor, label, second))
            ok("E2 文本框内域/修订只读，域指令 PAGE / TOC 抽取",
               field.get("editable") is False and field.get("reason") == "field"
               and field.get("fieldInstruction") == "PAGE" and field.get("isTextBox") is True
               and tracked.get("editable") is False and tracked.get("reason") == "tracked changes"
               and tracked.get("isTextBox") is True
               and toc.get("editable") is False and toc.get("reason") == "field"
               and toc.get("fieldInstruction") == 'TOC \\o "1-3"'
               and tail.get("editable") is True and tail.get("canInsertDelete") is True,
               (field, tracked, toc, tail))
        else:
            for label in ["E2 外层 anchor 只读 text box anchor，文本框内纯文本段可编辑",
                          "E2 文本框内域/修订只读，域指令 PAGE / TOC 抽取"]:
                ok(label, False, "unexpected paragraph count")

        # E3 编辑文本框段：.bak / zip / 转义 / drawing 保留 / 可继续编辑。
        before = fixture.read_bytes()
        old_hash = hashlib.sha256(before).hexdigest()
        edited = edit(fixture, part="body", paragraph=3, value="New Label & <ok>")
        bak = folder / "textbox.docx.bak"
        ok("E3 文本框段编辑 applied=1，.bak 等于修改前，unzip -t 通过",
           edited.get("ok") is True and edited.get("applied") == 1
           and bak.is_file() and sha(bak) == old_hash
           and subprocess.run(["/usr/bin/unzip", "-t", str(fixture)],
                              capture_output=True).returncode == 0,
           edited)
        xml = doc_xml(fixture)
        ps2 = body_paragraphs(fixture)
        ok("E3 XML 转义/首 run rPr 保留，drawing 与兄弟段/域代码未损",
           "New Label &amp; &lt;ok&gt;" in xml
           and "<w:rPr><w:b/></w:rPr>" in xml
           and "<w:drawing>" in xml and "<w:txbxContent>" in xml
           and "Old Label" not in xml
           and "Second Label" in xml and "Tracked" in xml
           and "PAGE" in xml and "TOC" in xml and "Tail" in xml,
           xml[:500])
        ok("E3 回读 textBox 文字更新且仍可编辑",
           len(ps2) == 8 and ps2[2].get("text") == "New Label & <ok>"
           and ps2[2].get("editable") is True and ps2[2].get("kind") == "textBox",
           ps2[2] if len(ps2) > 2 else ps2)
        again = edit(fixture, part="body", paragraph=3, value="Second Edit")
        ps3 = body_paragraphs(fixture)
        ok("E3 文本框段可连续再次编辑",
           again.get("applied") == 1 and ps3[2].get("text") == "Second Edit", again)

        # E4 域/anchor/修订只读：applied=0 且文件字节不变。
        stable_hash = sha(fixture)
        for label, index in [("域段", 5), ("外层 anchor", 2), ("修订文本框段", 6),
                             ("正文域段", 7)]:
            resp = edit(fixture, part="body", paragraph=index, value="HACK")
            unchanged = sha(fixture) == stable_hash
            ok(f"E4 只读{label}不应用且文件不变",
               resp.get("applied", 0) == 0 and unchanged, (index, resp))

        # E5 trackChanges:true 跳过文本框；普通正文 tracked 仍工作。
        tracked_copy = folder / "track.docx"
        shutil.copyfile(fixture, tracked_copy)
        before_track = sha(tracked_copy)
        skipped = edit(tracked_copy, part="body", paragraph=3, value="Tracked Edit",
                       trackChanges=True, author="E2E")
        ok("E5 trackChanges 编辑文本框跳过（applied=0、文件不变、无伪造 tracked）",
           skipped.get("applied", 0) == 0 and sha(tracked_copy) == before_track
           and 'w:author="E2E"' not in doc_xml(tracked_copy), skipped)
        body_track = edit(tracked_copy, part="body", paragraph=1, value="Tracked Body",
                          trackChanges=True, author="E2E")
        xml_track = doc_xml(tracked_copy)
        ok("E5 普通正文 trackChanges 仍写入 w:ins 且保留 drawing",
           body_track.get("applied") == 1 and "<w:ins" in xml_track
           and "Tracked Body" in xml_track and "<w:drawing>" in xml_track,
           body_track)

        # E6 readDocument listing 带 text box / field 标记；快照可拍。
        data_dir = startup.get("dataDir") or ""
        listing_ok = False
        chain_text = ""
        if data_dir:
            ws_dir = pathlib.Path(data_dir) / "agent-workspace" / "docx-textbox-e2e"
            ws_dir.mkdir(parents=True, exist_ok=True)
            target = ws_dir / "sample.docx"
            shutil.copyfile(fixture, target)
            chain = call("POST", "/diag/tool-chain", {"steps": [
                {"tool": "readDocument",
                 "args": {"path": "docx-textbox-e2e/sample.docx", "paragraphs": True}}]},
                timeout=60)
            chain_text = chain.get("text") or ""
            listing_ok = ("Editable paragraphs" in chain_text
                          and "(text box)" in chain_text
                          and "(field: PAGE)" in chain_text)
            try:
                target.unlink()
            except OSError:
                pass
        ok("E6 readDocument paragraphs listing 标出 text box 与只读域指令",
           listing_ok, chain_text[:500])

        shot = call("GET", "/panel/snapshot?name=docxtextbox", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("E6 docxtextbox 离屏快照可拍",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nDOCX 文本框/域指令 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
