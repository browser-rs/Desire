#!/usr/bin/env python3
"""VideoPro 时间线 In/Out 范围导出 E2E（v0.9.46 V-18）。

覆盖：范围 set/mark/clear 真值、非法请求零写、项目保存/重开保留、显式桥
in/out 覆盖、非法显式范围拒绝、导出/队列/重试按范围、parity 按范围、
无效保存范围按全片、快照 videotimelinerange、源夹具不变。
前置：封闭实例 + ffmpeg。不占前台、不联网。
用法：python3 tests/video-timeline-range-e2e.py（run-targeted video-timeline-range）
"""
import hashlib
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
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:1200]}"), flush=True)
    return bool(cond)


def call(method, path, body=None, timeout=240):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BASE + path, data=data, method=method,
        headers={"Content-Type": "application/json"} if data is not None else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def vedit(body, timeout=240):
    return call("POST", "/video/edit", body, timeout=timeout)


def state():
    return vedit({"action": "state"})


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def duration(path):
    if not pathlib.Path(path).is_file():
        return -1.0
    out = subprocess.run(
        [FFPROBE, "-v", "error", "-show_entries", "format=duration",
         "-of", "csv=p=0", str(path)],
        capture_output=True, text=True, timeout=60)
    try:
        return float(out.stdout.strip())
    except Exception:
        return -1.0


