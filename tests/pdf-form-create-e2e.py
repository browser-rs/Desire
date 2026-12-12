#!/usr/bin/env python3
"""PDF 表单创建 E2E（v0.9.18 ⑦-2）。

未签名 fixture → /pdf/form/create 加文本框+复选框（新文件）→
PDFKit 重新打开看到字段/类型/可填值；源不变；加密/签名与同名输出拒绝。

用法：python3 tests/pdf-form-create-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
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


def call(method, path, body=None, timeout=120):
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


def open_form(path):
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
    folder = pathlib.Path(data_dir) / "Automation" / f"pdf-create-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    source = folder / "base.pdf"
    output = folder / "with-fields.pdf"
    signed = folder / "signed.pdf"
    try:
        generated, err = make_pdf(source, unsigned=True)
        ok("生成未签名 fixture", generated, err)
        signed_ok, signed_err = make_pdf(signed, unsigned=False)
        ok("生成签名 fixture", signed_ok, signed_err)
        before = inspect(source)
        source_hash = hashlib.sha256(source.read_bytes()).hexdigest()

        created = call("POST", "/pdf/form/create", {
            "path": str(source),
            "outPath": str(output),
            "fields": [
                {"name": "E2E_Name", "type": "text", "page": 1,
                 "rect": {"x": 0.55, "y": 0.08, "width": 0.35, "height": 0.06},
                 "defaultValue": "Ada"},
                {"name": "E2E_Agree", "type": "checkbox", "page": 1,
                 "rect": {"x": 0.55, "y": 0.18, "width": 0.04, "height": 0.05},
                 "checked": True},
            ],
        })
        ok("创建字段成功", created.get("ok") is True and output.exists(),
           str(created)[:300])
        ok("源文件未变",
           hashlib.sha256(source.read_bytes()).hexdigest() == source_hash)
        fields = inspect(output)
        names = {f.get("name") for f in fields}
        ok("重新打开看到新字段", {"E2E_Name", "E2E_Agree"} <= names, str(fields)[:400])
        ok("已有字段保留", len(fields) >= len(before) + 2,
           f"{len(before)} -> {len(fields)}")

        state = open_form(output)
        form_fields = state.get("fields") or []
        text = next((f for f in form_fields if f.get("name") == "E2E_Name"), {})
        check = next((f for f in form_fields if f.get("name") == "E2E_Agree"), {})
        ok("PDFKit widget 文本字段", text.get("kind") == "text", str(text)[:200])
        ok("PDFKit widget 复选框", check.get("kind") == "checkbox", str(check)[:200])

        # v0.9.19 F14：表单控件不是批注（不进批注列表、不能被"删除批注"误删）；
        # F13：批注列表顺带暴露这个视图自己的文件。
        annotations = call("GET", "/pdf/annotations")
        ok("批注列表不含表单控件", annotations.get("count") == 0, str(annotations)[:300])
        ok("批注列表来源是当前模型的文件",
           pathlib.Path(annotations.get("modelFile") or "").name == output.name,
           str(annotations.get("modelFile")))

        filled = call("POST", "/pdf/form", {
            "name": "E2E_Name", "value": "Grace", "save": True})
        ok("新字段可填写", filled.get("ok") is not False, str(filled)[:200])
        reopened = open_form(output)
        value = next((f.get("value") for f in (reopened.get("fields") or [])
                      if f.get("name") == "E2E_Name"), None)
        ok("填写值落盘", value == "Grace", str(value))

        refused = call("POST", "/pdf/form/create", {
            "path": str(signed),
            "outPath": str(folder / "signed-out.pdf"),
            "fields": [{"name": "X", "type": "text", "page": 1,
                        "rect": {"x": 0.1, "y": 0.1, "width": 0.2, "height": 0.05}}],
        })
        ok("签名 PDF 拒绝", refused.get("ok") is False
           and "signature" in (refused.get("error") or "").lower(), str(refused))

        exists = call("POST", "/pdf/form/create", {
            "path": str(source), "outPath": str(output),
            "fields": [{"name": "Y", "type": "text", "page": 1,
                        "rect": {"x": 0.1, "y": 0.1, "width": 0.2, "height": 0.05}}],
        })
        ok("输出已存在拒绝", exists.get("ok") is False, str(exists))
        same = call("POST", "/pdf/form/create", {
            "path": str(source), "outPath": str(source),
            "fields": [{"name": "Z", "type": "text", "page": 1,
                        "rect": {"x": 0.1, "y": 0.1, "width": 0.2, "height": 0.05}}],
        })
        ok("原地覆盖拒绝", same.get("ok") is False, str(same))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPDF 表单创建 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
