#!/usr/bin/env python3
r"""VideoPro 透明画布 + ProRes 4444 (Alpha) 导出 E2E（v0.9.27 ⑤-1）。

透明 PNG（中心不透红块 + 四周透明）→ 新工程 addimage → canvas background=transparent →
exportpreset 内置/保存/应用 ProRes 4444 → 导出 .mov：ffprobe pix_fmt 带 alpha、抽取帧
角落 alpha=0、中心 alpha=255 且红色；非透明画布同预设 alpha 全 255；透明画布 + H.264
按黑底合成；非法背景/非法 codec 被拒；离屏快照；video-pro-actions 静态闸门。

用法：python3 tests/video-alpha-export-e2e.py（bash tests/run-targeted.sh video-alpha-export）
前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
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
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=240):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def vedit(body, timeout=240):
    return call("POST", "/video/edit", body, timeout=timeout)


def png_chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def make_transparent_png(path, width=640, height=360):
    """RGBA PNG：透明底 + 中心 220..420 × 120..240 不透明纯红。"""
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            if 220 <= x < 420 and 120 <= y < 240:
                row += bytes((255, 0, 0, 255))
            else:
                row += bytes((0, 0, 0, 0))
        rows.append(bytes(row))
    raw = (b"\x89PNG\r\n\x1a\n"
           + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
           + png_chunk(b"IDAT", zlib.compress(b"".join(rows)))
           + png_chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(raw)


def probe_stream(path):
    out = subprocess.run([FFPROBE, "-v", "error", "-select_streams", "v:0",
                          "-show_entries", "stream=codec_name,pix_fmt,width,height",
                          "-of", "json", str(path)],
                         capture_output=True, text=True, timeout=30)
    try:
        streams = json.loads(out.stdout or "{}").get("streams") or []
        return streams[0] if streams else {}
    except Exception:
        return {}


def alpha_px(path, x, y):
    out = subprocess.run([FFMPEG, "-hide_banner", "-loglevel", "error", "-i", str(path),
                          "-frames:v", "1", "-vf", f"alphaextract,crop=2:2:{x}:{y}",
                          "-f", "rawvideo", "-pix_fmt", "gray", "-"],
                         capture_output=True, timeout=30)
    return out.stdout[0] if out.stdout else None


def rgb_px(path, x, y):
    out = subprocess.run([FFMPEG, "-hide_banner", "-loglevel", "error", "-i", str(path),
                          "-frames:v", "1", "-vf", f"crop=2:2:{x}:{y}",
                          "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, timeout=30)
    return tuple(out.stdout[:3]) if len(out.stdout) >= 3 else None


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-video-alpha-"))
    still = folder / "transparent.png"
    alpha_mov = folder / "alpha.mov"
    opaque_mov = folder / "opaque.mov"
    h264_mp4 = folder / "flat.mp4"
    tab_index = None
    preset_name = "Alpha E2E"
    preset_id = None
    try:
        make_transparent_png(still)
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        deadline = time.time() + 25
        ready = False
        state = {}
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 就绪且命令面含 exportpreset",
           ready and "exportpreset" in (state.get("capabilities") or []),
           state.get("capabilities"))
        if not ready:
            return 1

        vedit({"action": "new"})
        added = vedit({"action": "addimage", "path": str(still), "duration": 0.5})
        canvas = vedit({"action": "canvas", "op": "set", "width": 640, "height": 360,
                        "frameRate": 24, "background": "transparent"})
        cdict = canvas.get("canvas") or {}
        state = vedit({"action": "state"})
        sc = state.get("canvas") or {}
        ok("透明 PNG 图片片段 + canvas transparent 回执/状态",
           added.get("ok") is True and canvas.get("ok") is True
           and cdict.get("background") == "transparent"
           and cdict.get("transparent") is True
           and sc.get("background") == "transparent" and sc.get("transparent") is True,
           (added, canvas, sc))

        listed = vedit({"action": "exportpreset", "op": "list"})
        presets = listed.get("presets") or []
        builtin = next((p for p in presets if p.get("name") == "ProRes 4444 (Alpha)"), None)
        ok("exportpreset list 含内置 ProRes 4444 (Alpha)（codec=prores4444）",
           listed.get("ok") is True and builtin is not None
           and builtin.get("codec") == "prores4444" and builtin.get("height") == 0,
           builtin)

        saved = vedit({"action": "exportpreset", "op": "save", "name": preset_name,
                       "codec": "prores4444", "height": 1080, "videoBitrateKbps": 5000})
        preset_id = saved.get("id")
        listed2 = vedit({"action": "exportpreset", "op": "list"})
        custom = next((p for p in listed2.get("presets") or []
                       if p.get("name") == preset_name), None)
        ok("exportpreset save prores4444（码率钳 0）",
           saved.get("ok") is True and custom is not None
           and custom.get("codec") == "prores4444"
           and custom.get("videoBitrateKbps") == 0,
           (saved, custom))
        applied = vedit({"action": "exportpreset", "op": "apply", "name": preset_name})
        ok("exportpreset apply 成功", applied.get("ok") is True, applied)

        bad_codec = vedit({"action": "exportpreset", "op": "save", "name": "Bad",
                           "codec": "av1"})
        bad_bg = vedit({"action": "canvas", "op": "set", "background": "not-a-color"})
        still_transparent = (vedit({"action": "state"}).get("canvas") or {})
        ok("非法 codec / 非法背景被拒且画布不变",
           bool(bad_codec.get("error")) and bool(bad_bg.get("error"))
           and still_transparent.get("background") == "transparent",
           (bad_codec, bad_bg, still_transparent))

        exported = vedit({"action": "export", "path": str(alpha_mov),
                          "preset": preset_name}, timeout=240)
        out_path = pathlib.Path(exported.get("path") or "")
        stream = probe_stream(out_path) if out_path.is_file() else {}
        pixel_format = str(stream.get("pix_fmt") or "")
        ok("透明画布 + ProRes 4444 导出 .mov，pix_fmt 含 alpha",
           exported.get("ok") is True and out_path.is_file()
           and out_path.suffix == ".mov" and exported.get("preset") == preset_name
           and stream.get("codec_name") == "prores"
           and ("a" in pixel_format.lower() and not pixel_format.startswith("yuv420"))
           and stream.get("width") == 640 and stream.get("height") == 360,
           (exported, stream))
        corner_a = alpha_px(out_path, 10, 10) if out_path.is_file() else None
        center_a = alpha_px(out_path, 320, 180) if out_path.is_file() else None
        center_rgb = rgb_px(out_path, 320, 180) if out_path.is_file() else None
        ok("透明导出抽帧：角落 alpha=0，中心 alpha=255 且为红色",
           corner_a == 0 and center_a == 255
           and center_rgb is not None and center_rgb[0] > 180
           and center_rgb[1] < 80 and center_rgb[2] < 80,
           (corner_a, center_a, center_rgb))

        vedit({"action": "canvas", "op": "set", "background": "#00FF00"})
        opaque = vedit({"action": "export", "path": str(opaque_mov),
                        "preset": preset_name}, timeout=240)
        opaque_path = pathlib.Path(opaque.get("path") or "")
        op_corner_a = alpha_px(opaque_path, 10, 10) if opaque_path.is_file() else None
        op_center_a = alpha_px(opaque_path, 320, 180) if opaque_path.is_file() else None
        op_corner_rgb = rgb_px(opaque_path, 10, 10) if opaque_path.is_file() else None
        ok("非透明画布（绿底）同预设：角落/中心 alpha 全 255 且角落绿色",
           opaque.get("ok") is True and op_corner_a == 255 and op_center_a == 255
           and op_corner_rgb is not None and op_corner_rgb[1] > 150
           and op_corner_rgb[0] < 90 and op_corner_rgb[2] < 90,
           (opaque, op_corner_a, op_center_a, op_corner_rgb))

        vedit({"action": "canvas", "op": "set", "background": "transparent"})
        flat = vedit({"action": "export", "path": str(h264_mp4),
                      "preset": "H.264 1080p"}, timeout=240)
        flat_path = pathlib.Path(flat.get("path") or "")
        flat_stream = probe_stream(flat_path) if flat_path.is_file() else {}
        flat_corner = rgb_px(flat_path, 10, 10) if flat_path.is_file() else None
        flat_center = rgb_px(flat_path, 320, 180) if flat_path.is_file() else None
        ok("透明画布 + H.264 仍可导出，透明区域按黑底合成",
           flat.get("ok") is True and flat_path.is_file() and flat_path.suffix == ".mp4"
           and flat_stream.get("codec_name") == "h264"
           and flat_stream.get("pix_fmt") == "yuv420p"
           and flat_corner is not None and sum(flat_corner) < 45
           and flat_center is not None and flat_center[0] > 170
           and flat_center[1] < 90 and flat_center[2] < 90,
           (flat, flat_stream, flat_corner, flat_center))

        shot = call("GET", "/panel/snapshot?name=videoanimation", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("VideoPro 离屏快照仍可拍",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))

        static = subprocess.run([sys.executable, str(ROOT / "tests" / "video-pro-actions.py")],
                                capture_output=True, text=True, timeout=60)
        ok("video-pro-actions 静态闸门通过（工具/桥描述同步）",
           static.returncode == 0, (static.stdout + static.stderr)[-240:])
    finally:
        if preset_id:
            try:
                vedit({"action": "exportpreset", "op": "delete", "id": preset_id})
            except Exception:
                pass
        try:
            vedit({"action": "exportpreset", "op": "apply", "name": "H.264 1080p"})
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)
        if tab_index is not None:
            try:
                call("POST", "/close-tab", {"index": tab_index})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\n透明画布 + ProRes 4444 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