def make_media(work):
    video = work / "src.mp4"
    audio = work / "tone.m4a"
    made = subprocess.run([
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", "color=c=red:size=64x36:d=3.0:r=12",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "12", str(video)],
        capture_output=True, text=True, timeout=120)
    made2 = subprocess.run([
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=3.0",
        "-c:a", "aac", str(audio)],
        capture_output=True, text=True, timeout=120)
    return (made.returncode == 0 and video.is_file()
            and made2.returncode == 0 and audio.is_file(), video, audio,
            (made.stderr + made2.stderr)[-300:])


def wait_state(predicate, timeout=30.0):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        try:
            last = state()
            if predicate(last):
                return last
        except Exception:
            pass
        time.sleep(0.3)
    return last


def wait_queue(job_id, wanted, timeout=60.0):
    deadline = time.time() + timeout
    last_match = {}
    while time.time() < deadline:
        try:
            last = state()
            for entry in last.get("exportQueue") or []:
                if entry.get("job") == job_id:
                    last_match = entry
                    if isinstance(wanted, (set, tuple, list)):
                        if entry.get("state") in wanted:
                            return entry
                    elif entry.get("state") == wanted:
                        return entry
        except Exception:
            pass
        time.sleep(0.4)
    return last_match


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 3
    if not os.path.exists(FFMPEG) or not os.path.exists(FFPROBE):
        print("skip: ffmpeg/ffprobe unavailable")
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v18-range-", dir=data_dir))
    tab_index = None
    try:
        ok("V-18 hermetic gates: dataDir/prefs/secrets/windowFrames",
           bool(startup.get("dataDir")) and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file"
           and startup.get("windowFrames") == "blocked", startup)
        made, video, audio, detail = make_media(work)
        ok("V-18 fixtures: 3s video + audio created", made, detail)
        if not made:
            return 1
        baseline = {str(p): (sha(p), p.stat().st_mtime_ns) for p in (video, audio)}

        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        st = wait_state(lambda s: s.get("ok") is True and "range" in s, 25)
        ok("V-18 editor ready", st.get("ok") is True, st)
        if st.get("ok") is not True:
            return 1
        vedit({"action": "new"})
        added_v = vedit({"action": "addclip", "path": str(video),
                         "track": "video", "duration": 3.0, "at": 0})
        added_a = vedit({"action": "addclip", "path": str(audio),
                         "track": "audio", "duration": 3.0, "at": 0})
        st = wait_state(lambda s: abs((s.get("duration") or 0) - 3.0) < 0.2, 15)
        ok("V-18 setup: video+audio clips on timeline (3s)",
           added_v.get("ok") is True and added_a.get("ok") is True
           and abs((st.get("duration") or 0) - 3.0) < 0.2, (added_v, added_a, st.get("duration")))
        r0 = st.get("range") or {}
        ok("V-18 default range: in/out/effective null (full timeline)",
           r0.get("in") is None and r0.get("out") is None
           and r0.get("effective") is None
           and abs((r0.get("exportDuration") or 0) - (st.get("duration") or 0)) < 0.01, r0)

        # ---- set / validation ----
        rset = vedit({"action": "range", "op": "set", "in": 0.5, "out": 1.5})
        st = state()
        eff = (st.get("range") or {}).get("effective") or {}
        ok("V-18 range set: effective 0.5-1.5 and state reflects it",
           rset.get("ok") is True
           and abs((eff.get("start") or -1) - 0.5) < 1e-6
           and abs((eff.get("end") or -1) - 1.5) < 1e-6
           and (st.get("range") or {}).get("in") == 0.5
           and (st.get("range") or {}).get("out") == 1.5
           and abs(((st.get("range") or {}).get("exportDuration") or 0) - 1.0) < 1e-6, (rset, st.get("range")))
        for payload in ({"in": 2, "out": 1}, {"in": -1, "out": 1},
                        {"in": 0.5, "out": 9}, {"in": 1, "out": 1.02}):
            bad = vedit({"action": "range", "op": "set", **payload})
            ok(f"V-18 range set invalid {payload} -> invalid-range, state unchanged",
               bad.get("ok") is False and bad.get("code") == "invalid-range"
               and bad.get("error") == "Error: invalid-range"
               and (state().get("range") or {}).get("out") == 1.5, bad)

        # ---- mark / clear semantics ----
        vedit({"action": "range", "op": "clear"})
        cleared_state = state()
        ok("V-18 range clear: both endpoints nil",
           (cleared_state.get("range") or {}).get("in") is None
           and (cleared_state.get("range") or {}).get("out") is None
           and (cleared_state.get("range") or {}).get("effective") is None)
        min_mark = vedit({"action": "range", "op": "mark", "edge": "in", "at": 1.0})
        s1 = state()
        ok("V-18 mark in only: pending, not effective",
           min_mark.get("ok") is True
           and (s1.get("range") or {}).get("in") == 1.0
           and (s1.get("range") or {}).get("out") is None
           and (s1.get("range") or {}).get("effective") is None, (min_mark, s1.get("range")))
        mout = vedit({"action": "range", "op": "mark", "edge": "out", "at": 2.0})
        s2 = state()
        eff2 = (s2.get("range") or {}).get("effective") or {}
        ok("V-18 mark out: effective 1.0-2.0",
           mout.get("ok") is True and abs((eff2.get("start") or -1) - 1.0) < 1e-6
           and abs((eff2.get("end") or -1) - 2.0) < 1e-6)
        cross = vedit({"action": "range", "op": "mark", "edge": "in", "at": 2.2})
        s3 = state()
        ok("V-18 mark crossing: clears out and reports clearedOut",
           cross.get("ok") is True and cross.get("clearedOut") is True
           and (s3.get("range") or {}).get("in") == 2.2
           and (s3.get("range") or {}).get("out") is None
           and (s3.get("range") or {}).get("effective") is None, (cross, s3.get("range")))
        bad_edge = vedit({"action": "range", "op": "mark", "edge": "middle", "at": 1})
        ok("V-18 mark invalid edge -> invalid-input",
           bad_edge.get("ok") is False and bad_edge.get("code") == "invalid-input", bad_edge)
        vedit({"action": "range", "op": "set", "in": 0.5, "out": 1.5})

        # ---- export uses project range ----
        out1 = work / "range1.mp4"
        exp1 = vedit({"action": "export", "path": str(out1)})
        st = state()
        d1 = duration(out1)
        last_range = ((st.get("range") or {}).get("lastRange") or {})
        ok("V-18 export without in/out uses project range + response fields",
           exp1.get("ok") is True and exp1.get("verified") is True
           and abs((exp1.get("range") or {}).get("start", -1) - 0.5) < 1e-6
           and abs((exp1.get("range") or {}).get("end", -1) - 1.5) < 1e-6
           and abs((exp1.get("exportDuration") or 0) - 1.0) < 1e-6
           and abs((exp1.get("duration") or 0) - 3.0) < 0.05,
           (exp1, st.get("range")))
        ok("V-18 range export output duration ~1s and state lastRange 0.5-1.5",
           out1.is_file() and abs(d1 - 1.0) < 0.45
           and abs((last_range.get("start") or -1) - 0.5) < 1e-6
           and abs((last_range.get("end") or -1) - 1.5) < 1e-6, (d1, last_range))

        # ---- explicit body override + invalid explicit ----
        out2 = work / "range2.mp4"
        exp2 = vedit({"action": "export", "path": str(out2), "in": 1.0, "out": 2.0})
        d2 = duration(out2)
        st = state()
        ok("V-18 explicit in/out overrides project range without mutating project",
           exp2.get("ok") is True
           and abs((exp2.get("range") or {}).get("start", -1) - 1.0) < 1e-6
           and abs((exp2.get("range") or {}).get("end", -1) - 2.0) < 1e-6
           and abs(d2 - 1.0) < 0.45
           and abs(((st.get("range") or {}).get("effective") or {}).get("start", -1) - 0.5) < 1e-6,
           (exp2, d2, st.get("range")))
        bad_out = work / "invalid.mp4"
        bad_exp = vedit({"action": "export", "path": str(bad_out), "in": 2.0, "out": 1.0})
        ok("V-18 explicit invalid range rejects before export (no file)",
           bad_exp.get("ok") is False and bad_exp.get("code") == "invalid-range"
           and not bad_out.exists(), bad_exp)

        # ---- parity honors range ----
        par = vedit({"action": "parity", "times": [0.25, 0.75]}, timeout=240)
        ok("V-18 parity on range export passes with range summary",
           par.get("ok") is True and par.get("passed") is True
           and len(par.get("frames") or []) == 2
           and all(f.get("passed") is True for f in (par.get("frames") or []))
           and abs((((par.get("range") or {}).get("lastRange") or {}).get("start") or -1) - 1.0) < 1e-6
           and abs((((par.get("range") or {}).get("lastRange") or {}).get("end") or -1) - 2.0) < 1e-6
           and abs((((par.get("range") or {}).get("effective") or {}).get("start") or -1) - 0.5) < 1e-6
           and abs((((par.get("range") or {}).get("effective") or {}).get("end") or -1) - 1.5) < 1e-6,
           (par.get("ok"), par.get("passed"), par.get("frames"), par.get("audio"), par.get("range")))
        ok("V-18 parity audio compared inside range (not skipped/failed)",
           isinstance(par.get("audio"), dict)
           and par.get("audio", {}).get("skipped") is False
           and par.get("audio", {}).get("passed") is True, par.get("audio"))

        # ---- save / load / invalid persisted ----
        dtl = work / "ranged.dtl"
        saved = vedit({"action": "save", "path": str(dtl)})
        raw = json.loads(dtl.read_text()) if dtl.is_file() else {}
        ok("V-18 project save writes rangeStart/rangeEnd",
           saved.get("ok") is True and raw.get("rangeStart") == 0.5
           and raw.get("rangeEnd") == 1.5, (saved, raw.get("rangeStart"), raw.get("rangeEnd")))
        vedit({"action": "new"})
        ok("V-18 new project clears range",
           (state().get("range") or {}).get("in") is None
           and (state().get("range") or {}).get("effective") is None)
        loaded = vedit({"action": "load", "path": str(dtl)})
        st = state()
        eff = (st.get("range") or {}).get("effective") or {}
        ok("V-18 project reopen restores range 0.5-1.5",
           loaded.get("ok") is True
           and abs((eff.get("start") or -1) - 0.5) < 1e-6
           and abs((eff.get("end") or -1) - 1.5) < 1e-6, (loaded, st.get("range")))
        bad_dtl = work / "invalid-range.dtl"
        invalid_raw = dict(raw)
        invalid_raw["rangeStart"] = 9.0
        invalid_raw["rangeEnd"] = 2.0
        bad_dtl.write_text(json.dumps(invalid_raw))
        bad_loaded = vedit({"action": "load", "path": str(bad_dtl)})
        st_bad = state()
        ok("V-18 invalid persisted range opens as full timeline + invalid flag",
           bad_loaded.get("ok") is True
           and (st_bad.get("range") or {}).get("effective") is None
           and (st_bad.get("range") or {}).get("invalid") is True
           and (st_bad.get("range") or {}).get("in") == 9.0, (bad_loaded, st_bad.get("range")))
        vedit({"action": "load", "path": str(dtl)})

        # ---- queue + retry preserve range ----
        queue_path = work / "queue_out.mp4"
        queue_path.write_bytes(b"occupied")
        pre = state()
        enq = vedit({"action": "export", "path": str(queue_path),
                     "preset": {"name": "RangeQueue", "codec": "h264",
                                "height": 360, "frameRate": 12,
                                "videoBitrateKbps": 300},
                     "queue": True})
        job = enq.get("job")
        ok("V-18 queue export accepts project range",
           enq.get("ok") is True and enq.get("queued") is True and bool(job)
           and abs((enq.get("exportDuration") or 0) - 1.0) < 1e-6
           and abs(((enq.get("range") or {}).get("end") or -1) - 1.5) < 1e-6, (enq, pre.get("range")))
        failed = wait_queue(job, "failed", 75) if job else {}
        ok("V-18 queue entry failed due to output conflict and carries range",
           failed.get("state") == "failed"
           and abs((failed.get("range") or {}).get("start", -1) - 0.5) < 1e-6
           and abs((failed.get("range") or {}).get("end", -1) - 1.5) < 1e-6, failed)
        if queue_path.exists():
            queue_path.unlink()
        retried = vedit({"action": "exportqueue", "op": "retry", "job": job}) if job else {}
        new_job = retried.get("job")
        done = wait_queue(new_job, "done", 45) if new_job else {}
        dq = duration(queue_path)
        ok("V-18 queue retry succeeds with preserved range duration ~1s",
           retried.get("ok") is True and bool(new_job)
           and done.get("state") == "done"
           and abs((done.get("range") or {}).get("start", -1) - 0.5) < 1e-6
           and abs((done.get("range") or {}).get("end", -1) - 1.5) < 1e-6
           and abs(dq - 1.0) < 0.45, (retried, done, dq))

        # ---- snapshot / fixtures unchanged ----
        snap = call("GET", "/panel/snapshot?name=videotimelinerange")
        snap_path = pathlib.Path(snap.get("path") or "")
        blob = snap_path.read_bytes() if snap_path.is_file() else b""
        ok("V-18 snapshot videotimelinerange PNG",
           blob.startswith(b"\x89PNG\r\n\x1a\n") and len(blob) > 1000, snap)
        unchanged = all(
            pathlib.Path(path_text).is_file()
            and sha(path_text) == digest
            and pathlib.Path(path_text).stat().st_mtime_ns == mtime
            for path_text, (digest, mtime) in baseline.items())
        ok("V-18 source fixtures untouched (hash+mtime)", unchanged)
        return finish()
    finally:
        try:
            if tab_index is not None:
                current = call("GET", "/state")
                for i in range(len(current.get("tabs") or []) - 1, -1, -1):
                    if (current["tabs"][i].get("url") or "").startswith(
                            "desire://tools/videoEditor"):
                        call("POST", "/close-tab", {"index": i})
                        break
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


def finish():
    passed = sum(1 for _, cond in checks if cond)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if checks and all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
