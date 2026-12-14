#!/usr/bin/env python3
r"""PPTX 导出带图 E2E（v0.9.22 ⑦-2）：查看器版式的 HTML/PDF 不再丢图片。

现场造一个最小 .pptx（一页标题 + 一张 PNG + 一页隐藏），走桥
`POST /documents/presentation/export-pdf`：
  - format=html → 自包含 HTML 里有 data:image/png;base64 与标题文字；
  - format=pdf  → 文件存在、有页对象与图片 XObject；
  - 不覆盖已有输出；隐藏页不进导出。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/pptx-export-images-e2e.py
"""

import base64
import json
import pathlib
import sys
import tempfile
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAFElEQVR4nGP8z8Dwn4EIwESMolGFlAEA"
    "0x8D/0kAAAAASUVORK5CYII=")

NS = ('xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"')


def build_pptx(path):
    presentation = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:presentation {NS}><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId4"/></p:sldIdLst></p:presentation>'''
    pres_rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide1.xml"/>
<Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide2.xml"/>
</Relationships>'''
    slide1 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sld {NS}><p:cSld><p:spTree>
<p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>Imaged slide</a:t></a:r></a:p></p:txBody></p:sp>
<p:pic><p:nvPicPr><p:cNvPr id="3" name="Picture 1" descr="Red dot"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>
<p:blipFill><a:blip r:embed="rId3"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>
<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="914400" cy="914400"/></a:xfrm>
<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>
</p:spTree></p:cSld></p:sld>'''
    slide1_rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/image1.png"/>
</Relationships>'''
    slide2 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sld {NS} show="0"><p:cSld><p:spTree>
<p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>Hidden slide</a:t></a:r></a:p></p:txBody></p:sp>
</p:spTree></p:cSld></p:sld>'''
    content_types = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="png" ContentType="image/png"/>
<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
<Override PartName="/ppt/slides/slide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>
<Override PartName="/ppt/slides/slide2.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>
</Types>'''
    root_rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
</Relationships>'''
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", root_rels)
        z.writestr("ppt/presentation.xml", presentation)
        z.writestr("ppt/_rels/presentation.xml.rels", pres_rels)
        z.writestr("ppt/slides/slide1.xml", slide1)
        z.writestr("ppt/slides/_rels/slide1.xml.rels", slide1_rels)
        z.writestr("ppt/slides/slide2.xml", slide2)
        z.writestr("ppt/media/image1.png", PNG)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    work = pathlib.Path(tempfile.mkdtemp(prefix="pptx-export-images-"))
    deck = work / "deck.pptx"
    build_pptx(deck)
    try:
        read = call("POST", "/documents/presentation", {"path": str(deck)})
        ok("夹具可被查看器读取（2 页、1 张图、1 页隐藏）",
           read.get("ok") is True and read.get("slides") == 2
           and read.get("images") == 1 and read.get("hidden") == [2], read)

        html_path = work / "deck.html"
        exported = call("POST", "/documents/presentation/export-pdf",
                        {"path": str(deck), "output": str(html_path), "format": "html"})
        html = html_path.read_text(encoding="utf-8") if html_path.is_file() else ""
        ok("HTML 导出成功且跳过隐藏页", exported.get("ok") is True
           and exported.get("slides") == 1, exported)
        ok("HTML 带内嵌图片", 'src="data:image/png;base64,' in html)
        ok("HTML 带标题文字与 alt", "Imaged slide" in html and 'alt="Red dot"' in html)
        ok("HTML 不含隐藏页", "Hidden slide" not in html, html[:200])

        again = call("POST", "/documents/presentation/export-pdf",
                     {"path": str(deck), "output": str(html_path), "format": "html"})
        ok("拒绝覆盖已有输出", "already exists" in str(again.get("error")), again)

        pdf_path = work / "deck.pdf"
        pdf = call("POST", "/documents/presentation/export-pdf",
                   {"path": str(deck), "output": str(pdf_path), "format": "pdf"})
        data = pdf_path.read_bytes() if pdf_path.is_file() else b""
        ok("PDF 导出成功", pdf.get("ok") is True and len(data) > 1_000, (pdf, len(data)))
        ok("PDF 有页对象", b"/Type /Page" in data or b"/Type/Page" in data, data[:80])
        ok("PDF 带图片对象", b"/Subtype /Image" in data or b"/Image" in data, f"bytes={len(data)}")
    finally:
        for item in sorted(work.rglob("*"), reverse=True):
            try:
                item.unlink() if item.is_file() else item.rmdir()
            except OSError:
                pass
        try:
            work.rmdir()
        except OSError:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\nPPTX 导出带图 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
