#!/usr/bin/env python3
"""VideoPro 主体蒙版渲染/跟踪 E2E（v0.9.17 ⑤-1）。

覆盖：
  1) mask set subject=true 回读；
  2) subject 蒙版下 frame 渲染不崩（无主体时回退矩形）；
  3) 无人物视频 mask track 明确返回 “No subject found”，不写假关键帧。

真实人物视频的抠像/跟踪观感交给手动验证（自动断言不伪造 Vision 结果）。

用法：python3 tests/video-subject-e2e.py
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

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


def edit(**kwargs):
    return call("POST", "/video/edit", kwargs)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-video-subject-"))
    video = folder / "subject.mp4"
    frame_png = folder / "frame.png"
    subprocess.run(["ffmpeg", "-y", "-f", "lavfi", "-i",
                    "color=c=red:s=320x180:d=1", "-pix_fmt", "yuv420p",
                    str(video)], check=True, capture_output=True, timeout=60)
    tab = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
    tab_index = tab.get("index")
    try:
        time.sleep(1.5)
        ok("新工程", edit(action="new").get("ok") is True)
        added = edit(action="addclip", path=str(video), track="video",
                     at=0, duration=1)
        ok("加入测试片段", added.get("ok") is True, added)
        clip = next((c for c in edit(action="state").get("clips", [])
                     if c.get("label") == "subject.mp4"), None)
        ok("状态含片段", clip is not None)
        if clip:
            clip_id = clip.get("id")
            set_result = edit(action="mask", id=clip_id, op="set",
                              shape="rectangle",
                              rect={"x": 0.2, "y": 0.2,
                                    "width": 0.6, "height": 0.6},
                              subject=True)
            ok("subject=true 回读", set_result.get("ok") is True
               and (set_result.get("mask") or {}).get("subject") is True,
               set_result)
            rendered = edit(action="frame", at=0.5, outPath=str(frame_png))
            ok("subject 蒙版下渲染不崩（无主体回退矩形）",
               rendered.get("ok") is not False and frame_png.exists(),
               rendered)
            tracked = edit(action="mask", id=clip_id, op="track")
            ok("无人物视频明确报 No subject found",
               "No subject found" in json.dumps(tracked, ensure_ascii=False),
               tracked)
            after = next((c for c in edit(action="state").get("clips", [])
                          if c.get("id") == clip_id), {})
            ok("失败不写假关键帧", (after.get("mask") or {}).get("keyframes", 0) == 0,
               after.get("mask"))
    finally:
        edit(action="new")
        if tab_index is not None:
            call("POST", "/close-tab", {"index": tab_index})
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nVideo subject E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
