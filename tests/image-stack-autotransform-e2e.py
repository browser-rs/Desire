#!/usr/bin/env python3
r"""ImagePro 图层堆栈自动对齐（旋转 + 缩放）E2E（v0.9.25 ⑥-1）。

生成随机纹理图 → 打开 ImagePro → 复制图层并 transform(+3.5°, ×1.04, +12,-8) →
选中两层 → layer stack {transform:true} → 返回 transforms 估计接近校正真值、新层 +1、
尺寸不变、一次 undo 还原；transform:false / align:"full" 兼容；纯色低纹理被拒；离屏快照。

用法：python3 tests/image-stack-autotransform-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import json
import math
import pathlib
import struct
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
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


def call(method, path, body=None, timeout=180):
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


def texture_png(width, height, seed):
    """平滑纹理（多频正弦 + 高斯斑点）：避免逐像素白噪被双线性重采样模糊淹没。"""
    waves = [
        (2.0, 1.5, 0.4), (4.0, -2.5, 1.1), (-3.0, 5.0, 2.3), (7.0, 3.0, 0.8),
        (1.0, -6.0, 1.9), (-6.0, -4.0, 0.2), (9.0, 2.0, 2.8), (-5.0, 7.0, 1.4),
    ]
    blobs = [(0.25, 0.3, 0.35), (0.7, 0.2, 0.25), (0.55, 0.7, 0.3), (0.18, 0.78, 0.22)]
    rows = []
    for y in range(height):
        row = b"\x00"
        v = y / float(height)
        for x in range(width):
            u = x / float(width)
            value = 0.5
            for fx, fy, phase in waves:
                value += 0.07 * math.sin(2 * math.pi * (fx * u + fy * v) + phase)
            for cx, cy, rad in blobs:
                dx, dy = u - cx, v - cy
                value += 0.25 * math.exp(-(dx * dx + dy * dy) / (2 * rad * rad))
            byte = int(round(min(1.0, max(0.0, value)) * 255))
            row += bytes((byte, byte, byte))
        rows.append(row)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(rows)))
            + chunk(b"IEND", b""))


def flat_png(width, height, value=200):
    row = b"\x00" + bytes((value, value, value)) * width
    data = row * height
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(data))
            + chunk(b"IEND", b""))


def png_size(path):
    raw = pathlib.Path(path).read_bytes()[:24]
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        return (0, 0)
    return struct.unpack(">II", raw[16:24])


def wait_session(path, timeout=25):
    call("POST", "/open-file", {"path": str(path)})
    target = pathlib.Path(path).resolve()
    deadline = time.time() + timeout
    while time.time() < deadline:
        state = call("GET", "/image/state")
        for entry in state.get("sessions") or []:
            if pathlib.Path(entry.get("file") or "").resolve() == target:
                return entry.get("id")
        time.sleep(0.3)
    return None


def main() -> int:
    guard_single_dev_instance()
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-stack-auto-"))
    texture = folder / "texture.png"
    flat = folder / "flat.png"
    composite = folder / "composite.png"
    try:
        texture.write_bytes(texture_png(128, 128, seed=42))
        flat.write_bytes(flat_png(64, 64))
        session = wait_session(texture)
        ok("打开纹理图编辑器会话", bool(session), "editor did not come up")
        if not session:
            return 1

        def edit(body):
            return call("POST", "/image/edit", {"session": session, **body})

        edit({"action": "layer", "op": "duplicate"})
        state = edit({"action": "state"})
        layers = state.get("layers") or []
        ok("复制出两层", len(layers) == 2, str(layers)[:200])
        ids = [row.get("id") for row in layers]
        moved = edit({"action": "transform", "dx": 12, "dy": -8,
                      "rotation": 3.5, "scale": 1.04})
        ok("给顶层加旋转/缩放/平移",
           moved.get("ok") is True and abs(moved.get("rotation", 0) - 3.5) < 1e-6
           and abs(moved.get("scale", 0) - 1.04) < 1e-6, moved)
        selected = edit({"action": "layer", "op": "select", "ids": ids})
        ok("选中两层", selected.get("ok") is True and len(selected.get("selected") or []) == 2,
           str(selected)[:200])

        stacked = edit({"action": "layer", "op": "stack", "mode": "median",
                        "align": True, "transform": True})
        transforms = stacked.get("transforms") or []
        rad = math.radians(3.5)
        c, s = math.cos(rad), math.sin(rad)
        expect_dx = -((c * 12 + s * -8) / 1.04)
        expect_dy = -((-s * 12 + c * -8) / 1.04)
        est = transforms[1] if len(transforms) > 1 else {}
        ok("stack transform:true 成功且新层 +1",
           stacked.get("ok") is True and stacked.get("layers") == 3
           and stacked.get("transform") is True and len(transforms) == 2,
           str(stacked)[:300])
        ok("返回 transform 估计接近真值（角度/缩放/平移）",
           abs(est.get("rotation", 99) + 3.5) <= 0.8
           and abs(est.get("scale", 99) - 1.0 / 1.04) <= 0.02
           and abs(est.get("dx", 999) - expect_dx) <= 2.5
           and abs(est.get("dy", 999) - expect_dy) <= 2.5
           and est.get("confidence", 0) > 0,
           f"got={est} expect=({-3.5:.2f},{1/1.04:.4f},{expect_dx:.2f},{expect_dy:.2f})")
        dumped = edit({"action": "dumpcomposite", "path": str(composite)})
        ok("堆栈图层产出非空且尺寸不变（128×128）",
           dumped.get("ok") is True and composite.is_file()
           and composite.stat().st_size > 1000 and png_size(composite) == (128, 128),
           (dumped, png_size(composite) if composite.is_file() else None))
        undone = edit({"action": "undo"})
        state2 = edit({"action": "state"})
        ok("一次 undo 还原为 2 层",
           undone.get("ok") is not False and len(state2.get("layers") or []) == 2,
           len(state2.get("layers") or []))
        # Undo 恢复为单选（既有语义）：重新选中两层再验证兼容路径。
        ids2 = [row.get("id") for row in state2.get("layers") or []]
        edit({"action": "layer", "op": "select", "ids": ids2})

        # transform 缺省 false（兼容旧行为）：只做旧平移对齐。
        legacy = edit({"action": "layer", "op": "stack", "mode": "mean", "align": True})
        ok("transform 缺省走旧平移路径（兼容）",
           legacy.get("ok") is True and legacy.get("transform") is False
           and legacy.get("layers") == 3, str(legacy)[:240])
        edit({"action": "undo"})
        state3 = edit({"action": "state"})
        edit({"action": "layer", "op": "select",
              "ids": [row.get("id") for row in state3.get("layers") or []]})

        # align:"full" 兼容写法开启旋转/缩放校正。
        full = edit({"action": "layer", "op": "stack", "mode": "mean", "align": "full"})
        ok('align:"full" 开启相似变换', full.get("ok") is True
           and full.get("transform") is True and len(full.get("transforms") or []) == 2,
           str(full)[:240])

        # 纯色低纹理：两层都被拒。
        flat_session = wait_session(flat)
        ok("打开纯色图编辑器会话", bool(flat_session))
        if flat_session:
            def fedit(body):
                return call("POST", "/image/edit", {"session": flat_session, **body})
            fedit({"action": "layer", "op": "duplicate"})
            fstate = fedit({"action": "state"})
            fids = [row.get("id") for row in fstate.get("layers") or []]
            fedit({"action": "layer", "op": "select", "ids": fids})
            rejected = fedit({"action": "layer", "op": "stack", "mode": "mean",
                              "align": True, "transform": True})
            ok("纯色低纹理两层被拒（返回 error 且层数不变）",
               bool(rejected.get("error"))
               and len(fedit({"action": "state"}).get("layers") or []) == 2,
               str(rejected)[:240])

        shot = call("GET", "/panel/snapshot?name=imagestack", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("堆栈弹层离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        import shutil
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\n图层堆栈自动变换 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
