#!/usr/bin/env python3
"""VideoPro 预览/导出对齐证据 E2E（v0.9.34 V-01）。

覆盖：导出后 `/video/edit {"action":"parity"}` 产出导出等价抽帧指标并通过；
显式错误导出文件失败并给出 frame-diff-exceeds-threshold；工程改动后默认检查
stale-export；无导出/坏路径/坏时间/坏阈值错误码；exportReport.lastParity/canParity；
videoparity 快照。不占前台、不请求系统授权。
用法：python3 tests/video-parity-e2e.py（run-targeted video-parity）
前置：封闭实例 + ffmpeg。
"""
import json
import os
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

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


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


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-parity-"))
    source = folder / "src.mp4"
    wrong = folder / "wrong.mp4"
    tab_index = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast",
            "-c:a", "aac", "-shortest", str(source),
        ], capture_output=True, text=True, timeout=120)
        ok("生成 2 秒带音频夹具", source.is_file(), made.stderr[-200:])
        made2 = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=blue:size=640x360:rate=24:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast",
            "-c:a", "aac", "-shortest", str(wrong),
        ], capture_output=True, text=True, timeout=120)
        ok("生成错色导出夹具", wrong.is_file(), made2.stderr[-200:])
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        deadline = time.time() + 25
        state = {}
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True:
                break
            time.sleep(0.3)
        ok("VideoPro 就绪且 capabilities 含 parity",
           state.get("ok") is True and "parity" in (state.get("capabilities") or []),
           state.get("capabilities"))
        no_export = vedit({"action": "parity"})
        ok("未导出时 parity → no-export",
           no_export.get("ok") is False and no_export.get("code") == "no-export", no_export)

        vedit({"action": "new"})
        added = vedit({"action": "addclip", "path": str(source), "track": "video",
                       "duration": 2})
        added_audio = vedit({"action": "addclip", "path": str(source), "track": "audio",
                             "duration": 2})
        state = vedit({"action": "state"})
        clips = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        audio_clips = [c for c in state.get("clips") or [] if c.get("kind") == "audio"]
        ok("加入视频与音频片段", added.get("ok") is True and len(clips) == 1
           and added_audio.get("ok") is True and len(audio_clips) == 1,
           (added, added_audio, clips, audio_clips))
        if len(clips) != 1 or len(audio_clips) != 1:
            return 1
        dest = folder / "export.mp4"
        exported = vedit({"action": "export", "path": str(dest)}, timeout=240)
        ok("导出成功且输出存在",
           exported.get("ok") is True and dest.is_file() and dest.stat().st_size > 1000,
           exported)
        report0 = vedit({"action": "state"}).get("exportReport") or {}
        ok("exportReport.canParity=true、lastParity=null",
           report0.get("canParity") is True and report0.get("lastParity") is None, report0)

        result = vedit({"action": "parity", "maxMeanAbsDiff": 12.0,
                        "maxAudioDeltaDB": 2.0}, timeout=240)
        frames = result.get("frames") or []
        ok("导出等价抽帧 parity 通过：3 帧指标 + 尺寸 + 音频在阈值内",
           result.get("ok") is True and result.get("passed") is True
           and result.get("kind") == "export-equivalent"
           and result.get("context") == "last-export"
           and len(frames) == 3
           and all(f.get("passed") is True and f.get("exportWidth") == 640
                   and f.get("meanAbsDiff") is not None for f in frames)
           and (result.get("thresholds") or {}).get("maxMeanAbsDiff") == 12.0,
           result)
        audio = result.get("audio") or {}
        ok("音频对照实际测量：参考/导出 LUFS 与 Δ 在阈值内并通过",
           audio.get("skipped") is False and audio.get("passed") is True
           and audio.get("referenceIntegratedLUFS") is not None
           and audio.get("exportIntegratedLUFS") is not None
           and (audio.get("deltaLU") or 9) <= 2.0, audio)
        report1 = vedit({"action": "state"}).get("exportReport") or {}
        ok("exportReport.lastParity 记录最近报告",
           isinstance(report1.get("lastParity"), dict)
           and report1["lastParity"].get("passed") is True, report1.get("lastParity"))

        # 显式错误文件：帧差失败
        wrong_result = vedit({"action": "parity", "destination": str(wrong),
                              "maxMeanAbsDiff": 6.0}, timeout=240)
        ok("显式错色导出 → 失败并给出 frame-diff-exceeds-threshold（context=explicit-destination）",
           wrong_result.get("ok") is True and wrong_result.get("passed") is False
           and wrong_result.get("context") == "explicit-destination"
           and "frame-diff-exceeds-threshold" in (wrong_result.get("failureCodes") or []),
           wrong_result)

        bad_time = vedit({"action": "parity", "times": [99]})
        ok("非法采样时刻 → invalid-time",
           bad_time.get("ok") is False and bad_time.get("code") == "invalid-time", bad_time)
        bad_threshold = vedit({"action": "parity", "maxMeanAbsDiff": 999})
        ok("越界阈值 → invalid-query",
           bad_threshold.get("ok") is False and bad_threshold.get("code") == "invalid-query",
           bad_threshold)
        missing = vedit({"action": "parity", "destination": str(folder / "nope.mp4")})
        ok("不存在的显式目标 → output-unreadable",
           missing.get("ok") is False and missing.get("code") == "output-unreadable", missing)

        # 工程改动后默认目标 → stale-export
        vedit({"action": "addtext", "text": "changed", "at": 0, "duration": 0.5})
        stale = vedit({"action": "parity"})
        ok("导出后工程改动 → stale-export（不拿旧输出误导）",
           stale.get("ok") is False and stale.get("code") == "stale-export", stale)
        explicit = vedit({"action": "parity", "destination": str(dest),
                          "times": [0.5, 1.0]}, timeout=240)
        ok("显式 destination 可对当前工程复核并折回显式上下文",
           explicit.get("ok") is True and explicit.get("context") == "explicit-destination"
           and len(explicit.get("frames") or []) == 2, explicit)

        snap = call("GET", "/panel/snapshot?name=videoparity")
        ok("videoparity 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
    finally:
        try:
            vedit({"action": "new"})
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)
        # Close the editor tab so later tests start from a clean tab list.
        if tab_index is not None:
            try:
                call("POST", "/tabs/close", {"index": tab_index})
            except Exception:
                pass

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
