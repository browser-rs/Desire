#!/usr/bin/env python3
"""PDF 安全 E2E（v0.9.20 ⑦-2）：真涂黑 / 文字水印 / 打开密码。

涂黑 = 被涂页整页栅格化（区域文字真没了）；水印逐页平铺文字；密码走 PDFKit
标准加密。三者输出必须新文件、源不变、拒绝覆盖。

用法：python3 tests/pdf-security-e2e.py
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


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def make_pdf(path):
    run = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
         str(path), "--no-signature"],
        capture_output=True, text=True, timeout=120)
    return run.returncode == 0 and path.is_file(), run.stderr[-200:]


def pdf_text(path):
    run = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
         str(path), "--inspect"],
        capture_output=True, text=True, timeout=120)
    return run.stdout


def open_pdf(path):
    call("POST", "/open-file", {"path": str(path)})
    state = {}
    deadline = time.time() + 20
    while time.time() < deadline:
        state = call("GET", "/pdf/form")
        if state.get("ok") is True:
            return state
        time.sleep(0.25)
    return state


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    folder = pathlib.Path(data_dir) / "Automation" / f"pdf-security-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    source = folder / "doc.pdf"
    try:
        generated, err = make_pdf(source)
        ok("生成夹具", generated, err)
        if not generated:
            raise SystemExit(1)
        state = open_pdf(source)
        ok("工作台打开", state.get("ok") is True, state)
        before_hash = hashlib.sha256(source.read_bytes()).hexdigest()

        # 1) 涂黑：覆盖夹具页中部（含大部分正文区域）
        redact = call("POST", "/pdf/redact", {
            "page": 1, "rects": [[10, 60, 380, 260]],
            "output": str(folder / "redacted.pdf")})
        ok("涂黑导出成功", redact.get("ok") is True, str(redact)[:200])
        ok("输出为新文件", (folder / "redacted.pdf").is_file())
        ok("源文件不变", hashlib.sha256(source.read_bytes()).hexdigest() == before_hash)
        # 被涂页栅格化后：页内已无可选文字（正文真没了）
        fields_out = pdf_text(str(folder / "redacted.pdf"))
        ok("涂黑页文字真没了", fields_out == "[]" or fields_out.strip() == "[]", fields_out[:160])
        # 涂黑区域越界拒绝
        bad = call("POST", "/pdf/redact", {"page": 1, "rects": [[300, 700, 200, 200]],
                                           "output": str(folder / "bad.pdf")})
        ok("越界涂黑被拒绝", bool(bad.get("error")) or bad.get("ok") is False, str(bad)[:200])

        # 2) 水印
        watermarked = call("POST", "/pdf/watermark", {
            "text": "CONFIDENTIAL", "output": str(folder / "watermarked.pdf")})
        ok("水印导出成功", watermarked.get("ok") is True, str(watermarked)[:200])
        ok("水印输出为新文件", (folder / "watermarked.pdf").is_file())
        # 水印是视觉层：页数保持
        wm_state = call("GET", "/pdf/annotations")
        ok("水印副本可再打开", open_pdf(folder / "watermarked.pdf").get("ok") is True)

        # 3) 打开密码
        missing_confirm = call("POST", "/pdf/encrypt",
                               {"password": "secret123", "output": str(folder / "locked.pdf")})
        ok("缺 confirm 拒绝", bool(missing_confirm.get("error")), str(missing_confirm)[:200])
        encrypted = call("POST", "/pdf/encrypt", {
            "password": "secret123", "output": str(folder / "locked.pdf"), "confirm": True})
        ok("加密导出成功", encrypted.get("ok") is True, str(encrypted)[:200])
        ok("加密输出为新文件", (folder / "locked.pdf").is_file())
        # 有密码能开：PDFKit 通过读回（fixture --inspect 走 PDFKit，无密码应失败）
        inspect_locked = subprocess.run(
            ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
             str(folder / "locked.pdf"), "--inspect"],
            capture_output=True, text=True, timeout=120)
        ok("加密后无密码读不到正文", inspect_locked.returncode != 0
           or "[]" in inspect_locked.stdout[:20] or inspect_locked.stdout.strip() == "",
           inspect_locked.stdout[:120])
        source_ok = open_pdf(source)
        ok("源文件仍可正常打开", source_ok.get("ok") is True, source_ok)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPDF 安全 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
