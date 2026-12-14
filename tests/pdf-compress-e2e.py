#!/usr/bin/env python3
r"""PDF 压缩 E2E（v0.9.23 ⑦-2）。

- 图像 PDF（5 页大图）→ raster96 输出更小、页数一致、含内嵌图片、文字为空（变图）；
  raster150 同样变小；源文件哈希不变。
- 文字 PDF（5 页，可提取文本）→ structure 档保留可选中文字（pdftotext 能抽出），
  页数一致；raster96 档文字为空但页数一致。
- 错误面：输出 = 源、未知档位、坏 PDF、缺参数都被拒。

前置：封闭实例（run-targeted 起）、ffmpeg、pdftotext/pdfinfo/pdfimages（poppler）。
用法：python3 tests/pdf-compress-e2e.py
"""

import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
PDFINFO = shutil.which("pdfinfo")
PDFTOTEXT = shutil.which("pdftotext")
PDFIMAGES = shutil.which("pdfimages")


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def build_image_pdf(path, images):
    """最小 PDF：每页一张 JPEG（DCTDecode 直接引用图像字节）。"""
    objects = {}
    page_ids = []
    next_id = 3
    for image_path, (width, height) in images:
        data = pathlib.Path(image_path).read_bytes()
        page_id, content_id, image_id = next_id, next_id + 1, next_id + 2
        next_id += 3
        page_ids.append(page_id)
        content = f"q 612 0 0 792 0 0 cm /Im0 Do Q".encode()
        objects[page_id] = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
            f"/Resources << /XObject << /Im0 {image_id} 0 R >> >> "
            f"/Contents {content_id} 0 R >>").encode()
        objects[content_id] = (f"<< /Length {len(content)} >>\nstream\n".encode()
                               + content + b"\nendstream")
        objects[image_id] = (
            f"<< /Type /XObject /Subtype /Image /Width {width} /Height {height} "
            f"/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode "
            f"/Length {len(data)} >>\nstream\n".encode() + data + b"\nendstream")
    objects[1] = b"<< /Type /Catalog /Pages 2 0 R >>"
    kids = " ".join(f"{pid} 0 R" for pid in page_ids)
    objects[2] = f"<< /Type /Pages /Kids [{kids}] /Count {len(page_ids)} >>".encode()
    write_pdf(path, objects)


def build_text_pdf(path, pages=5):
    objects = {}
    page_ids = []
    next_id = 4
    for index in range(pages):
        page_id, content_id = next_id, next_id + 1
        next_id += 2
        page_ids.append(page_id)
        text = f"PDF-COMPRESS-TEXT page {index + 1}"
        content = f"BT /F1 18 Tf 72 700 Td ({text}) Tj ET".encode()
        objects[page_id] = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
            f"/Resources << /Font << /F1 3 0 R >> >> /Contents {content_id} 0 R >>").encode()
        objects[content_id] = (f"<< /Length {len(content)} >>\nstream\n".encode()
                               + content + b"\nendstream")
    objects[1] = b"<< /Type /Catalog /Pages 2 0 R >>"
    kids = " ".join(f"{pid} 0 R" for pid in page_ids)
    objects[2] = f"<< /Type /Pages /Kids [{kids}] /Count {len(page_ids)} >>".encode()
    objects[3] = b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    write_pdf(path, objects)


def write_pdf(path, objects):
    out = bytearray(b"%PDF-1.4\n")
    offsets = {}
    for number in sorted(objects):
        offsets[number] = len(out)
        out += f"{number} 0 obj\n".encode() + objects[number] + b"\nendobj\n"
    xref = len(out)
    max_id = max(objects) + 1
    out += f"xref\n0 {max_id}\n".encode()
    out += b"0000000000 65535 f \n"
    for number in range(1, max_id):
        if number in offsets:
            out += f"{offsets[number]:010d} 00000 n \n".encode()
        else:
            out += b"0000000000 65535 f \n"
    out += f"trailer\n<< /Size {max_id} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    pathlib.Path(path).write_bytes(bytes(out))


