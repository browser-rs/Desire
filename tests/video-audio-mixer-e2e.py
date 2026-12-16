#!/usr/bin/env python3
"""VideoPro 轨道混音 E2E（v0.9.29 ⑤-1）：solo / mute / 轨道增益。

双音（440Hz / 880Hz）音频轨与带伴音的视频轨：track solo/mute/gain 状态、
导出频段电平断言、solo 覆盖 mute、视频轨伴音控制、undo 一步回退、非法参数拒绝、
video-pro-actions 静态闸门。

用法：python3 tests/video-audio-mixer-e2e.py
前置：封闭实例（run-targeted 起）与 ffmpeg。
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

ROOT = pathlib.Path(__file__).resolve().parents[1]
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


def band_mean(path, freq):
    """窄带带通后的平均电平（dB）：看某个频率是否还在混音里。"""
    run = subprocess.run([
        FFMPEG, "-hide_banner", "-nostats", "-i", str(path),
        "-af", f"bandpass=f={freq}:width_type=h:w=45,volumedetect",
        "-f", "null", "-"], capture_output=True, text=True, timeout=120)
    m = re.search(r"mean_volume: ([-\d.]+) dB", run.stderr)
    return float(m.group(1)) if m else None


def track_by_id(state, track_id):
    return next((t for t in state.get("tracks") or [] if t.get("id") == track_id), None)


def track_state():
    return video_edit({"action": "state"})


def export_audio(path):
    return video_edit({"action": "export", "path": str(path), "preset": {"codec": "audio"}})


def add_audio_track(name):
    r = video_edit({"action": "track", "op": "add", "kind": "audio", "name": name})
    return r.get("id") if r.get("ok") is True else None


def add_clip(path, track_type, track_id=None, duration=2):
    body = {"action": "addclip", "path": str(path), "track": track_type, "duration": duration}
    if track_id:
        body["trackID"] = track_id
    return video_edit(body)


def track_op(op, track_id, **extra):
    return video_edit({"action": "track", "op": op, "id": track_id, **extra})


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-audio-mixer-"))
    tone440 = folder / "tone440.m4a"
    tone880 = folder / "tone880.m4a"
    video440 = folder / "video440.mp4"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=2",
            "-c:a", "aac", "-b:a", "128k", str(tone440)], capture_output=True, text=True, timeout=120)
        made2 = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=880:sample_rate=48000:duration=2",
            "-c:a", "aac", "-b:a", "128k", str(tone880)], capture_output=True, text=True, timeout=120)
        made3 = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=black:s=160x120:d=2:r=24",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k",
            "-shortest", str(video440)], capture_output=True, text=True, timeout=120)
        ok("生成双音与带伴音视频夹具",
           tone440.is_file() and tone880.is_file() and video440.is_file(),
           (made.stderr + made2.stderr + made3.stderr)[-300:])
        if not (tone440.is_file() and tone880.is_file() and video440.is_file()):
            return 2

        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        deadline = time.time() + 20
        ready = False
        while time.time() < deadline:
            state = video_edit({"action": "state"})
            if isinstance(state, dict) and "error" not in state:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 会话", ready, str(state)[:200])
        if not ready:
            return 1

        # ---------- 双音频轨 ----------
        video_edit({"action": "new"})
        a = add_audio_track("A")
        b = add_audio_track("B")
        ok("新建工程并添加两条音频轨", bool(a and b and a != b), (a, b))
        ok("两条音频轨各加 440Hz / 880Hz 片段",
           add_clip(tone440, "audio", a).get("ok") is True
           and add_clip(tone880, "audio", b).get("ok") is True)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("state 轨道行带 solo/gainDB/audible",
           isinstance(ta, dict) and isinstance(tb, dict)
           and ta.get("solo") is False and ta.get("gainDB") == 0
           and ta.get("audible") is True and tb.get("audible") is True, (ta, tb))

        control = folder / "control.m4a"
        export_audio(control)
        c440, c880 = band_mean(control, 440), band_mean(control, 880)
        ok("对照导出双频段均可测量",
           c440 is not None and c880 is not None and c440 > -45 and c880 > -45,
           (c440, c880))

        solo_a = track_op("solo", a)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("E2 solo A：state 显示 A 可闻 / B 被排除",
           solo_a.get("ok") is True and ta.get("solo") is True
           and ta.get("audible") is True and tb.get("audible") is False, (ta, tb))
        solo_a_file = folder / "solo-a.m4a"
        export_audio(solo_a_file)
        sa440, sa880 = band_mean(solo_a_file, 440), band_mean(solo_a_file, 880)
        ok("E2 solo A：导出只剩 440Hz",
           sa440 is not None and sa880 is not None
           and c880 is not None and sa880 <= c880 - 12
           and abs(sa440 - c440) <= 4, (sa440, sa880, c440, c880))

        track_op("solo", a)
        track_op("solo", b)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("E3 solo 切到 B：A 不再可闻",
           ta.get("solo") is False and ta.get("audible") is False
           and tb.get("solo") is True and tb.get("audible") is True, (ta, tb))
        solo_b_file = folder / "solo-b.m4a"
        export_audio(solo_b_file)
        sb440, sb880 = band_mean(solo_b_file, 440), band_mean(solo_b_file, 880)
        ok("E3 solo B：导出只剩 880Hz",
           sb440 is not None and sb880 is not None
           and c440 is not None and sb440 <= c440 - 12
           and abs(sb880 - c880) <= 4, (sb440, sb880, c440, c880))

        track_op("solo", b)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("E3 关闭 solo 恢复双轨可闻",
           ta.get("solo") is False and tb.get("solo") is False
           and ta.get("audible") is True and tb.get("audible") is True, (ta, tb))

        # mute A：440 消失；solo muted A：solo 覆盖 mute。
        track_op("mute", a)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("E3 mute A：A 不可闻 / B 可闻",
           ta.get("muted") is True and ta.get("audible") is False
           and tb.get("audible") is True, (ta, tb))
        muted_file = folder / "muted-a.m4a"
        export_audio(muted_file)
        ma440, ma880 = band_mean(muted_file, 440), band_mean(muted_file, 880)
        ok("E3 mute A：导出 440Hz 消失、880Hz 保留",
           ma440 is not None and ma880 is not None
           and c440 is not None and ma440 <= c440 - 12
           and abs(ma880 - c880) <= 4, (ma440, ma880, c440, c880))

        track_op("solo", a)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("E3 solo 一个 muted 轨仍可闻",
           ta.get("muted") is True and ta.get("solo") is True
           and ta.get("audible") is True and tb.get("audible") is False, (ta, tb))
        solo_muted = folder / "solo-muted-a.m4a"
        export_audio(solo_muted)
        sm440, sm880 = band_mean(solo_muted, 440), band_mean(solo_muted, 880)
        ok("E3 solo muted A：导出 440Hz 恢复",
           sm440 is not None and sm880 is not None
           and abs(sm440 - c440) <= 4 and sm880 <= c880 - 12,
           (sm440, sm880, c440, c880))

        # undo：一次 solo 切回一步撤销（A solo 仍开、A muted；undo 回到 A muted solo=false）。
        video_edit({"action": "undo"})
        st = track_state()
        ta = track_by_id(st, a)
        ok("E6 轨道 solo 是一步 undo",
           ta.get("solo") is False and ta.get("muted") is True, ta)

        # ---------- 增益（新工程对照） ----------
        video_edit({"action": "new"})
        ga = add_audio_track("GainA")
        gb = add_audio_track("GainB")
        add_clip(tone440, "audio", ga)
        add_clip(tone880, "audio", gb)
        g_control = folder / "gain-control.m4a"
        export_audio(g_control)
        gc440, gc880 = band_mean(g_control, 440), band_mean(g_control, 880)
        ok("增益对照可测量",
           gc440 is not None and gc880 is not None and gc440 > -45 and gc880 > -45,
           (gc440, gc880))

        gain_minus = track_op("gain", ga, gainDB=-12)
        st = track_state()
        tga = track_by_id(st, ga)
        ok("E4 gain A -12 dB 回显",
           gain_minus.get("ok") is True and tga.get("gainDB") == -12, tga)
        g_minus = folder / "gain-minus12.m4a"
        export_audio(g_minus)
        gm440, gm880 = band_mean(g_minus, 440), band_mean(g_minus, 880)
        ok("E4 -12 dB：440Hz 电平下降约 12 dB（±2.5），880Hz 不变",
           gm440 is not None and gm880 is not None
           and abs((gm440 - gc440) + 12) <= 2.5 and abs(gm880 - gc880) <= 2,
           (gm440, gm880, gc440, gc880))

        gain_plus = track_op("gain", ga, gainDB=6)
        st = track_state()
        tga = track_by_id(st, ga)
        ok("E4 gain A +6 dB 回显", gain_plus.get("ok") is True and tga.get("gainDB") == 6, tga)
        g_plus = folder / "gain-plus6.m4a"
        export_audio(g_plus)
        gp440, gp880 = band_mean(g_plus, 440), band_mean(g_plus, 880)
        ok("E4 +6 dB：440Hz 电平上升约 6 dB（±2.5），880Hz 不变",
           gp440 is not None and gp880 is not None
           and abs((gp440 - gc440) - 6) <= 2.5 and abs(gp880 - gc880) <= 2,
           (gp440, gp880, gc440, gc880))

        reset = track_op("gain", ga, gainDB=None)
        st = track_state()
        tga = track_by_id(st, ga)
        g_reset = folder / "gain-reset.m4a"
        export_audio(g_reset)
        gr440 = band_mean(g_reset, 440)
        ok("E4 gainDB:null 复位回 0 dB 并回到对照电平",
           reset.get("ok") is True and tga.get("gainDB") == 0
           and gr440 is not None and abs(gr440 - gc440) <= 2,
           (tga, gr440, gc440))

        # undo 一次 gain。
        track_op("gain", ga, gainDB=-12)
        video_edit({"action": "undo"})
        tga = track_by_id(track_state(), ga)
        ok("E6 轨道 gain 是一步 undo", tga.get("gainDB") == 0, tga)

        bad = [
            track_op("gain", ga, gainDB="loud"),
            track_op("gain", ga, gainDB=True),
            track_op("gain", "00000000-0000-0000-0000-000000000000", gainDB=-6),
            track_op("solo", "00000000-0000-0000-0000-000000000000"),
        ]
        ok("E6 非法 gain / 未知轨道返回 error 且状态不变",
           all(r.get("ok") is not True and r.get("error") for r in bad)
           and track_by_id(track_state(), ga).get("gainDB") == 0,
           [r.get("error") for r in bad])

        # ---------- 视频轨伴音 ----------
        video_edit({"action": "new"})
        addclip = add_clip(video440, "video")
        st = track_state()
        vtrack = next((t for t in st.get("tracks") or [] if t.get("kind") == "video"), {})
        vid = vtrack.get("id")
        aud = add_audio_track("Bed")
        add_clip(tone880, "audio", aud)
        st = track_state()
        vtrack = next(t for t in st["tracks"] if t["id"] == vid)
        atrack = next(t for t in st["tracks"] if t["id"] == aud)
        ok("E5 视频轨片段加入且伴音默认可闻",
           addclip.get("ok") is True and bool(vid) and vtrack.get("audible") is True
           and vtrack.get("muted") is False and atrack.get("audible") is True, vtrack)
        v_control = folder / "video-control.m4a"
        export_audio(v_control)
        vc440, vc880 = band_mean(v_control, 440), band_mean(v_control, 880)
        ok("E5 视频伴音与音频轨对照可测量",
           vc440 is not None and vc880 is not None and vc440 > -45 and vc880 > -45,
           (vc440, vc880))

        track_op("mute", vid)
        st = track_state()
        vtrack = next(t for t in st["tracks"] if t["id"] == vid)
        v_muted = folder / "video-muted.m4a"
        export_audio(v_muted)
        vm440, vm880 = band_mean(v_muted, 440), band_mean(v_muted, 880)
        ok("E5 视频轨 mute 生效，伴音消失、音频轨保留",
           vtrack.get("muted") is True and vtrack.get("audible") is False
           and v_muted.is_file() and vm440 is not None and vm880 is not None
           and vm440 <= vc440 - 12 and abs(vm880 - vc880) <= 4,
           (vtrack, vc440, vm440, vc880, vm880))

        track_op("solo", vid)
        st = track_state()
        vtrack = next(t for t in st["tracks"] if t["id"] == vid)
        v_solo = folder / "video-solo.m4a"
        export_audio(v_solo)
        vs440, vs880 = band_mean(v_solo, 440), band_mean(v_solo, 880)
        ok("E5 视频轨 solo 覆盖 mute，仅视频伴音可闻",
           vtrack.get("solo") is True and vtrack.get("audible") is True
           and vs440 is not None and vs880 is not None
           and abs(vs440 - vc440) <= 4 and vs880 <= vc880 - 12,
           (vtrack, vc440, vs440, vc880, vs880))

        track_op("solo", vid)
        track_op("solo", aud)
        st = track_state()
        vtrack = next(t for t in st["tracks"] if t["id"] == vid)
        atrack = next(t for t in st["tracks"] if t["id"] == aud)
        both = folder / "voice-solo.m4a"
        export_audio(both)
        b440, b880 = band_mean(both, 440), band_mean(both, 880)
        ok("E5 音频轨 solo 时视频轨伴音被静音",
           atrack.get("audible") is True and vtrack.get("audible") is False
           and b440 is not None and b880 is not None
           and b440 <= vc440 - 12 and abs(b880 - vc880) <= 4,
           (atrack, vtrack, b440, b880, vc440, vc880))

        static = subprocess.run([sys.executable, str(ROOT / "tests" / "video-pro-actions.py")],
                                capture_output=True, text=True, timeout=60)
        ok("E6 video-pro-actions 静态闸门通过", static.returncode == 0,
           (static.stdout + static.stderr)[-300:])
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nVideoPro 轨道混音 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
