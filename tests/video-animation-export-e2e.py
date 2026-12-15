#!/usr/bin/env python3
r"""VideoPro 片段导出 GIF / APNG E2E（v0.9.25 ⑤-1）。

ffmpeg 生成 4 秒彩条测试片 → 新建 VideoPro 工程加 clip → exportanimation GIF/APNG →
`tools/animprobe.swift` 从产物字节读回帧数/尺寸/延时/循环 → 范围夹取 / fps / 宽度 /
调色路径 / 超 30 秒 / 帧数超 360 拒绝 / 工程不变 / 离屏快照 / 命令面静态检查。

前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
用法：python3 tests/video-animation-export-e2e.py（bash tests/run-targeted.sh video-animation-export）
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
PROBE = pathlib.Path("/tmp/desire-animprobe")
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


def probe(path):
    if not path.is_file():
        return {}
    out = subprocess.run([str(PROBE), str(path)], capture_output=True, text=True, timeout=60)
    try:
        return json.loads(out.stdout or "{}")
    except json.JSONDecodeError:
        return {}


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    subprocess.run(["xcrun", "swiftc", "-O", str(ROOT / "tools" / "animprobe.swift"),
                    "-o", str(PROBE)], check=True, capture_output=True)
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-video-anim-"))
    source = folder / "clip.mp4"
    still = folder / "still.png"
    gif = folder / "out.gif"
    apng = folder / "out.png"
    clamped = folder / "clamped.gif"
    wide = folder / "wide.gif"
    graded = folder / "graded.gif"
    rejected = folder / "rejected.gif"
    long_file = folder / "long.gif"
    too_many = folder / "many.gif"
    tab_index = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=4",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast",
            str(source)], capture_output=True, text=True, timeout=120)
        ok("生成 4 秒测试片", source.is_file(), made.stderr[-200:])
        subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                        "-f", "lavfi", "-i", "color=c=blue:s=320x180", "-frames:v", "1",
                        str(still)], capture_output=True, text=True, timeout=60)
        if not source.is_file() or not still.is_file():
            return 2

        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        deadline = time.time() + 25
        ready = False
        state = {}
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 就绪", ready, str(state)[:200])
        if not ready:
            return 1
        ok("命令面含 exportanimation",
           "exportanimation" in (state.get("capabilities") or []), state.get("capabilities"))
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

        exported = vedit({"action": "exportanimation", "format": "gif", "path": str(gif),
                          "start": 0, "end": 1, "fps": 8, "maxWidth": 320, "loop": 0})
        info = probe(gif)
        ok("GIF：1 秒 8fps 320 宽，产物字节读回 8 帧 / 320×180 / 延时 0.125s",
           exported.get("ok") is True and exported.get("frames") == 8
           and exported.get("width") == 320 and exported.get("height") == 180
           and info.get("ok") is True and info.get("frames") == 8
           and info.get("width") == 320 and info.get("height") == 180
           and info.get("loop") == 0
           and all(abs(d - 0.125) < 0.03 for d in info.get("delays") or []),
           f"{exported} probe={info}")

        exported = vedit({"action": "exportanimation", "format": "apng", "path": str(apng),
                          "start": 0, "end": 1, "fps": 8, "maxWidth": 320, "loop": 2})
        info = probe(apng)
        ok("APNG：产物字节读回 8 帧 / 循环 2 次 / 每帧 0.125s",
           exported.get("ok") is True and apng.is_file()
           and info.get("ok") is True and info.get("frames") == 8
           and info.get("width") == 320 and info.get("height") == 180
           and info.get("loop") == 2
           and all(abs(d - 0.125) < 0.03 for d in info.get("delays") or []),
           f"{exported} probe={info}")

        exported = vedit({"action": "exportanimation", "format": "gif", "path": str(clamped),
                          "start": -2, "end": 99, "fps": 5, "maxWidth": 320})
        info = probe(clamped)
        ok("范围夹取到时间线内（start=0 / end=4 / 20 帧）",
           exported.get("ok") is True
           and abs(exported.get("start", -1)) < 1e-6
           and abs(exported.get("end", -1) - 4) < 0.05
           and exported.get("frames") == 20
           and info.get("frames") == 20,
           f"{exported} probe={info}")

        exported = vedit({"action": "exportanimation", "format": "gif", "path": str(wide),
                          "start": 0, "end": 1, "fps": 5, "maxWidth": 480})
        info = probe(wide)
        ok("fps/宽度影响帧数与尺寸（5fps / 480 宽 → 5 帧 / 480×270）",
           exported.get("ok") is True and exported.get("frames") == 5
           and info.get("frames") == 5
           and info.get("width") == 480 and info.get("height") == 270,
           f"{exported} probe={info}")

        graded_edit = vedit({"action": "color", "op": "set", "id": clip_id, "exposure": 0.5})
        exported = vedit({"action": "exportanimation", "format": "gif", "path": str(graded),
                          "start": 0, "end": 0.5, "fps": 5, "maxWidth": 320})
        info = probe(graded)
        ok("调色片段走自定义合成器也能导出（0.5s × 5fps → 3 帧）",
           graded_edit.get("ok") is True and exported.get("ok") is True
           and exported.get("frames") == 3 and info.get("frames") == 3,
           f"{graded_edit} {exported} probe={info}")
        vedit({"action": "color", "op": "clear", "id": clip_id})

        state = vedit({"action": "state"})
        after_ids = [c.get("id") for c in state.get("clips") or []]
        ok("导出不修改工程（片段/时长不变）",
           after_ids == before_ids and abs((state.get("duration") or 0) - (before_duration or 0)) < 1e-6,
           (before_ids, after_ids, before_duration, state.get("duration")))

        bad_fps = vedit({"action": "exportanimation", "format": "gif", "path": str(rejected),
                         "start": 0, "end": 1, "fps": 4})
        ok("fps 越界被拒且不落文件",
           bool(bad_fps.get("error")) and not rejected.exists(), str(bad_fps)[:200])
        bad_width = vedit({"action": "exportanimation", "format": "gif", "path": str(rejected),
                           "start": 0, "end": 1, "maxWidth": 500})
        ok("宽度白名单外被拒且不落文件",
           bool(bad_width.get("error")) and not rejected.exists(), str(bad_width)[:200])

        vedit({"action": "new"})
        long_add = vedit({"action": "addimage", "path": str(still), "duration": 31})
        long_state = vedit({"action": "state"})
        long_export = vedit({"action": "exportanimation", "format": "gif", "path": str(long_file),
                             "start": 0, "end": 31, "fps": 5, "maxWidth": 320})
        ok("超过 30 秒被拒（不静默截断）",
           long_add.get("ok") is True and (long_state.get("duration") or 0) > 30
           and bool(long_export.get("error")) and not long_file.exists(),
           (long_add, long_state.get("duration"), long_export))

        vedit({"action": "new"})
        many_add = vedit({"action": "addimage", "path": str(still), "duration": 20})
        many_export = vedit({"action": "exportanimation", "format": "gif", "path": str(too_many),
                             "start": 0, "end": 20, "fps": 20, "maxWidth": 320})
        ok("超过 360 帧被拒（20 秒 × 20fps = 400）",
           many_add.get("ok") is True and bool(many_export.get("error")) and not too_many.exists(),
           (many_add, many_export))

        shot = call("GET", "/panel/snapshot?name=videoanimation", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("导出弹层离屏快照拍得出来",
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
    print(f"\n视频片段动图导出 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