def pdf_pages(path):
    if not PDFINFO:
        return -1
    out = subprocess.run([PDFINFO, str(path)], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if line.startswith("Pages:"):
            return int(line.split(":", 1)[1].strip())
    return -1


def pdf_text(path):
    if not PDFTOTEXT:
        return ""
    return subprocess.run([PDFTOTEXT, str(path), "-"], capture_output=True, text=True).stdout


def pdf_image_count(path):
    if not PDFIMAGES:
        return -1
    out = subprocess.run([PDFIMAGES, "-list", str(path)], capture_output=True, text=True).stdout
    lines = [line for line in out.splitlines() if line.strip()]
    return max(0, len(lines) - 2)


def main() -> int:
    guard_single_dev_instance()
    if not (PDFINFO and PDFTOTEXT and PDFIMAGES):
        print("－ 缺少 poppler（pdfinfo/pdftotext/pdfimages），跳过")
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-pdf-compress-"))
    try:
        images = []
        for index in range(5):
            jpg = work / f"page{index}.jpg"
            subprocess.run([
                FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                "-f", "lavfi", "-i", f"testsrc2=size=1200x900:rate=1:duration=1",
                "-frames:v", "1", "-q:v", "2", str(jpg)],
                check=True, timeout=60)
            images.append((jpg, (1200, 900)))
        image_pdf = work / "images.pdf"
        build_image_pdf(image_pdf, images)
        text_pdf = work / "text.pdf"
        build_text_pdf(text_pdf, pages=5)
        ok("夹具：图像 PDF 与文字 PDF 各 5 页",
           pdf_pages(image_pdf) == 5 and pdf_pages(text_pdf) == 5,
           (pdf_pages(image_pdf), pdf_pages(text_pdf)))

        source_hash = sha(image_pdf)
        raster96 = work / "images-96.pdf"
        result = call("POST", "/pdf/compress", {
            "path": str(image_pdf), "output": str(raster96), "preset": "raster96"})
        ok("raster96：压缩成功且更小",
           result.get("ok") is True and result.get("pages") == 5
           and result.get("outputBytes", 0) > 0
           and result.get("outputBytes", 0) < result.get("inputBytes", 0),
           str(result)[:260])
        ok("raster96：页数一致（pdfinfo）", pdf_pages(raster96) == 5,
           pdf_pages(raster96))
        ok("raster96：每页是内嵌图片",
           pdf_image_count(raster96) >= 5, pdf_image_count(raster96))
        ok("raster96：文字不可提取（已变图）",
           pdf_text(raster96).strip() == "", repr(pdf_text(raster96)[:80]))
        ok("源文件未被修改", sha(image_pdf) == source_hash)

        raster150 = work / "images-150.pdf"
        result150 = call("POST", "/pdf/compress", {
            "path": str(image_pdf), "output": str(raster150), "preset": "raster150"})
        ok("raster150：也变小且页数一致",
           result150.get("ok") is True
           and result150.get("outputBytes", 0) < result150.get("inputBytes", 0)
           and pdf_pages(raster150) == 5, str(result150)[:220])

        structure = work / "text-structure.pdf"
        structure_result = call("POST", "/pdf/compress", {
            "path": str(text_pdf), "output": str(structure), "preset": "structure"})
        extracted = pdf_text(structure)
        ok("structure：保留可提取文字",
           structure_result.get("ok") is True
           and structure_result.get("searchableText") is True
           and "PDF-COMPRESS-TEXT" in extracted and pdf_pages(structure) == 5,
           f"{str(structure_result)[:180]} text={extracted[:80]!r}")

        text_raster = work / "text-raster96.pdf"
        text_raster_result = call("POST", "/pdf/compress", {
            "path": str(text_pdf), "output": str(text_raster), "preset": "raster96"})
        ok("文字 PDF 走 raster96：文字不可提取、页数一致",
           text_raster_result.get("ok") is True and pdf_pages(text_raster) == 5
           and pdf_text(text_raster).strip() == "",
           f"{str(text_raster_result)[:160]} text={pdf_text(text_raster)[:60]!r}")

        same = call("POST", "/pdf/compress", {
            "path": str(image_pdf), "output": str(image_pdf), "preset": "raster96"})
        ok("输出 = 源被拒", same.get("ok") is False and bool(same.get("error")), str(same))
        bad_preset = call("POST", "/pdf/compress", {
            "path": str(image_pdf), "output": str(work / "x.pdf"), "preset": "ultra"})
        ok("未知档位被拒", bad_preset.get("ok") is False, str(bad_preset))
        broken = work / "broken.pdf"
        broken.write_text("this is not a pdf")
        bad_input = call("POST", "/pdf/compress", {
            "path": str(broken), "output": str(work / "y.pdf"), "preset": "raster96"})
        ok("坏 PDF 报错", bad_input.get("ok") is False and bool(bad_input.get("error")),
           str(bad_input))
        missing = call("POST", "/pdf/compress", {"path": str(image_pdf)})
        ok("缺 output 被拒", missing.get("ok") is False, str(missing))
    finally:
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\nPDF 压缩 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
