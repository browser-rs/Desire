#!/usr/bin/env python3
"""PPTX 既有图片替换 + 主题色 E2E（v0.9.18 ⑦-1）。

生成 deck → 追加一页红图 → 读主题色 → 替换为蓝图（同扩展名覆盖）→ 校验
slide XML 逐字节不变、媒体字节换成新图、源文件不变；再换成 JPEG（异扩展名
新增 media + rel/content-types）。坏输入/同名输出拒绝。

用法：python3 tests/pptx-image-replace-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import hashlib
import json
import pathlib
import struct
import subprocess
import sys
import urllib.request
import uuid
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
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def png_rgb(width, height, rgb):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw = (b"\x00" + bytes(rgb) * width) * height
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def zip_entry(path, name):
    with zipfile.ZipFile(path) as z:
        return z.read(name)


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(data_dir) / "Automation" / f"pptx-replace-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    deck = folder / "base.pptx"
    with_image = folder / "with-image.pptx"
    replaced = folder / "replaced.pptx"
    jpg_out = folder / "replaced-jpg.pptx"
    red = folder / "red.png"
    blue = folder / "blue.png"
    blue_jpg = folder / "blue.jpg"
    try:
        made = call("POST", "/documents/presentation/export", {
            "outline": "Replacement Deck\n- first slide",
            "path": str(deck)})
        ok("生成基础 deck", made.get("ok") is True and deck.exists(), made)
        red.write_bytes(png_rgb(100, 80, (220, 30, 30)))
        blue.write_bytes(png_rgb(120, 60, (30, 60, 220)))
        subprocess.run(["sips", "-s", "format", "jpeg", str(blue),
                        "--out", str(blue_jpg)],
                       check=True, capture_output=True, timeout=30)
        added = call("POST", "/documents/presentation/image-slide", {
            "path": str(deck), "imagePath": str(red), "output": str(with_image)})
        ok("追加图片页", added.get("ok") is True and with_image.exists(), added)

        theme = call("GET", f"/documents/presentation/theme?path={with_image}")
        colors = theme.get("colors") or []
        ok("读取主题色", theme.get("ok") is True and len(colors) >= 4, theme)
        ok("主题色含 accent1", any(c.get("name") == "accent1" for c in colors), colors)

        before_hash = hashlib.sha256(with_image.read_bytes()).hexdigest()
        replaced_result = call("POST", "/documents/presentation/replace-image", {
            "path": str(with_image), "imagePath": str(blue),
            "output": str(replaced), "slide": 2, "picture": 0})
        ok("替换同扩展名图片", replaced_result.get("ok") is True and replaced.exists(),
           replaced_result)
        ok("源文件未变", hashlib.sha256(with_image.read_bytes()).hexdigest() == before_hash)
        ok("同扩展名覆盖 media", replaced_result.get("overwroteMedia") is True,
           replaced_result)
        media_path = replaced_result.get("mediaPath")
        ok("媒体字节已换成新图",
           media_path and zip_entry(replaced, media_path) == blue.read_bytes(),
           str(media_path))
        slide_xml = "ppt/slides/slide2.xml"
        ok("slide XML 逐字节保留",
           zip_entry(with_image, slide_xml) == zip_entry(replaced, slide_xml))

        jpg_result = call("POST", "/documents/presentation/replace-image", {
            "path": str(with_image), "imagePath": str(blue_jpg),
            "output": str(jpg_out), "slide": 2})
        ok("异扩展名替换", jpg_result.get("ok") is True, jpg_result)
        ok("异扩展名不覆盖旧 media", jpg_result.get("overwroteMedia") is False,
           jpg_result)
        jpg_media = jpg_result.get("mediaPath") or ""
        ok("新 media 为 jpeg", jpg_media.endswith(".jpeg"), jpg_media)
        ok("新 media 写入了新图",
           zip_entry(jpg_out, jpg_media) == blue_jpg.read_bytes(), jpg_media)
        rels = zip_entry(jpg_out, "ppt/slides/_rels/slide2.xml.rels").decode()
        ok("slide rels 指向新 media",
           "../media/" + jpg_media.split("/")[-1] in rels, rels[:300])
        types = zip_entry(jpg_out, "[Content_Types].xml").decode()
        ok("Content-Types 补 jpeg", 'Extension="jpeg"' in types, types[:400])
        ok("slide XML 仍保留 xfrm",
           b"<a:xfrm" in zip_entry(jpg_out, slide_xml))

        exists = call("POST", "/documents/presentation/replace-image", {
            "path": str(with_image), "imagePath": str(blue),
            "output": str(replaced), "slide": 2})
        ok("输出已存在拒绝", exists.get("ok") is False, exists)
        same = call("POST", "/documents/presentation/replace-image", {
            "path": str(with_image), "imagePath": str(blue),
            "output": str(with_image), "slide": 2})
        ok("原地覆盖拒绝", same.get("ok") is False, same)
        missing = call("POST", "/documents/presentation/replace-image", {
            "path": str(with_image), "imagePath": str(blue),
            "output": str(folder / "missing.pptx"), "slide": 99})
        ok("不存在的页拒绝", missing.get("ok") is False, missing)
        bad = folder / "bad.txt"
        bad.write_text("not an image", encoding="utf-8")
        unsupported = call("POST", "/documents/presentation/replace-image", {
            "path": str(with_image), "imagePath": str(bad),
            "output": str(folder / "bad.pptx"), "slide": 2})
        ok("非图片拒绝", unsupported.get("ok") is False, unsupported)
    finally:
        for path in (deck, with_image, replaced, jpg_out, red, blue, blue_jpg):
            try:
                path.unlink()
            except FileNotFoundError:
                pass
        for leftover in ("missing.pptx", "bad.pptx"):
            try:
                (folder / leftover).unlink()
            except FileNotFoundError:
                pass
        try:
            folder.rmdir()
        except OSError:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\nPPTX 图片替换 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
