#!/usr/bin/env python3
r"""PPTX 图片裁剪 E2E（v0.9.25 ⑦-2）。

PresentationWriter 生成 deck → image-slide 加一张图 → Python 在 slide2 复制出第二张
<p:pic> → POST /documents/pptx/crop-image 原地裁剪 image 0 → 检查 srcRect 值/位置、
第二张图与其他部件字节不变、.pptx.bak、unzip -t、readPresentation imageDetails 回显、
再次覆盖、reset 清除、inPlace=false 新文件、非法裁剪/索引被拒、离屏快照。

用法：python3 tests/pptx-image-crop-e2e.py（bash tests/run-targeted.sh pptx-image-crop）
前置：封闭实例（run-targeted 起）与 ffmpeg。
"""
import hashlib
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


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


def unzip_text(path, member):
    out = subprocess.run(["/usr/bin/unzip", "-p", str(path), member],
                         capture_output=True, check=False)
    return out.stdout.decode("utf-8", "replace")


def entries(path):
    with zipfile.ZipFile(path) as archive:
        return {name: archive.read(name) for name in archive.namelist()}


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def pics(slide_xml):
    return re.findall(r"<p:pic\b[^>]*>.*?</p:pic>", slide_xml, flags=re.S)


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-pptx-crop-"))
    still = folder / "photo.png"
    source_deck = folder / "base.pptx"
    deck = folder / "deck.pptx"
    new_file = folder / "deck-cropped.pptx"
    try:
        made = subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                               "-f", "lavfi", "-i", "color=c=red:s=640x360",
                               "-frames:v", "1", str(still)],
                              capture_output=True, text=True, timeout=60)
        ok("生成测试图片", still.is_file(), made.stderr[-200:])
        if not still.is_file():
            return 2
        exported = call("POST", "/documents/presentation/export",
                        {"outline": "# Deck\n## First\n- one", "path": str(source_deck)})
        ok("生成两页 deck", exported.get("ok") is True and source_deck.is_file(), exported)
        added = call("POST", "/documents/presentation/image-slide",
                     {"path": str(source_deck), "imagePath": str(still),
                      "output": str(deck)})
        ok("追加图片页", added.get("ok") is True and deck.is_file(), added)
        if not deck.is_file():
            return 1

        # 在 slide2 复制出第二张 <p:pic>（共用同一图片关系），验证只改 imageIndex 对应图。
        data = entries(deck)
        slide_xml = data["ppt/slides/slide2.xml"].decode("utf-8")
        found = pics(slide_xml)
        ok("slide2 初始有一张图片且无 srcRect",
           len(found) == 1 and "<a:srcRect" not in slide_xml, (len(found), slide_xml[:200]))
        if len(found) != 1:
            return 1
        second = re.sub(r'name="[^"]*"', 'name="Second"', found[0], count=1)
        slide_xml = slide_xml.replace(found[0], found[0] + "\n" + second, 1)
        data["ppt/slides/slide2.xml"] = slide_xml.encode("utf-8")
        with zipfile.ZipFile(deck, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, blob in data.items():
                archive.writestr(name, blob)
        original_entries = data
        original_hash = sha(deck)

        cropped = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": 0.1, "t": 0.05, "r": 0.2, "b": 0.15}, "inPlace": True})
        backup = pathlib.Path(cropped.get("backup") or "")
        ok("原地裁剪成功并返回 backup",
           cropped.get("ok") is True and cropped.get("path") == str(deck)
           and cropped.get("slide") == 2 and cropped.get("imageIndex") == 0
           and abs((cropped.get("crop") or {}).get("l", -1) - 0.1) < 1e-6
           and backup.is_file() and backup.name.endswith(".pptx.bak"),
           cropped)
        ok("backup 是裁剪前的完整副本",
           backup.is_file() and sha(backup) == original_hash, str(backup))
        check = subprocess.run(["/usr/bin/unzip", "-t", str(deck)],
                               capture_output=True, text=True, timeout=60)
        ok("裁剪后 zip 完整（unzip -t）", check.returncode == 0,
           (check.stdout + check.stderr)[-200:])

        after_entries = entries(deck)
        after_slide = after_entries["ppt/slides/slide2.xml"].decode("utf-8")
        after_pics = pics(after_slide)
        ok("srcRect 只写入第一张图、值/位置正确（blip 后 stretch 前）",
           len(after_pics) == 2
           and '<a:srcRect l="10000" t="5000" r="20000" b="15000"/>' in after_pics[0]
           and "<a:srcRect" not in after_pics[1]
           and re.search(r'<a:blip\b[^>]*/><a:srcRect l="10000" t="5000" r="20000" b="15000"/><a:stretch>',
                         after_pics[0]) is not None,
           after_pics)
        others_same = all(
            after_entries[name] == blob for name, blob in original_entries.items()
            if name != "ppt/slides/slide2.xml")
        ok("其他部件（媒体/rels/其他页）字节不变", others_same,
           [name for name in original_entries if name in after_entries
            and after_entries[name] != original_entries[name]])

        read = call("POST", "/documents/presentation", {"path": str(deck)})
        details = read.get("imageDetails") or []
        row0 = next((r for r in details if r.get("slide") == 2 and r.get("index") == 0), {})
        row1 = next((r for r in details if r.get("slide") == 2 and r.get("index") == 1), {})
        ok("readPresentation imageDetails 回显 crop（第一张有、第二张无）",
           read.get("ok") is True and read.get("images") == 2 and len(details) == 2
           and abs((row0.get("crop") or {}).get("l", -1) - 0.1) < 1e-6
           and row1.get("crop") is None,
           read.get("imageDetails"))

        overwritten = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": 0.2, "t": 0, "r": 0, "b": 0}})
        after2 = unzip_text(deck, "ppt/slides/slide2.xml")
        ok("已有 srcRect 被替换而非重复",
           overwritten.get("ok") is True
           and after2.count("<a:srcRect") == 1
           and 'l="20000"' in after2 and 'l="10000"' not in after2,
           (overwritten, after2.count("<a:srcRect")))

        reset = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0})
        reset_xml = unzip_text(deck, "ppt/slides/slide2.xml")
        ok("crop 省略/null 清除 srcRect",
           reset.get("ok") is True and "<a:srcRect" not in reset_xml,
           (reset, reset_xml[:200]))
        zero = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": 0, "t": 0, "r": 0, "b": 0}})
        ok("零裁剪也清除 srcRect",
           zero.get("ok") is True and "<a:srcRect" not in unzip_text(deck, "ppt/slides/slide2.xml"),
           zero)
        reset_hash = sha(deck)

        copied = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": 0.25, "t": 0.1, "r": 0.1, "b": 0}, "inPlace": False,
            "output": str(new_file)})
        copied_xml = unzip_text(new_file, "ppt/slides/slide2.xml") if new_file.is_file() else ""
        ok("inPlace=false 写新文件、源文件不变",
           copied.get("ok") is True and copied.get("path") == str(new_file)
           and "backup" not in copied and new_file.is_file()
           and sha(deck) == reset_hash
           and '<a:srcRect l="25000" t="10000" r="10000" b="0"/>' in copied_xml,
           (copied, sha(deck) == reset_hash))

        bad = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": -0.1, "t": 0, "r": 0, "b": 0}})
        bad_sum = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 0,
            "crop": {"l": 0.49, "t": 0, "r": 0.5, "b": 0}})
        ok("非法裁剪被拒且不改源文件",
           bad.get("ok") is False and bad_sum.get("ok") is False
           and sha(deck) == reset_hash,
           (bad, bad_sum))
        bad_slide = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 9, "imageIndex": 0,
            "crop": {"l": 0.1, "t": 0, "r": 0, "b": 0}})
        bad_index = call("POST", "/documents/pptx/crop-image", {
            "path": str(deck), "slide": 2, "imageIndex": 9,
            "crop": {"l": 0.1, "t": 0, "r": 0, "b": 0}})
        ok("无效 slide / imageIndex 被拒",
           bad_slide.get("ok") is False and bad_index.get("ok") is False,
           (bad_slide, bad_index))

        reread = call("POST", "/documents/presentation", {"path": str(deck)})
        ok("裁剪/清除后文档仍可回读",
           reread.get("ok") is True and reread.get("slides") == 2
           and reread.get("images") == 2, reread)

        shot = call("GET", "/panel/snapshot?name=pptxcrop", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("裁剪弹层离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nPPTX 图片裁剪 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
