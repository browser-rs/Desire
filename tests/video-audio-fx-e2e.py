#!/usr/bin/env python3
"""VideoPro 音频处理链 E2E（v0.9.19 ⑤-1）。

1 kHz 正弦测试片：不处理导出一份作对照；给片段加 -18 dB @1 kHz 峰值 EQ 与
-6 dBFS 限制器再导出——用 ffmpeg volumedetect 断言平均电平大幅下降、峰值不越
天花板；清掉 FX 后电平回到对照水平。

用法：python3 tests/video-audio-fx-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）与 ffmpeg。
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
checks = []
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"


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


def segment_mean(path, start, end):
    """只要某一段的平均电平（降噪断言按段看：噪声段该降、正弦段不该动）。"""
    run = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-ss", f"{start}", "-t", f"{end}",
                          "-i", str(path), "-af", "volumedetect", "-f", "null", "-"],
                         capture_output=True, text=True, timeout=120)
    mean = re.search(r"mean_volume: ([\-\d.]+) dB", run.stderr)
    return float(mean.group(1)) if mean else None


def volumes(path):
    run = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-i", str(path),
                          "-af", "volumedetect", "-f", "null", "-"],
                         capture_output=True, text=True, timeout=120)
    mean = re.search(r"mean_volume: ([-\d.]+) dB", run.stderr)
    peak = re.search(r"max_volume: ([-\d.]+) dB", run.stderr)
    return (float(mean.group(1)) if mean else None,
            float(peak.group(1)) if peak else None)


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-audiofx-"))
    source = folder / "tone.mp4"
    control = folder / "control.m4a"
    processed = folder / "fx.m4a"
    cleared = folder / "cleared.m4a"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=black:s=320x240:d=3:r=30",
            "-f", "lavfi", "-i", "sine=frequency=1000:sample_rate=48000:duration=3",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k",
            "-shortest", str(source)], capture_output=True, text=True, timeout=120)
        ok("生成 1kHz 测试片", source.is_file(), made.stderr[-300:])
        if not source.is_file():
            return 2

        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        ok("打开 VideoPro", opened.get("ok") is True, str(opened))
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
        ok("拿到片段 id", bool(clip_id), str(clips)[:240])
        if not clip_id:
            return 1

        exported = video_edit({"action": "export", "path": str(control),
                               "preset": {"codec": "audio"}})
        ok("对照导出（无 FX）", exported.get("ok") is True and control.is_file(),
           str(exported)[:300])
        control_mean, control_peak = volumes(control)
        ok("对照可测量", control_mean is not None, f"{control_mean}/{control_peak}")

        applied = video_edit({"action": "audiofx", "op": "set", "id": clip_id,
                              "settings": {
                                  "eq": [{"kind": "peak", "frequency": 1000,
                                          "gainDB": -18, "q": 1.0}],
                                  "limiterCeilingDB": -6,
                              }})
        ok("设置音频处理链", applied.get("ok") is True and applied.get("active") is True,
           str(applied)[:240])
        state = video_edit({"action": "state"})
        fx = next((c.get("audioFX") for c in state.get("clips") or []
                   if c.get("id") == clip_id), None)
        ok("状态回显 FX", isinstance(fx, dict) and fx.get("eqBands") == 1, str(fx))

        exported = video_edit({"action": "export", "path": str(processed),
                               "preset": {"codec": "audio"}})
        ok("带 FX 导出", exported.get("ok") is True and processed.is_file(),
           str(exported)[:300])
        fx_mean, fx_peak = volumes(processed)
        ok("EQ 让 1kHz 电平明显下降",
           fx_mean is not None and control_mean is not None and fx_mean <= control_mean - 10,
           f"mean {control_mean} -> {fx_mean}")
        ok("限制器不越 -6 dBFS 天花板",
           fx_peak is not None and fx_peak <= -5.0, f"peak {fx_peak}")

        video_edit({"action": "audiofx", "op": "clear", "id": clip_id})
        exported = video_edit({"action": "export", "path": str(cleared),
                               "preset": {"codec": "audio"}})
        cleared_mean, _ = volumes(cleared)
        ok("清除 FX 后电平回到对照",
           cleared_mean is not None and control_mean is not None
           and abs(cleared_mean - control_mean) <= 3,
           f"cleared {cleared_mean} vs control {control_mean}")

        preset = video_edit({"action": "audiofx", "op": "preset", "id": clip_id,
                             "preset": "vocal"})
        ok("预设展开（人声）", preset.get("ok") is True and preset.get("active") is True,
           str(preset)[:240])
        state = video_edit({"action": "state"})
        fx = next((c.get("audioFX") for c in state.get("clips") or []
                   if c.get("id") == clip_id), None)
        ok("预设回显 3 段 EQ + 压缩 + 限制",
           isinstance(fx, dict) and fx.get("eqBands") == 3
           and fx.get("compressor") is True and fx.get("limiterCeilingDB") == -1, str(fx))
        bad = video_edit({"action": "audiofx", "op": "preset", "id": clip_id,
                          "preset": "nope"})
        ok("非法预设被拒绝", bad.get("ok") is not True, str(bad)[:200])
        video_edit({"action": "audiofx", "op": "clear", "id": clip_id})

        # ---------------- 降噪（v0.9.21 ⑤-1）：正弦 + 白噪 ----------------
        noisy = folder / "noisy.mp4"
        noise_control = folder / "noise-control.m4a"
        noise_processed = folder / "noise-fx.m4a"
        noise_bypassed = folder / "noise-bypassed.m4a"
        noise_cleared = folder / "noise-cleared.m4a"
        noise = f"0.03*random(0)-0.015+0.3*sin(2*PI*1000*t)*between(t,1,2)"
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=black:s=320x240:d=3:r=30",
            "-f", "lavfi", "-i", f"aevalsrc='{noise}|{noise}':s=48000:d=3",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k",
            "-shortest", str(noisy)], capture_output=True, text=True, timeout=120)
        ok("生成 正弦 + 白噪 测试片", noisy.is_file(), made.stderr[-300:])
        if noisy.is_file():
            video_edit({"action": "new"})
            added = video_edit({"action": "addclip", "path": str(noisy), "track": "video"})
            state = video_edit({"action": "state"})
            noisy_clips = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
            noisy_id = noisy_clips[0].get("id") if noisy_clips else None
            ok("加入带噪片段", added.get("ok") is True and noisy_id is not None, str(added)[:200])
        else:
            noisy_id = None
        if noisy_id:
            video_edit({"action": "export", "path": str(noise_control),
                        "preset": {"codec": "audio"}})
            control_noise = segment_mean(noise_control, 0.1, 0.8)
            control_tone = segment_mean(noise_control, 1.2, 0.6)
            applied = video_edit({"action": "audiofx", "op": "set", "id": noisy_id,
                                  "settings": {"denoise": {"amount": 0.6}}})
            ok("设置降噪（amount 0.6）", applied.get("ok") is True and applied.get("active") is True,
               str(applied)[:200])
            video_edit({"action": "export", "path": str(noise_processed),
                        "preset": {"codec": "audio"}})
            fx_noise = segment_mean(noise_processed, 0.1, 0.8)
            fx_tone = segment_mean(noise_processed, 1.2, 0.6)
            ok("降噪：噪声段下降 ≥ 6 dB",
               control_noise is not None and fx_noise is not None
               and fx_noise <= control_noise - 6,
               f"noise {control_noise} -> {fx_noise}")
            ok("降噪：正弦段衰减 ≤ 1 dB",
               control_tone is not None and fx_tone is not None
               and abs(fx_tone - control_tone) <= 1.0,
               f"tone {control_tone} -> {fx_tone}")

            video_edit({"action": "audiofx", "op": "set", "id": noisy_id,
                        "settings": {"denoise": {"amount": 0.8}, "bypassed": True}})
            video_edit({"action": "export", "path": str(noise_bypassed),
                        "preset": {"codec": "audio"}})
            bypass_noise = segment_mean(noise_bypassed, 0.1, 0.8)
            ok("旁路导出与对照一致",
               control_noise is not None and bypass_noise is not None
               and abs(bypass_noise - control_noise) <= 0.5,
               f"bypass {bypass_noise} vs control {control_noise}")

            video_edit({"action": "audiofx", "op": "clear", "id": noisy_id})
            video_edit({"action": "export", "path": str(noise_cleared),
                        "preset": {"codec": "audio"}})
            cleared_noise = segment_mean(noise_cleared, 0.1, 0.8)
            ok("清空降噪后回到对照",
               control_noise is not None and cleared_noise is not None
               and abs(cleared_noise - control_noise) <= 0.5,
               f"cleared {cleared_noise} vs control {control_noise}")
    finally:
        try:
            call("POST", "/close-tab", {"index": 1})
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nVideoPro 音频链 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
