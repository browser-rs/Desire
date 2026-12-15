#!/usr/bin/env python3
r"""PSD 16-bit 导出往返 E2E（v0.9.27 ⑥-1）。

16-bit RGBA PNG 夹具（含半透明像素）→ 打开编辑器（pixelFormat.bitDepth=16）→
选区 + 图层蒙版 → 导出 PSD：文件头 depth=16、composite 16-bit 大端平面样本值、
图层通道 [-2,-1,0,1,2] 长度/字节序、mask 8→16 扩展、.psd.bak 备份；重新打开 PSD
读回 depth=16/16-bit 图层/蒙版；8-bit PNG 导出仍 depth=8；导出后源 PNG 不变。

用法：python3 tests/psd-16bit-e2e.py（bash tests/run-targeted.sh psd-16bit）
前置：封闭实例（run-targeted 起）。不占前台。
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
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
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
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def make_png(path, width, height, pixels, depth=16):
    """RGBA PNG（depth 8 或 16，pixels = [(r,g,b,a), ...] row-major）。"""
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            r, g, b, a = pixels[y * width + x]
            if depth == 16:
                row += struct.pack(">HHHH", r, g, b, a)
            else:
                row += bytes((r, g, b, a))
        rows.append(bytes(row))
    raw = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, depth, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(b"".join(rows)))
           + chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(raw)


def u16(b, i):
    return (b[i] << 8) | b[i + 1]


def i16(b, i):
    value = u16(b, i)
    return value - 65536 if value >= 32768 else value


def u32(b, i):
    return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]


def parse_psd(path):
    data = pathlib.Path(path).read_bytes()
    if data[:4] != b"8BPS":
        return {"ok": False, "error": "bad signature"}
    version = u16(data, 4)
    channels = u16(data, 12)
    height = u32(data, 14)
    width = u32(data, 18)
    depth = u16(data, 22)
    color_mode = u16(data, 24)
    pos = 26
    color_len = u32(data, pos); pos += 4 + color_len
    res_len = u32(data, pos); pos += 4 + res_len
    layer_len = u32(data, pos); layer_start = pos + 4; pos = layer_start + layer_len
    global_len = u32(data, pos); pos += 4 + global_len
    comp_start = pos
    # 图层记录
    p = layer_start
    count = u16(data, p); p += 2
    records = []
    for _ in range(count):
        top, left = u32(data, p), u32(data, p + 4)
        bottom, right = u32(data, p + 8), u32(data, p + 12)
        p += 16
        nch = u16(data, p); p += 2
        chans = []
        for _ in range(nch):
            cid = i16(data, p); p += 2
            clen = u32(data, p); p += 4
            chans.append((cid, clen))
        p += 8  # "8BIM" + blend key
        opacity, clipping, flags = data[p], data[p + 1], data[p + 2]
        p += 4
        extra_len = u32(data, p); p += 4
        p += extra_len
        records.append({
            "rect": [left, top, right, bottom], "channels": chans,
            "opacity": opacity, "visible": bool(flags & 2),
        })
    ch_start = p
    layers = []
    for rec in records:
        planes = {}
        for cid, clen in rec["channels"]:
            compression = u16(data, ch_start)
            planes[cid] = data[ch_start + 2:ch_start + clen]
            rec.setdefault("compressions", {})[cid] = compression
            ch_start += clen
        rec = dict(rec)
        rec["planes"] = planes
        layers.append(rec)
    bps = depth // 8
    plane_size = width * height * bps
    compression = u16(data, comp_start)
    planes = []
    for channel in range(4):
        start = comp_start + 2 + channel * plane_size
        planes.append(data[start:start + plane_size])
    return {
        "ok": True, "version": version, "channels": channels,
        "width": width, "height": height, "depth": depth,
        "colorMode": color_mode, "compositeCompression": compression,
        "composite": planes, "layers": layers, "data": data,
        "layerStart": layer_start, "layerLen": layer_len,
    }


def sample16(plane, index):
    offset = index * 2
    return (plane[offset] << 8) | plane[offset + 1]


def open_session(path):
    call("POST", "/open-file", {"path": str(path)})
    target = pathlib.Path(path).resolve()
    deadline = time.time() + 25
    while time.time() < deadline:
        state = call("GET", "/image/state")
        for entry in (state.get("sessions") or []):
            if pathlib.Path(entry.get("file") or "").resolve() == target:
                return entry.get("id")
        time.sleep(0.3)
    return None


def edit(session, body):
    return call("POST", "/image/edit", {"session": session, **body})


def state_of(session):
    return call("GET", f"/image/state?session={session}")


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-psd16-"))
    src16 = folder / "source16.png"
    src8 = folder / "source8.png"
    out_psd = folder / "out16.psd"
    out8_psd = folder / "out8.psd"
    width, height = 4, 4
    # 16 位夹具：像素 (2,0) 半透明（alpha 0x8000）且位于蒙版可见区，其余不透明。
    pixels16 = [(0x8000, 0x4000, 0xC000, 0xFFFF)] * (width * height)
    pixels16[2] = (0x8000, 0x4000, 0xC000, 0x8000)
    pixels8 = [(128, 64, 192, 255)] * (width * height)
    try:
        make_png(src16, width, height, pixels16, depth=16)
        make_png(src8, width, height, pixels8, depth=8)
        src16_bytes = src16.read_bytes()

        session16 = open_session(src16)
        st16 = state_of(session16) if session16 else {}
        pf = st16.get("pixelFormat") or {}
        ok("16-bit PNG 打开：编辑器就绪且 bitDepth=16",
           bool(session16) and st16.get("ok") is True
           and st16.get("width") == width and st16.get("height") == height
           and pf.get("bitDepth") == 16,
           (session16, st16.get("width"), st16.get("height"), pf))
        if not session16:
            return 1

        selected = edit(session16, {"action": "select", "kind": "rect",
                                    "rect": [2, 0, 2, 4]})
        masked = edit(session16, {"action": "mask", "source": "selection",
                                  "target": "layerMask", "feather": 0})
        ok("16-bit 文档：选区 → 图层蒙版成功",
           selected.get("ok") is True and masked.get("ok") is True,
           (selected, masked))

        exported = edit(session16, {"action": "export", "path": str(out_psd),
                                    "format": "psd"})
        ok("16-bit 导出 PSD 成功且生成文件（downgradedTo8Bit=false）",
           exported.get("ok") is True and out_psd.is_file()
           and out_psd.stat().st_size > 200
           and exported.get("downgradedTo8Bit") is False,
           exported)
        if not out_psd.is_file():
            return 1
        first_bytes = out_psd.read_bytes()
        psd = parse_psd(out_psd)
        ok("PSD 文件头：8BPS v1 / 4 通道 / 4×4 / depth=16 / RGB",
           psd.get("ok") is True and psd.get("version") == 1
           and psd.get("channels") == 4
           and psd.get("width") == width and psd.get("height") == height
           and psd.get("depth") == 16 and psd.get("colorMode") == 3,
           {k: psd.get(k) for k in ("width", "height", "depth", "channels")})

        comp = psd.get("composite") or []
        if len(comp) == 4 and len(comp[0]) == width * height * 2:
            # 像素 2（半透明，蒙版可见）与像素 3（不透明）的直通 RGBA 通道值近似夹具。
            def near16(v, target, tol=0x600):
                return abs(v - target) <= tol
            semi = [sample16(plane, 2) for plane in comp]
            opaque = [sample16(plane, 3) for plane in comp]
            ok("PSD composite 16-bit 大端平面：半透明/不透明像素直通值保留",
               near16(semi[0], 0x8000) and near16(semi[1], 0x4000)
               and near16(semi[2], 0xC000) and near16(semi[3], 0x8000)
               and near16(opaque[0], 0x8000) and near16(opaque[1], 0x4000)
               and near16(opaque[2], 0xC000) and opaque[3] > 0xF000,
               f"semi={semi} opaque={opaque}")
        else:
            ok("PSD composite 16-bit 大端平面：半透明/不透明像素直通值保留",
               False, f"composite planes={[len(x) for x in comp]}")

        layers = psd.get("layers") or []
        layer0 = layers[0] if layers else {}
        channels0 = layer0.get("channels") or []
        planes0 = layer0.get("planes") or {}
        mask_plane = planes0.get(-2, b"")
        alpha_plane = planes0.get(-1, b"")
        red_plane = planes0.get(0, b"")
        ok("PSD 图层记录：通道 [-2,-1,0,1,2]，每通道长度 = 2 + 像素×2",
           len(layers) == 1
           and [cid for cid, _ in channels0] == [-2, -1, 0, 1, 2]
           and all(clen == 2 + width * height * 2 for _, clen in channels0)
           and all(v == 0 for v in (layer0.get("compressions") or {}).values()),
           (channels0,))
        if len(mask_plane) == width * height * 2 and len(red_plane) == width * height * 2:
            left_mask = sample16(mask_plane, 0)
            right_mask = sample16(mask_plane, 2)  # 像素 (2,0) 在选区
            l_red = sample16(red_plane, 3)
            l_alpha = sample16(alpha_plane, 2)
            ok("PSD 图层 16-bit 通道：mask 8→16 扩展（0x0000/0xFFFF）且颜色大端保留",
               left_mask == 0 and right_mask == 0xFFFF
               and abs(l_red - 0x8000) <= 0x600
               and abs(l_alpha - 0x8000) <= 0x600,
               f"mask=({left_mask},{right_mask}) red={l_red} alpha={l_alpha}")
        else:
            ok("PSD 图层 16-bit 通道：mask 8→16 扩展（0x0000/0xFFFF）且颜色大端保留",
               False, f"mask={len(mask_plane)} red={len(red_plane)}")

        second = edit(session16, {"action": "export", "path": str(out_psd),
                                  "format": "psd"})
        bak = folder / "out16.psd.bak"
        ok("再次导出覆盖前留下 .psd.bak 且等于上一份字节",
           second.get("ok") is True and bak.is_file()
           and bak.read_bytes() == first_bytes,
           f"bak={bak.is_file()} size={bak.stat().st_size if bak.is_file() else 0}")
        ok("导出 PSD 不修改源 16-bit PNG",
           src16.read_bytes() == src16_bytes)

        reopened = open_session(out_psd)
        st_psd = state_of(reopened) if reopened else {}
        psd_pf = st_psd.get("pixelFormat") or {}
        psd_layers = st_psd.get("layers") or []
        ok("PSDLayerParser 往返：重新打开 PSD 读到 bitDepth=16 的图层/蒙版",
           bool(reopened) and st_psd.get("ok") is True
           and psd_pf.get("bitDepth") == 16
           and len(psd_layers) >= 1
           and any(l.get("mask") is True for l in psd_layers),
           (reopened, psd_pf, [(l.get("name"), l.get("mask")) for l in psd_layers]))

        session8 = open_session(src8)
        st8 = state_of(session8) if session8 else {}
        exported8 = edit(session8, {"action": "export", "path": str(out8_psd),
                                    "format": "psd"}) if session8 else {}
        psd8 = parse_psd(out8_psd) if out8_psd.is_file() else {}
        ok("8-bit 文档导出 PSD 仍为 depth=8（不回归）",
           bool(session8) and (st8.get("pixelFormat") or {}).get("bitDepth") == 8
           and exported8.get("ok") is True and psd8.get("ok") is True
           and exported8.get("downgradedTo8Bit") is False
           and psd8.get("depth") == 8
           and all(clen == 2 + width * height for _, clen in
                   ((psd8.get("layers") or [{}])[0].get("channels") or [])),
           (exported8, psd8.get("depth"),
            [(cid, clen) for cid, clen in
             ((psd8.get("layers") or [{}])[0].get("channels") or [])]))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nPSD 16-bit 导出往返 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
