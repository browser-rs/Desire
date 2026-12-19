#!/usr/bin/env python3
"""VideoPro 替换片段素材保留时间与特效 E2E（v0.9.45 V-17）。

覆盖：ffmpeg 红/蓝/短/带音轨/纯音频/图片/LUT 夹具；preview 零写（preserved/cleared/
requiredSourceSpan）；apply 需 confirm；apply 后来源、时间、speed/ramp/淡变/音量/包络、
调色+LUT、关键帧、遮罩、音频 FX、混合/构图/裁切、转场、链接、标签全部保留；
第一帧颜色变蓝；一步 undo 回红；短源/同源/缺文件/坏文件/非媒体/类型/文字/无源/
未知 clip 错误码零改；updateLabel；音频轨音频/带音轨视频；视频→静帧；源文件
hash/mtime 不变；保存重开/工程包保留替换；快照 videoclipreplace。
前置：封闭实例 + ffmpeg。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:1200]}"), flush=True)
    return bool(cond)


def call(method, path, body=None, timeout=180):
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


def vedit(body, timeout=180):
    return call("POST", "/video/edit", body, timeout=timeout)


def state():
    return vedit({"action": "state"})


def clip_by_id(st, clip_id):
    return next((c for c in (st.get("clips") or []) if c.get("id") == clip_id), None)


def same_clip(a, b):
    """Compare clip editing state; `selected` is transient UI selection, not edit state."""
    strip = lambda c: {k: v for k, v in (c or {}).items() if k != "selected"}
    return a is not None and b is not None and strip(a) == strip(b)


def make_video(path, color, duration=4.0, with_audio=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    cmd = [FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
           "-f", "lavfi", "-i", f"color=c={color}:s=64x36:d={duration}:r=12"]
    if with_audio:
        cmd += ["-f", "lavfi", "-i",
                f"sine=frequency=440:sample_rate=44100:duration={duration}",
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "12",
                "-c:a", "aac", "-shortest", str(path)]
    else:
        cmd += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "12", str(path)]
    made = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    return made.returncode == 0 and path.is_file(), made.stderr[-300:]


def make_audio(path, duration=3.0):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.suffix.lower() == ".m4a":
        cmd = [FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
               "-f", "lavfi", "-i", f"sine=frequency=440:sample_rate=44100:duration={duration}",
               "-c:a", "aac", str(path)]
    else:
        cmd = [FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
               "-f", "lavfi", "-i", f"sine=frequency=440:sample_rate=44100:duration={duration}",
               str(path)]
    made = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    return made.returncode == 0 and path.is_file(), made.stderr[-300:]


def png_bytes(width, height, rgb):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    rows = []
    for _ in range(height):
        row = bytearray([0])
        for _ in range(width):
            row += bytes(rgb)
        rows.append(bytes(row))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(rows)))
            + chunk(b"IEND", b""))


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def wait_until(fn, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def frame_rgb(out_path, at=0.5):
    if out_path.exists():
        out_path.unlink()
    response = vedit({"action": "frame", "at": at, "outPath": str(out_path)})
    if not out_path.is_file():
        return response, (0.0, 0.0, 0.0)
    out = subprocess.run([
        FFMPEG, "-v", "error", "-i", str(out_path), "-frames:v", "1",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, timeout=60)
    data = out.stdout
    width = int(response.get("width") or 0)
    height = int(response.get("height") or 0)
    if width <= 0 or height <= 0 or len(data) < width * height * 3:
        return response, (0.0, 0.0, 0.0)
    x0 = max(0, width // 2 - 4)
    x1 = min(width, width // 2 + 5)
    y0 = max(0, height // 2 - 4)
    y1 = min(height, height // 2 + 5)
    totals = [0.0, 0.0, 0.0]
    count = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            base = (y * width + x) * 3
            totals[0] += data[base]
            totals[1] += data[base + 1]
            totals[2] += data[base + 2]
            count += 1
    if count == 0:
        return response, (0.0, 0.0, 0.0)
    return response, tuple(round(total / count, 1) for total in totals)


def url_to_path(raw):
    if isinstance(raw, dict):
        raw = raw.get("relative") or raw.get("absolute") or ""
    if isinstance(raw, str) and raw.startswith("file://"):
        return urllib.parse.unquote(urllib.parse.urlparse(raw).path)
    return raw or ""


def saved_clip(path, clip_id):
    data = json.loads(pathlib.Path(path).read_text())
    for track in data.get("tracks") or []:
        for clip in track.get("clips") or []:
            if clip.get("id") == clip_id:
                return clip
    return None


def saved_source_paths(path):
    data = json.loads(pathlib.Path(path).read_text())
    return [url_to_path(s.get("path")) for s in (data.get("sources") or [])]


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 3
    if not os.path.exists(FFMPEG):
        print("skip: ffmpeg unavailable")
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v17-replace-", dir=data_dir))
    editor_tab = None
    try:
        ok("V-17 hermetic gates: dataDir/prefs/secrets/windowFrames",
           bool(startup.get("dataDir")) and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file"
           and startup.get("windowFrames") == "blocked", startup)

        red = work / "red.mp4"
        blue = work / "blue.mp4"
        extra = work / "extra.mp4"
        blue_av = work / "blue_av.mp4"
        short = work / "short.mp4"
        tone = work / "tone.m4a"
        tone2 = work / "tone2.m4a"
        image = work / "still-green.png"
        corrupt = work / "corrupt.mp4"
        notes = work / "notes.txt"
        lut = work / "identity.cube"
        made_red, d1 = make_video(red, "red", 4.0)
        made_blue, d2 = make_video(blue, "blue", 4.0)
        made_extra, d3 = make_video(extra, "yellow", 4.0)
        made_av, d4 = make_video(blue_av, "cyan", 4.0, with_audio=True)
        made_short, d5 = make_video(short, "green", 0.5)
        made_audio, d6 = make_audio(tone, 3.0)
        made_audio2, d7 = make_audio(tone2, 4.0)
        image.write_bytes(png_bytes(64, 36, (20, 190, 40)))
        corrupt.write_bytes(b"this is not a playable mp4 container")
        notes.write_text("not media", encoding="utf-8")
        # .cube standard order: red varies fastest, then green, then blue.
        lut.write_text(
            'TITLE "identity"\nLUT_3D_SIZE 2\n'
            "0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n",
            encoding="utf-8")
        ok("V-17 fixture: red/blue/extra/av/short/audio/image/corrupt/lut created",
           all([made_red, made_blue, made_extra, made_av, made_short,
                made_audio, made_audio2]) and image.is_file()
           and corrupt.is_file() and notes.is_file() and lut.is_file(),
           [d1, d2, d3, d4, d5, d6, d7])
        if not all([made_red, made_blue, made_extra, made_av, made_short,
                    made_audio, made_audio2]):
            return 1
        fixture_paths = [red, blue, extra, blue_av, short, tone, tone2,
                         image, corrupt, notes, lut]
        baseline = {str(p): (sha(p), p.stat().st_mtime_ns) for p in fixture_paths}

        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        editor_tab = opened.get("index")
        deadline = time.time() + 25
        ready = False
        st = {}
        while time.time() < deadline:
            st = state()
            if isinstance(st, dict) and st.get("ok") is True:
                ready = True
                break
            time.sleep(0.3)
        ok("V-17 editor ready", ready, st)
        if not ready:
            return 1
        vedit({"action": "new"})

        added = vedit({"action": "addclip", "path": str(red), "track": "video",
                       "in": 0.25, "duration": 2.0, "at": 0})
        main_id = added.get("id")
        ok("V-17 setup: main red clip added (in 0.25, duration 2.0)",
           added.get("ok") is True and bool(main_id), added)
        if not main_id:
            return 1
        extra_added = vedit({"action": "addclip", "path": str(extra),
                             "track": "video", "duration": 1.0, "at": 3.0})
        extra_id = extra_added.get("id")
        ok("V-17 setup: second clip added for link group",
           extra_added.get("ok") is True and bool(extra_id), extra_added)
        if not extra_id:
            return 1
        linked = vedit({"action": "link", "ids": [main_id, extra_id]})
        ok("V-17 setup: clips linked",
           linked.get("ok") is True and bool(linked.get("linkID")), linked)
        link_id = linked.get("linkID")
        wait_until(lambda: {"red.mp4", "extra.mp4"} <= {
            s.get("name") for s in (state().get("sources") or [])}, 10)

        # Apply rich editing surface to main clip.
        setclip = vedit({
            "action": "setclip", "id": main_id,
            "speed": 1.25, "volume": 0.6, "fadeIn": 0.2, "fadeOut": 0.3,
            "fit": "fill", "flipH": True, "flipV": False,
            "crop": {"left": 0.05, "top": 0.05, "right": 0.05, "bottom": 0.05},
            "blend": "screen",
            "chroma": {"enabled": True, "colorHex": "#FF00FF",
                       "similarity": 0.2, "smoothness": 0.1, "spill": 0.2},
        })
        env = vedit({"action": "envelope", "id": main_id, "points": [
            {"at": 0, "volume": 1.0}, {"at": 0.5, "volume": 0.5},
            {"at": 1, "volume": 0.9}]})
        kf1 = vedit({"action": "keyframe", "op": "add", "id": main_id,
                     "property": "opacity", "time": 0.5, "value": 1.0})
        kf2 = vedit({"action": "keyframe", "op": "add", "id": main_id,
                     "property": "scale", "time": 1.0, "value": 1.0})
        mask = vedit({"action": "mask", "op": "set", "id": main_id,
                      "shape": "rectangle",
                      "rect": {"x": 0.05, "y": 0.05, "width": 0.9, "height": 0.9},
                      "feather": 2})
        grade = vedit({"action": "color", "op": "set", "id": main_id,
                       "exposure": 0.15, "contrast": 0.05, "saturation": 0.05,
                       "warmth": 0.05, "sharpen": 0.1, "vignette": 0.1})
        lut_applied = vedit({"action": "color", "op": "lut", "id": main_id,
                             "path": str(lut)})
        fx = vedit({"action": "audiofx", "op": "preset", "id": main_id,
                    "preset": "vocal"})
        ramp = vedit({"action": "speedramp", "id": main_id, "to": 1.5})
        st = state()
        before = clip_by_id(st, main_id)
        ok("V-17 setup: speed/fade/volume/ramp/grade+LUT/envelope/keyframe/mask/FX/link",
           before is not None
           and before.get("speed") == 1.25 and before.get("speedRampTo") == 1.5
           and before.get("volume") == 0.6
           and before.get("fadeIn") == 0.2 and before.get("fadeOut") == 0.3
           and before.get("envelope") == 3
           and len(before.get("keyframes") or []) == 2
           and isinstance(before.get("color"), dict)
           and str((before.get("color") or {}).get("lut") or "").endswith(".cube")
           and isinstance(before.get("mask"), dict)
           and isinstance(before.get("audioFX"), dict)
           and before.get("linkID") == link_id
           and setclip.get("ok") and env.get("ok") and kf1.get("ok")
           and kf2.get("ok") and mask.get("ok") and grade.get("ok")
           and lut_applied.get("ok") and fx.get("ok") and ramp.get("ok"),
           (setclip, env, kf1, kf2, mask, grade, lut_applied, fx, ramp, before))
        before_can_undo = st.get("canUndo")

        # ---- preview: non-mutating, preserves/clears ----
        preview = call("POST", "/video/project/clips/replace/preview",
                       {"clip": main_id, "path": str(blue)})
        st_after_preview = state()
        ok("V-17 preview: plan metadata and required span",
           preview.get("ok") is True and preview.get("clipID") == main_id
           and url_to_path(preview.get("oldSource")) == str(red)
           and url_to_path(preview.get("newSource")) == str(blue)
           and preview.get("sourceKind") == "video"
           and abs(float(preview.get("requiredSourceSpan") or -1) - 3.0) < 0.001
           and preview.get("labelUpdated") is False, preview)
        preserved = preview.get("preserved") or []
        ok("V-17 preview: preserved/cleared lists exact",
           preview.get("cleared") == ["reversed", "deflicker"]
           and {"id", "start", "duration", "sourceStart", "speed", "speedRampTo",
                "volume", "fadeIn", "fadeOut", "volumeEnvelope", "audioFX",
                "colorGrade", "keyframes", "mask", "chromaKey", "blend", "fit",
                "flipH", "flipV", "crop", "incomingTransition", "linkID",
                "label"} <= set(preserved)
           and "reversed" not in preserved and "deflicker" not in preserved,
           preview)
        ok("V-17 preview: read-only (clip and undo unchanged)",
           same_clip(clip_by_id(st_after_preview, main_id), before)
           and st_after_preview.get("canUndo") == before_can_undo
           and len(st_after_preview.get("sources") or [])
           == len(st.get("sources") or []),
           (st_after_preview.get("canUndo"), before_can_undo))

        # ---- apply without confirm ----
        refused = call("POST", "/video/project/clips/replace/apply",
                       {"clip": main_id, "path": str(blue)})
        st_refused = state()
        ok("V-17 apply without confirm rejected confirm-required zero write",
           refused.get("ok") is False and refused.get("code") == "confirm-required"
           and refused.get("error") == "Error: confirm-required"
           and same_clip(clip_by_id(st_refused, main_id), before)
           and st_refused.get("canUndo") == before_can_undo, refused)

        # ---- apply with confirm ----
        applied = call("POST", "/video/project/clips/replace/apply",
                       {"clip": main_id, "path": str(blue), "confirm": True})
        st = state()
        after = clip_by_id(st, main_id)
        ok("V-17 apply: receipt old/new/sourceAdded/preserved/cleared/label",
           applied.get("ok") is True and applied.get("clipID") == main_id
           and url_to_path(applied.get("oldSource")) == str(red)
           and url_to_path(applied.get("newSource")) == str(blue)
           and applied.get("sourceAdded") is True
           and applied.get("labelUpdated") is False
           and applied.get("cleared") == ["reversed", "deflicker"]
           and set(applied.get("preserved") or []) == set(preserved), applied)
        edit_keys = ["id", "track", "kind", "start", "duration", "sourceStart",
                     "label", "speed", "volume", "fadeIn", "fadeOut",
                     "quarterTurns", "envelope", "keyframes", "color",
                     "deflicker", "chroma", "mask", "title", "normalizeDBFS",
                     "loudnessTarget", "ducking", "audioFX", "speedRampTo",
                     "fit", "flipH", "flipV", "crop", "blend", "still",
                     "incomingTransition", "reversed", "linkID"]
        ok("V-17 apply: all editing fields preserved on clip",
           after is not None
           and all(after.get(key) == before.get(key) for key in edit_keys),
           {key: (before.get(key), (after or {}).get(key))
            for key in edit_keys if (after or {}).get(key) != before.get(key)})
        ok("V-17 apply: source pool has red and blue (add-not-remove)",
           any(s.get("name") == "red.mp4" for s in st.get("sources") or [])
           and any(s.get("name") == "blue.mp4" for s in st.get("sources") or []),
           [s.get("name") for s in st.get("sources") or []])
        applied_frame_res, applied_rgb = frame_rgb(work / "after-blue.png")
        ok("V-17 apply: rendered frame is blue",
           applied_frame_res.get("ok") is True
           and applied_rgb[2] > applied_rgb[0] + 40
           and applied_rgb[2] > applied_rgb[1] + 20,
           (applied_rgb, applied_frame_res.get("ok"), applied_frame_res.get("error")))

        saved_blue = work / "after-blue.dtl"
        save_blue = vedit({"action": "save", "path": str(saved_blue)})
        blue_project_clip = saved_clip(saved_blue, main_id) if saved_blue.is_file() else None
        ok("V-17 apply: saved project clip sourceURL is blue and edits preserved",
           save_blue.get("ok") is True and blue_project_clip is not None
           and url_to_path(blue_project_clip.get("sourceURL")) == str(blue)
           and blue_project_clip.get("speed") == before.get("speed")
           and blue_project_clip.get("speedRampTo") == before.get("speedRampTo")
           and (blue_project_clip.get("colorGrade") or {}).get("lutPath")
           == (before.get("color") or {}).get("lut")
           and len(blue_project_clip.get("keyframes") or []) == 2
           and blue_project_clip.get("linkID") == link_id
           and blue_project_clip.get("label") == "red.mp4",
           (save_blue, blue_project_clip))
        ok("V-17 apply: saved project sources keep old red and add blue",
           str(red) in saved_source_paths(saved_blue)
           and str(blue) in saved_source_paths(saved_blue),
           saved_source_paths(saved_blue))

        # ---- one undo restores red source and all edits ----
        undo = vedit({"action": "undo"})
        st_undo = state()
        after_undo = clip_by_id(st_undo, main_id)
        undo_frame_res, undo_rgb = frame_rgb(work / "after-undo.png")
        ok("V-17 undo: one step restores clip edits and red source",
           undo.get("ok") is True and same_clip(after_undo, before)
           and undo_frame_res.get("ok") is True
           and undo_rgb[0] > undo_rgb[2] + 40
           and undo_rgb[0] > undo_rgb[1] + 20,
           (undo, same_clip(after_undo, before), undo_rgb))

        # ---- error / guard surface (all zero-write) ----
        preview_short = call("POST", "/video/project/clips/replace/preview",
                             {"clip": main_id, "path": str(short)})
        ok("V-17 short source: preview source-too-short zero write",
           preview_short.get("ok") is False
           and preview_short.get("code") == "source-too-short"
           and same_clip(clip_by_id(state(), main_id), before), preview_short)
        apply_short = call("POST", "/video/project/clips/replace/apply",
                           {"clip": main_id, "path": str(short), "confirm": True})
        ok("V-17 short source: apply rejected zero write",
           apply_short.get("ok") is False
           and apply_short.get("code") == "source-too-short"
           and same_clip(clip_by_id(state(), main_id), before), apply_short)

        same = call("POST", "/video/project/clips/replace/preview",
                    {"clip": main_id, "path": str(work) + "/./" + red.name})
        ok("V-17 same source normalized rejected same-source",
           same.get("ok") is False and same.get("code") == "same-source"
           and same_clip(clip_by_id(state(), main_id), before), same)

        missing = call("POST", "/video/project/clips/replace/preview",
                       {"clip": main_id, "path": str(work / "missing.mp4")})
        ok("V-17 missing source rejected source-missing",
           missing.get("ok") is False and missing.get("code") == "source-missing",
           missing)
        unreadable = call("POST", "/video/project/clips/replace/preview",
                          {"clip": main_id, "path": str(corrupt)})
        ok("V-17 corrupt media rejected source-unreadable",
           unreadable.get("ok") is False
           and unreadable.get("code") == "source-unreadable", unreadable)
        directory = call("POST", "/video/project/clips/replace/preview",
                         {"clip": main_id, "path": str(work)})
        ok("V-17 directory rejected source-unreadable",
           directory.get("ok") is False
           and directory.get("code") == "source-unreadable", directory)
        notmedia = call("POST", "/video/project/clips/replace/preview",
                        {"clip": main_id, "path": str(notes)})
        ok("V-17 non-media rejected not-media",
           notmedia.get("ok") is False and notmedia.get("code") == "not-media",
           notmedia)
        kind_mismatch = call("POST", "/video/project/clips/replace/preview",
                             {"clip": main_id, "path": str(tone)})
        ok("V-17 audio-only into video track rejected kind-mismatch",
           kind_mismatch.get("ok") is False
           and kind_mismatch.get("code") == "kind-mismatch", kind_mismatch)
        unknown_clip = call("POST", "/video/project/clips/replace/preview",
                            {"clip": str(uuid.uuid4()), "path": str(blue)})
        ok("V-17 unknown clip rejected clip-not-found",
           unknown_clip.get("ok") is False
           and unknown_clip.get("code") == "clip-not-found", unknown_clip)
        invalid = call("POST", "/video/project/clips/replace/preview",
                       {"clip": main_id})
        ok("V-17 missing path rejected invalid-input",
           invalid.get("ok") is False and invalid.get("code") == "invalid-input",
           invalid)
        no_session = call("POST", "/video/project/clips/replace/preview",
                          {"clip": main_id, "path": str(blue),
                           "session": str(uuid.uuid4())})
        ok("V-17 explicit unknown session rejected no-session",
           no_session.get("ok") is False and no_session.get("code") == "no-session",
           no_session)

        text_added = vedit({"action": "addtext", "text": "caption", "at": 0,
                            "duration": 1.0})
        st_text = state()
        text_clip = next((c for c in st_text.get("clips") or []
                          if c.get("kind") == "text"), None)
        text_id = text_clip.get("id") if text_clip else None
        text_replace = call("POST", "/video/project/clips/replace/preview",
                            {"clip": text_id, "path": str(blue)}) if text_id else {}
        ok("V-17 text clip rejected unsupported-clip",
           text_added.get("ok") is True and bool(text_id)
           and text_replace.get("ok") is False
           and text_replace.get("code") == "unsupported-clip", (text_added, text_replace))
        if text_id:
            vedit({"action": "delete", "ids": [text_id]})

        # ---- updateLabel optional ----
        label_preview = call("POST", "/video/project/clips/replace/preview",
                             {"clip": main_id, "path": str(blue),
                              "updateLabel": True})
        ok("V-17 updateLabel preview flags labelUpdated and omits label from preserved",
           label_preview.get("ok") is True
           and label_preview.get("labelUpdated") is True
           and "label" not in (label_preview.get("preserved") or []),
           label_preview)
        label_apply = call("POST", "/video/project/clips/replace/apply",
                           {"clip": main_id, "path": str(blue),
                            "updateLabel": True, "confirm": True})
        st_label = state()
        labeled_clip = clip_by_id(st_label, main_id)
        ok("V-17 updateLabel apply sets label to filename without extension",
           label_apply.get("ok") is True and label_apply.get("labelUpdated") is True
           and (labeled_clip or {}).get("label") == "blue", (label_apply, labeled_clip))
        vedit({"action": "undo"})
        ok("V-17 updateLabel undo restores original label",
           (clip_by_id(state(), main_id) or {}).get("label") == "red.mp4")

        # ---- audio clip: audio-only and video-with-audio accepted ----
        audio_added = vedit({"action": "addclip", "path": str(tone),
                             "track": "audio"})
        audio_id = audio_added.get("id")
        ok("V-17 setup: audio clip added",
           audio_added.get("ok") is True and bool(audio_id), audio_added)
        if audio_id:
            wait_until(lambda: any(s.get("name") == "tone.m4a"
                                   for s in (state().get("sources") or [])), 10)
            vedit({"action": "setclip", "id": audio_id, "volume": 0.7, "fadeIn": 0.1})
            audio_before = clip_by_id(state(), audio_id)
            audio_preview = call("POST", "/video/project/clips/replace/preview",
                                 {"clip": audio_id, "path": str(tone2)})
            ok("V-17 audio clip accepts audio-only source",
               audio_preview.get("ok") is True
               and audio_preview.get("sourceKind") == "audio"
               and "sourceStart" in (audio_preview.get("preserved") or []),
               audio_preview)
            audio_apply = call("POST", "/video/project/clips/replace/apply",
                               {"clip": audio_id, "path": str(tone2),
                                "confirm": True})
            audio_after = clip_by_id(state(), audio_id)
            ok("V-17 audio clip replace preserves volume/fades and adds source",
               audio_apply.get("ok") is True
               and (audio_after or {}).get("volume") == audio_before.get("volume")
               and (audio_after or {}).get("fadeIn") == audio_before.get("fadeIn")
               and (audio_after or {}).get("duration") == audio_before.get("duration"),
               (audio_apply, audio_before, audio_after))
            av_preview = call("POST", "/video/project/clips/replace/preview",
                              {"clip": audio_id, "path": str(blue_av)})
            ok("V-17 audio clip accepts video with audio",
               av_preview.get("ok") is True
               and av_preview.get("sourceKind") == "video", av_preview)
            vedit({"action": "undo"})
            ok("V-17 audio clip undo restores previous source state",
               clip_by_id(state(), audio_id) == audio_before)

        # ---- image replaces video clip (video → still) ----
        image_preview = call("POST", "/video/project/clips/replace/preview",
                             {"clip": main_id, "path": str(image)})
        ok("V-17 video→still preview sourceKind image, no duration rejection",
           image_preview.get("ok") is True
           and image_preview.get("sourceKind") == "image"
           and image_preview.get("cleared") == ["reversed", "deflicker"]
           and "sourceStart" not in (image_preview.get("preserved") or []),
           image_preview)
        image_apply = call("POST", "/video/project/clips/replace/apply",
                           {"clip": main_id, "path": str(image), "confirm": True})
        st_image = state()
        image_clip = clip_by_id(st_image, main_id)
        image_frame_res, image_rgb = frame_rgb(work / "after-image.png")
        ok("V-17 video→still apply: still true, sourceStart 0, effects/timing kept",
           image_apply.get("ok") is True and (image_clip or {}).get("still") is True
           and (image_clip or {}).get("sourceStart") == 0
           and (image_clip or {}).get("duration") == before.get("duration")
           and (image_clip or {}).get("speed") == before.get("speed")
           and (image_clip or {}).get("mask") == before.get("mask")
           and (image_clip or {}).get("keyframes") == before.get("keyframes")
           and (image_clip or {}).get("color") == before.get("color")
           and image_frame_res.get("ok") is True
           and image_rgb[1] > image_rgb[0] + 30 and image_rgb[1] > image_rgb[2] + 30,
           (image_apply, image_clip, image_rgb))
        vedit({"action": "undo"})
        ok("V-17 video→still undo restores red video clip",
           same_clip(clip_by_id(state(), main_id), before))

        # ---- final apply + save/load + project pack retain replacement ----
        final_apply = call("POST", "/video/project/clips/replace/apply",
                           {"clip": main_id, "path": str(blue), "confirm": True})
        final_save = work / "final-replaced.dtl"
        save_res = vedit({"action": "save", "path": str(final_save)})
        ok("V-17 save replaced project: blue source in .dtl",
           final_apply.get("ok") is True and save_res.get("ok") is True
           and url_to_path((saved_clip(final_save, main_id) or {}).get("sourceURL"))
           == str(blue), (final_apply, save_res))
        vedit({"action": "new"})
        load_res = vedit({"action": "load", "path": str(final_save)})
        loaded_clip = clip_by_id(state(), main_id)
        load_frame_res, load_rgb = frame_rgb(work / "after-load.png")
        ok("V-17 load project: replacement source/effects/color persisted",
           load_res.get("ok") is True and loaded_clip is not None
           and loaded_clip.get("speed") == before.get("speed")
           and loaded_clip.get("speedRampTo") == before.get("speedRampTo")
           and loaded_clip.get("keyframes") == before.get("keyframes")
           and loaded_clip.get("mask") == before.get("mask")
           and loaded_clip.get("color") == before.get("color")
           and load_frame_res.get("ok") is True
           and load_rgb[2] > load_rgb[0] + 40,
           (load_rgb, load_res, {k: (before.get(k), (loaded_clip or {}).get(k))
            for k in ("speed", "speedRampTo", "keyframes", "mask", "color")
            if (loaded_clip or {}).get(k) != before.get(k)}))

        pack = work / "replaced.dtlpack"
        packed = call("POST", "/video/project/pack", {"output": str(pack)})
        ok("V-17 project pack: collects replaced media/LUT",
           packed.get("ok") is True and (pack / "manifest.json").is_file()
           and (pack / "project.dtl").is_file()
           and (pack / "files").is_dir(), packed)
        if pack.is_dir():
            manifest = json.loads((pack / "manifest.json").read_text())
            packed_paths = {url_to_path(f.get("originalPath"))
                            for f in manifest.get("files") or []}
            ok("V-17 project pack: manifest includes blue source + LUT",
               str(blue) in packed_paths
               and any(str(p).endswith(".cube") for p in packed_paths),
               sorted(packed_paths))
            verified = call("POST", "/video/project/pack/verify",
                            {"directory": str(pack)})
            ok("V-17 project pack verify ok",
               verified.get("ok") is True and verified.get("errorCount") == 0,
               verified)
            opened_pack = call("POST", "/video/project/pack/open",
                               {"directory": str(pack)})
            pack_clip = clip_by_id(state(), main_id)
            pack_frame_res, pack_rgb = frame_rgb(work / "after-pack.png")
            ok("V-17 project pack open: source remapped to pack and frame blue",
               opened_pack.get("ok") is True and pack_clip is not None
               and str(((pack_clip or {}).get("color") or {}).get("lut") or "")
               .startswith(str(pack / "files") + "/")
               and pack_frame_res.get("ok") is True
               and pack_rgb[2] > pack_rgb[0] + 40,
               (pack_rgb, opened_pack, str(((pack_clip or {}).get("color") or {}).get("lut") or "")))

        snap = call("GET", "/panel/snapshot?name=videoclipreplace")
        snap_path = pathlib.Path(snap.get("path") or "")
        snap_blob = snap_path.read_bytes() if snap_path.is_file() else b""
        ok("V-17 snapshot videoclipreplace PNG",
           snap_blob.startswith(b"\x89PNG\r\n\x1a\n") and len(snap_blob) > 1000,
           snap)

        # ---- sources never modified ----
        changed = []
        for path_text, (digest, mtime_ns) in baseline.items():
            p = pathlib.Path(path_text)
            if (not p.is_file() or sha(p) != digest
                    or p.stat().st_mtime_ns != mtime_ns):
                changed.append(path_text)
        ok("V-17 source fixtures untouched (hash + mtime)", not changed, changed)
        return finish()
    finally:
        try:
            if editor_tab is not None:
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
