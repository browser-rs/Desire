#!/usr/bin/env python3
"""PPTX 幻灯片编号按放映顺序（v0.9.19 F10）。

PowerPoint 重排幻灯片只改 `ppt/presentation.xml` 的 `sldIdLst`，不改部件文件名。
查看器按放映顺序编号，而文字编辑/图片替换此前按 `slideN.xml` 排序——调过顺序的
deck 会改错页。本用例把图片页排到放映第一位（部件仍是 slide3.xml），断言：
读取按放映顺序、替换图片落在正确的部件、另一页报"没有图片"。

用法：python3 tests/pptx-slide-order-e2e.py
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
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def png_bytes(red, green, blue):
    def chunk(tag, data):
        body = struct.pack(">I", len(data)) + tag + data
        return body + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes([red, green, blue]) * 4 for _ in range(4))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", 4, 4, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def reorder_deck(path, order):
    """把 sldIdLst 里的元素按 order（rId 列表）重排，其余部件字节保留。"""
    work = pathlib.Path(tempfile.mkdtemp(prefix="pptx-order-"))
    try:
        subprocess.run(["/usr/bin/unzip", "-q", "-o", str(path), "-d", str(work)], check=True)
        presentation = work / "ppt/presentation.xml"
        xml = presentation.read_text(encoding="utf-8")
        start = xml.index("<p:sldIdLst>")
        end = xml.index("</p:sldIdLst>") + len("</p:sldIdLst>")
        block = xml[start:end]
        entries = {}
        for name in order:
            marker = f'r:id="{name}"'
            at = block.index(marker)
            open_at = block.rindex("<p:sldId ", 0, at)
            close_at = block.index("/>", at) + 2
            entries[name] = block[open_at:close_at]
        inner = "".join(entries[name] for name in order)
        rebuilt = "<p:sldIdLst>" + inner + "</p:sldIdLst>"
        presentation.write_text(xml[:start] + rebuilt + xml[end:], encoding="utf-8")
        out = path.with_name(path.stem + "-reordered.pptx")
        subprocess.run(["/usr/bin/zip", "-q", "-r", str(out)] +
                       sorted(p.name for p in work.iterdir()), cwd=work, check=True)
        return out
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main() -> int:
    guard_single_dev_instance()
    ok("封闭实例（--data-dir）", bool(instance_data_dir()))
    if not instance_data_dir():
        print("\n✗ 需要封闭实例：tools/launch-hermetic.sh --fresh")
        return 2

    work = pathlib.Path(tempfile.mkdtemp(prefix="pptx-slide-order-"))
    try:
        image_a = work / "a.png"
        image_b = work / "b.png"
        image_a.write_bytes(png_bytes(255, 0, 0))
        image_b.write_bytes(png_bytes(0, 0, 255))
        deck = work / "deck.pptx"
        exported = call("POST", "/documents/presentation/export", {
            "outline": "# Deck\n\n## First\n- one\n\n## Second\n- two\n",
            "path": str(deck)})
        ok("夹具：两页文字 deck", exported.get("ok") is True, str(exported)[:200])
        plus = work / "deck-plus.pptx"
        inserted = call("POST", "/documents/presentation/image-slide", {
            "path": str(deck), "imagePath": str(image_a), "output": str(plus)})
        ok("夹具：追加图片页（3 页）", inserted.get("ok") is True and inserted.get("slides") == 3,
           str(inserted)[:200])
        if not (inserted.get("ok") and inserted.get("slides") == 3):
            return 1

        # parts: slide1=First, slide2=Second, slide3=图片页。放映顺序改成 [3,1,2]。
        import zipfile
        with zipfile.ZipFile(plus) as z:
            rels = z.read("ppt/_rels/presentation.xml.rels").decode()
        rid_for = {}
        for chunk in rels.split("<Relationship ")[1:]:
            head = chunk.split(">")[0]
            rid = head.split('Id="')[1].split('"')[0]
            target = head.split('Target="')[1].split('"')[0]
            if target.endswith("slide3.xml"):
                rid_for[3] = rid
            elif target.endswith("slide1.xml"):
                rid_for[1] = rid
            elif target.endswith("slide2.xml"):
                rid_for[2] = rid
        reordered = reorder_deck(plus, [rid_for[3], rid_for[1], rid_for[2]])
        before_bytes = plus.read_bytes()

        read = call("POST", "/documents/presentation", {"path": str(reordered), "notes": False})
        markdown = read.get("markdown") or ""
        blocks = markdown.split("\n## ")
        ok("读取：页数", read.get("slides") == 3, str(read.get("slides")))
        ok("读取：第一页是图片页（放映顺序）",
           len(blocks) > 1 and "First" not in blocks[1] and "Second" not in blocks[1],
           blocks[0][:120] if blocks else "")
        ok("读取：文字页顺序保持 1→2",
           len(blocks) > 3 and "First" in blocks[2] and "Second" in blocks[3],
           str([b[:24] for b in blocks]))

        # 放映第 1 页 = 部件 slide3（有图）：替换必须落在 slide3 的 media。
        replaced = work / "replaced.pptx"
        result = call("POST", "/documents/presentation/replace-image", {
            "path": str(reordered), "imagePath": str(image_b),
            "output": str(replaced), "slide": 1})
        ok("替换：放映第 1 页有图片可换", result.get("ok") is True, str(result)[:240])
        with zipfile.ZipFile(replaced) as z:
            target = None
            rels_xml = z.read("ppt/slides/_rels/slide3.xml.rels").decode()
            for chunk in rels_xml.split("<Relationship ")[1:]:
                head = chunk.split(">")[0]
                if 'Type="' in head and head.split('Type="')[1].startswith(
                        "http://schemas.openxmlformats.org/officeDocument/2006/relationships/image"):
                    target = "ppt/" + head.split('Target="')[1].split('"')[0].replace("../", "")
            media = z.read(target) if target else b""
        ok("替换：改的是部件 slide3 的 media",
           target is not None and media == image_b.read_bytes(), f"target={target}")
        ok("替换：源文件未变", reordered.read_bytes() != before_bytes
           and plus.read_bytes() == before_bytes)

        # 放映第 2 页 = 部件 slide1（纯文字）：必须报"没有图片"，不能改到 slide3。
        wrong = work / "wrong.pptx"
        rejected = call("POST", "/documents/presentation/replace-image", {
            "path": str(reordered), "imagePath": str(image_b),
            "output": str(wrong), "slide": 2})
        ok("替换：放映第 2 页没有图片（按放映顺序判定）",
           rejected.get("ok") is not True and not wrong.exists(), str(rejected)[:240])
    finally:
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPPTX 放映顺序 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
