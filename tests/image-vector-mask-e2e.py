#!/usr/bin/env python3
"""ImagePro 矢量路径蒙版 E2E（v0.9.18 ⑥-1）。

打开 200×200 纯色 PNG → vectormask 设置三角形（归一化、左上原点）→
state 回读 → 导出 PNG，读取像素验证三角形内不透明、外透明 → 清空/非法拒绝。

用法：python3 tests/image-vector-mask-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import struct
import sys
import time
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def edit(**kwargs):
    return call("POST", "/image/edit", kwargs)


def png_rgb(width, height, rgb):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw = (b"\x00" + bytes(rgb) * width) * height
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def read_rgba(path):
    data = pathlib.Path(path).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, width, height, ctype, idat = 8, 0, 0, 0, b""
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos+4])[0]
        kind = data[pos+4:pos+8]
        body = data[pos+8:pos+8+length]
        if kind == b"IHDR":
            width, height, depth, ctype = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and ctype in (2, 6), (depth, ctype)
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
        pos += 12 + length
    channels = 4 if ctype == 6 else 3
    raw = zlib.decompress(idat)
    stride = width * channels
    rows, prev, off = [], bytearray(stride), 0
    for _ in range(height):
        f = raw[off]; off += 1
        line = bytearray(raw[off:off+stride]); off += stride
        for i in range(stride):
            a = line[i-channels] if i >= channels else 0
            b = prev[i]
            c = prev[i-channels] if i >= channels else 0
            if f == 1: line[i] = (line[i] + a) & 0xFF
            elif f == 2: line[i] = (line[i] + b) & 0xFF
            elif f == 3: line[i] = (line[i] + ((a + b) // 2)) & 0xFF
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xFF
        rows.append(bytes(line))
        prev = line
    def alpha(x, y):
        row = rows[min(max(y, 0), height-1)]
        if channels == 4:
            return row[min(max(x, 0), width-1)*4 + 3]
        return 255
    return width, height, alpha


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(data_dir) / "Automation" / f"vector-mask-{int(time.time())}"
    folder.mkdir(parents=True, exist_ok=True)
    canvas = folder / "canvas.png"
    exported = folder / "masked.png"
    try:
        canvas.write_bytes(png_rgb(200, 200, (30, 60, 200)))
        opened = call("POST", "/new-tab", {"url": "about:blank"})
        tab_index = opened.get("index")
        call("POST", "/navigate", {"url": f"file://{canvas}", "index": tab_index})
        ready = False
        for _ in range(40):
            state = edit(action="state")
            if state.get("ok") is True:
                ready = True
                break
            time.sleep(0.25)
        ok("ImagePro 就绪", ready)
        if not ready:
            return 1
        layer = next((l for l in edit(action="state").get("layers") or []
                      if l.get("active")), None)
        ok("存在活动图层", layer is not None)
        if not layer:
            return 1

        triangle = [{"x": 0.1, "y": 0.1}, {"x": 0.9, "y": 0.1},
                    {"x": 0.5, "y": 0.9}]
        applied = edit(action="vectormask", points=triangle)
        ok("设置矢量蒙版", applied.get("ok") is True, applied)
        applied_mask = applied.get("vectorMask") or {}
        ok("回读点数", applied_mask.get("points") == 3, str(applied_mask))
        state_mask = (next((l for l in edit(action="state").get("layers") or []
                            if l.get("id") == layer.get("id")), {}).get("vectorMask") or {})
        ok("state 回显矢量蒙版", state_mask.get("points") == 3, str(state_mask))

        out = edit(action="export", path=str(exported), format="png")
        ok("导出 PNG", out.get("ok") is True and exported.is_file(), out)
        width, height, alpha = read_rgba(exported)
        ok("导出尺寸不变", width == 200 and height == 200, f"{width}x{height}")
        ok("三角形内保留", alpha(100, 50) > 200, str(alpha(100, 50)))
        ok("三角形外透明", alpha(10, 190) < 50, str(alpha(10, 190)))

        cleared = edit(action="vectormask", clear=True)
        ok("清空矢量蒙版", cleared.get("ok") is True
           and cleared.get("vectorMask") is None, cleared)
        bad = edit(action="vectormask", points=[{"x": 0.1, "y": 0.1},
                                                {"x": 0.2, "y": 0.2}])
        ok("非法路径拒绝", bad.get("ok") is not True and bool(bad.get("error")), bad)
    finally:
        if 'tab_index' in locals() and tab_index is not None:
            call("POST", "/close-tab", {"index": tab_index})
        try:
            canvas.unlink()
        except FileNotFoundError:
            pass
        try:
            exported.unlink()
        except FileNotFoundError:
            pass
        try:
            folder.rmdir()
        except OSError:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\n矢量蒙版 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
