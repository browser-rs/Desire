#!/usr/bin/env python3
"""PDF OCR 可搜索导出 E2E（v0.9.16 ⑦-2）。

覆盖：扫描 PDF（只有位图）→ OCR 输出新 PDF → PDFKit 能取到文本/搜索到标记；
输出不覆盖源、已存在输出拒绝。

用法：python3 tests/pdf-ocr-e2e.py
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import urllib.request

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


def compile_tool(folder, source, name):
    binary = folder / name
    run = subprocess.run(
        ["xcrun", "swiftc", str(ROOT / source), "-o", str(binary)],
        capture_output=True, text=True, timeout=120)
    if run.returncode != 0:
        return None, run.stderr[-400:]
    return binary, ""


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-pdf-ocr-"))
    try:
        scan_tool, error = compile_tool(
            folder, "tests/tools/pdf-scan-main.swift", "scan")
        ok("扫描 fixture 工具编译", scan_tool is not None, error)
        if scan_tool is None:
            raise SystemExit(1)
        png = folder / "scan.png"
        subprocess.run([str(scan_tool), str(png)], check=True,
                       capture_output=True, timeout=60)
        scan = folder / "scan.pdf"
        subprocess.run(["/usr/bin/sips", "-s", "format", "pdf",
                        str(png), "--out", str(scan)],
                       check=True, capture_output=True, timeout=60)
        text_tool, error = compile_tool(
            folder, "tests/tools/pdf-text-main.swift", "pdftext")
        ok("PDF 文本工具编译", text_tool is not None, error)
        if text_tool is None:
            raise SystemExit(1)
        before = subprocess.run([str(text_tool), str(scan)],
                                capture_output=True, text=True, timeout=60)
        ok("扫描件本身没有文本层", "SEARCHABLE" not in before.stdout, before.stdout)

        output = folder / "scan-searchable.pdf"
        made = call("POST", "/pdf/ocr-searchable",
                    {"path": str(scan), "output": str(output)})
        ok("OCR 导出成功", made.get("ok") is True, made)
        ok("页数保留", made.get("pages") == 1, made)
        ok("写入文本块", (made.get("textBlocks") or 0) > 0, made)
        after = subprocess.run([str(text_tool), str(output)],
                               capture_output=True, text=True, timeout=60)
        ok("输出可提取文本", "SEARCHABLE" in after.stdout, after.stdout)
        # v0.9.19 F15：两条 PDF OCR 路径此前不设识别语言（Vision 默认英文）。
        ok("中文扫描件识别出中文", "中文识别标记" in after.stdout, after.stdout[:600])
        again = call("POST", "/pdf/ocr-searchable",
                     {"path": str(scan), "output": str(output)})
        ok("不覆盖已有输出", again.get("ok") is not True, again)
        same = call("POST", "/pdf/ocr-searchable",
                    {"path": str(scan), "output": str(scan)})
        ok("不允许覆盖源文件", same.get("ok") is not True, same)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPDF OCR E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
