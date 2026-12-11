#!/usr/bin/env python3
"""VideoPro 蒙版命令 E2E（v0.9.16 ⑤-1）。

打开 VideoPro → 新工程 → 加 1 秒测试片 → mask set/clear → state 回读。
渲染像素不在此断言（合成器由 harness/导出链路覆盖）。

用法：python3 tests/video-mask-e2e.py
"""
import json
import pathlib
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
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-video-mask-"))
    video = folder / "mask.mp4"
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
        state = edit(action="state")
        clip = next((c for c in state.get("clips", [])
                     if c.get("label") == "mask.mp4"), None)
        ok("状态含片段", clip is not None, state)
        if clip:
            clip_id = clip.get("id")
            set_result = edit(action="mask", id=clip_id, op="set",
                              shape="rectangle",
                              rect={"x": 0.25, "y": 0.25,
                                    "width": 0.5, "height": 0.5},
                              feather=10)
            ok("设置蒙版", set_result.get("ok") is True, set_result)
            after = next((c for c in edit(action="state").get("clips", [])
                          if c.get("id") == clip_id), {})
            mask = after.get("mask") or {}
            ok("回读矩形", mask.get("shape") == "rectangle"
               and abs((mask.get("rect") or {}).get("x", -1) - 0.25) < 1e-6,
               after)
            ok("回读羽化", mask.get("feather") == 10, after)
            cleared = edit(action="mask", id=clip_id, op="clear")
            ok("清除蒙版", cleared.get("ok") is True, cleared)
            final = next((c for c in edit(action="state").get("clips", [])
                          if c.get("id") == clip_id), {})
            ok("清除后为空", final.get("mask") is None, final)
    finally:
        edit(action="new")
        if tab_index is not None:
            call("POST", "/close-tab", {"index": tab_index})
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nVideo mask E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
