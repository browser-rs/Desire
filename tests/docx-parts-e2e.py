#!/usr/bin/env python3
"""DOCX 页眉页脚写回 E2E（v0.9.10 ⑦-1）。

textutil 生成正文 docx → 注入 header1/footer1 + rels/content-types → 桥列出
body/header/footer → 改三处文字 → XML/其他部件/.bak/unzip -t → Agent
readDocument paragraphs:true + editDocument part 路径。

前置：封闭实例 + agent workspace；macOS textutil。
用法：python3 tests/docx-parts-e2e.py
（或 bash tests/run-targeted.sh docx-parts）
"""

import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
HEADER = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>Header old</w:t></w:r></w:p></w:hdr>'''
FOOTER = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>Footer old</w:t></w:r></w:p></w:ftr>'''


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def chain(steps):
    return call("POST", "/diag/tool-chain", {"steps": steps})


def zip_text(path, member):
    with zipfile.ZipFile(path) as z:
        return z.read(member).decode("utf-8", "replace")


def zip_hashes(path):
    with zipfile.ZipFile(path) as z:
        return {name: hashlib.sha256(z.read(name)).hexdigest() for name in z.namelist()}


def inject_parts(path):
    with zipfile.ZipFile(path) as zin:
        items = [(info, zin.read(info.filename)) for info in zin.infolist()]
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zout:
        for info, data in items:
            if info.filename == "[Content_Types].xml":
                text = data.decode()
                text = text.replace("</Types>",
                    '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
                    '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/></Types>')
                data = text.encode()
            if info.filename == "word/_rels/document.xml.rels":
                text = data.decode()
                text = text.replace("</Relationships>",
                    '<Relationship Id="rIdHeader9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>'
                    '<Relationship Id="rIdFooter9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/></Relationships>')
                data = text.encode()
            zout.writestr(info, data)
        zout.writestr("word/header1.xml", HEADER)
        zout.writestr("word/footer1.xml", FOOTER)


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    run = uuid.uuid4().hex[:8]
    folder = workspace / f"docx-parts-{run}"
    folder.mkdir(parents=True, exist_ok=True)
    rel = f"docx-parts-{run}/parts.docx"
    deck = folder / "parts.docx"
    html = folder / "parts.html"
    try:
        html.write_text("<html><body><p>Body old</p><p>Keep this</p></body></html>")
        subprocess.run(["/usr/bin/textutil", "-convert", "docx", "-output", str(deck),
                        str(html)], check=True)
        with zipfile.ZipFile(deck) as z:
            if "word/_rels/document.xml.rels" not in z.namelist():
                raise RuntimeError("textutil docx has no document rels")
        inject_parts(deck)
        before = zip_hashes(deck)

        listing = call("GET", "/documents/docx/parts?path=" + urllib.parse.quote(str(deck)))
        parts = listing.get("parts") or []
        part_ids = [p.get("part") for p in parts]
        ok("桥列出 body/header/footer", listing.get("ok") is True
           and part_ids[:3] == ["body", "header1", "footer1"], listing)
        body = next((p for p in parts if p.get("part") == "body"), {})
        body_index = next((p.get("index") for p in body.get("paragraphs") or []
                           if "Body old" in (p.get("text") or "")), None)
        ok("正文段落可定位", body_index is not None, body)

        edited = call("POST", "/documents/docx/edit", {
            "path": str(deck),
            "edits": [
                {"part": "body", "paragraph": body_index, "value": "Body new"},
                {"part": "header1", "paragraph": 1, "value": "Header new"},
                {"part": "footer1", "paragraph": 1, "value": "Footer new"},
            ]})
        ok("桥写回三处", edited.get("ok") is True and edited.get("applied") == 3, edited)
        body_xml = zip_text(deck, "word/document.xml")
        header_xml = zip_text(deck, "word/header1.xml")
        footer_xml = zip_text(deck, "word/footer1.xml")
        ok("正文/页眉/页脚文字已变",
           "Body new" in body_xml and "Header new" in header_xml
           and "Footer new" in footer_xml
           and "Body old" not in body_xml and "Header old" not in header_xml, header_xml[:200])
        ok("其他部分逐字节不变",
           all(zip_hashes(deck).get(k) == v for k, v in before.items()
               if k not in ("word/document.xml", "word/header1.xml", "word/footer1.xml")))
        test = subprocess.run(["/usr/bin/unzip", "-t", "-q", str(deck)],
                              capture_output=True, text=True)
        ok("zip 校验通过", test.returncode == 0, test.stdout[-100:])
        backup = deck.with_suffix(".docx.bak")
        ok(".bak 已生成", backup.is_file() and "Header old" in zip_text(backup, "word/header1.xml"))

        manual = call("GET", "/documents/docx/parts?path=" + urllib.parse.quote(str(deck)))
        h1 = next((p for p in manual.get("parts") or [] if p.get("part") == "header1"), {})
        h1_index = next((p.get("index") for p in h1.get("paragraphs") or []), None)
        agent_read = chain([{"tool": "readDocument",
                             "args": {"path": rel, "paragraphs": True}}])
        text = agent_read.get("text") or ""
        ok("readDocument paragraphs 列出 parts",
           "Editable paragraphs" in text and "Header 1" in text, text[-600:])
        agent_edit = chain([{"tool": "editDocument", "args": {
            "path": rel,
            "edits": [{"part": "header1", "paragraph": h1_index, "value": "Agent header"}],
        }}])
        atext = agent_edit.get("text") or ""
        ok("Agent editDocument part 写回",
           agent_edit.get("ok") is True and "Edited 1" in atext
           and "Agent header" in zip_text(deck, "word/header1.xml"), atext)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\nDOCX 页眉页脚 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
