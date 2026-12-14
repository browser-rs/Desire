#!/usr/bin/env python3
r"""VideoPro 噪声门 E2E（v0.9.22 ⑤-2）：底噪段压下去、讲话段不动、旁路/清除可回。

夹具 = 3 秒音频：1 秒 -46dB 低鸣 / 1 秒 -6dB 1kHz / 1 秒低鸣。门限 -30dB：
低鸣段应掉 ≥15dB，正弦段保持；bypass 与 clear 后回到对照。
前置：封闭实例 + ffmpeg。
用法：python3 tests/video-noise-gate-e2e.py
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
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def video_edit(body, timeout=180):
    return call("POST", "/video/edit", body, timeout=timeout)


def segment_mean(path, start, duration):
    run = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-ss", f"{start}", "-t", f"{duration}",
                          "-i", str(path), "-af", "volumedetect", "-f", "null", "-"],
                         capture_output=True, text=True, timeout=120)
    mean = re.search(r"mean_volume: ([\-\d.]+) dB", run.stderr)
    return float(mean.group(1)) if mean else None


def main() -> int:
    guard_single_dev_instance()
    if not pathlib.Path(FFMPEG).is_file():
        print("✗ 没有 ffmpeg")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-gate-"))
    source = folder / "hum-tone-hum.mp4"
    control = folder / "control.m4a"
    gated = folder / "gated.m4a"
    bypassed = folder / "bypassed.m4a"
    cleared = folder / "cleared.m4a"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=200:sample_rate=48000:duration=1",
            "-f", "lavfi", "-i", "sine=frequency=1000:sample_rate=48000:duration=1",
            "-f", "lavfi", "-i", "sine=frequency=200:sample_rate=48000:duration=1",
            "-f", "lavfi", "-i", "color=c=black:s=320x240:d=3:r=30",
            "-filter_complex",
            "[0:a]volume=0.005[a0];[1:a]volume=0.5[a1];[2:a]volume=0.005[a2];"
            "[a0][a1][a2]concat=n=3:v=0:a=1[a]",
            "-map", "[a]", "-map", "3:v", "-c:v", "libx264", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-shortest", str(source),
        ], capture_output=True, text=True, timeout=120)
        ok("生成 3 段测试片（低鸣/正弦/低鸣）", source.is_file(), made.stderr[-300:])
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
        ok("编辑器会话就绪", ready, str(state)[:200])
        if not ready:
            return 1
        video_edit({"action": "new"})
        added = video_edit({"action": "addclip", "path": str(source), "track": "video"})
        ok("加入测试片段", added.get("ok") is True, str(added)[:240])
        state = video_edit({"action": "state"})
        clips = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        clip_id = clips[0].get("id") if clips else None
        ok("拿到片段 id", bool(clip_id), str(clips)[:200])
        if not clip_id:
            return 1

        exported = video_edit({"action": "export", "path": str(control),
                               "preset": {"codec": "audio"}})
        ok("对照导出", exported.get("ok") is True and control.is_file(), str(exported)[:300])
        hum1 = segment_mean(control, 0.2, 0.6)
        tone = segment_mean(control, 1.2, 0.6)
        hum2 = segment_mean(control, 2.2, 0.6)
        ok("对照可测量（低鸣 / 正弦 / 低鸣）",
           hum1 is not None and tone is not None and hum2 is not None, f"{hum1}/{tone}/{hum2}")

        applied = video_edit({"action": "audiofx", "op": "set", "id": clip_id,
                              "settings": {"gate": {"thresholdDB": -30, "rangeDB": -80,
                                                    "attackMs": 1, "releaseMs": 20,
                                                    "holdMs": 0}}})
        ok("设置噪声门", applied.get("ok") is True and applied.get("active") is True,
           str(applied)[:240])
        state = video_edit({"action": "state"})
        fx = next((c.get("audioFX") for c in state.get("clips") or []
                   if c.get("id") == clip_id), None)
        ok("状态回显 gate", isinstance(fx, dict) and fx.get("gate") is True, str(fx))
        exported = video_edit({"action": "export", "path": str(gated),
                               "preset": {"codec": "audio"}})
        ok("带门限导出", exported.get("ok") is True and gated.is_file(), str(exported)[:300])
        g1 = segment_mean(gated, 0.2, 0.6)
        gt = segment_mean(gated, 1.2, 0.6)
        g2 = segment_mean(gated, 2.2, 0.6)
        ok("低鸣段被压下去（≥15dB）",
           g1 is not None and hum1 is not None and g1 <= hum1 - 15
           and g2 is not None and hum2 is not None and g2 <= hum2 - 15,
           f"hum {hum1}->{g1}, {hum2}->{g2}")
        ok("正弦段基本不动（±3dB）",
           gt is not None and tone is not None and abs(gt - tone) <= 3,
           f"tone {tone}->{gt}")

        video_edit({"action": "audiofx", "op": "set", "id": clip_id,
                    "settings": {"gate": {"thresholdDB": -30, "rangeDB": -80},
                                 "bypassed": True}})
        video_edit({"action": "export", "path": str(bypassed), "preset": {"codec": "audio"}})
        b1 = segment_mean(bypassed, 0.2, 0.6)
        ok("旁路后低鸣回到对照", b1 is not None and hum1 is not None and abs(b1 - hum1) <= 4,
           f"hum {hum1} -> {b1}")

        video_edit({"action": "audiofx", "op": "clear", "id": clip_id})
        video_edit({"action": "export", "path": str(cleared), "preset": {"codec": "audio"}})
        c1 = segment_mean(cleared, 0.2, 0.6)
        ok("清除 FX 后低鸣回到对照", c1 is not None and hum1 is not None and abs(c1 - hum1) <= 4,
           f"hum {hum1} -> {c1}")
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\nVideoPro 噪声门 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
