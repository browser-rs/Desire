#!/usr/bin/env python3
r"""逐帧动画导出 E2E（v0.9.21 ⑥-1）：可见图层逐帧导出 GIF / APNG。

流程：打开一张 320×240 的图 → 三个图层各填一色 → 导出 GIF（`exportanimation`）→ 用
`tools/animprobe.swift` 从产物字节读回帧数 / 每帧延时 / 循环次数 / 尺寸；隐藏一层再导
APNG；全部隐藏时导出被拒且不落文件；离屏快照拍导出弹层。

不占前台（只走桥 + 文件），锁屏下也跑得了。
前置：封闭实例（run-targeted 起）与 ffmpeg（造底图）。
用法：python3 tests/image-animation-e2e.py（bash tests/run-targeted.sh image-animation）
"""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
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
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def probe(path):
    out = subprocess.run([str(PROBE), str(path)], capture_output=True, text=True, timeout=60)
    return json.loads(out.stdout or "{}")


def edit(session, **body):
    return call("POST", "/image/edit", {"session": session, **body})


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    subprocess.run(["xcrun", "swiftc", "-O", str(ROOT / "tools" / "animprobe.swift"),
                    "-o", str(PROBE)], check=True, capture_output=True)
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-anim-"))
    source = work / "frames.png"
    gif = work / "anim.gif"
    apng = work / "anim.png"
    rejected = work / "rejected.gif"
    bad_duration_file = work / "bad-duration.gif"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=white:s=320x240:d=1", "-frames:v", "1",
            str(source)], capture_output=True, text=True, timeout=60)
        ok("生成 320×240 底图", source.is_file(), made.stderr[-200:])
        if not source.is_file():
            return 2

        call("POST", "/open-file", {"path": str(source)})
        session = None
        deadline = time.time() + 25
        target = os.path.abspath(str(source))
        while time.time() < deadline and not session:
            state = call("GET", "/image/state")
            for entry in state.get("sessions") or []:
                if os.path.abspath(entry.get("file") or "") == target:
                    session = entry.get("id")
                    break
            time.sleep(0.3)
        ok("编辑器会话就绪", bool(session), "editor did not come up")
        if not session:
            return 1

        edit(session, action="fill", color="#FF0000")
        edit(session, action="layer", op="add", name="frame 2")
        edit(session, action="fill", color="#00FF00")
        edit(session, action="layer", op="add", name="frame 3")
        edit(session, action="fill", color="#0000FF")
        state = call("GET", f"/image/state?{urllib.parse.urlencode({'session': session})}")
        layers = state.get("layers") or []
        ok("三个可见图层", len(layers) == 3 and all(layer.get("visible", True) for layer in layers),
           json.dumps(layers, ensure_ascii=False)[:240])

        exported = edit(session, action="exportanimation", format="gif", path=str(gif),
                        frameDuration=0.12, loop=0)
        info = probe(gif) if gif.is_file() else {}
        ok("GIF：三帧、每帧 0.12 秒、无限循环、尺寸不变",
           exported.get("ok") is True and exported.get("frames") == 3
           and gif.is_file() and info.get("frames") == 3
           and all(abs(delay - 0.12) < 0.03 for delay in info.get("delays") or [])
           and info.get("loop") == 0 and info.get("width") == 320 and info.get("height") == 240,
           f"{exported.get('error')} {info}")

        third = layers[-1]
        edit(session, action="layer", op="visible", id=third.get("id"), visible=False)
        exported = edit(session, action="exportanimation", format="apng", path=str(apng),
                        frameDuration=0.12, loop=2)
        info = probe(apng) if apng.is_file() else {}
        ok("APNG：隐藏图层不算帧（两帧）、循环 2 次",
           exported.get("ok") is True and apng.is_file() and info.get("frames") == 2
           and info.get("loop") == 2
           and all(abs(delay - 0.12) < 0.03 for delay in info.get("delays") or []),
           f"{exported.get('error')} {info}")

        for layer in layers:
            edit(session, action="layer", op="visible", id=layer.get("id"), visible=False)
        after = call("GET", f"/image/state?{urllib.parse.urlencode({'session': session})}")
        visible_after = [row for row in after.get("layers") or [] if row.get("visible")]
        refused = edit(session, action="exportanimation", format="gif", path=str(rejected))
        message = str(refused.get("error")).lower()
        ok("全部隐藏时导出被拒且不落文件",
           refused.get("ok") is not True and not rejected.exists()
           and ("visible" in message or "可见" in message),
           f"{refused} visibleAfter={json.dumps(visible_after, ensure_ascii=False)}")

        bad_format = edit(session, action="exportanimation", format="webp", path=str(rejected))
        ok("不支持的格式被拒（动图 WebP 本机 ImageIO 写不了）",
           bad_format.get("ok") is not True and "gif|apng" in str(bad_format.get("error")),
           str(bad_format)[:200])

        for layer in layers:
            edit(session, action="layer", op="visible", id=layer.get("id"), visible=True)
        bad_duration = edit(session, action="exportanimation", format="gif",
                            path=str(bad_duration_file), frameDuration=0.001)
        ok("时长越界被拒、不落文件",
           bad_duration.get("ok") is not True and not bad_duration_file.exists(),
           str(bad_duration)[:200])

        shot = call("GET", "/panel/snapshot?name=imageanimation", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("导出弹层离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\n逐帧动画 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
