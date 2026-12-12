#!/usr/bin/env python3
"""DOCX 内嵌图片 E2E（v0.9.19 ⑦-2）。

夹具：两段文字、各内嵌一张 PNG（第一张带替代文字）。走桥：
列出 2 张 → 查看器 HTML 含 2 个 <img> → 第一张换成 JPEG（异扩展名：新增
media + rel + Content-Type）→ 第二张换同扩展名 PNG（原地覆盖）→ 越界索引拒绝。
断言 document.xml 字节不变、源文件不变、输出 unzip -t 通过、图片字节正确。

用法：python3 tests/docx-images-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def png_bytes(rgb):
    def chunk(tag, data):
        body = struct.pack(">I", len(data)) + tag + data
        return body + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(rgb) * 8 for _ in range(8))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


DOCUMENT = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
    ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
    ' xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"'
    ' xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"'
    ' xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>'
    '<w:p><w:r><w:t>Before</w:t></w:r><w:r><w:drawing><wp:inline>'
    '<wp:extent cx="952500" cy="952500"/><wp:docPr id="1" name="Pic One" descr="Alt One"/>'
    '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
    '<pic:pic><pic:nvPicPr><pic:cNvPr id="1" name="Pic One"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="rId5"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="952500" cy="952500"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>'
    '<w:p><w:r><w:drawing><wp:inline>'
    '<wp:extent cx="476250" cy="476250"/><wp:docPr id="2" name="Pic Two"/>'
    '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
    '<pic:pic><pic:nvPicPr><pic:cNvPr id="2" name="Pic Two"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="rId6"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="476250" cy="476250"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>'
    "</w:body></w:document>"
)

RELS = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId5" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image1.png"/>'
    '<Relationship Id="rId6" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image2.png"/>'
    "</Relationships>"
)

ROOT_RELS = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
    "</Relationships>"
)

CONTENT_TYPES = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Default Extension="png" ContentType="image/png"/>'
    '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    "</Types>"
)


def write_fixture(path):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", CONTENT_TYPES)
        z.writestr("_rels/.rels", ROOT_RELS)
        z.writestr("word/document.xml", DOCUMENT)
        z.writestr("word/_rels/document.xml.rels", RELS)
        z.writestr("word/media/image1.png", png_bytes((220, 40, 40)))
        z.writestr("word/media/image2.png", png_bytes((40, 60, 220)))


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-docx-images-"))
    source = folder / "images.docx"
    new_jpeg = folder / "new.jpg"
    new_png = folder / "new.png"
    first_out = folder / "out-jpeg.docx"
    second_out = folder / "out-png.docx"
    try:
        write_fixture(source)
        source_bytes = source.read_bytes()
        new_png.write_bytes(png_bytes((30, 200, 90)))
        subprocess.run(["/usr/bin/sips", "-s", "format", "jpeg", str(new_png),
                        "--out", str(new_jpeg)],
                       check=True, capture_output=True, timeout=60)

        listed = call("POST", "/documents/docx/images", {"path": str(source)})
        images = listed.get("images") or []
        ok("列出两张图", listed.get("ok") is True and listed.get("count") == 2,
           str(listed)[:240])
        ok("图片元数据（名称/替代文字/内嵌）",
           len(images) == 2 and images[0].get("name") == "Pic One"
           and images[0].get("alt") == "Alt One" and images[0].get("inline") is True,
           str(images)[:240])

        preview = call("POST", "/documents/docx/html", {"path": str(source)})
        html = preview.get("html") or ""
        ok("查看器 HTML 含 2 个 <img>",
           preview.get("ok") is True and html.count("<img") >= 2
           and "__DESIRE_IMG_" not in html, str(preview)[:200])

        replaced = call("POST", "/documents/docx/replace-image", {
            "path": str(source), "imagePath": str(new_jpeg),
            "output": str(first_out), "index": 1})
        ok("异扩展名替换成功", replaced.get("ok") is True
           and replaced.get("overwrote") is False
           and str(replaced.get("media", "")).endswith(".jpeg"), str(replaced)[:240])
        with zipfile.ZipFile(first_out) as z:
            document_after = z.read("word/document.xml")
            media = z.read("word/media/image1.jpeg")
            rels = z.read("word/_rels/document.xml.rels").decode()
            types = z.read("[Content_Types].xml").decode()
        ok("document.xml 字节不变", document_after == DOCUMENT.encode())
        ok("新 media 是选中的 JPEG", media == new_jpeg.read_bytes())
        ok("rels 与 Content-Type 已补",
           'Target="media/image1.jpeg"' in rels and 'Extension="jpeg"' in types
           and "image/jpeg" in types)
        ok("源文件不变", source.read_bytes() == source_bytes)
        ok("输出包完整", subprocess.run(["/usr/bin/unzip", "-t", "-q", str(first_out)],
                                        capture_output=True).returncode == 0)

        again = call("POST", "/documents/docx/images", {"path": str(first_out)})
        ok("替换后仍列出两张图", again.get("count") == 2, str(again)[:200])

        replaced = call("POST", "/documents/docx/replace-image", {
            "path": str(source), "imagePath": str(new_png),
            "output": str(second_out), "index": 2})
        ok("同扩展名原地覆盖", replaced.get("ok") is True
           and replaced.get("overwrote") is True
           and replaced.get("media") == "word/media/image2.png", str(replaced)[:240])
        with zipfile.ZipFile(second_out) as z:
            media = z.read("word/media/image2.png")
        ok("覆盖后的图片字节正确", media == new_png.read_bytes())

        bad = call("POST", "/documents/docx/replace-image", {
            "path": str(source), "imagePath": str(new_png),
            "output": str(folder / "bad.docx"), "index": 9})
        ok("越界索引被拒绝", bad.get("ok") is not True, str(bad)[:200])
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nDOCX 内嵌图片 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
