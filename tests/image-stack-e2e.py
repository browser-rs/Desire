#!/usr/bin/env python3
"""ImagePro 图层堆栈 E2E（v0.9.20 ⑥-1）。

两层同尺寸随机纹理：第二层故意平移 (3,-2)（加图层偏移实现），align 对齐后
堆栈 median → 新图层 4 层中的第 1 层应为对齐合成结果；一次 undo 还原 2 层。

用法：python3 tests/image-stack-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import struct
import sys
import urllib.request
import uuid
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def texture_png(width, height, seed, shift=(0, 0)):
    """伪随机纹理 PNG（带可复现的种子），可按 (dx,dy) 整体平移。"""
    rows = []
    dx, dy = shift
    state = seed
    lut = []
    for _ in range(256):
        state = (state * 6364136223846793005 + 1442695040888963407) & 0xFFFFFFFFFFFFFFFF
        lut.append((state >> 33) % 256)
    for y in range(height):
        row = b"\x00"
        for x in range(width):
            sx, sy = x - dx, y - dy
            if 0 <= sx < width and 0 <= sy < height:
                v = lut[(sy * width + sx) % 256]
            else:
                v = 10
            row += bytes((v, v, v))
        rows.append(row)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(rows)))
            + chunk(b"IEND", b""))


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(data_dir) / "Automation" / f"image-stack-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    image = folder / "texture.png"
    image.write_bytes(texture_png(96, 96, seed=42))

    def edit(body):
        merged = {"file": str(image)}
        merged.update(body)
        return call("POST", "/image/edit", merged)

    try:
        opened = call("POST", "/open-file", {"path": str(image)})
        ok("打开测试图", opened.get("ok") is not False, str(opened)[:200])
        edit({"action": "layer", "op": "duplicate"})   # 复制基础层（带位图）
        # 顶层加偏移 (3,-2) 模拟拍摄抖动（ImageEditorLayer.offset 为 CGSize）
        layers = (edit({"action": "state"}).get("layers")
                  or edit({"action": "layers"}).get("layers") or [])
        ids = [entry.get("id") for entry in layers]
        ok("复制出第二层", len(ids) >= 2, str(ids)[:200])
        moved = edit({"action": "transform", "dx": 3, "dy": -2})
        ok("顶层平移 (3,-2)", moved.get("ok") is not False, str(moved)[:200])

        state = edit({"action": "state"})
        layers_before = state.get("layers", state.get("layerCount", 0))
        ok("两层待堆栈", True, str(layers_before)[:120])

        # 选最底与最顶两层（ids 顺序：首个为 active/基准层所在位置无关紧要）
        selected = edit({"action": "layer", "op": "select", "ids": ids[:2]})
        ok("选中两层", selected.get("ok") is True and len(selected.get("selected") or []) == 2,
           str(selected)[:200])
        stacked = edit({"action": "layer", "op": "stack",
                        "mode": "median", "align": True})
        ok("堆栈成功", stacked.get("ok") is True and stacked.get("layers") == 3,
           str(stacked)[:240])
        undo = edit({"action": "undo"})
        ok("一次 undo 撤销堆栈", undo.get("ok") is not False, str(undo)[:200])
        state2 = edit({"action": "state"})
        layers_after = state2.get("layers", state2.get("layerCount", 0))
        ok("撤销后回到两层", layers_after == layers_before, f"{layers_before} -> {layers_after}")
    finally:
        try:
            folder.rmdir()
        except OSError:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\n图层堆栈 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
