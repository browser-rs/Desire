#!/usr/bin/env python3
"""ImagePro 动图导入为帧序列 E2E（v0.9.24 ⑥-1）。

3 帧 GIF 打开 → 3 个帧层（首帧可见）+ frameSequenceCount=3 → 帧动画导出 3 帧 GIF；
普通 PNG 仍为 1 层无序列；临时 GIF 清理。

用法：python3 tests/image-animated-import-e2e.py
前置：封闭实例（run-targeted 起）与 ffmpeg/ffprobe。
"""
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
PROBE = pathlib.Path("/tmp/desire-animprobe")
ROOT = pathlib.Path(__file__).resolve().parents[1]
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


SESSION = None


def edit(body):
    payload = {"session": SESSION, **body} if SESSION else body
    return call("POST", "/image/edit", payload)


def wait_session(path, timeout=25):
    """通过 /open-file 打开并等对应会话出现；返回 session 或 None。"""
    call("POST", "/open-file", {"path": str(path)})
    deadline = time.time() + timeout
    while time.time() < deadline:
        st = call("GET", "/image/state")
        for entry in st.get("sessions") or []:
            if pathlib.Path(entry.get("file") or "").resolve() == pathlib.Path(path).resolve():
                return entry["id"]
        time.sleep(0.3)
    return None


def wait_state(pred, timeout=15):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = edit({"action": "state"})
        if pred(last):
            return last
        time.sleep(0.25)
    return last


def animprobe(path):
    if not path.is_file():
        return {}
    out = subprocess.run([str(PROBE), str(path)], capture_output=True, text=True, timeout=60)
    try:
        return json.loads(out.stdout or "{}")
    except json.JSONDecodeError:
        return {}


def apng_chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def animated_apng_bytes(width, height, colors, delays):
    """最小 APNG 生成器：每帧纯色 + 独立延时（秒），供逐帧延时导入/导出断言。"""
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png += apng_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += apng_chunk(b"acTL", struct.pack(">II", len(colors), 0))
    seq = 0
    for index, (rgb, delay) in enumerate(zip(colors, delays)):
        png += apng_chunk(b"fcTL", struct.pack(
            ">IIIIIHHBB", seq, width, height, 0, 0,
            max(1, int(round(delay * 1000))), 1000, 0, 0))
        seq += 1
        raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
        data = zlib.compress(raw)
        if index == 0:
            png += apng_chunk(b"IDAT", data)
        else:
            png += apng_chunk(b"fdAT", struct.pack(">I", seq) + data)
            seq += 1
    png += apng_chunk(b"IEND", b"")
    return bytes(png)


