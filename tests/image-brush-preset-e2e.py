#!/usr/bin/env python3
"""ImagePro 自定义画笔预设 E2E（v0.9.9 件 ⑥-1）。

保存当前画笔 → state.list 与落盘文件 → 套用（全字段还原）→ 同名覆盖保留 id →
保留名/空名拒绝 → 删除后不可套用 → 内置 8 个不回归。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/image-brush-preset-e2e.py
（或 bash tests/run-targeted.sh image-brush-preset）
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
TAG = f"BRUSH-{int(time.time())}"
TMP = pathlib.Path(tempfile.mkdtemp(prefix="image-brush-preset-e2e-"))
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


def wait_until(fn, timeout=15):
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


def near(a, b, tol=0.002):
    try:
        return abs(float(a) - float(b)) <= tol
    except (TypeError, ValueError):
        return False


def write_png(path: pathlib.Path, width=64, height=64):
    raw = b"".join(b"\x00" + b"\xff\xff\xff" * width for _ in range(height))

    def chunk(kind, data):
        body = kind + data
        return (struct.pack(">I", len(data)) + body
                + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF))

    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b""))


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fixture = TMP / "brush-preset.png"
    store_file = pathlib.Path(data_dir) / "storage" / "imagepro.brushPresets.json"
    preset_id = None
    try:
        write_png(fixture)
        opened = call("POST", "/open-file", {"path": str(fixture)})
        ready = wait_until(lambda: (lambda s: s if (s.get("ok") and s.get("width"))
                                    else None)(state()))
        ok("ImagePro 打开夹具", ready is not None and not opened.get("error"),
           opened or ready)
        if ready is None:
            raise SystemExit(1)

        wanted = {
            "size": 73, "opacity": 0.42, "hardness": 0.66, "spacing": 0.37,
            "flow": 0.58, "roundness": 0.61, "angle": -17, "smoothing": 22,
            "pressureSize": False, "pressureFlow": True,
        }
        saved = edit(action="brushpreset", op="save", name=TAG, **wanted)
        preset = saved.get("preset") or {}
        preset_id = preset.get("id")
        settings = preset.get("settings") or {}
        ok("保存当前画笔", saved.get("ok") is True and bool(preset_id)
           and all(near(settings.get(k), v) for k, v in wanted.items()),
           saved)

        listed = edit(action="brushpreset", op="list")
        row = next((p for p in listed.get("presets") or []
                    if p.get("name") == TAG), None)
        ok("list 含用户预设", listed.get("ok") is True and row is not None,
           listed)
        st = state()
        state_row = next((p for p in st.get("userBrushPresets") or []
                          if p.get("name") == TAG), None)
        ok("state.userBrushPresets 回显", state_row is not None,
           st.get("userBrushPresets"))
        ok("预设落盘（DiskStore）",
           bool(wait_until(lambda: store_file.exists()
                           and TAG in store_file.read_text(errors="replace"))),
           str(store_file))

        # 先套内置 airbrush 把当前画笔改掉，再套用户预设：必须整组还原。
        call_edit = edit(action="brushpreset", op="apply", name="airbrush")
        before = (state().get("brush") or {})
        applied = edit(action="brushpreset", op="apply", name=TAG)
        after = (state().get("brush") or {})
        ok("套用用户预设还原全部参数",
           call_edit.get("ok") is True and applied.get("ok") is True
           and applied.get("kind") == "user"
           and all(near(after.get(k), v) for k, v in wanted.items()),
           {"before": before, "after": after, "applied": applied})

        overwritten = edit(action="brushpreset", op="save", name=TAG, hardness=0.11)
        new_row = overwritten.get("preset") or {}
        listed2 = edit(action="brushpreset", op="list")
        same = [p for p in listed2.get("presets") or [] if p.get("name") == TAG]
        ok("同名覆盖保留 id、不新增",
           new_row.get("id") == preset_id and len(same) == 1
           and near((new_row.get("settings") or {}).get("hardness"), 0.11),
           overwritten)
        edit(action="brushpreset", op="apply", name=TAG)
        ok("覆盖后套用生效",
           near((state().get("brush") or {}).get("hardness"), 0.11),
           state().get("brush"))

        reserved = edit(action="brushpreset", op="save", name="Airbrush")
        empty = edit(action="brushpreset", op="save", name="   ")
        ok("保留名/空名拒绝",
           reserved.get("ok") is not True and empty.get("ok") is not True,
           {"reserved": reserved, "empty": empty})

        deleted = edit(action="brushpreset", op="delete", name=TAG)
        gone = edit(action="brushpreset", op="apply", name=TAG)
        ok("删除后不可套用",
           deleted.get("ok") is True and gone.get("ok") is not True
           and not any(p.get("name") == TAG
                       for p in state().get("userBrushPresets") or []),
           {"deleted": deleted, "apply": gone})
        ok("删除已落盘",
           bool(wait_until(lambda: store_file.exists()
                           and TAG not in store_file.read_text(errors="replace"))),
           str(store_file))

        builtin = edit(action="brushpreset", op="apply", name="airbrush")
        brush = state().get("brush") or {}
        ok("内置预设不回归",
           builtin.get("ok") is True and builtin.get("kind") == "builtin"
           and near(brush.get("flow"), 0.25) and near(brush.get("hardness"), 0.05),
           builtin)
    finally:
        try:
            edit(action="brushpreset", op="delete", name=TAG)
        except Exception:
            pass
        shutil.rmtree(TMP, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\nImagePro 画笔预设 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
