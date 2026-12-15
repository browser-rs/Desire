#!/usr/bin/env python3
r"""ImagePro 帧序列编辑器 E2E（v0.9.26 ⑥-1）：list/move/duplicate/delay/delete/reset/undo/上限/快照。

前置：封闭实例（run-targeted 起）与 ffmpeg/ffprobe。不占前台。
用法：python3 tests/image-frame-edit-e2e.py
"""
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib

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


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(
        ">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def apng_bytes(width, height, colors, delays):
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"acTL", struct.pack(">II", len(colors), 0))
    seq = 0
    for index, (rgb, delay) in enumerate(zip(colors, delays)):
        png += chunk(b"fcTL", struct.pack(">IIIIIHHBB", seq, width, height, 0, 0,
                                          max(1, int(round(delay * 1000))), 1000, 0, 0))
        seq += 1
        raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
        data = zlib.compress(raw)
        if index == 0:
            png += chunk(b"IDAT", data)
        else:
            png += chunk(b"fdAT", struct.pack(">I", seq) + data)
            seq += 1
    png += chunk(b"IEND", b"")
    return bytes(png)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    subprocess.run(["xcrun", "swiftc", "-O", str(ROOT / "tools" / "animprobe.swift"),
                    "-o", str(PROBE)], check=True, capture_output=True)
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-framedit-"))
    source = folder / "anim.png"
    plain = folder / "plain.png"
    source.write_bytes(apng_bytes(64, 64, [(255, 0, 0), (0, 255, 0), (0, 0, 255)],
                                  [0.05, 0.2, 0.05]))
    subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                    "-f", "lavfi", "-i", "color=c=gray:s=32x32", "-frames:v", "1",
                    str(plain)], check=True, timeout=60)
    try:
        call("POST", "/open-file", {"path": str(source)})
        session = None
        deadline = time.time() + 25
        target = str(source.resolve())
        while time.time() < deadline and not session:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if str(pathlib.Path(entry.get("file") or "").resolve()) == target:
                    session = entry.get("id")
                    break
            time.sleep(0.3)
        ok("打开三帧动图会话", bool(session))
        if not session:
            return 1

        def edit(body):
            return call("POST", "/image/edit", {"session": session, **body})

        deadline = time.time() + 15
        st = {}
        while time.time() < deadline:
            st = edit({"action": "state"})
            if st.get("frameSequenceCount") == 3 and st.get("frameDelayCount") == 3:
                break
            time.sleep(0.25)
        listed = edit({"action": "frames", "op": "list"})
        frames = listed.get("frames") or []
        delays = listed.get("frameDelays") or []
        ok("frames list 返回 3 帧与源延时",
           listed.get("ok") is True and listed.get("count") == 3
           and len(frames) == 3 and [round(d, 2) for d in delays] == [0.05, 0.2, 0.05],
           listed)

        moved = edit({"action": "frames", "op": "move", "from": 0, "to": 2})
        moved_delays = moved.get("frameDelays") or []
        ok("move 0→2：帧顺序与 frameDelays 同步重排",
           moved.get("ok") is True
           and [f.get("name") for f in moved.get("frames") or []] == ["Frame 2", "Frame 3", "Frame 1"]
           and [round(d, 2) for d in moved_delays] == [0.2, 0.05, 0.05],
           moved)

        dup = edit({"action": "frames", "op": "duplicate", "index": 1})
        dup_frames = dup.get("frames") or []
        ok("duplicate 后 4 帧且新帧延时复制",
           dup.get("ok") is True and dup.get("count") == 4
           and dup_frames[2].get("name", "").endswith("copy")
           and abs((dup_frames[2].get("delay") or 0) - 0.05) < 1e-6
           and len({f.get("id") for f in dup_frames}) == 4,
           dup)

        delayed = edit({"action": "frames", "op": "delay", "index": 0, "seconds": 1.0})
        ok("delay 设置单帧 1.0s",
           delayed.get("ok") is True
           and [round(d, 2) for d in delayed.get("frameDelays") or []] == [1.0, 0.05, 0.05, 0.05],
           delayed)

        gif = folder / "out.gif"
        exported = edit({"action": "exportanimation", "path": str(gif), "format": "gif",
                         "frameDuration": 0.1, "loop": 0})
        probe = {}
        if gif.is_file():
            pr = subprocess.run([str(PROBE), str(gif)], capture_output=True, text=True, timeout=60)
            probe = json.loads(pr.stdout or "{}")
        delays_s = probe.get("delays") or []
        ok("导出 GIF 读回顺序/延时（1.0 / 0.05 / 0.05 / 0.05）",
           exported.get("ok") is True and exported.get("frames") == 4
           and probe.get("frames") == 4
           and [round(float(d), 2) for d in delays_s] == [1.0, 0.05, 0.05, 0.05],
           (exported, probe))

        deleted = edit({"action": "frames", "op": "delete", "index": 1})
        ok("delete 后剩 3 帧且延时同步移除",
           deleted.get("ok") is True and deleted.get("count") == 3
           and [round(d, 2) for d in deleted.get("frameDelays") or []] == [1.0, 0.05, 0.05],
           deleted)

        reset = edit({"action": "frames", "op": "reset"})
        ok("reset 清空 frameDelays",
           reset.get("ok") is True and reset.get("frameDelays") is None
           and all(f.get("delay") is None for f in reset.get("frames") or []), reset)

        undone = edit({"action": "undo"})
        state_undo = edit({"action": "frames", "op": "list"})
        ok("undo 恢复序列与延时",
           undone.get("ok") is not False and state_undo.get("count") == 3
           and [round(d, 2) for d in state_undo.get("frameDelays") or []] == [1.0, 0.05, 0.05],
           state_undo)
        edit({"action": "undo"})
        state_undo2 = edit({"action": "frames", "op": "list"})
        ok("再 undo 恢复删除前的 4 帧",
           state_undo2.get("count") == 4
           and [round(d, 2) for d in state_undo2.get("frameDelays") or []] == [1.0, 0.05, 0.05, 0.05],
           state_undo2)

        dup_ok = True
        last = state_undo2
        while (last.get("count") or 0) < 120:
            last = edit({"action": "frames", "op": "duplicate", "index": 0})
            if last.get("ok") is not True:
                dup_ok = False
                break
        over = edit({"action": "frames", "op": "duplicate", "index": 0})
        ok("复制到 120 帧后继续复制被拒",
           dup_ok and last.get("count") == 120 and "error" in over
           and "120" in str(over.get("error")), (last.get("count"), over))

        bad_delay = edit({"action": "frames", "op": "delay", "index": 0, "seconds": 0.001})
        clamped = edit({"action": "frames", "op": "delay", "index": 0, "seconds": 99})
        ok("非法/越界延时处理（非有限拒绝、有限夹取到 10s）",
           bad_delay.get("ok") is True and abs((bad_delay.get("frameDelays") or [0])[0] - 0.02) < 1e-6
           and abs((clamped.get("frameDelays") or [0])[0] - 10.0) < 1e-6,
           (bad_delay.get("frameDelays", [])[:1], clamped.get("frameDelays", [])[:1]))

        call("POST", "/open-file", {"path": str(plain)})
        plain_session = None
        deadline = time.time() + 20
        ptarget = str(plain.resolve())
        while time.time() < deadline and not plain_session:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if str(pathlib.Path(entry.get("file") or "").resolve()) == ptarget:
                    plain_session = entry.get("id")
                    break
            time.sleep(0.3)
        if plain_session:
            pl = call("POST", "/image/edit", {"session": plain_session, "action": "frames", "op": "list"})
            pm = call("POST", "/image/edit", {"session": plain_session, "action": "frames", "op": "move", "from": 0, "to": 1})
            ok("普通图无序列：list 空且编辑报错",
               pl.get("count") == 0 and pl.get("hasSequence") is False
               and "error" in pm, (pl, pm))
        else:
            ok("普通图无序列：list 空且编辑报错", False, "plain session missing")

        shot = call("GET", "/panel/snapshot?name=imageframes", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("帧序列编辑器离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000 and shot.get("frames") == 3,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\n帧序列编辑器 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
