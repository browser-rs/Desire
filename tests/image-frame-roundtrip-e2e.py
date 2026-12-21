#!/usr/bin/env python3
"""ImagePro .desimage 帧序列/逐帧延时往返 E2E（v0.9.46 I-17）。

覆盖：导入 APNG 帧序列+逐帧延时 → frames move/delay 修改 → 保存 .desimage 写
manifest frameSequence/frameDelays → 改动后再打开工程恢复顺序/延时/无警告 →
压缩副本保留帧字段 → 普通 PNG 工程不写帧键 → 坏帧序列/坏延时 manifest 打开
成功仅降级并带 frameWarning；临时目录/标签清理。不占前台、不联网。
用法：python3 tests/image-frame-roundtrip-e2e.py（run-targeted image-frame-roundtrip）
前置：封闭实例（run-targeted 起）。
"""
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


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
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def png_bytes(width, height, rgb):
    raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def apng_bytes(width, height, colors, delays):
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"acTL", struct.pack(">II", len(colors), 0))
    seq = 0
    for index, (rgb, delay) in enumerate(zip(colors, delays)):
        png += chunk(b"fcTL", struct.pack(
            ">IIIIIHHBB", seq, width, height, 0, 0,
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


def wait_session(path, timeout=25):
    call("POST", "/open-file", {"path": str(path)})
    deadline = time.time() + timeout
    while time.time() < deadline:
        st = call("GET", "/image/state")
        for entry in st.get("sessions") or []:
            if pathlib.Path(entry.get("file") or "").resolve() == pathlib.Path(path).resolve():
                return entry.get("id")
        time.sleep(0.25)
    return None


def edit(session, **body):
    return call("POST", "/image/edit", {"session": session, **body})


def wait_state(session, pred, timeout=15):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = edit(session, action="state")
        if pred(last):
            return last
        time.sleep(0.2)
    return last


def approx(values, expected, tol=0.006):
    return len(values) == len(expected) and all(
        abs(float(a) - float(b)) <= tol for a, b in zip(values, expected))


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i17-"))
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    try:
        anim = work / "frames.png"
        anim.write_bytes(apng_bytes(32, 32, [(255, 0, 0), (0, 255, 0), (0, 0, 255)],
                                    [0.05, 0.2, 0.05]))
        session = wait_session(anim)
        ok("动图会话打开", bool(session))
        if not session:
            return 1
        st = wait_state(session, lambda s: s.get("ok") is True
                        and s.get("frameSequenceCount") == 3
                        and s.get("frameDelayCount") == 3)
        saved_delays = [0.05, 0.2, 0.05]
        ok("初始帧序列 3 + 逐帧延时 3 + 无警告",
           st.get("frameSequenceCount") == 3 and st.get("frameDelayCount") == 3
           and approx(st.get("frameDelays") or [], saved_delays)
           and st.get("frameWarning") is None,
           {k: st.get(k) for k in ("frameSequenceCount", "frameDelayCount", "frameDelays", "frameWarning")})
        listed = edit(session, action="frames", op="list")
        initial_ids = [f.get("id") for f in listed.get("frames") or []]
        ok("frames list 返回 3 个帧 ID", len(initial_ids) == 3 and listed.get("hasSequence") is True,
           listed)

        moved = edit(session, action="frames", op="move", **{"from": 0, "to": 2})
        ok("frames move 调整顺序",
           moved.get("ok") is True
           and [f.get("id") for f in moved.get("frames") or []]
           == [initial_ids[1], initial_ids[2], initial_ids[0]], moved)
        moved_delays = [float(v) for v in (moved.get("frameDelays") or [])]
        delayed = edit(session, action="frames", op="delay", index=1, seconds=0.35)
        delayed_delays = delayed.get("frameDelays") or []
        ok("frames delay 改逐帧延时",
           delayed.get("ok") is True
           and len(delayed_delays) == 3
           and abs(float(delayed_delays[1]) - 0.35) < 0.006
           and approx([delayed_delays[0], delayed_delays[2]],
                      [moved_delays[0], moved_delays[2]]), delayed)
        expected_ids = [f.get("id") for f in delayed.get("frames") or []]
        expected_delays = [float(v) for v in (delayed.get("frameDelays") or [])]

        project = work / "framed.desimage"
        saved = edit(session, action="project", op="save", path=str(project))
        manifest_path = project / "manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.is_file() else {}
        ok("保存 .desimage 成功且 manifest 含帧序列/延时",
           saved.get("ok") is True and manifest.get("frameSequence") == expected_ids
           and approx(manifest.get("frameDelays") or [], expected_delays), manifest)

        # 改动当前帧状态后再打开工程应恢复保存时的顺序与延时
        edit(session, action="frames", op="delete", index=0)
        mutated = edit(session, action="frames", op="list")
        ok("打开前先把帧改为不同状态",
           len(mutated.get("frames") or []) == 2, mutated)
        reopened = edit(session, action="project", op="open", path=str(project))
        restored_state = wait_state(session, lambda s: s.get("ok") is True
                                    and s.get("frameSequenceCount") == 3)
        restored = edit(session, action="frames", op="list")
        ok("重开工程恢复帧顺序与逐帧延时",
           reopened.get("ok") is True
           and [f.get("id") for f in restored.get("frames") or []] == expected_ids
           and approx(restored.get("frameDelays") or [], expected_delays)
           and restored_state.get("frameWarning") is None,
           (reopened, restored, restored_state.get("frameWarning")))

        # 压缩副本保留帧字段
        compact = work / "framed-compact.desimage"
        compacted = call("POST", "/image/project/compact/apply", {
            "path": str(project), "output": str(compact)})
        compact_manifest_path = compact / "manifest.json"
        compact_manifest = (json.loads(compact_manifest_path.read_text(encoding="utf-8"))
                            if compact_manifest_path.is_file() else {})
        ok("压缩副本保留 frameSequence/frameDelays",
           compacted.get("ok") is True
           and compact_manifest.get("frameSequence") == expected_ids
           and approx(compact_manifest.get("frameDelays") or [], expected_delays),
           (compacted, compact_manifest.get("frameSequence")))

        # 普通 PNG 工程不写帧键
        plain = work / "plain.png"
        plain.write_bytes(png_bytes(24, 24, (10, 20, 30)))
        plain_session = wait_session(plain)
        ok("普通图片会话打开", bool(plain_session))
        if plain_session:
            plain_project = work / "plain.desimage"
            edit(plain_session, action="project", op="save", path=str(plain_project))
            plain_manifest = json.loads((plain_project / "manifest.json").read_text(encoding="utf-8"))
            ok("普通工程 manifest 不含帧键",
               "frameSequence" not in plain_manifest and "frameDelays" not in plain_manifest,
               plain_manifest.keys())
            edit(plain_session, action="project", op="open", path=str(plain_project))
            plain_state = edit(plain_session, action="state")
            plain_frames = edit(plain_session, action="frames", op="list")
            ok("普通工程重开无帧序列/无警告",
               plain_state.get("frameSequenceCount") == 0
               and plain_state.get("frameWarning") is None
               and plain_frames.get("hasSequence") is False, plain_state)

        # 坏帧序列 manifest：不存在层 id → 丢弃序列+延时并提示
        bad_seq = work / "badseq.desimage"
        shutil.copytree(project, bad_seq)
        m = json.loads((bad_seq / "manifest.json").read_text(encoding="utf-8"))
        m["frameSequence"] = [str(uuid.uuid4()), expected_ids[0]]
        m["frameDelays"] = [0.1, 0.1]
        (bad_seq / "manifest.json").write_text(json.dumps(m), encoding="utf-8")
        opened_bad = edit(session, action="project", op="open", path=str(bad_seq))
        bad_state = edit(session, action="state")
        bad_frames = edit(session, action="frames", op="list")
        ok("坏帧序列：工程打开成功、降级丢弃并带 frameWarning",
           opened_bad.get("ok") is True
           and bad_state.get("frameWarning") == "frames-invalid"
           and bad_state.get("frameSequenceCount") == 0
           and bad_state.get("frameDelayCount") == 0
           and bad_frames.get("hasSequence") is False
           and len(bad_state.get("layers") or []) == 3,
           (opened_bad, bad_state.get("frameWarning"), bad_state.get("layers")))

        # 坏延时 manifest：保留序列、延时清空并提示
        bad_delay = work / "baddelay.desimage"
        shutil.copytree(project, bad_delay)
        m = json.loads((bad_delay / "manifest.json").read_text(encoding="utf-8"))
        m["frameSequence"] = expected_ids
        m["frameDelays"] = [0.1]  # 数量不符
        (bad_delay / "manifest.json").write_text(json.dumps(m), encoding="utf-8")
        opened_delay = edit(session, action="project", op="open", path=str(bad_delay))
        delay_state = edit(session, action="state")
        ok("坏延时：保留帧序列、延时清空并提示",
           opened_delay.get("ok") is True
           and delay_state.get("frameWarning") == "frame-delays-invalid"
           and delay_state.get("frameSequenceCount") == 3
           and delay_state.get("frameDelayCount") == 0
           and (delay_state.get("frameDelays") or []) == [],
           (opened_delay, delay_state.get("frameWarning"),
            delay_state.get("frameSequenceCount"), delay_state.get("frameDelays")))

        # 超界延时同样降级
        low_delay = work / "lowdelay.desimage"
        shutil.copytree(project, low_delay)
        m = json.loads((low_delay / "manifest.json").read_text(encoding="utf-8"))
        m["frameSequence"] = expected_ids
        m["frameDelays"] = [0.001, 0.1, 0.1]
        (low_delay / "manifest.json").write_text(json.dumps(m), encoding="utf-8")
        opened_low = edit(session, action="project", op="open", path=str(low_delay))
        low_state = edit(session, action="state")
        ok("超界延时降级提示",
           opened_low.get("ok") is True
           and low_state.get("frameWarning") == "frame-delays-invalid"
           and low_state.get("frameSequenceCount") == 3,
           (opened_low, low_state.get("frameWarning")))
    finally:
        try:
            st = call("GET", "/state")
            for idx in sorted([i for i, t in enumerate(st.get("tabs") or [])
                               if t.get("id") not in tabs_before], reverse=True):
                call("POST", "/close-tab", {"index": idx})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, value in checks if not value]
    print(f"\n帧序列往返 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
