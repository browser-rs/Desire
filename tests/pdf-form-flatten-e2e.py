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
