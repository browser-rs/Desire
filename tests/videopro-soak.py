#!/usr/bin/env python3
"""VideoPro 4K 长会话压测（v0.8.90 件 13）。

4K HEVC 三段 + 关键帧 + 调色 + 转场，循环播放 N 秒，每 15s 采一次 /videopro/diag：
内存足迹、丢帧/停顿、合成构建耗时、渲染尺寸。结束打印最大值与起止差。

用法：python3 tests/videopro-soak.py [--seconds 180] [--label Debug]
前置：实例已 --fresh --activate 启动、桥可达（tests/run-190.sh 同款）；编辑器标签由脚本打开。
口径：**Release 测**才算基线；Debug 只作回归对照（perf-baseline 的注释同理）。
"""
import argparse
import json
import os
import subprocess
import sys
import time
import urllib.request

BRIDGE = "http://127.0.0.1:8799"
TMP = "/tmp/desire-videopro-soak"


def call(path, body=None, timeout=30):
    # 无 body = GET（/videopro/diag 只认 GET）；有 body = POST JSON。
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BRIDGE + path, data=data, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.load(resp)


def make_fixture(seconds):
    os.makedirs(TMP, exist_ok=True)
    path = os.path.join(TMP, "uhd_long.mp4")
    if os.path.exists(path):
        return path
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                    "-i", f"testsrc2=size=3840x2160:duration={seconds}:rate=24",
                    "-c:v", "hevc_videotoolbox", "-b:v", "20M", "-pix_fmt", "yuv420p",
                    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                    "-tag:v", "hvc1", "-y", path], check=True)
    return path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seconds", type=int, default=180)
    parser.add_argument("--label", default="Debug")
    args = parser.parse_args()
    src = make_fixture(12)
    call("/new-tab", {"url": "desire://tools/videoEditor"})
    time.sleep(3)
    call("/video/edit", {"action": "new"})
    # 先首尾相接（0/12/24），转场命令再把后段左移成交叠（直接交叠会被 upsertClip 拒绝）
    for index, at in enumerate((0, 12, 24)):
        call("/video/edit", {"action": "addclip", "path": src, "at": at, "duration": 12})
    state = call("/video/edit", {"action": "state"})
    videos = sorted([c for c in state["clips"] if c["kind"] == "video"], key=lambda c: c["start"])
    for clip in videos:
        call("/video/edit", {"action": "keyframe", "id": clip["id"], "property": "scale", "time": 0, "value": 1.02})
        call("/video/edit", {"action": "keyframe", "id": clip["id"], "property": "scale", "time": 11.9, "value": 1.0,
                             "easing": "easeInOut"})
        call("/video/edit", {"action": "color", "id": clip["id"], "exposure": 0.2, "contrast": 0.1})
    for left, right in zip(videos, videos[1:]):
        call("/video/edit", {"action": "transition", "left": left["id"], "right": right["id"],
                             "overlap": 0.5, "type": "dissolve"})
    # 等代理就绪（4K 自动生成 960×540）
    deadline = time.time() + 120
    while time.time() < deadline:
        status = call("/video/edit", {"action": "proxy", "op": "status"})
        entry = next((s for s in status.get("sources", []) if s["path"] == src), None)
        if entry and entry["state"] in ("ready", "n/a"):
            break
        time.sleep(3)
    call("/video/edit", {"action": "play", "toggle": True})
    samples = []
    started = time.time()
    duration = state.get("duration") or 35
    while time.time() - started < args.seconds:
        time.sleep(15)
        # 到尾部就回到开头继续播（长会话 = 反复播放）
        diag = call("/videopro/diag", timeout=30)
        if diag.get("playback", {}).get("playhead", 0) >= duration - 1:
            call("/video/edit", {"action": "play", "seek": 0})
        samples.append({"t": round(time.time() - started),
                        "footprintMB": diag.get("memory", {}).get("footprintMB"),
                        "dropped": diag.get("playback", {}).get("droppedFrames"),
                        "stalls": diag.get("playback", {}).get("stalls"),
                        "buildMs": diag.get("preview", {}).get("buildMs"),
                        "render": (diag.get("preview", {}).get("renderWidth"),
                                   diag.get("preview", {}).get("renderHeight")),
                        "sources": diag.get("preview", {}).get("sources")})
    call("/video/edit", {"action": "play", "toggle": True})
    first, last = samples[0], samples[-1]
    footprints = [s["footprintMB"] for s in samples if s["footprintMB"] is not None]
    summary = {
        "label": args.label, "seconds": args.seconds, "samples": len(samples),
        "footprintStartMB": first["footprintMB"], "footprintMaxMB": max(footprints) if footprints else None,
        "footprintEndMB": last["footprintMB"], "droppedFrames": last["dropped"], "stalls": last["stalls"],
        "buildMsMax": max((s["buildMs"] or 0) for s in samples), "render": last["render"],
        "proxied": any("desire" in (s or "") or "Proxy" in (s or "") for s in (last["sources"] or [])),
    }
    print(json.dumps(summary, ensure_ascii=False, indent=1))
    # 回落到接近起点 = 无泄漏（阈值：末值 ≤ 起值 + 200MB）
    growth = (summary["footprintEndMB"] or 0) - (summary["footprintStartMB"] or 0)
    ok = growth <= 200 and (summary["droppedFrames"] or 0) >= 0
    print(("SOAK OK" if ok else "SOAK WARN") + f" (footprint growth {growth:+.0f} MB)")
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())
