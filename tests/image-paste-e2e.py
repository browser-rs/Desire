#!/usr/bin/env python3
"""ImagePro 粘贴为图层 E2E（v0.9.7 件 ⑥-1）。

通过桥的 base64/path 两条路验证：一步历史 "Paste Layer"、fit 居中不放大、
图层数增加、活动层名正确、坏 base64 拒绝。系统剪贴板（⌘V）路径不碰用户
剪贴板，由手动验证；超 100MP 自动降采样由 harness 覆盖。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/image-paste-e2e.py
（或 bash tests/run-targeted.sh image-paste）
"""

import base64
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


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def call_tolerant(method, path, body=None, timeout=30):
    try:
        return call(method, path, body, timeout)
    except Exception as error:
        return {"error": str(error)}


def png_rgb(width, height, rgb):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    row = b"\x00" + bytes(rgb) * width
    raw = row * height
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def image_state():
    return call("POST", "/image/edit", {"action": "state"})


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    temp_files = []
    try:
        canvas_path = pathlib.Path(f"/tmp/paste-e2e-{int(time.time())}-canvas.png")
        canvas_path.write_bytes(png_rgb(200, 100, (30, 60, 200)))
        temp_files.append(canvas_path)
        call("POST", "/navigate", {"url": f"file://{canvas_path}"})
        ready = False
        for _ in range(40):
            result = call_tolerant("POST", "/image/edit", {"action": "state"})
            if result.get("ok") is True:
                ready = True
                break
            time.sleep(0.25)
        ok("ImagePro 就绪", ready)
        if not ready:
            raise SystemExit(1)

        before = image_state()
        before_layers = len(before.get("layers") or [])
        before_history = len(before.get("history") or [])

        png = png_rgb(8, 6, (220, 40, 40))
        pasted = call("POST", "/image/edit", {
            "action": "paste", "base64": base64.b64encode(png).decode()})
        ok("base64 粘贴成功", pasted.get("ok") is True, pasted)

        after = image_state()
        after_layers = after.get("layers") or []
        ok("图层数 +1", len(after_layers) == before_layers + 1, after_layers)
        active = next((layer for layer in after_layers if layer.get("active")), None)
        ok("活动层是粘贴的图片",
           bool(active) and active.get("name") in {"Pasted Image", "粘贴的图片", "貼上的圖片"},
           active)
        offset = after.get("layerOffset") or [0, 0]
        ok("fit 居中且不放大",
           abs(offset[0] - 96) < 1.5 and abs(offset[1] - 47) < 1.5, offset)
        history = after.get("history") or []
        ok("一步历史 Paste Layer",
           len(history) == before_history + 1 and history[-1] == "Paste Layer", history[-2:])

        path = pathlib.Path(f"/tmp/paste-e2e-{int(time.time())}.png")
        path.write_bytes(png)
        temp_files.append(path)
        pasted_path = call("POST", "/image/edit", {"action": "paste", "path": str(path)})
        ok("path 粘贴成功", pasted_path.get("ok") is True, pasted_path)
        state = image_state()
        active = next((layer for layer in state.get("layers") or [] if layer.get("active")), None)
        ok("path 粘贴用文件名命名", active and active.get("name") == path.name, active)

        invalid = call("POST", "/image/edit", {"action": "paste", "base64": "not-a-png"})
        ok("坏 base64 拒绝", "invalid" in (invalid.get("error") or "").lower(), invalid)
        ok("失败不新增图层",
           len(image_state().get("layers") or []) == before_layers + 2)
    finally:
        for path in temp_files:
            try:
                path.unlink(missing_ok=True)
            except Exception:
                pass

    failed = [name for name, good in checks if not good]
    print(f"\n粘贴图层 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
