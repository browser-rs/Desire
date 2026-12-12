#!/usr/bin/env python3
"""PDF 表单 flatten E2E（v0.9.14 ⑦-2）：本地 fixture，不联网。

覆盖：
  1) 未签名表单 → `/pdf/form/flatten` 生成新 PDF；源文件字节不变；
  2) 输出重开后无 Widget（表单控件已移除），页数保持；
  3) 签名域 PDF 被拒绝（不会破坏签名）；
  4) output 与源相同被拒绝。

fixture 复用 `tests/tools/pdf-form-fixture.swift`（加 --no-signature）。
用法：python3 tests/pdf-form-flatten-e2e.py
"""

import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def make_pdf(path, unsigned):
    args = ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"), str(path)]
    if unsigned:
        args.append("--no-signature")
    run = subprocess.run(args, capture_output=True, text=True, timeout=120)
    return run.returncode == 0 and path.is_file(), run.stderr[-200:]


def inspect(pdf):
    run = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
         str(pdf), "--inspect"],
        capture_output=True, text=True, timeout=120)
    for line in reversed(run.stdout.strip().splitlines()):
        try:
            return json.loads(line)
        except Exception:
            continue
    return []


def geometry(pdf):
    run = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
         str(pdf), "--geometry"],
        capture_output=True, text=True, timeout=120)
    for line in reversed(run.stdout.strip().splitlines()):
        try:
            return json.loads(line)
        except Exception:
            continue
    return []


def open_pdf(path):
    call("POST", "/open-file", {"path": str(path)})
    deadline = time.time() + 20
    state = {}
    while time.time() < deadline:
        state = call("GET", "/pdf/form")
        if state.get("ok") is True:
            return state
        time.sleep(0.25)
    return state


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(data_dir) / "Automation" / f"pdf-flatten-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    source = folder / "form.pdf"
    output = folder / "form-flattened.pdf"
    signed = folder / "signed.pdf"
    try:
        generated, err = make_pdf(source, unsigned=True)
        ok("生成未签名表单 fixture", generated, err)
        if not generated:
            raise SystemExit(1)
        state = open_pdf(source)
        ok("工作台打开源 PDF", state.get("ok") is True, state)
        ok("源 PDF 有表单字段", len(state.get("fields", [])) >= 3, state.get("fields"))
        before = hashlib.sha256(source.read_bytes()).hexdigest()

        refused_same = call("POST", "/pdf/form/flatten",
                            {"output": str(source), "confirm": True})
        ok("output 与源相同 → 拒绝", bool(refused_same.get("error")), refused_same)
        no_confirm = call("POST", "/pdf/form/flatten", {"output": str(output)})
        ok("缺 confirm → 拒绝", bool(no_confirm.get("error")), no_confirm)

        flattened = call("POST", "/pdf/form/flatten",
                         {"output": str(output), "confirm": True})
        ok("表单 flatten 成功", flattened.get("ok") is True, flattened)
        ok("输出为新文件", output.is_file())
        after = hashlib.sha256(source.read_bytes()).hexdigest()
        ok("源文件字节未变", before == after)

        fields_out = inspect(output)
        ok("输出无 Widget", fields_out == [], fields_out)

        output_state = open_pdf(output)
        ok("输出可打开", output_state.get("ok") is True, output_state)
        ok("输出重开后无表单字段", output_state.get("fields") == [], output_state.get("fields"))
        ok("页数保持", output_state.get("pageCount") == state.get("pageCount"),
           (state.get("pageCount"), output_state.get("pageCount")))

        # v0.9.20 H5：旋转 90° 的横版页——flatten 必须按**显示方向**出页
        # （宽高交换、rotation=0），不能拿未旋转的 mediaBox 去装已旋转的缩略图。
        rotated = folder / "rotated.pdf"
        rotated_gen = subprocess.run(
            ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
             str(rotated), "--no-signature", "--wide", "--rotate90"],
            capture_output=True, text=True, timeout=120)
        ok("生成旋转页 fixture", rotated_gen.returncode == 0 and rotated.is_file(),
           rotated_gen.stderr[-200:])
        open_pdf(rotated)
        rotated_flat = folder / "rotated-flat.pdf"
        flat_rot = call("POST", "/pdf/form/flatten",
                        {"output": str(rotated_flat), "confirm": True})
        ok("旋转页 flatten 成功", flat_rot.get("ok") is True, flat_rot)
        src_geo = geometry(rotated)
        out_geo = geometry(rotated_flat)
        if src_geo and out_geo:
            src = src_geo[0]
            swapped = src.get("rotation") in (90, 270)
            display_w = src.get("height") if swapped else src.get("width")
            display_h = src.get("width") if swapped else src.get("height")
            out = out_geo[0]
            ratio_src = display_w / display_h
            ratio_out = out.get("width", 1) / max(1, out.get("height", 1))
            ok("旋转页 flatten 宽高按显示方向",
               abs(ratio_out - ratio_src) < 0.03, f"{src} -> {out}")
            ok("旋转页 flatten 后 rotation=0", out.get("rotation") == 0, out)
        else:
            ok("旋转页 flatten 宽高按显示方向", False, f"{src_geo} / {out_geo}")
            ok("旋转页 flatten 后 rotation=0", False, f"{src_geo} / {out_geo}")

        signed_ok, signed_err = make_pdf(signed, unsigned=False)
        ok("生成签名 fixture", signed_ok, signed_err)
        signed_state = open_pdf(signed)
        ok("签名 PDF 打开", signed_state.get("ok") is True, signed_state)
        signed_flat = call("POST", "/pdf/form/flatten",
                           {"output": str(folder / "signed-flat.pdf"), "confirm": True})
        ok("签名 PDF → 拒绝 flatten",
           signed_flat.get("refusal") == "signed" and bool(signed_flat.get("error")),
           signed_flat)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPDF form flatten E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
