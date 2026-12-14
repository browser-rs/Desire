#!/usr/bin/env python3
"""VideoPro 视频去闪烁 E2E（v0.9.24 ⑤-1）。

ffmpeg 生成亮度周期闪烁测试片 → 采样导出帧亮度方差 → deflicker 分析写增益 →
再采样方差显著下降 → 保存/重开工程保留 → strength=0 清除 → 非法参数报错。

用法：python3 tests/video-deflicker-e2e.py
前置：封闭实例（run-targeted 起）与 ffmpeg。
"""
import json
import math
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
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def vedit(body, timeout=180):
    return call("POST", "/video/edit", body, timeout=timeout)


def mean_luma(png: pathlib.Path) -> float:
    out = subprocess.run([FFMPEG, "-v", "error", "-i", str(png),
                          "-vf", "scale=1:1:flags=area", "-f", "rawvideo",
                          "-pix_fmt", "gray", "-"], capture_output=True, timeout=30)
    return (out.stdout[0] / 255.0) if out.stdout else 0.0


def variance(values):
    if not values:
        return 0.0
    m = sum(values) / len(values)
    return sum((v - m) ** 2 for v in values) / len(values)


def sample_lumas(store_id, folder, times, tag):
    out = []
    for i, t in enumerate(times):
        path = folder / f"{tag}_{i:02d}.png"
        res = vedit({"action": "frame", "at": t, "outPath": str(path)})
        if res.get("ok") is True and path.is_file():
            out.append(mean_luma(path))
    return out


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-deflicker-"))
    source = folder / "flicker.mp4"
    project = folder / "project.dtl"
    tab_index = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=gray:s=160x90:r=25:d=4",
            "-vf", "geq=lum='128+35*sin(2*PI*T*1)':cb=128:cr=128",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", str(source)],
            capture_output=True, text=True, timeout=120)
        ok("生成闪烁测试片", source.is_file(), made.stderr[-200:])
        if not source.is_file():
            return 2
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        deadline = time.time() + 20
        ready = False
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True or "error" not in state:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 就绪", ready, str(state)[:200])
        if not ready:
            return 1
        vedit({"action": "new"})
        added = vedit({"action": "addclip", "path": str(source), "track": "video", "duration": 4})
        ok("加入测试片段", added.get("ok") is True, added)
        state = vedit({"action": "state"})
        clips = [c for c in state.get("clips") or [] if c.get("kind") == "video"]
        ok("读取片段 id", len(clips) == 1)
        if len(clips) != 1:
            return 1
        clip_id = clips[0]["id"]
        times = [0.10 + i * 0.15 for i in range(8)]
        before = sample_lumas(None, folder, times, "before")
        v0 = variance(before)
        ok("采样到闪烁亮度序列（前）", len(before) == 8 and v0 > 0.002,
           (len(before), v0, before))

        res = vedit({"action": "deflicker", "id": clip_id, "strength": 0.8})
        ok("deflicker 分析并写回增益",
           res.get("ok") is True and res.get("gainCount", 0) > 0
           and res.get("min", 1) < 1.0 <= res.get("max", 1), res)
        state = vedit({"action": "state"})
        row = next((c for c in state.get("clips") or [] if c.get("id") == clip_id), {})
        ok("state 暴露 deflicker 摘要",
           isinstance(row.get("deflicker"), dict)
           and abs(row["deflicker"].get("strength", 0) - 0.8) < 0.001
           and row["deflicker"].get("gainCount", 0) > 0, row.get("deflicker"))
        after = sample_lumas(None, folder, times, "after")
        v1 = variance(after)
        ok("去闪烁后亮度方差显著下降",
           len(after) == 8 and v1 < v0 * 0.7 and v1 < 0.0075,
           (v0, v1, before, after))

        saved = vedit({"action": "save", "path": str(project)})
        ok("保存工程", saved.get("ok") is True and project.is_file(), saved)
        vedit({"action": "new"})
        loaded = vedit({"action": "load", "path": str(project)})
        state = vedit({"action": "state"})
        row = next((c for c in state.get("clips") or [] if c.get("id") == clip_id), {})
        ok("重开工程保留 deflicker 与增益",
           loaded.get("ok") is True and isinstance(row.get("deflicker"), dict)
           and row["deflicker"].get("gainCount", 0) > 0
           and abs(row["deflicker"].get("strength", 0) - 0.8) < 0.001,
           (loaded, row.get("deflicker")))

        cleared = vedit({"action": "deflicker", "id": clip_id, "strength": 0})
        state = vedit({"action": "state"})
        row = next((c for c in state.get("clips") or [] if c.get("id") == clip_id), {})
        ok("strength=0 清除", cleared.get("ok") is True and cleared.get("cleared") is True
           and row.get("deflicker") is None, (cleared, row.get("deflicker")))
        bad = vedit({"action": "deflicker", "id": "00000000-0000-0000-0000-000000000000", "strength": 0.5})
        bad2 = vedit({"action": "deflicker", "id": clip_id, "strength": "x"})
        ok("非法 id / strength 报错", bool(bad.get("error")) and bool(bad2.get("error")), (bad, bad2))
        removed = vedit({"action": "delete", "ids": [clip_id]})
        ok("清理片段", removed.get("ok") is True, removed)
    finally:
        import shutil as _shutil
        _shutil.rmtree(folder, ignore_errors=True)
        if tab_index is not None:
            try:
                call("POST", "/close-tab", {"index": tab_index})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\n视频去闪烁 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
