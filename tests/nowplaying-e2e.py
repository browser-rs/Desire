#!/usr/bin/env python3
"""Now Playing / 媒体键 E2E（v0.9.7 件 ⑤-1）。

VideoPro 播放时写到系统「正在播放」：标题/时长/进度/速率/命令可用；暂停保留
元数据（rate=0，媒体键仍可继续）；再播恢复。无需前台（内页导航与 /video/edit
在后台实例可用），不按真实媒体键——只验证状态面，键位由用户手动验。

前置：封闭实例（run-targeted --fresh）；本机有 ffmpeg（没有则跳过并返回 0）。
用法：python3 tests/nowplaying-e2e.py
（或 bash tests/run-targeted.sh nowplaying）
"""

import json
import pathlib
import shutil
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
        return json.loads(raw) if raw else {}
    except Exception as error:
        return {"error": str(error)}


def now_playing():
    return call("GET", "/diag/nowplaying")


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    ffmpeg = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
    if not pathlib.Path(ffmpeg).exists():
        print("skip: ffmpeg not installed")
        return 0
    media = f"/tmp/nowplaying-e2e-{int(time.time())}.mp4"
    try:
        subprocess.run([
            ffmpeg, "-y", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=15",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100",
            "-t", "2", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", media,
        ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True, timeout=60)

        call("POST", "/navigate", {"url": "desire://tools/videoEditor"})
        ready = False
        for _ in range(40):
            result = call("POST", "/video/edit", {"action": "new"})
            if result.get("ok") is True:
                ready = True
                break
            time.sleep(0.25)
        ok("VideoPro 就绪", ready)
        if not ready:
            raise SystemExit(1)

        call("POST", "/video/edit", {"action": "addmedia", "paths": [media]})
        clip = call("POST", "/video/edit",
                    {"action": "addclip", "path": media, "track": "video", "at": 0})
        ok("测试片段已加入", clip.get("ok") is True, clip)
        time.sleep(0.5)

        play = call("POST", "/video/edit", {"action": "play", "toggle": True})
        ok("开始播放", play.get("playing") is True, play)
        state = {}
        for _ in range(40):
            state = now_playing()
            if state.get("active") is True and (state.get("elapsed") or 0) > 0.2:
                break
            time.sleep(0.2)
        ok("Now Playing 已激活",
           state.get("active") is True and state.get("commandsEnabled") is True, state)
        ok("元数据（时长/速率/标题）",
           abs((state.get("duration") or 0) - 2) < 0.3
           and (state.get("rate") or 0) > 0.5
           and bool(state.get("title")), state)
        ok("播放状态为 playing", "State(rawValue: 1)" in (state.get("playbackState") or ""), state)

        call("POST", "/video/edit", {"action": "play", "toggle": True})
        time.sleep(0.5)
        paused = now_playing()
        ok("暂停保留元数据且 rate=0",
           paused.get("active") is True and (paused.get("rate") or 0) == 0
           and "State(rawValue: 2)" in (paused.get("playbackState") or ""), paused)

        call("POST", "/video/edit", {"action": "play", "toggle": True})
        time.sleep(0.5)
        resumed = now_playing()
        ok("再播恢复 rate", (resumed.get("rate") or 0) > 0.5, resumed)
    finally:
        try:
            pathlib.Path(media).unlink(missing_ok=True)
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\nNow Playing E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