def close(tab_index):
    if tab_index is not None:
        try:
            call("POST", "/close-tab", {"index": tab_index})
        except Exception:
            pass


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-anim-"))
    subprocess.run(["xcrun", "swiftc", "-O", str(ROOT / "tools" / "animprobe.swift"),
                    "-o", str(PROBE)], check=True, capture_output=True)
    tabs = []
    try:
        for i, color in enumerate(("red", "green", "blue"), start=1):
            subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                            "-f", "lavfi", "-i", f"color=c={color}:s=64x64",
                            "-frames:v", "1", str(folder / f"f{i}.png")],
                           check=True, timeout=60)
        gif = folder / "anim.gif"
        subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                        "-framerate", "5", "-start_number", "1", "-i", str(folder / "f%d.png"),
                        "-vf", "split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
                        str(gif)], check=True, timeout=60)
        ok("生成 3 帧 GIF", gif.is_file())
        global SESSION
        SESSION = wait_session(gif)
        ok("打开动图编辑器会话", bool(SESSION))
        if not SESSION:
            return 1
        state = wait_state(lambda s: s.get("ok") is True and s.get("frameSequenceCount") == 3
                           and len(s.get("layers") or []) == 3)
        layers = state.get("layers") or []
        ok("动图打开为 3 个帧层 + 帧序列 3",
           state.get("ok") is True and len(layers) == 3
           and state.get("frameSequenceCount") == 3,
           (state.get("frameSequenceCount"), len(layers)))
        ok("仅首帧可见",
           sum(1 for row in layers if row.get("visible")) == 1
           and any(row.get("name") == "Frame 1" for row in layers),
           [(row.get("name"), row.get("visible")) for row in layers])
        out = folder / "export.gif"
        exported = edit({"action": "exportanimation", "path": str(out),
                         "format": "gif", "frameDuration": 0.2, "loop": 0})
        ok("帧动画导出成功写 3 帧 GIF",
           exported.get("ok") is True and exported.get("frames") == 3
           and exported.get("width") == 64 and out.is_file(), exported)
        if out.is_file():
            probe = subprocess.run([FFPROBE, "-v", "error", "-count_frames", "-select_streams", "v:0",
                                    "-show_entries", "stream=nb_read_frames", "-of", "csv=p=0",
                                    str(out)], capture_output=True, text=True, timeout=30)
            count = (probe.stdout.strip().split("\n") or ["0"])[0]
            ok("导出 GIF 实际帧数 3", count.strip() == "3", probe.stdout[:80])
        # 逐帧延时（v0.9.25 ⑥-2）：源 APNG 三帧延时 0.05/0.2/0.05。
        varying = folder / "varying.png"
        varying.write_bytes(animated_apng_bytes(
            64, 64, [(255, 0, 0), (0, 255, 0), (0, 0, 255)], [0.05, 0.2, 0.05]))
        SESSION = wait_session(varying)
        st_var = wait_state(lambda s: s.get("ok") is True and s.get("frameSequenceCount") == 3
                            and s.get("frameDelayCount") == 3
                            and s.get("uniform") is False)
        got_delays = st_var.get("frameDelays") or []
        ok("逐帧延时导入：state 带 frameDelays（0.05/0.2/0.05）且 uniform=false",
           st_var.get("ok") is True and len(got_delays) == 3
           and all(abs(a - b) < 0.02 for a, b in zip(got_delays, [0.05, 0.2, 0.05]))
           and st_var.get("uniform") is False,
           (got_delays, st_var.get("frameDelayCount"), st_var.get("uniform")))
        vgif = folder / "varying.gif"
        exported = edit({"action": "exportanimation", "path": str(vgif),
                         "format": "gif", "frameDuration": 0.5, "loop": 0})
        info = animprobe(vgif)
        ok("导出 GIF 使用源逐帧延时（读回 0.05/0.2/0.05）",
           exported.get("ok") is True and exported.get("uniform") is False
           and len(exported.get("frameDelays") or []) == 3
           and info.get("frames") == 3
           and all(abs(a - b) < 0.03
                   for a, b in zip(info.get("delays") or [0, 0, 0], [0.05, 0.2, 0.05])),
           (exported, info))
        vpng = folder / "varying-export.png"
        exported = edit({"action": "exportanimation", "path": str(vpng),
                         "format": "apng", "frameDuration": 0.5, "loop": 0})
        info = animprobe(vpng)
        ok("导出 APNG 使用源逐帧延时（读回 0.05/0.2/0.05）",
           exported.get("ok") is True and exported.get("uniform") is False
           and info.get("frames") == 3
           and all(abs(a - b) < 0.02
                   for a, b in zip(info.get("delays") or [0, 0, 0], [0.05, 0.2, 0.05])),
           (exported, info))
        unigif = folder / "uniform.gif"
        exported = edit({"action": "exportanimation", "path": str(unigif),
                         "format": "gif", "frameDuration": 0.3, "loop": 0,
                         "uniform": True})
        info = animprobe(unigif)
        ok("uniform=true 强制统一时长且返回 frameDelays=null",
           exported.get("ok") is True and exported.get("uniform") is True
           and exported.get("frameDelays") is None
           and info.get("frames") == 3
           and all(abs(d - 0.3) < 0.03 for d in info.get("delays") or []),
           (exported, info))
        ok("uniform 导出弹层仍可拍（含 Use source timing 开关）",
           call("GET", "/panel/snapshot?name=imageanimation", timeout=60)
               .get("path", "") != "")

        # 普通 PNG 行为不变
        png = folder / "plain.png"
        shutil.copy(folder / "f1.png", png)
        SESSION = wait_session(png)
        st2 = wait_state(lambda s: s.get("ok") is True and len(s.get("layers") or []) == 1
                         and "frameSequenceCount" in s)
        ok("普通 PNG 仍为 1 层无帧序列且无逐帧延时",
           st2.get("ok") is True and len(st2.get("layers") or []) == 1
           and st2.get("frameSequenceCount") == 0
           and st2.get("frameDelayCount") == 0 and st2.get("uniform") is True,
           (st2.get("frameSequenceCount"), st2.get("frameDelayCount")))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\n动图导入 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
