#!/usr/bin/env python3
"""绿幕抠像 E2E（v0.9.5 件 5-1）：绿幕 + 红块 fixture，开 key 后背景透明（合成黑）、
前景保留；关 key / undo 恢复；导出帧与预览帧同源；非法颜色拒绝。

前置：封闭实例在跑（run-targeted 默认起）。fixture 用 ffmpeg 本地合成。
用法：python3 tests/chroma-key-e2e.py
      （或 bash tests/run-targeted.sh chroma-key）
"""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=180):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


def edit(**body):
    return call("/video/edit", body)


def state():
    return call("/video/state")


def sample(path, at=0.5, width=320, height=180):
    """ffmpeg 抽帧到 width×height 的 RGB 字节；返回 (buf, w, h)。"""
    args = ["ffmpeg", "-v", "error"]
    if path.lower().endswith((".png", ".jpg", ".jpeg")):
        args += ["-i", path]
    else:
        args += ["-ss", str(at), "-i", path]
    args += ["-frames:v", "1", "-vf", f"scale={width}:{height}",
             "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    out = subprocess.run(args, capture_output=True).stdout
    return out, width, height


def pixel(buf, width, x, y):
    offset = (y * width + x) * 3
    if offset + 2 >= len(buf):
        return None
    return buf[offset], buf[offset + 1], buf[offset + 2]


def is_green(rgb):
    return bool(rgb) and rgb[1] > 120 and rgb[0] < 100 and rgb[2] < 100


def is_dark(rgb):
    return bool(rgb) and max(rgb) < 55


def is_red(rgb):
    return bool(rgb) and rgb[0] > 130 and rgb[1] < 100 and rgb[2] < 100


def main() -> int:
    guard_single_dev_instance()
    work = pathlib.Path(tempfile.mkdtemp(prefix="chroma-e2e-"))
    fixture = work / "green.mp4"
    frame_png = work / "frame.png"
    exported = work / "keyed.mp4"
    try:
        subprocess.run([
            "ffmpeg", "-v", "error", "-f", "lavfi",
            "-i", "color=c=#00FF00:s=320x180:d=2:r=24",
            "-vf", "drawbox=x=100:y=50:w=120:h=80:color=red:t=fill",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "24", "-y", str(fixture),
        ], check=True)
        ok("fixture 生成", fixture.is_file() and fixture.stat().st_size > 1000)

        # VideoPro 命令要求编辑器页存在（/video/edit 定向到活动编辑器）。
        opened = call("/new-tab", {"url": "desire://tools/videoEditor"})
        time.sleep(2.5)
        ok("编辑器页打开", opened.get("index") is not None, opened)

        edit(action="new")
        edit(action="addclip", path=str(fixture))
        clip = next((c for c in state().get("clips", []) if c.get("kind") == "video"), None)
        ok("片段加入", clip is not None, state().get("clips"))
        if not clip:
            raise SystemExit(1)
        clip_id = clip["id"]

        # 1) 未开 key：背景是绿色。
        response = edit(action="frame", at=0.5, outPath=str(frame_png))
        ok("抽帧成功", response.get("ok") is True and frame_png.is_file(), response)
        buf, w, h = sample(str(frame_png))
        ok("开 key 前背景为绿", is_green(pixel(buf, w, 20, 20)), pixel(buf, w, 20, 20))
        ok("开 key 前红块存在", is_red(pixel(buf, w, w // 2, h // 2)),
           pixel(buf, w, w // 2, h // 2))

        # 2) 开 key：背景透明（合成到黑底），前景红块保留。
        keyed = edit(action="setclip", id=clip_id,
                     chroma={"enabled": True, "colorHex": "#00FF00",
                             "similarity": 0.35, "smoothness": 0.12, "spill": 0.6})
        ok("setclip chroma 接受", keyed.get("ok") is True, keyed)
        echo = next((c for c in state().get("clips", []) if c.get("id") == clip_id), {})
        ok("state 回显绿幕参数", (echo.get("chroma") or {}).get("colorHex") == "#00FF00",
           echo.get("chroma"))
        edit(action="frame", at=0.5, outPath=str(frame_png))
        buf, w, h = sample(str(frame_png))
        ok("开 key 后背景变黑", is_dark(pixel(buf, w, 20, 20)), pixel(buf, w, 20, 20))
        ok("开 key 后红块保留", is_red(pixel(buf, w, w // 2, h // 2)),
           pixel(buf, w, w // 2, h // 2))

        # 3) 导出整段：与抽帧同源（自定义合成器也走导出路径）。
        if exported.exists():
            exported.unlink()
        exported_result = edit(action="export", path=str(exported))
        ok("导出成功", exported_result.get("ok") is True and exported.is_file(),
           exported_result)
        if exported.is_file():
            buf, w, h = sample(str(exported))
            ok("导出帧背景透明为黑", is_dark(pixel(buf, w, 20, 20)), pixel(buf, w, 20, 20))
            ok("导出帧红块保留", is_red(pixel(buf, w, w // 2, h // 2)),
               pixel(buf, w, w // 2, h // 2))

        # 4) undo 恢复未 key 的绿色。
        edit(action="undo")
        edit(action="frame", at=0.5, outPath=str(frame_png))
        buf, w, h = sample(str(frame_png))
        ok("undo 恢复绿色背景", is_green(pixel(buf, w, 20, 20)), pixel(buf, w, 20, 20))

        # 5) enabled=false 等同关闭；非法颜色拒绝。
        edit(action="setclip", id=clip_id,
             chroma={"enabled": True, "colorHex": "#00FF00"})
        edit(action="setclip", id=clip_id, chroma={"enabled": False})
        edit(action="frame", at=0.5, outPath=str(frame_png))
        buf, w, h = sample(str(frame_png))
        ok("enabled=false 关闭 key", is_green(pixel(buf, w, 20, 20)),
           pixel(buf, w, 20, 20))
        bad = edit(action="setclip", id=clip_id, chroma={"enabled": True, "colorHex": "green"})
        ok("非法颜色拒绝", bool(bad.get("error")), bad)
    finally:
        import shutil
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\n绿幕抠像 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
