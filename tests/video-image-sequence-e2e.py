#!/usr/bin/env python3
r"""VideoPro 图片序列导入 E2E（v0.9.23 ⑤-2）。

三张 PNG 帧 → addimagesequence（fps=10）→ 3 个等长 still 片段首尾相接（0/0.1/0.2）
→ 一次撤销整批移除；缺号文件夹报 missing；非法帧率/空文件夹被拒；非编号目录走
自然排序；导出帧可用。

用法：python3 tests/video-image-sequence-e2e.py
前置：封闭实例（run-targeted 起）与 ffmpeg。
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
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def video_edit(body, timeout=180):
    return call("POST", "/video/edit", body, timeout=timeout)


def make_png(path, color):
    subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                    "-f", "lavfi", "-i", f"color=c={color}:s=64x36",
                    "-frames:v", "1", str(path)], check=True, timeout=60)


def main() -> int:
    guard_single_dev_instance()
    root = pathlib.Path(tempfile.mkdtemp(prefix="desire-seq-"))
    seq = root / "seq"
    gap = root / "gap"
    mixed = root / "mixed"
    empty = root / "empty"
    for folder in (seq, gap, mixed, empty):
        folder.mkdir()
    frame = root / "frame.png"
    try:
        make_png(seq / "frame_00001.png", "red")
        make_png(seq / "frame_00002.png", "green")
        make_png(seq / "frame_00003.png", "blue")
        make_png(gap / "frame_00001.png", "red")
        make_png(gap / "frame_00003.png", "blue")
        make_png(mixed / "b10.png", "blue")
        make_png(mixed / "a.png", "red")
        make_png(mixed / "b2.png", "green")

        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        deadline = time.time() + 20
        ready = False
        while time.time() < deadline:
            state = video_edit({"action": "state"})
            if state.get("ok") is True or "error" not in state:
                ready = True
                break
            time.sleep(0.4)
        ok("打开 VideoPro 就绪", ready, str(state)[:200])
        if not ready:
            return 1
        video_edit({"action": "new"})

        added = video_edit({"action": "addimagesequence", "folder": str(seq), "fps": 10})
        ok("导入 3 帧序列（fps=10）",
           added.get("ok") is True and added.get("count") == 3
           and added.get("numbered") is True and added.get("missing") == [],
           added)
        state = video_edit({"action": "state"})
        clips = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        clips.sort(key=lambda c: c.get("start", 0))
        ok("三个等长 still 片段首尾相接",
           len(clips) == 3
           and all(c.get("still") is True for c in clips)
           and abs(clips[0].get("start", -1)) < 0.001
           and abs(clips[1].get("start", -1) - 0.1) < 0.001
           and abs(clips[2].get("start", -1) - 0.2) < 0.001
           and all(abs(c.get("duration", 0) - 0.1) < 0.001 for c in clips),
           [(c.get("start"), c.get("duration"), c.get("still")) for c in clips])
        ok("顺序按编号（1/2/3）",
           [c.get("label") for c in clips]
           == ["frame_00001.png", "frame_00002.png", "frame_00003.png"],
           [c.get("label") for c in clips])
        ok("总时长 = 3/fps", abs(state.get("duration", 0) - 0.3) < 0.001,
           state.get("duration"))

        video_edit({"action": "undo"})
        after_undo = video_edit({"action": "state"})
        ok("一次撤销整批移除",
           not [c for c in after_undo.get("clips") or [] if c.get("kind") == "video"],
           len(after_undo.get("clips") or []))

        gap_added = video_edit({"action": "addimagesequence", "folder": str(gap), "fps": 10})
        ok("缺号序列导入但报 missing",
           gap_added.get("ok") is True and gap_added.get("count") == 2
           and gap_added.get("missing") == [2], gap_added)

        bad_fps = video_edit({"action": "addimagesequence", "folder": str(seq), "fps": 0})
        too_fast = video_edit({"action": "addimagesequence", "folder": str(seq), "fps": 61})
        ok("非法帧率被拒", bool(bad_fps.get("error")) and bool(too_fast.get("error")),
           (bad_fps, too_fast))
        empty_add = video_edit({"action": "addimagesequence", "folder": str(empty), "fps": 10})
        missing_dir = video_edit({"action": "addimagesequence",
                                  "folder": str(root / "nope"), "fps": 10})
        ok("空文件夹 / 不存在的目录被拒",
           bool(empty_add.get("error")) and bool(missing_dir.get("error")),
           (empty_add, missing_dir))

        video_edit({"action": "new"})
        mixed_added = video_edit({"action": "addimagesequence",
                                  "folder": str(mixed), "fps": 10})
        state = video_edit({"action": "state"})
        labels = [c.get("label") for c in sorted(state.get("clips") or [],
                                                 key=lambda c: c.get("start", 0))]
        ok("非编号目录自然排序（a, b2, b10）",
           mixed_added.get("ok") is True and mixed_added.get("numbered") is False
           and labels == ["a.png", "b2.png", "b10.png"], labels)

        shot = video_edit({"action": "frame", "at": 0.05, "outPath": str(frame)})
        ok("序列时间线可导出帧", shot.get("ok") is True and frame.is_file(),
           (shot, frame.is_file()))
    finally:
        shutil.rmtree(root, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\n图片序列导入 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
