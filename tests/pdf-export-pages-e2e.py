#!/usr/bin/env python3
"""「导出 PDF」按 A4 分页（v0.9.19 F16）。

旧实现把 `WKPDFConfiguration.rect` 设成全文高度：一份 10 页的文档导出来是
**一张长页**。现在走打印通道按 A4 分页。用例：长 Markdown → convertDocument
→ PDF，断言页数 > 1 且每页都是 A4。

用法：python3 tests/pdf-export-pages-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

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


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2

    folder = workspace / f"pdf-pages-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    markdown = folder / "long.md"
    lines = ["# 长文档", ""]
    for index in range(1, 220):
        lines.append(f"## 小节 {index}")
        lines.append("")
        lines.append("这是一段用于把文档撑到多页的正文。" * 4)
        lines.append("")
    markdown.write_text("\n".join(lines), encoding="utf-8")
    rel = str(markdown.relative_to(workspace))
    out_rel = str((folder / "long.pdf").relative_to(workspace))

    try:
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "convertDocument",
            "args": {"src": rel, "format": "pdf", "path": out_rel},
        }]})
        text = resp.get("text") or ""
        out = folder / "long.pdf"
        ok("Markdown → PDF 成功", out.is_file(), text[:300])
        if not out.is_file():
            return 1

        tool = folder / "pdftext"
        build = subprocess.run(["xcrun", "swiftc", str(ROOT / "tests/tools/pdf-text-main.swift"),
                                "-o", str(tool)], capture_output=True, text=True, timeout=180)
        ok("PDF 页信息工具编译", build.returncode == 0, build.stderr[-300:])
        if build.returncode != 0:
            return 1
        run = subprocess.run([str(tool), str(out), "--pages"], capture_output=True,
                             text=True, timeout=60)
        rows = [line for line in run.stdout.splitlines() if line.startswith("pages=") or line.startswith("page=")]
        pages = int(rows[0].split("=")[1]) if rows else 0
        ok("多页输出（不是一张长页）", pages > 1, f"pages={pages}")
        sizes = []
        for line in rows[1:]:
            _, dims = line.split(" ", 1)
            width, height = dims.split("x")
            sizes.append((float(width), float(height)))
        a4 = all(abs(w - 595.28) <= 2 and abs(h - 841.89) <= 2 for w, h in sizes)
        ok("每页都是 A4", sizes and a4, str(sizes[:3]))
        ok("没有超高长页", all(h < 1000 for _, h in sizes), str([h for _, h in sizes][:3]))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPDF 分页导出 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
