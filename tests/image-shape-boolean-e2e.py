#!/usr/bin/env python3
r"""ImagePro 矢量形状布尔 E2E（v0.9.23 ⑥-1）。

200×200 画布：红矩形（20,20)-(120,120) + 蓝椭圆（70,20)-(170,120)。
四种操作逐一执行 → 结果层是 path 形状（Union/Subtract/…，源层隐藏，一步 undo）→
导出 PNG 在四个采样点验证区域：
  A-only (30,70)、overlap (100,70)、B-only (160,70)、outside (185,185)
union：前三个覆盖；subtract：仅 A-only；intersect：仅 overlap；exclude：A-only + B-only。
结果继承下层填充色（红）——蓝椭圆不泄漏。另验：非法 op、非形状候选（line）、
空结果（不相交交集）被拒。

用法：python3 tests/image-shape-boolean-e2e.py
前置：封闭实例（run-targeted 起）。
"""

import json
import pathlib
import struct
import sys
import time
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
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


def read_pixels(path):
    data = pathlib.Path(path).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, width, height, ctype, idat = 8, 0, 0, 0, b""
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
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
        f = raw[off]
        off += 1
        line = bytearray(raw[off:off + stride])
        off += stride
        for i in range(stride):
            a = line[i - channels] if i >= channels else 0
            b = prev[i]
            c = prev[i - channels] if i >= channels else 0
            if f == 1:
                line[i] = (line[i] + a) & 0xFF
            elif f == 2:
                line[i] = (line[i] + b) & 0xFF
            elif f == 3:
                line[i] = (line[i] + ((a + b) // 2)) & 0xFF
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xFF
        rows.append(bytes(line))
        prev = line

    def pixel(x, y):
        row = rows[min(max(y, 0), height - 1)]
        base = min(max(x, 0), width - 1) * channels
        return tuple(row[base:base + 3])

    return pixel


def is_red(pixel):
    return pixel[0] > 150 and pixel[1] < 90 and pixel[2] < 90


def layer_by_id(state_payload, layer_id):
    return next((layer for layer in state_payload.get("layers") or []
                 if layer.get("id") == layer_id), None)


def main() -> int:
    guard_single_dev_instance()
    stamp = str(int(time.time()))
    folder = pathlib.Path(f"/tmp/desire-shape-boolean-{stamp}")
    folder.mkdir(parents=True, exist_ok=True)
    canvas = folder / "canvas.png"
    exported = folder / "out.png"
    tab_index = None
    try:
        canvas.write_bytes(png_rgb(200, 200, (0, 0, 0)))
        opened = call("POST", "/new-tab", {"url": "about:blank"})
        tab_index = opened.get("index")
        call("POST", "/navigate", {"url": f"file://{canvas}", "index": tab_index})
        ready = False
        for _ in range(40):
            state_payload = edit(action="state")
            if state_payload.get("ok") is True:
                ready = True
                break
            time.sleep(0.25)
        ok("ImagePro 就绪", ready)
        if not ready:
            return 1

        rect = edit(action="shape", kind="rectangle",
                    **{"from": [20, 20], "to": [120, 120]},
                    fill="#FF0000", stroke="#FF0000", width=1)
        oval = edit(action="shape", kind="ellipse",
                    **{"from": [70, 20], "to": [170, 120]},
                    fill="#0000FF", stroke="#0000FF", width=1)
        rect_id = rect.get("layer")
        oval_id = oval.get("layer")
        ok("创建矩形与椭圆形状层",
           rect.get("ok") is True and oval.get("ok") is True and rect_id and oval_id,
           (rect, oval))
        if not rect_id or not oval_id:
            return 1

        expectations = {
            "union":     {"a": True,  "overlap": True,  "b": True,  "outside": False},
            "subtract":  {"a": True,  "overlap": False, "b": False, "outside": False},
            "intersect": {"a": False, "overlap": True,  "b": False, "outside": False},
            "exclude":   {"a": True,  "overlap": False, "b": True,  "outside": False},
        }
        for operation, expected in expectations.items():
            applied = edit(action="shapeboolean", op=operation, ids=[rect_id, oval_id])
            result_id = applied.get("layer")
            ok(f"{operation}：命令成功并返回新层",
               applied.get("ok") is True and bool(result_id), applied)
            state_payload = edit(action="state")
            result_layer = layer_by_id(state_payload, result_id)
            rect_layer = layer_by_id(state_payload, rect_id)
            oval_layer = layer_by_id(state_payload, oval_id)
            ok(f"{operation}：结果层是 path 形状且源层隐藏",
               bool(result_layer)
               and result_layer.get("shapeKind") == "path"
               and result_layer.get("booleanPath") is True
               and rect_layer.get("visible") is False
               and oval_layer.get("visible") is False,
               (result_layer, rect_layer, oval_layer))
            if exported.exists():
                exported.unlink()
            out = edit(action="export", path=str(exported), format="png")
            ok(f"{operation}：导出 PNG", out.get("ok") is True and exported.is_file(), out)
            pixel = read_pixels(exported)
            samples = {"a": (30, 70), "overlap": (100, 70),
                       "b": (160, 70), "outside": (185, 185)}
            actual = {key: is_red(pixel(*point)) for key, point in samples.items()}
            ok(f"{operation}：区域像素断言（继承下层红色填充）",
               actual == expected,
               f"expected={expected} actual={actual}")
            undo = edit(action="undo")
            state_payload = edit(action="state")
            rect_layer = layer_by_id(state_payload, rect_id)
            oval_layer = layer_by_id(state_payload, oval_id)
            ok(f"{operation}：一步 undo 还原源层",
               undo.get("ok") is True
               and layer_by_id(state_payload, result_id) is None
               and rect_layer.get("visible") is True
               and oval_layer.get("visible") is True,
               (undo, rect_layer, oval_layer))

        bad_op = edit(action="shapeboolean", op="merge", ids=[rect_id, oval_id])
        ok("非法操作被拒", bool(bad_op.get("error")), bad_op)
        line = edit(action="shape", kind="line", **{"from": [10, 180], "to": [60, 180]},
                    stroke="#FFFFFF", width=2)
        line_id = line.get("layer")
        not_shape = edit(action="shapeboolean", op="union", ids=[line_id, rect_id])
        ok("线形状不是布尔候选", bool(not_shape.get("error")), not_shape)
        far_a = edit(action="shape", kind="rectangle",
                     **{"from": [250, 250], "to": [280, 280]},
                     fill="#FF0000", stroke="#FF0000", width=1).get("layer")
        far_b = edit(action="shape", kind="rectangle",
                     **{"from": [350, 350], "to": [380, 380]},
                     fill="#FF0000", stroke="#FF0000", width=1).get("layer")
        empty = edit(action="shapeboolean", op="intersect", ids=[far_a, far_b])
        ok("不相交交集为空被拒", bool(empty.get("error")), empty)
    finally:
        folder_exists = folder.exists()
        if 'tab_index' in locals() and tab_index is not None:
            try:
                call("POST", "/close-tab", {"index": tab_index})
            except Exception:
                pass
        if folder_exists:
            for child in folder.iterdir():
                child.unlink(missing_ok=True)
            folder.rmdir()

    failed = [label for label, good in checks if not good]
    print(f"\n矢量形状布尔 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
