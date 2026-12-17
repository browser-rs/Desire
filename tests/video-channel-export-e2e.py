#!/usr/bin/env python3
"""渠道多画幅导出包与封面帧 E2E（v0.9.35 V-07）。

覆盖：横屏/竖屏画布、height 短边缩放、封面帧 15/50/85 或指定时间、ffprobe
回读尺寸/时长/编码、manifest 哈希/字节数/状态/.bak、无效渠道/重复渠道/空
时间线错误、源工程不变、videochannelexport 快照。
用法：python3 tests/video-channel-export-e2e.py（run-targeted video-channel-export）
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
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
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


def probe(path):
    out = subprocess.run([FFPROBE, "-v", "error", "-print_format", "json",
                          "-show_streams", "-show_format", str(path)],
                         capture_output=True, text=True, timeout=60).stdout
    data = json.loads(out) if out else {}
    video = next((s for s in data.get("streams") or [] if s.get("codec_type") == "video"), {})
    return {
        "width": int(video.get("width") or 0),
        "height": int(video.get("height") or 0),
        "codec": video.get("codec_name") or "",
        "duration": float((data.get("format") or {}).get("duration") or 0),
    }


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
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-channel-export-"))
    source = work / "src.mp4"
    out_dir = work / "out"
    out_dir.mkdir()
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
        empty = vedit({"action": "channelExport", "directory": str(out_dir), "channels": ["x"]})
        ok("空时间线 → empty-timeline", empty.get("ok") is False
           and empty.get("code") == "empty-timeline", empty)
        add_v = vedit({"action": "addclip", "path": str(source), "track": "video", "duration": 2})
        add_a = vedit({"action": "addclip", "path": str(source), "track": "audio", "duration": 2})
        ok("加入视频与音频片段", add_v.get("ok") is True and add_a.get("ok") is True, (add_v, add_a))
        before_state = vedit({"action": "state"})

        invalid_dir = vedit({"action": "channelExport", "directory": "", "channels": ["x"]})
        ok("缺少输出目录 → invalid-input",
           invalid_dir.get("ok") is False and invalid_dir.get("code") == "invalid-input", invalid_dir)
        invalid_ch = vedit({"action": "channelExport", "directory": str(out_dir), "channels": ["nope"]})
        ok("未知渠道 → invalid-channel",
           invalid_ch.get("ok") is False and invalid_ch.get("code") == "invalid-channel", invalid_ch)
        dup_ch = vedit({"action": "channelExport", "directory": str(out_dir),
                        "channels": ["x", "X"]})
        ok("重复渠道 → duplicate-channel",
           dup_ch.get("ok") is False and dup_ch.get("code") == "duplicate-channel", dup_ch)

        res = vedit({
            "action": "channelExport", "directory": str(out_dir),
            "channels": ["x", "xiaohongshu"], "covers": True,
            "times": [0.5, 1.5], "height": 360, "preset": "H.264 1080p",
        }, timeout=300)
        manifest_path = pathlib.Path(res.get("manifestPath") or "")
        ok("渠道导出完成：ok=true、status=done、manifest/manifestPath 存在",
           res.get("ok") is True and res.get("status") == "done"
           and manifest_path.is_file(), res)
        if not manifest_path.is_file():
            return 1
        manifest = json.loads(manifest_path.read_text())
        records = {r.get("channelSlug"): r for r in manifest.get("records") or []}
        folder = pathlib.Path(res.get("folderPath") or manifest_path.parent)
        ok("manifest schema/project/预设/状态字段",
           manifest.get("schema") == "video-channel-export/1"
           and manifest.get("projectFingerprint")
           and manifest.get("presetName") == "H.264 1080p"
           and manifest.get("status") == "done"
           and manifest.get("estimatedOutputs") == 6
           and len(records) == 2, manifest)
        ok("manifest 写入后保留 .bak 备份",
           manifest_path.with_suffix(".json.bak").is_file(), str(manifest_path))

        for slug, w, h in [("x", 640, 360), ("xiaohongshu", 360, 640)]:
            rec = records.get(slug) or {}
            video = folder / (rec.get("file") or "")
            info = probe(video) if video.is_file() else {}
            ok(f"{slug}：画幅 {w}×{h}、时长≈2s、H.264、sha256/byteCount 一致",
               rec.get("status") == "done"
               and rec.get("width") == w and rec.get("height") == h
               and abs(float(rec.get("duration") or 0) - 2.0) < 0.1
               and video.is_file() and info.get("width") == w and info.get("height") == h
               and abs(info.get("duration", 0) - 2.0) < 0.15
               and info.get("codec") in ("h264", "hevc")
               and rec.get("sha256") == sha256(video)
               and rec.get("byteCount") == video.stat().st_size,
               (rec, info, sha256(video) if video.is_file() else ""))
            covers = rec.get("coverFiles") or []
            cover_ok = len(covers) == 2
            for cover in covers:
                cpath = folder / (cover.get("path") or "")
                if not (cpath.is_file() and cpath.suffix == ".png"
                        and cpath.stat().st_size > 100
                        and cover.get("sha256") == sha256(cpath)
                        and 0 < float(cover.get("time") or 0) < 2.0):
                    cover_ok = False
            ok(f"{slug}：封面帧 2 张落盘且哈希/时间一致", cover_ok, covers)

        after_state = vedit({"action": "state"})
        ok("源工程不变（仍 1 视频 + 1 音频片段、画布/标题未改）",
           len([c for c in after_state.get("clips") or [] if c.get("kind") == "video"]) == 1
           and len([c for c in after_state.get("clips") or [] if c.get("kind") == "audio"]) == 1
           and after_state.get("canvas") == before_state.get("canvas"), after_state.get("canvas"))
        response_text = json.dumps(res)
        ok("响应仅摘要（不含视频/封面二进制内容）",
           len(response_text) < 20000 and "testsrc" not in response_text
           and "base64" not in response_text)

        snap = call("GET", "/panel/snapshot?name=videochannelexport")
        ok("videochannelexport 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
    finally:
        try:
            vedit({"action": "new"}, timeout=60)
        except Exception:
            pass
        try:
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                url = (st.get("tabs") or [])[i].get("url") or ""
                if "videoEditor" in url:
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
