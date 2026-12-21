#!/usr/bin/env python3
"""I-18 单图导出水印与预览 E2E（v0.9.47）。

PNG 文档 → 无水印/文本水印 PNG 导出（像素探针：水印区变化、角落不变、尺寸不变）→
JPEG 导出 → 空文本/坏图/PSD/ORA 错误码且零写文件 → 源文件不变 →
快照 imageexportwatermark。不占前台/不联网。
"""
import hashlib
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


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


def make_png(path, width, height, pixel):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    row = bytes([0]) + bytes(list(pixel) * width)
    raw = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(row * height))
           + chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(raw)


def decode_png(path):
    data = pathlib.Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not png")
    pos = 8
    idat = bytearray()
    width = height = depth = color = interlace = 0
    while pos + 8 <= len(data):
        length, tag = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if tag == b"IHDR":
            width, height, depth, color, _, _, interlace = struct.unpack(">IIBBBBB", body)
        elif tag == b"IDAT":
            idat += body
        elif tag == b"IEND":
            break
    if depth != 8 or interlace != 0 or color not in (0, 2, 4, 6):
        raise ValueError(f"unsupported png depth={depth} color={color} interlace={interlace}")
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[color]
    bpp = channels
    stride = width * bpp
    raw = zlib.decompress(bytes(idat))
    rows = []
    prev = bytearray(stride)
    offset = 0
    for _ in range(height):
        ftype = raw[offset]
        offset += 1
        cur = bytearray(raw[offset:offset + stride])
        offset += stride
        for i in range(stride):
            left = cur[i - bpp] if i >= bpp else 0
            up = prev[i]
            upleft = prev[i - bpp] if i >= bpp else 0
            if ftype == 1:
                cur[i] = (cur[i] + left) & 0xFF
            elif ftype == 2:
                cur[i] = (cur[i] + up) & 0xFF
            elif ftype == 3:
                cur[i] = (cur[i] + ((left + up) >> 1)) & 0xFF
            elif ftype == 4:
                p = left + up - upleft
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - upleft)
                pred = left if pa <= pb and pa <= pc else (up if pb <= pc else upleft)
                cur[i] = (cur[i] + pred) & 0xFF
        rows.append(bytes(cur))
        prev = cur
    return width, height, channels, rows


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="image-watermark-e2e-"))
    src = folder / "source.png"
    base_png = folder / "base.png"
    wm_png = folder / "wm.png"
    wm_jpg = folder / "wm.jpg"
    bad_png = folder / "bad.png"
    psd_out = folder / "wm.psd"
    ora_out = folder / "wm.ora"
    try:
        make_png(src, 64, 48, (40, 80, 160, 255))
        original_hash = sha(src)
        call("POST", "/open-file", {"path": str(src)})
        sid = None
        end = time.time() + 15
        while time.time() < end and not sid:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if pathlib.Path(entry.get("file") or "").resolve() == src.resolve():
                    sid = entry.get("id")
                    break
            time.sleep(0.25)
        ok("I-18 打开图片会话", bool(sid), sid)
        if not sid:
            return 1
        edit = lambda **body: call("POST", "/image/edit", {"session": sid, **body})
        plain = edit(action="export", path=str(base_png), format="png")
        ok("I-18 无 watermark 导出回归", plain.get("ok") is True and base_png.is_file()
           and plain.get("watermarkApplied") is None, plain)
        wm_params = {"kind": "text", "text": "WWWW", "position": 8, "opacity": 1.0,
                     "scale": 0.15, "rotation": 0, "tile": False, "tileSpacing": 0.25,
                     "colorHex": "#FFFFFF"}
        wm = edit(action="export", path=str(wm_png), format="png", watermark=wm_params)
        ok("I-18 PNG 水印导出", wm.get("ok") is True and wm.get("watermarkApplied") is True
           and wm_png.is_file(), wm)
        if wm_png.is_file() and base_png.is_file():
            bw, bh, bc, brows = decode_png(base_png)
            ww, wh, wc, wrows = decode_png(wm_png)
            changed = total = 0
            for y in range(min(bh, wh)):
                for x in range(min(bw, ww)):
                    total += 1
                    if brows[y][x * bc:x * bc + 3] != wrows[y][x * wc:x * wc + 3]:
                        changed += 1
            corner_same = brows[0][0:3] == wrows[0][0:3]
            ok("I-18 像素探针：水印变化+尺寸不变+角落不变",
               (bw, bh) == (ww, wh) == (64, 48) and changed > 0 and corner_same,
               {"changed": changed, "total": total, "corner": corner_same})
        jpg = edit(action="export", path=str(wm_jpg), format="jpg", watermark=wm_params)
        ok("I-18 JPEG 水印导出", jpg.get("ok") is True and jpg.get("watermarkApplied") is True
           and wm_jpg.is_file(), jpg)
        empty = edit(action="export", path=str(bad_png), format="png",
                     watermark={**wm_params, "text": "   "})
        ok("I-18 空文本拒绝", empty.get("code") == "watermark-empty-text"
           and empty.get("ok") is not True and not bad_png.exists(), empty)
        missing_wm = edit(action="export", path=str(bad_png), format="png",
                          watermark={**wm_params, "kind": "image",
                                     "imagePath": str(folder / "missing.png")})
        ok("I-18 坏图拒绝", missing_wm.get("code") == "watermark-image-missing"
           and not bad_png.exists(), missing_wm)
        psd = edit(action="export", path=str(psd_out), format="psd", watermark=wm_params)
        ok("I-18 PSD 不支持", psd.get("code") == "watermark-unsupported-format"
           and not psd_out.exists(), psd)
        ora = edit(action="export", path=str(ora_out), format="ora", watermark=wm_params)
        ok("I-18 ORA 不支持", ora.get("code") == "watermark-unsupported-format"
           and not ora_out.exists(), ora)
        ok("I-18 源文件未修改", sha(src) == original_hash)
        snap = call("GET", "/panel/snapshot?name=imageexportwatermark", timeout=60)
        ok("I-18 imageexportwatermark 快照", snap.get("path")
           and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("width", 0) >= 760 and snap.get("height", 0) >= 580, snap)
        passed = sum(1 for _, cond in checks if cond)
        print(f"\nimage-export-watermark E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        try:
            call("POST", "/image/close", {"session": sid})
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
