#!/usr/bin/env python3
"""VideoPro 手绘路径（roto）蒙版 E2E（v0.9.18 ⑤-1）。

新工程 → 1 秒测试片 → mask set 三角形路径 + smooth → 回读路径/关键帧 →
追加 4 点关键帧 → frame 渲染出 PNG → 非法路径拒绝 → clear。

用法：python3 tests/video-roto-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def edit(**kwargs):
    return call("POST", "/video/edit", kwargs)


def clip_of(clip_id):
    return next((c for c in edit(action="state").get("clips", [])
                 if c.get("id") == clip_id), {})


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-video-roto-"))
    video = folder / "roto.mp4"
    automation = pathlib.Path(data_dir) / "Automation"
    automation.mkdir(parents=True, exist_ok=True)
    frame = automation / f"roto-{uuid.uuid4().hex[:6]}.png"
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
                     if c.get("label") == "roto.mp4"), None)
        ok("状态含片段", clip is not None)
        if not clip:
            return 1
        clip_id = clip.get("id")
        triangle = [{"x": 0.2, "y": 0.2}, {"x": 0.8, "y": 0.2},
                    {"x": 0.5, "y": 0.8}]
        created = edit(action="mask", id=clip_id, op="set",
                       path=triangle, smooth=True)
        ok("设置三角形路径", created.get("ok") is True, created)
        mask = clip_of(clip_id).get("mask") or {}
        ok("回读路径点数", mask.get("pathPoints") == 3, str(mask))
        ok("回读路径关键帧", mask.get("pathKeyframes") == 1, str(mask))
        ok("回读平滑标记", mask.get("smoothPath") is True, str(mask))

        quad = [{"x": 0.3, "y": 0.3}, {"x": 0.7, "y": 0.3},
                {"x": 0.7, "y": 0.7}, {"x": 0.3, "y": 0.7}]
        keyed = edit(action="mask", id=clip_id, op="keyframe",
                     at=0.5, path=quad)
        ok("追加关键帧", keyed.get("ok") is True and keyed.get("keyframes") == 2,
           keyed)
        reopened = clip_of(clip_id).get("mask") or {}
        ok("回读两个关键帧", reopened.get("pathKeyframes") == 2, str(reopened))

        rendered = edit(action="frame", at=0.5, outPath=str(frame))
        ok("按路径渲染帧", rendered.get("ok") is True, str(rendered)[:300])
        ok("渲染文件写盘", frame.is_file() and frame.stat().st_size > 1_000,
           f"{frame.stat().st_size if frame.is_file() else 'missing'}")

        bad = edit(action="mask", id=clip_id, op="set",
                   path=[{"x": 0.1, "y": 0.1}, {"x": 0.2, "y": 0.2}])
        ok("非法路径拒绝", bad.get("ok") is not True and bool(bad.get("error")), bad)

        cleared = edit(action="mask", id=clip_id, op="clear")
        ok("清除蒙版", cleared.get("ok") is True, cleared)
        ok("清除后为空", clip_of(clip_id).get("mask") is None)
    finally:
        edit(action="new")
        if tab_index is not None:
            call("POST", "/close-tab", {"index": tab_index})
        shutil.rmtree(folder, ignore_errors=True)
        try:
            frame.unlink()
        except FileNotFoundError:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\nVideo roto E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
