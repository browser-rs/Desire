#!/usr/bin/env python3
"""ImagePro 图层多选对齐/分布 E2E（v0.9.10 ⑥-1）。

打开 500×500 夹具，建两层并缩放/偏移 → bridge 多选 → 左对齐 → undo →
锁定层不移动 → 三层水平分布；state 的 selected/offset 同步。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/image-align-e2e.py
（或 bash tests/run-targeted.sh image-align）
"""

import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
TMP = pathlib.Path(tempfile.mkdtemp(prefix="image-align-e2e-"))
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


def edit(**body):
    return call("POST", "/image/edit", body)


def state():
    return call("GET", "/image/state")


def wait_until(fn, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def write_png(path: pathlib.Path, width=500, height=500):
    raw = b"".join(b"\x00" + b"\x80\x80\x80" * width for _ in range(height))

    def chunk(kind, data):
        body = kind + data
        return (struct.pack(">I", len(data)) + body
                + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF))

    path.write_bytes(b"\x89PNG\r\n\x1a\n"
                     + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw))
                     + chunk(b"IEND", b""))


def layers():
    return state().get("layers") or []


def layer_by_name(name):
    return next((layer for layer in layers() if layer.get("name") == name), None)


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fixture = TMP / "align.png"
    try:
        write_png(fixture)
        opened = call("POST", "/open-file", {"path": str(fixture)})
        ready = wait_until(lambda: (lambda s: s if s.get("ok") and s.get("width") == 500
                                    else None)(state()))
        ok("ImagePro 打开 500×500 夹具", ready is not None and not opened.get("error"),
           opened or ready)
        if ready is None:
            raise SystemExit(1)

        for name, scale, dx, dy in (("B", 0.5, 100, 50), ("C", 0.25, 300, 150)):
            edit(action="layer", op="add", name=name)
            edit(action="layer", op="scale", scale=scale)
            edit(action="move", dx=dx, dy=dy)
        base = layers()[0]
        b = layer_by_name("B")
        c = layer_by_name("C")
        ok("图层几何回显", base and b and c and b.get("scale") == 0.5
           and c.get("offsetX") == 300, layers())

        selected = edit(action="layer", op="select", ids=[base["id"], b["id"], c["id"]])
        ok("多选三层的 selected 状态",
           selected.get("ok") is True
           and all(layer.get("selected") for layer in layers() if layer.get("id")
                   in {base["id"], b["id"], c["id"]}), selected)

        aligned = edit(action="layer", op="align", mode="left")
        b2 = layer_by_name("B")
        c2 = layer_by_name("C")
        ok("左对齐到 union 左缘", aligned.get("ok") is True
           and aligned.get("moved") >= 2
           and b2.get("offsetX") == 0 and c2.get("offsetX") == 0, aligned)

        call("POST", "/image/edit", {"action": "undo"})
        b3 = layer_by_name("B")
        c3 = layer_by_name("C")
        ok("对齐一步 undo 恢复", b3.get("offsetX") == 100 and c3.get("offsetX") == 300,
           layers())

        # 锁定 C：再次偏移后左对齐，C 不应移动。
        edit(action="layer", op="select", ids=[b["id"]])
        edit(action="move", dx=100, dy=0)
        edit(action="layer", op="select", ids=[c["id"]])
        edit(action="move", dx=50, dy=0)
        edit(action="layer", op="lock")
        locked_before = layer_by_name("C")
        edit(action="layer", op="select", ids=[base["id"], b["id"], c["id"]])
        call("POST", "/image/edit", {"action": "layer", "op": "align", "mode": "left"})
        locked_after = layer_by_name("C")
        ok("锁定层不被对齐移动",
           locked_before.get("offsetX") == locked_after.get("offsetX"), locked_after)

        # 解锁后设三个不同中心，水平分布。
        edit(action="layer", op="select", ids=[c["id"]])
        edit(action="layer", op="unlock")
        edit(action="move", dx=-250, dy=-100)
        edit(action="layer", op="select", ids=[base["id"], b["id"], c["id"]])
        edit(action="layer", op="align", mode="top")
        distributed = edit(action="layer", op="distribute", axis="horizontal")
        rows = [layer_by_name(name) for name in ("B", "C")]
        ok("分布命令执行", distributed.get("ok") is True
           and distributed.get("moved", 0) >= 1, distributed)
        all_rows = [layer_by_name(name) for name in (base.get("name"), "B", "C")]
        centers = sorted(row.get("offsetX", 0) + 250 * row.get("scale", 1)
                         for row in all_rows if row)
        ok("分布后中心等距",
           len(centers) == 3
           and abs((centers[1] - centers[0]) - (centers[2] - centers[1])) <= 1.5,
           {"rows": all_rows, "centers": centers})
    finally:
        shutil.rmtree(TMP, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\nImagePro 对齐分布 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
