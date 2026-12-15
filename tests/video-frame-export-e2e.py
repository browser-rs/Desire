#!/usr/bin/env python3
r"""VideoPro 导出 PNG/JPEG 帧序列 E2E（v0.9.26 ⑤-1）。

4 秒测试片 → exportframes PNG/JPEG 480px → 文件名/帧数/尺寸/可解码；fps/宽度/范围夹取/
调色片段；非空目录与非法参数拒绝；工程不变；离屏快照；video-pro-actions 静态闸门。

前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
用法：python3 tests/video-frame-export-e2e.py
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
SIPS = shutil.which("sips") or "/usr/bin/sips"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=240):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def vedit(body, timeout=240):
    return call("POST", "/video/edit", body, timeout=timeout)


def image_size(path):
    out = subprocess.run([SIPS, "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                         capture_output=True, text=True, timeout=30)
    width = height = 0
    for line in out.stdout.splitlines():
        if "pixelWidth:" in line:
            width = int(line.split(":")[-1].strip())
        elif "pixelHeight:" in line:
            height = int(line.split(":")[-1].strip())
    return width, height


def files(directory):
    return sorted(p.name for p in pathlib.Path(directory).iterdir() if p.is_file())


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-vframes-"))
    source = folder / "clip.mp4"
    tab_index = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=4",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast",
            str(source)], capture_output=True, text=True, timeout=120)
        ok("生成 4 秒测试片", source.is_file(), made.stderr[-200:])
        if not source.is_file():
            return 2
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        deadline = time.time() + 25
        ready = False
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 就绪", ready, str(state)[:200])
        if not ready:
            return 1
        ok("命令面含 exportframes",
           "exportframes" in (state.get("capabilities") or []), state.get("capabilities"))
        vedit({"action": "new"})
        added = vedit({"action": "addclip", "path": str(source), "track": "video",
                       "duration": 4})
        state = vedit({"action": "state"})
        clips = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        ok("加入 4 秒测试片段", added.get("ok") is True and len(clips) == 1, (added, clips))
        if len(clips) != 1:
            return 1
        clip_id = clips[0]["id"]
        before_ids = [c.get("id") for c in state.get("clips") or []]
        before_duration = state.get("duration")

        d_png = folder / "png"
        out = vedit({"action": "exportframes", "directory": str(d_png), "prefix": "frame",
                     "start": 0, "end": 1, "fps": 5, "format": "png", "maxWidth": "480"})
        names = files(d_png) if d_png.is_dir() else []
        first = d_png / "frame_00001.png"
        ok("PNG：5 帧、编号文件名、480×270、可解码",
           out.get("ok") is True and out.get("frames") == 5 and out.get("width") == 480
           and out.get("height") == 270
           and names == [f"frame_{i:05d}.png" for i in range(1, 6)]
           and first.is_file() and first.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
           and image_size(first) == (480, 270),
           f"{out} names={names} size={image_size(first) if first.is_file() else None}")

        d_jpg = folder / "jpg"
        out_j = vedit({"action": "exportframes", "directory": str(d_jpg), "prefix": "shot",
                       "start": 0, "end": 1, "fps": 5, "format": "jpg",
                       "quality": 0.8, "maxWidth": 480})
        jfirst = d_jpg / "shot_00001.jpg"
        ok("JPEG：5 帧、480×270、可被 ImageIO 读取",
           out_j.get("ok") is True and out_j.get("frames") == 5
           and out_j.get("format") == "jpg" and abs(out_j.get("quality", 0) - 0.8) < 1e-6
           and sorted(p.name for p in d_jpg.iterdir()) == [f"shot_{i:05d}.jpg" for i in range(1, 6)]
           and jfirst.is_file() and jfirst.read_bytes()[:2] == b"\xff\xd8"
           and image_size(jfirst) == (480, 270),
           f"{out_j} size={image_size(jfirst) if jfirst.is_file() else None}")

        d_fps = folder / "fps"
        out_f = vedit({"action": "exportframes", "directory": str(d_fps), "prefix": "alt",
                       "start": 0, "end": 1, "fps": 10, "format": "png", "maxWidth": "640"})
        alt1 = d_fps / "alt_00001.png"
        ok("fps/宽度影响帧数与尺寸（10fps/640 → 10 帧 640×360）",
           out_f.get("ok") is True and out_f.get("frames") == 10
           and len(files(d_fps)) == 10 and alt1.is_file()
           and image_size(alt1) == (640, 360),
           f"{out_f} size={image_size(alt1) if alt1.is_file() else None}")

        d_clamp = folder / "clamp"
        out_c = vedit({"action": "exportframes", "directory": str(d_clamp), "prefix": "c",
                       "start": -1, "end": 99, "fps": 5, "format": "png", "maxWidth": "320"})
        ok("范围夹取到时间线（start=0/end=4，20 帧）",
           out_c.get("ok") is True and abs(out_c.get("start", -1)) < 1e-6
           and abs(out_c.get("end", -1) - 4) < 0.05 and out_c.get("frames") == 20
           and len(files(d_clamp)) == 20, out_c)
        clamp_last = d_clamp / "c_00020.png"
        ok("只给 maxWidth 时按比例缩到 320×180",
           clamp_last.is_file() and image_size(clamp_last) == (320, 180),
           image_size(clamp_last) if clamp_last.is_file() else None)

        graded_edit = vedit({"action": "color", "op": "set", "id": clip_id, "exposure": 0.5})
        d_grade = folder / "grade"
        out_g = vedit({"action": "exportframes", "directory": str(d_grade), "prefix": "g",
                       "start": 0, "end": 0.5, "fps": 5, "format": "png", "maxWidth": "320"})
        ok("调色片段走自定义合成器也能导出（0.5s × 5fps → 3 帧）",
           graded_edit.get("ok") is True and out_g.get("ok") is True
           and out_g.get("frames") == 3 and len(files(d_grade)) == 3, (graded_edit, out_g))
        vedit({"action": "color", "op": "clear", "id": clip_id})

        state = vedit({"action": "state"})
        after_ids = [c.get("id") for c in state.get("clips") or []]
        ok("导出不修改工程（片段/时长不变）",
           after_ids == before_ids
           and abs((state.get("duration") or 0) - (before_duration or 0)) < 1e-6,
           (before_ids, after_ids, before_duration, state.get("duration")))

        nonempty = folder / "nonempty"
        nonempty.mkdir()
        (nonempty / "keep.txt").write_text("keep", encoding="utf-8")
        rejected_dest = vedit({"action": "exportframes", "directory": str(nonempty),
                               "prefix": "x", "start": 0, "end": 0.5, "fps": 5})
        ok("非空目录被拒且不写/不改已有文件",
           bool(rejected_dest.get("error")) and files(nonempty) == ["keep.txt"]
           and (nonempty / "keep.txt").read_text() == "keep", rejected_dest)

        file_target = folder / "target.txt"
        file_target.write_text("not a dir", encoding="utf-8")
        rejected_file = vedit({"action": "exportframes", "directory": str(file_target),
                               "prefix": "x", "start": 0, "end": 0.5, "fps": 5})
        ok("目标是文件被拒且文件内容不变",
           bool(rejected_file.get("error"))
           and file_target.read_text(encoding="utf-8") == "not a dir", rejected_file)

        bad_dir = folder / "bad"
        bad_fps = vedit({"action": "exportframes", "directory": str(bad_dir),
                         "start": 0, "end": 1, "fps": 0})
        bad_fps2 = vedit({"action": "exportframes", "directory": str(bad_dir),
                          "start": 0, "end": 1, "fps": 61})
        bad_format = vedit({"action": "exportframes", "directory": str(bad_dir),
                            "start": 0, "end": 1, "format": "bmp"})
        bad_width = vedit({"action": "exportframes", "directory": str(bad_dir),
                           "start": 0, "end": 1, "maxWidth": "500"})
        ok("非法参数（fps/格式/宽度）被拒且不落文件",
           all("error" in r for r in [bad_fps, bad_fps2, bad_format, bad_width])
           and not bad_dir.exists(), [bad_fps, bad_fps2, bad_format, bad_width])
        missing_dir = vedit({"action": "exportframes", "start": 0, "end": 1})
        ok("缺少 directory 被拒", bool(missing_dir.get("error")), missing_dir)

        shot = call("GET", "/panel/snapshot?name=videoframes", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("帧序列导出弹层离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
        static = subprocess.run([sys.executable, str(ROOT / "tests" / "video-pro-actions.py")],
                                capture_output=True, text=True, timeout=60)
        ok("video-pro-actions 静态闸门通过", static.returncode == 0,
           (static.stdout + static.stderr)[-240:])
    finally:
        shutil.rmtree(folder, ignore_errors=True)
        if tab_index is not None:
            try:
                call("POST", "/close-tab", {"index": tab_index})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\n视频帧序列导出 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
