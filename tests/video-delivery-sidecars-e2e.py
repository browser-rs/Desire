#!/usr/bin/env python3
"""渠道交付伴随文件 E2E（v0.9.36 V-08）。

覆盖：channelExport 导出字幕（srt/vtt/ass 校验）与章节 sidecar 到 sidecars/，
manifest sidecars 字段/哈希/计数/字节数与回读；无字幕/无标记时 skipped 不阻断；
非法格式/轨道拒绝；源工程不变；videochannelexport 快照。
用法：python3 tests/video-delivery-sidecars-e2e.py（run-targeted video-delivery-sidecars）
前置：封闭实例 + ffmpeg/ffprobe。不占前台、不联网。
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
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=300):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def vedit(body, timeout=300):
    return call("POST", "/video/edit", body, timeout=timeout)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v08-sidecars-"))
    source = work / "src.mp4"
    out_dir = work / "out"
    out_dir2 = work / "out-skip"
    out_dir.mkdir()
    out_dir2.mkdir()
    editor_tab = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast",
            "-c:a", "aac", "-shortest", str(source),
        ], capture_output=True, text=True, timeout=120)
        ok("生成 2s 测试源", source.is_file(), made.stderr[-200:])
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        editor_tab = opened.get("index")
        deadline = time.time() + 25
        state = {}
        while time.time() < deadline:
            state = vedit({"action": "state"}, timeout=60)
            if state.get("ok") is True:
                break
            time.sleep(.3)
        ok("VideoPro 编辑器就绪", state.get("ok") is True, state)

        vedit({"action": "new"})
        vedit({"action": "addclip", "path": str(source), "track": "video", "duration": 2})
        vedit({"action": "addclip", "path": str(source), "track": "audio", "duration": 2})
        srt = work / "zh.srt"
        srt.write_text("1\n00:00:00,000 --> 00:00:01,000\n你好，世界。\n\n"
                       "2\n00:00:01,000 --> 00:00:01,900\n第二段。\n", encoding="utf-8")
        added = vedit({"action": "addsubtitles", "path": str(srt)})
        ok("字幕导入时间线", added.get("added") == 2, added)
        m1 = vedit({"action": "marker", "op": "add", "at": 0.5, "name": "Intro"})
        m2 = vedit({"action": "marker", "op": "add", "at": 1.5, "name": "Outro"})
        ok("添加两个章节标记", m1.get("ok") is True and m2.get("ok") is True, (m1, m2))
        before = vedit({"action": "state"})
        before_markers = before.get("markers") or []

        invalid_fmt = vedit({"action": "channelExport", "directory": str(out_dir),
                             "channels": ["x"], "covers": False,
                             "subtitles": {"format": "docx", "tracks": "all"}})
        invalid_tracks = vedit({"action": "channelExport", "directory": str(out_dir),
                                "channels": ["x"], "covers": False,
                                "subtitles": {"format": "srt", "tracks": "first"}})
        ok("非法字幕格式/轨道拒绝且不写 manifest",
           invalid_fmt.get("code") == "invalid-subtitle-option"
           and invalid_tracks.get("code") == "invalid-subtitle-option"
           and not any(out_dir.rglob("manifest.json")), (invalid_fmt, invalid_tracks))

        res = vedit({
            "action": "channelExport", "directory": str(out_dir),
            "channels": ["x"], "covers": False,
            "subtitles": {"format": "vtt", "tracks": "all"},
            "chapters": True,
        }, timeout=300)
        manifest_path = pathlib.Path(res.get("manifestPath") or "")
        ok("渠道导出含伴随文件成功：ok/status=done、manifest 存在",
           res.get("ok") is True and res.get("status") == "done"
           and manifest_path.is_file(), res)
        if not manifest_path.is_file():
            return 1
        manifest = json.loads(manifest_path.read_text())
        folder = pathlib.Path(res.get("folderPath") or manifest_path.parent)
        sides = {s.get("kind"): s for s in manifest.get("sidecars") or []}
        sub = sides.get("subtitles") or {}
        chap = sides.get("chapters") or {}
        sub_path = folder / (sub.get("file") or "")
        chap_path = folder / (chap.get("file") or "")
        ok("manifest sidecars 记录字幕/章节 done、文件/计数/哈希/字节数",
           len(sides) == 2
           and sub.get("status") == "done" and sub.get("cueCount") == 2
           and sub.get("file") == "sidecars/subtitles.vtt"
           and sub_path.is_file() and sub.get("sha256") == sha256(sub_path)
           and sub.get("byteCount") == sub_path.stat().st_size
           and chap.get("status") == "done" and chap.get("markerCount") == 2
           and chap.get("file") == "sidecars/chapters.txt"
           and chap_path.is_file() and chap.get("sha256") == sha256(chap_path)
           and chap.get("byteCount") == chap_path.stat().st_size,
           manifest.get("sidecars"))
        vtt_text = sub_path.read_text(encoding="utf-8") if sub_path.is_file() else ""
        chap_text = chap_path.read_text(encoding="utf-8") if chap_path.is_file() else ""
        ok("伴随文件内容可回读（WebVTT cue + MM:SS 章节行）",
           vtt_text.startswith("WEBVTT") and "你好，世界。" in vtt_text
           and "第二段。" in vtt_text
           and "0:01 Intro" in chap_text and "0:02 Outro" in chap_text,
           (vtt_text[:120], chap_text))
        manifest_bridge = res.get("sidecars") or (res.get("manifest") or {}).get("sidecars") or []
        ok("导出响应摘要包含 sidecars（不全量泄露哈希）",
           len(manifest_bridge) == 2
           and all(len(s.get("sha256") or "") == 12 for s in manifest_bridge),
           manifest_bridge)

        after = vedit({"action": "state"})
        ok("源工程不变（字幕/标记/片段仍在）",
           len(after.get("markers") or []) == len(before_markers)
           and len([c for c in after.get("clips") or [] if c.get("kind") == "video"]) == 1,
           after.get("markers"))

        # 新工程无字幕/无标记：sidecar skipped 不阻断 done
        vedit({"action": "new"})
        vedit({"action": "addclip", "path": str(source), "track": "video", "duration": 2})
        res2 = vedit({
            "action": "channelExport", "directory": str(out_dir2),
            "channels": ["x"], "covers": False,
            "subtitles": True, "chapters": True,
        }, timeout=300)
        m2p = pathlib.Path(res2.get("manifestPath") or "")
        m2 = json.loads(m2p.read_text()) if m2p.is_file() else {}
        s2 = {s.get("kind"): s for s in m2.get("sidecars") or []}
        ok("无字幕/无标记 → sidecar skipped + errorCode，整体仍 done",
           res2.get("ok") is True and res2.get("status") == "done"
           and s2.get("subtitles", {}).get("status") == "skipped"
           and s2.get("subtitles", {}).get("errorCode") == "no-subtitles"
           and s2.get("chapters", {}).get("status") == "skipped"
           and s2.get("chapters", {}).get("errorCode") == "no-markers"
           and m2.get("status") == "done", m2.get("sidecars"))

        snap = call("GET", "/panel/snapshot?name=videochannelexport")
        ok("videochannelexport 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            vedit({"action": "new"}, timeout=60)
        except Exception:
            pass
        try:
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                url = (st.get("tabs") or [])[i].get("url") or ""
                if url.startswith("desire://tools/videoEditor"):
                    call("POST", "/close-tab", {"index": i})
                    break
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
