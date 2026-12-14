#!/usr/bin/env python3
r"""VideoPro 音视频联动 E2E（v0.9.23 ⑤-1）。

4 秒带音轨测试片：同源视频 + 音频各加一条 → link → 移动视频音频跟随 →
split 成对分裂（左右各成一组）→ 取消链接后独立 → 移动只动视频 → 保存重开
link 仍在 → 导出帧可用。

用法：python3 tests/video-linked-clips-e2e.py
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


def clips_by_id(state):
    return {c.get("id"): c for c in (state.get("clips") or [])}


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-linked-"))
    source = folder / "clip.mp4"
    project = folder / "project.dtl"
    frame = folder / "frame.png"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=navy:s=320x180:d=4:r=30",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=4",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
            "-shortest", str(source)], capture_output=True, text=True, timeout=120)
        ok("生成带音轨测试片", source.is_file(), made.stderr[-300:])
        if not source.is_file():
            return 2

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
        video_edit({"action": "addclip", "path": str(source), "track": "video",
                    "duration": 4})
        video_edit({"action": "addclip", "path": str(source), "track": "audio",
                    "duration": 4})
        state = video_edit({"action": "state"})
        videos = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        audios = [c for c in state.get("clips") or [] if c.get("kind") == "audio"]
        ok("视频与音频各一条", len(videos) == 1 and len(audios) == 1,
           (len(videos), len(audios)))
        if len(videos) != 1 or len(audios) != 1:
            return 1
        v = videos[0]["id"]
        a = audios[0]["id"]

        linked = video_edit({"action": "link", "ids": [v, a]})
        state = video_edit({"action": "state"})
        by_id = clips_by_id(state)
        link_id = linked.get("linkID")
        ok("链接成功且同组共享 linkID",
           linked.get("ok") is True and bool(link_id)
           and by_id.get(v, {}).get("linkID") == link_id
           and by_id.get(a, {}).get("linkID") == link_id, (linked, by_id.get(v)))
        missing = video_edit({"action": "link", "ids": [v]})
        ok("少于两条链接被拒", bool(missing.get("error")), missing)

        moved = video_edit({"action": "move", "id": v, "at": 1})
        state = video_edit({"action": "state"})
        by_id = clips_by_id(state)
        ok("移动视频音频跟随",
           moved.get("ok") is True
           and abs((by_id.get(v) or {}).get("start", -1) - 1) < 0.001
           and abs((by_id.get(a) or {}).get("start", -1) - 1) < 0.001,
           (by_id.get(v), by_id.get(a)))

        video_edit({"action": "split", "at": 2})
        state = video_edit({"action": "state"})
        videos = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        audios = [c for c in state.get("clips") or [] if c.get("kind") == "audio"]
        ok("split 成对分裂（左右各 2 条）", len(videos) == 2 and len(audios) == 2,
           (len(videos), len(audios)))
        if len(videos) != 2 or len(audios) != 2:
            return 1
        v_left = next(c for c in videos if abs(c.get("start", 0) - 1) < 0.05)
        v_right = next(c for c in videos if abs(c.get("start", 0) - 2) < 0.05)
        a_left = next(c for c in audios if abs(c.get("start", 0) - 1) < 0.05)
        a_right = next(c for c in audios if abs(c.get("start", 0) - 2) < 0.05)
        ok("左对同组、右对同组且左右不同组",
           v_left.get("linkID") and v_left.get("linkID") == a_left.get("linkID")
           and v_right.get("linkID") and v_right.get("linkID") == a_right.get("linkID")
           and v_left.get("linkID") != v_right.get("linkID"),
           (v_left.get("linkID"), v_right.get("linkID")))
        ok("右段源入点顺延",
           abs(v_right.get("sourceStart", 0) - 1) < 0.01
           and abs(a_right.get("sourceStart", 0) - 1) < 0.01,
           (v_right.get("sourceStart"), a_right.get("sourceStart")))

        video_edit({"action": "move", "id": v_left["id"], "at": 0.5})
        state = video_edit({"action": "state"})
        by_id = clips_by_id(state)
        ok("移动左视频，左音频跟随",
           abs((by_id.get(v_left["id"]) or {}).get("start", -1) - 0.5) < 0.001
           and abs((by_id.get(a_left["id"]) or {}).get("start", -1) - 0.5) < 0.001,
           (by_id.get(v_left["id"]), by_id.get(a_left["id"])))
        ok("右组不跟着动",
           abs((by_id.get(v_right["id"]) or {}).get("start", -1) - 2) < 0.001
           and abs((by_id.get(a_right["id"]) or {}).get("start", -1) - 2) < 0.001,
           (by_id.get(v_right["id"]), by_id.get(a_right["id"])))

        unlinked = video_edit({"action": "unlink", "id": v_left["id"]})
        state = video_edit({"action": "state"})
        by_id = clips_by_id(state)
        ok("取消链接清掉左组",
           unlinked.get("ok") is True
           and by_id.get(v_left["id"], {}).get("linkID") is None
           and by_id.get(a_left["id"], {}).get("linkID") is None,
           (unlinked, by_id.get(v_left["id"])))
        ok("取消链接不动右组",
           by_id.get(v_right["id"], {}).get("linkID") == v_right.get("linkID")
           and by_id.get(a_right["id"], {}).get("linkID") == v_right.get("linkID"),
           by_id.get(v_right["id"]))

        video_edit({"action": "move", "id": v_left["id"], "at": 0})
        state = video_edit({"action": "state"})
        by_id = clips_by_id(state)
        ok("取消后各自独立（移动视频音频不动）",
           abs((by_id.get(v_left["id"]) or {}).get("start", -1)) < 0.001
           and abs((by_id.get(a_left["id"]) or {}).get("start", -1) - 0.5) < 0.001,
           (by_id.get(v_left["id"]), by_id.get(a_left["id"])))

        saved = video_edit({"action": "save", "path": str(project)})
        ok("保存工程", saved.get("ok") is True and project.is_file(), saved)
        video_edit({"action": "new"})
        loaded = video_edit({"action": "load", "path": str(project)})
        state = video_edit({"action": "state"})
        by_id = clips_by_id(state)
        ok("重开工程后 link 仍在",
           loaded.get("ok") is True
           and by_id.get(v_right["id"], {}).get("linkID") == v_right.get("linkID")
           and by_id.get(a_right["id"], {}).get("linkID") == v_right.get("linkID")
           and by_id.get(v_left["id"], {}).get("linkID") is None,
           (loaded, by_id.get(v_right["id"])))

        shot = video_edit({"action": "frame", "at": 0.2, "outPath": str(frame)})
        ok("联动后的时间线可导出帧", shot.get("ok") is True and frame.is_file(),
           (shot, frame.is_file()))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\n音视频联动 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
