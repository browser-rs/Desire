#!/usr/bin/env python3
"""ImagePro 图层滤镜栈 E2E（v0.9.19 ⑥-1）。

一张 96×96 花纹图：无滤镜导出 → 加高斯模糊 → 再加像素化 → 重排顺序 →
关掉像素化（应与只有模糊一致）→ 打开（应与重排后一致）→ 移除 → 清空
（应回到无滤镜）。像素比对走 ffmpeg 解 PNG 后对 rawvideo 取 SHA256，
不受 PNG 封装/元数据影响。

用法：python3 tests/image-filter-stack-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）与 ffmpeg。
"""
import hashlib
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def png_bytes(width, height):
    def chunk(tag, data):
        body = struct.pack(">I", len(data)) + tag + data
        return body + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            row += bytes(((x * 2 + y) % 256, (y * 3) % 256,
                          200 if ((x // 6) + (y // 6)) % 2 else 40))
        rows.append(bytes(row))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(rows)))
            + chunk(b"IEND", b""))


def pixel_hash(path):
    run = subprocess.run([FFMPEG, "-v", "error", "-i", str(path), "-frames:v", "1",
                          "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, timeout=120)
    return hashlib.sha256(run.stdout).hexdigest()


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-filter-stack-"))
    image = folder / "pattern.png"
    image.write_bytes(png_bytes(96, 96))
    target = {"file": str(image)}

    def edit(body):
        merged = dict(target)
        merged.update(body)
        return call("POST", "/image/edit", merged)

    def export(name):
        path = folder / name
        result = edit({"action": "export", "path": str(path), "format": "png"})
        ok(f"导出 {name}", result.get("ok") is True and path.is_file(), str(result)[:200])
        return pixel_hash(path) if path.is_file() else None

    try:
        opened = call("POST", "/open-file", {"path": str(image)})
        ok("打开测试图", opened.get("ok") is not False, str(opened)[:200])
        time.sleep(0.8)
        state = edit({"action": "state"})
        ok("图像编辑器就绪", state.get("error") is None, str(state)[:200])

        base = export("base.png")

        added = edit({"action": "profilter", "op": "add", "kind": "gaussianBlur",
                      "radius": 3})
        ok("加入高斯模糊", added.get("ok") is True and added.get("count") == 1,
           str(added)[:240])
        blur = export("blur.png")
        ok("单层滤镜改变像素", base is not None and blur is not None and blur != base)

        added = edit({"action": "profilter", "op": "add", "kind": "pixelate",
                      "radius": 8})
        kinds = [f.get("kind") for f in added.get("filters") or []]
        ok("追加第二层（保序）", added.get("count") == 2
           and kinds == ["gaussianBlur", "pixelate"], str(added)[:240])
        two = export("two.png")
        ok("两层滤镜与单层不同", two is not None and two != blur)

        moved = edit({"action": "profilter", "op": "move", "from": 1, "to": 0})
        kinds = [f.get("kind") for f in moved.get("filters") or []]
        ok("重排到 [pixelate, gaussianBlur]", kinds == ["pixelate", "gaussianBlur"],
           str(moved)[:240])
        reordered = export("reordered.png")
        ok("顺序影响导出像素", reordered is not None and reordered != two)

        toggled = edit({"action": "profilter", "op": "toggle", "index": 0})
        filters = toggled.get("filters") or []
        ok("关掉第一层保留参数", toggled.get("count") == 2 and len(filters) == 2
           and filters[0].get("enabled") is False and filters[0].get("radius") == 8,
           str(toggled)[:240])
        disabled = export("disabled.png")
        ok("关掉像素化后回到单层模糊", disabled == blur)

        toggled = edit({"action": "profilter", "op": "toggle", "index": 0})
        filters = toggled.get("filters") or []
        ok("重新打开第一层", filters and filters[0].get("enabled") is True)
        again = export("again.png")
        ok("重开后与重排结果一致", again == reordered)

        removed = edit({"action": "profilter", "op": "remove", "index": 0})
        ok("移除像素化后只剩模糊", removed.get("count") == 1
           and (removed.get("filters") or [{}])[0].get("kind") == "gaussianBlur",
           str(removed)[:240])
        single = export("single.png")
        ok("移除后与单层模糊一致", single == blur)

        cleared = edit({"action": "profilter", "op": "clear"})
        ok("清空滤镜栈", cleared.get("count") == 0, str(cleared)[:200])
        restored = export("restored.png")
        ok("清空后回到原图像素", restored == base)

        # 同类上限 2：第三层必须报错（放在最后，避免污染前面的顺序断言）。
        first = edit({"action": "profilter", "op": "add", "kind": "gaussianBlur"})
        second = edit({"action": "profilter", "op": "add", "kind": "gaussianBlur"})
        rejected = edit({"action": "profilter", "op": "add", "kind": "gaussianBlur"})
        ok("同类第二层允许、第三层被拒绝",
           first.get("count") == 1 and second.get("count") == 2
           and rejected.get("ok") is not True, str(rejected)[:220])
        edit({"action": "profilter", "op": "clear"})
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nImagePro 滤镜栈 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
