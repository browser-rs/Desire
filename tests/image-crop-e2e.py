#!/usr/bin/env python3
r"""ImagePro 非破坏裁剪 E2E（v0.9.22 ⑥-1）：裁剪只改 cropRect，导出按裁剪尺寸；
撤销可回、可重裁、工程保存往返、flatten 才真正改画布。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/image-crop-e2e.py
"""

import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def gif_size(path):
    data = pathlib.Path(path).read_bytes()
    if len(data) < 10 or data[:3] != b"GIF":
        return (0, 0)
    return (int.from_bytes(data[6:8], "little"), int.from_bytes(data[8:10], "little"))


def psd_size(path):
    data = pathlib.Path(path).read_bytes()
    if len(data) < 26 or data[:4] != b"8BPS":
        return (0, 0)
    height = int.from_bytes(data[14:18], "big")
    width = int.from_bytes(data[18:22], "big")
    return (width, height)


def png_size(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                         capture_output=True, text=True, timeout=60).stdout
    width = re.search(r"pixelWidth: (\d+)", out)
    height = re.search(r"pixelHeight: (\d+)", out)
    return (int(width.group(1)), int(height.group(1))) if width and height else (0, 0)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-crop-"))
    source = work / "crop-seed.png"
    exported = work / "out.png"
    project = work / "crop.desimage"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=200x120:rate=1:duration=1",
            "-frames:v", "1", str(source),
        ], capture_output=True, text=True, timeout=60)
        ok("生成 200×120 夹具", source.is_file() and png_size(source) == (200, 120),
           made.stderr[-200:])
        if not source.is_file():
            return 2

        opened = call("POST", "/open-file", {"path": str(source)})
        ok("打开图片编辑器", opened.get("error") is None, opened)
        session = None
        deadline = time.time() + 25
        while time.time() < deadline:
            state = call("GET", "/image/state")
            if state.get("ok"):
                for entry in state.get("sessions") or []:
                    if pathlib.Path(entry.get("file") or "").resolve() == source.resolve():
                        session = entry["id"]
                        break
            if session:
                break
            time.sleep(0.35)
        ok("拿到会话", bool(session), str(state)[:160] if session is None else "")
        if not session:
            return 1

        def edit(**body):
            payload = {"session": session, **body}
            return call("POST", "/image/edit", payload)

        def export(name="out.png"):
            target = work / name
            if target.exists():
                target.unlink()
            result = edit(action="export", path=str(target), format="png")
            return (target, result)

        crop = edit(action="setcrop", rect=[20, 10, 100, 60])
        ok("setcrop 成功且不改画布",
           crop.get("ok") is True and crop.get("width") == 200 and crop.get("height") == 120
           and crop.get("cropWidth") == 100 and crop.get("cropHeight") == 60, crop)
        target, result = export()
        ok("导出按裁剪尺寸 100×60", result.get("ok") is True and png_size(target) == (100, 60),
           png_size(target))

        edit(action="undo")
        target, result = export("undo.png")
        ok("撤销裁剪后导出回到 200×120",
           result.get("ok") is True and png_size(target) == (200, 120), png_size(target))

        recrop = edit(action="setcrop", rect=[40, 20, 80, 40])
        target, result = export("recrop.png")
        ok("可重裁成 80×40",
           recrop.get("ok") is True and png_size(target) == (80, 40), png_size(target))

        cleared = edit(action="setcrop", rect=None)
        target, result = export("clear.png")
        ok("setcrop null 还原全图",
           cleared.get("ok") is True and png_size(target) == (200, 120), png_size(target))

        edit(action="setcrop", rect=[20, 10, 100, 60])
        saved = edit(action="project", op="save", path=str(project))
        ok("工程保存", saved.get("ok") is True, saved)
        reopened = edit(action="project", op="open", path=str(project))
        target, result = export("reopen.png")
        ok("工程重开后 cropRect 仍在（导出 100×60）",
           reopened.get("ok") is True and png_size(target) == (100, 60), png_size(target))

        # v0.9.23 ⑧-2：PSD 导出与帧动画也按文档 cropRect 裁。
        edit(action="setcrop", rect=[20, 10, 100, 60])
        psd_path = work / "cropped.psd"
        psd_result = edit(action="export", path=str(psd_path))
        ok("PSD 导出按裁剪尺寸 100×60",
           psd_result.get("ok") is True and psd_path.is_file()
           and psd_size(psd_path) == (100, 60),
           (psd_result, psd_size(psd_path) if psd_path.is_file() else None))
        edit(action="layer", op="add", name="Frame2")
        gif_path = work / "cropped.gif"
        anim = edit(action="exportanimation", path=str(gif_path), format="gif",
                    frameDuration=0.1, loop=1)
        ok("帧动画 GIF 按裁剪尺寸 100×60",
           anim.get("ok") is True and (anim.get("width"), anim.get("height")) == (100, 60)
           and gif_path.is_file() and gif_size(gif_path) == (100, 60),
           (anim, gif_size(gif_path) if gif_path.is_file() else None))
        apng_path = work / "cropped.apng"
        anim_png = edit(action="exportanimation", path=str(apng_path), format="apng",
                        frameDuration=0.1, loop=1)
        ok("帧动画 APNG 按裁剪尺寸 100×60",
           anim_png.get("ok") is True
           and (anim_png.get("width"), anim_png.get("height")) == (100, 60),
           anim_png)
        flat = edit(action="flattencrop")
        state = call("GET", "/image/state")
        target, result = export("flat.png")
        ok("flattencrop 真正改画布（100×60）",
           flat.get("ok") is True and flat.get("width") == 100 and flat.get("height") == 60
           and png_size(target) == (100, 60), (flat, png_size(target)))
    finally:
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\nImagePro 非破坏裁剪 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
