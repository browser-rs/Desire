#!/usr/bin/env python3
"""PPTX 图片页保真 E2E（v0.9.15 ⑦-2）：本地 fixture，不联网。

覆盖：
  1) 读取带 `p:pic` 的 PPTX → `/documents/presentation` 回显 images/imageSlides；
  2) `/documents/presentation/reexport` 保留 `ppt/media` 与图片关系；
  3) 输出不能覆盖源文件。

用法：python3 tests/pptx-image-e2e.py
"""

import base64
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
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


def entries(path):
    out = subprocess.run(["/usr/bin/unzip", "-Z1", str(path)],
                         capture_output=True, text=True, check=False)
    return out.stdout.splitlines()


def make_fixture(folder):
    shutil.copy(ROOT / "apps/macos/Desire/Features/Office/PresentationWriter.swift",
                folder / "PresentationWriter.swift")
    shutil.copy(ROOT / "apps/macos/Desire/App/ProcessTimeout.swift",
                folder / "ProcessTimeout.swift")
    shutil.copy(ROOT / "tests/tools/pptx-image-main.swift", folder / "main.swift")
    binary = folder / "make-pptx"
    run = subprocess.run(
        ["xcrun", "swiftc", str(folder / "PresentationWriter.swift"),
         str(folder / "ProcessTimeout.swift"),
         str(ROOT / "apps/macos/Desire/Features/Office/PresentationReaderCore.swift"),
         str(ROOT / "apps/macos/Desire/Features/Office/PPTXImageCore.swift"),
         str(folder / "main.swift"), "-o", str(binary)],
        capture_output=True, text=True, timeout=120)
    if run.returncode != 0:
        return None, run.stderr[-400:]
    deck = folder / "image.pptx"
    run = subprocess.run([str(binary), str(deck)], capture_output=True, text=True,
                         timeout=60)
    if run.returncode != 0 or not deck.is_file():
        return None, run.stderr[-300:]
    return deck, ""


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-pptx-image-"))
    try:
        deck, error = make_fixture(folder)
        ok("图片 PPTX fixture 生成", deck is not None, error)
        if deck is None:
            raise SystemExit(1)
        read = call("POST", "/documents/presentation", {"path": str(deck)})
        ok("读取带图 PPTX", read.get("ok") is True and read.get("images") == 1, read)
        ok("图片页码", read.get("imageSlides") == [1], read)

        output = folder / "reexported.pptx"
        reexported = call("POST", "/documents/presentation/reexport",
                          {"path": str(deck), "output": str(output)})
        ok("图片页再导出成功", reexported.get("ok") is True, reexported)
        media = [e for e in entries(output) if e.startswith("ppt/media/") and not e.endswith("/")]
        ok("输出保留 media", len(media) == 1, media)
        rels = [e for e in entries(output) if e.endswith(".rels")]
        has_image_rel = False
        for rel in rels:
            raw = subprocess.run(["/usr/bin/unzip", "-p", str(output), rel],
                                 capture_output=True, check=False).stdout
            if b"/image" in raw:
                has_image_rel = True
                break
        ok("输出保留图片关系", has_image_rel)
        reread = call("POST", "/documents/presentation", {"path": str(output)})
        ok("输出回读图片", reread.get("images") == 1, reread)

        same = call("POST", "/documents/presentation/reexport",
                    {"path": str(deck), "output": str(deck)})
        ok("不允许覆盖源文件", same.get("ok") is not True, same)

        # 插入单图页（v0.9.15 ⑦-2 补全）
        image = folder / "insert.png"
        image.write_bytes(base64.b64decode(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMB/axKm4sAAAAASUVORK5CYII="))
        plus = folder / "plus.pptx"
        inserted = call("POST", "/documents/presentation/image-slide",
                        {"path": str(deck), "imagePath": str(image),
                         "output": str(plus)})
        ok("插入图片页成功", inserted.get("ok") is True, inserted)
        ok("插入后页数 +1", inserted.get("slides") == 2, inserted)
        ok("插入后图片数 +1", inserted.get("images") == 2, inserted)
        zip_test = subprocess.run(["/usr/bin/unzip", "-t", "-q", str(plus)],
                                  capture_output=True, text=True, check=False)
        ok("插入后 zip 完整", zip_test.returncode == 0, zip_test.stderr[-200:])
        names = entries(plus)
        ok("插入后新增 slide2", "ppt/slides/slide2.xml" in names, names)
        ok("插入后新增 slide2 rels", "ppt/slides/_rels/slide2.xml.rels" in names, names)
        media = [e for e in names if e.startswith("ppt/media/") and not e.endswith("/")]
        ok("插入后 media 两件", len(media) == 2, media)
        reread_plus = call("POST", "/documents/presentation", {"path": str(plus)})
        ok("插入后回读两页两图",
           reread_plus.get("slides") == 2 and reread_plus.get("images") == 2
           and reread_plus.get("imageSlides") == [1, 2], reread_plus)
        again = call("POST", "/documents/presentation/image-slide",
                     {"path": str(deck), "imagePath": str(image),
                      "output": str(plus)})
        ok("插入不覆盖已有输出", again.get("ok") is not True, again)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPPTX image E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
