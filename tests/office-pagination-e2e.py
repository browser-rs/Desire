#!/usr/bin/env python3
"""打印分页核心与 PDF 块边界 E2E（v0.9.35 O-08）。

覆盖：Markdown → PDF 按 DOM 块边界分页（A4 页、表格行/段落不切断、长 pre
拆分记录 splitCount）、空内容/无线索退回 geometric-fallback；白板多卡 PDF
块边界或显式 geometric-fallback 告警 + complete 字段；文本/页数回读。
用法：python3 tests/office-pagination-e2e.py（run-targeted office-pagination）
前置：封闭实例 + xcrun swiftc。不占前台、不联网。
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE_HELPER = r'''
import Foundation
import PDFKit
guard CommandLine.arguments.count > 1,
      let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else {
    print("ERROR"); exit(1)
}
print("pages=\(doc.pageCount)")
for i in 0..<doc.pageCount {
    let page = doc.page(at: i)!
    let box = page.bounds(for: .mediaBox)
    print("PAGE_BEGIN \(i + 1) \(Int(box.width.rounded())) \(Int(box.height.rounded()))")
    print(page.string ?? "")
    print("PAGE_END \(i + 1)")
}
'''


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=240):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def parse_pages(text):
    pages = []
    for block in text.split("PAGE_BEGIN ")[1:]:
        head, rest = block.split("\n", 1)
        parts = head.split()
        body = rest.split("\nPAGE_END", 1)[0] if "\nPAGE_END" in rest else rest
        pages.append({"no": int(parts[0]), "width": int(parts[1]),
                      "height": int(parts[2]), "text": body})
    return pages


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o08-"))
    try:
        helper_src = work / "pages.swift"
        helper_bin = work / "pages"
        helper_src.write_text(PAGE_HELPER, encoding="utf-8")
        build = subprocess.run(["xcrun", "swiftc", str(helper_src), "-o", str(helper_bin)],
                               capture_output=True, text=True, timeout=180)
        ok("编译 PDF 页读取工具", build.returncode == 0, build.stderr[-300:])
        if build.returncode != 0:
            return 1

        # 长 Markdown：段落 + 表格行 + 长代码块
        lines = ["# Pagination Fixture", ""]
        for i in range(1, 61):
            lines.append(f"PARA-{i:03d} " + "打印分页检查段落内容。" * 6 + f" TAIL-{i:03d}")
            lines.append("")
        lines.append("| Row | Value |")
        lines.append("| --- | --- |")
        for i in range(1, 41):
            lines.append(f"| ROW-{i:03d} | VALUE-{i:03d} |")
        lines.append("")
        lines.append("```text")
        for i in range(1, 261):
            lines.append(f"CODE-LINE-{i:03d} long pre block content")
        lines.append("```")
        md = work / "long.md"
        md.write_text("\n".join(lines), encoding="utf-8")
        out_pdf = work / "long.pdf"
        res = call("POST", "/diag/office-markdown", {
            "path": str(md), "output": str(out_pdf), "format": "pdf"}, timeout=240)
        ok("Markdown → PDF 成功且标 block-boundary 分页",
           res.get("ok") is True and out_pdf.is_file()
           and res.get("pagination") == "block-boundary" and (res.get("pages") or 0) >= 2,
           res)
        pages = []
        if out_pdf.is_file() and res.get("pagination") == "block-boundary":
            run = subprocess.run([str(helper_bin), str(out_pdf)], capture_output=True,
                                 text=True, timeout=120)
            pages = parse_pages(run.stdout)
            ok("PDF 页数与响应一致、每页 A4",
               len(pages) == res.get("pages")
               and all(abs(p["width"] - 595) <= 2 and abs(p["height"] - 842) <= 2
                       for p in pages),
               [(p["width"], p["height"]) for p in pages[:3]])
            joined = "\n".join(p["text"] for p in pages)
            counts_para = {i: len(re.findall(rf"PARA-{i:03d}", joined)) for i in range(1, 61)}
            counts_row = {i: len(re.findall(rf"ROW-{i:03d}", joined)) for i in range(1, 41)}
            counts_code = {i: len(re.findall(rf"CODE-LINE-{i:03d}", joined)) for i in range(1, 261)}
            bad_para = {k: v for k, v in counts_para.items() if v != 1}
            bad_row = {k: v for k, v in counts_row.items() if v != 1}
            bad_code = {k: v for k, v in counts_code.items() if v != 1}
            ok("全部段落/表格行/代码行均存在且不重复",
               not bad_para and not bad_row and not bad_code,
               {"para": bad_para, "row": bad_row, "code": dict(list(bad_code.items())[:10]),
                "pages": len(pages), "sample": [p["text"][:160] for p in pages[:2]]})
            broken_para = []
            for i in range(1, 61):
                page = next((p["text"] for p in pages if f"PARA-{i:03d}" in p["text"]), "")
                if f"TAIL-{i:03d}" not in page:
                    broken_para.append(i)
            ok("段落原子：每段起止标记在同一页（不被页边界切断）", not broken_para,
               broken_para[:10])
            row_intact = True
            for i in range(1, 41):
                page = next((p["text"] for p in pages if f"ROW-{i:03d}" in p["text"]), "")
                if f"VALUE-{i:03d}" not in page:
                    row_intact = False
                    break
            ok("表格行原子：行名与值在同一页", row_intact)
            ok("长 pre 超高拆分记录 splitCount/splitIDs",
               (res.get("splitCount") or 0) >= 1 and len(res.get("splitIDs") or []) >= 1,
               (res.get("splitCount"), res.get("splitIDs")))
            ok("分页结果带 avoidedSplits（插页避切��",
               isinstance(res.get("avoidedSplits"), int) and res.get("avoidedSplits") >= 0,
               res.get("avoidedSplits"))

        # 空/无块内容 → 明确 geometric-fallback
        blank = work / "blank.md"
        blank.write_text("   \n\n", encoding="utf-8")
        blank_pdf = work / "blank.pdf"
        fallback = call("POST", "/diag/office-markdown", {
            "path": str(blank), "output": str(blank_pdf), "format": "pdf"}, timeout=120)
        ok("无线索/空内容退回几何切片并标 geometric-fallback + reason",
           fallback.get("ok") is True and fallback.get("pagination") == "geometric-fallback"
           and bool(fallback.get("fallbackReason")), fallback)

        # 白板多卡 PDF：优先块边界，坐标不稳时明确 fallback 告警
        call("POST", "/agent/new", {})
        blocks = []
        for i in range(1, 13):
            blocks.append({
                "type": "note",
                "title": f"Card {i:02d}",
                "content": f"WB-CARD-{i:02d} " + "白板卡片分页检查内容。" * 6,
                "height": 150,
            })
        rendered = call("POST", "/whiteboard", {"action": "render",
                                                "title": "Pagination Board",
                                                "blocks": blocks})
        ok("创建多卡白板", rendered.get("ok") is True, rendered)
        wb_dir = work / "wb"
        wb = call("POST", "/whiteboard/export", {
            "format": "pdf", "dir": str(wb_dir)}, timeout=240)
        wb_pdf = pathlib.Path(((wb.get("files") or [{}])[0]).get("path") or "")
        wb_ok = wb.get("ok") is True and wb_pdf.is_file() and (wb.get("pages") or 0) >= 1
        ok("白板 PDF 导出成功且包含分页模式/avoided/split 字段",
           wb_ok and wb.get("pagination") in ("block-boundary", "geometric-fallback")
           and isinstance(wb.get("avoidedSplits"), int)
           and isinstance(wb.get("splitCount"), int), wb)
        if wb.get("pagination") == "geometric-fallback":
            ok("白板 fallback：明确告警且 complete=false（不静默假称块保持）",
               "pagination-geometric-fallback" in (wb.get("warnings") or [])
               and wb.get("complete") is False, wb)
        else:
            ok("白板块边界分页：成功时 warnings 不含 fallback 且页数为 A4",
               "pagination-geometric-fallback" not in (wb.get("warnings") or [])
               and wb.get("complete") is True, wb)
        if wb_pdf.is_file():
            run = subprocess.run([str(helper_bin), str(wb_pdf)], capture_output=True,
                                 text=True, timeout=120)
            wpages = parse_pages(run.stdout)
            ok("白板 PDF 为有效 A4 页且页数与响应一致（栅格整板，不宣称文本层）",
               len(wpages) == (wb.get("pages") or 0) and len(wpages) >= 1
               and all(abs(p["width"] - 595) <= 2 and abs(p["height"] - 842) <= 2
                       for p in wpages)
               and wb_pdf.stat().st_size > 1000,
               [(p["width"], p["height"]) for p in wpages[:3]])
    finally:
        try:
            call("POST", "/whiteboard", {"action": "clear"})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
