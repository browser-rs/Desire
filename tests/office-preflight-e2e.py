#!/usr/bin/env python3
"""办公文件打开前兼容预检 E2E（v0.9.36 O-09）。

覆盖：docx/pptx/xlsx 只读 feature 报告（宏/嵌入对象/外链/修订/内容控件/域/
文本框/注释/图表/SmartArt/共享公式/透视表/数据验证/条件格式/合并/冻结）；
纯文件 full-editor；缺失/旧格式/非法类型/坏包错误码；不改文件不泄露正文；快照。
用法：python3 tests/office-preflight-e2e.py（run-targeted office-preflight）
前置：封闭实例。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def make_zip(path, files):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, content in files.items():
            z.writestr(name, content)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def feature_codes(report):
    return {f.get("code") for f in report.get("features") or []}


def diag_codes(report):
    return {d.get("code") for d in report.get("diagnostics") or []}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o09-preflight-"))
    try:
        rich_docx = work / "rich.docx"
        make_zip(rich_docx, {
            "word/document.xml": (
                '<w:document><w:body><w:sdt/><w:ins w:id="1"><w:r><w:t>SECRET DOC BODY</w:t></w:r></w:ins>'
                '<w:fldChar/><w:txbxContent><w:t>Hidden text</w:t></w:txbxContent>'
                '<w:hyperlink r:id="x" TargetMode="External"/></w:body></w:document>'),
            "word/comments.xml": "<w:comments/>",
            "word/commentsExtended.xml": "<w:commentsEx/>",
            "word/embeddings/oleObject1.bin": b"ole-object",
            "word/vbaProject.bin": b"macro-binary",
            "customXml/item1.xml": "<customXml/>",
        })
        plain_docx = work / "plain.docx"
        make_zip(plain_docx, {
            "word/document.xml": "<w:document><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p></w:body></w:document>",
        })
        rich_pptx = work / "rich.pptx"
        make_zip(rich_pptx, {
            "ppt/slides/slide1.xml": '<a:tbl><a:tc><a:tcPr gridSpan="2" rowSpan="1"/></a:tc></a:tbl>',
            "ppt/charts/chart1.xml": "<c:chartSpace/>",
            "ppt/diagrams/data1.xml": "<dgm:dataModel/>",
            "ppt/comments/modernComment1.xml": "<p:cmLst/>",
        })
        rich_xlsx = work / "rich.xlsx"
        make_zip(rich_xlsx, {
            "xl/worksheets/sheet1.xml": (
                '<worksheet><sheetData><c><f t="shared" si="0"/></c></sheetData>'
                '<dataValidation/><conditionalFormatting/><mergeCells/>'
                '<sheetViews><sheetView><pane xSplit="1"/></sheetView></sheetViews></worksheet>'),
            "xl/pivotTables/pivotTable1.xml": "<pivotTableDefinition/>",
            "xl/charts/chart1.xml": "<c:chartSpace/>",
        })
        hashes = {p: sha(p) for p in (rich_docx, plain_docx, rich_pptx, rich_xlsx)}

        rich = call("POST", "/documents/preflight", {"path": str(rich_docx)})
        codes = feature_codes(rich)
        ok("rich docx：识别宏/嵌入对象/外链/修订/内容控件/域/文本框/现代+旧注释",
           rich.get("ok") is True and rich.get("kind") == "docx"
           and rich.get("readOnly") is True and rich.get("editLevel") == "limited-edit"
           and {"macros", "embedded-objects", "external-links", "tracked-changes",
                "content-controls", "fields", "text-boxes", "modern-comments",
                "legacy-comments"} <= codes
           and {"macros-preserved", "readonly-features", "custom-xml"} <= diag_codes(rich)
           and "SECRET DOC BODY" not in json.dumps(rich, ensure_ascii=False)
           and "Hidden text" not in json.dumps(rich, ensure_ascii=False), rich)
        plain = call("POST", "/documents/preflight", {"path": str(plain_docx)})
        ok("plain docx：无特殊特性 → full-editor + plain-package，不返回正文",
           plain.get("ok") is True and plain.get("editLevel") == "full-editor"
           and plain.get("features") == []
           and "plain-package" in diag_codes(plain)
           and "Hello" not in json.dumps(plain, ensure_ascii=False), plain)

        pptx = call("POST", "/documents/preflight", {"path": str(rich_pptx)})
        pcodes = feature_codes(pptx)
        ok("pptx：识别图表/SmartArt/现代注释/合并单元格",
           pptx.get("ok") is True and pptx.get("kind") == "pptx"
           and pptx.get("editLevel") == "limited-edit"
           and {"charts", "smartart", "modern-comments", "merged-table-cells"} <= pcodes,
           pptx)
        xlsx = call("POST", "/documents/preflight", {"path": str(rich_xlsx)})
        xcodes = feature_codes(xlsx)
        ok("xlsx：识别共享公式/透视表/数据验证/条件格式/图表/合并/冻结窗格",
           xlsx.get("ok") is True and xlsx.get("kind") == "xlsx"
           and xlsx.get("editLevel") == "limited-edit"
           and {"shared-array-formulas", "pivot-tables", "data-validation",
                "conditional-formatting", "charts", "merged-cells",
                "freeze-panes"} <= xcodes, xlsx)

        missing = call("POST", "/documents/preflight", {"path": str(work / "nope.docx")})
        legacy = work / "legacy.doc"
        legacy.write_bytes(b"\xd0\xcf\x11\xe0old-doc")
        legacy_res = call("POST", "/documents/preflight", {"path": str(legacy)})
        txt = work / "note.txt"
        txt.write_text("plain text", encoding="utf-8")
        invalid_kind = call("POST", "/documents/preflight", {"path": str(txt)})
        bad_zip = work / "broken.docx"
        bad_zip.write_bytes(b"not-a-zip")
        bad_pkg = call("POST", "/documents/preflight", {"path": str(bad_zip)})
        empty_zip = work / "empty.docx"
        with zipfile.ZipFile(empty_zip, "w"):
            pass
        empty_res = call("POST", "/documents/preflight", {"path": str(empty_zip)})
        no_path = call("POST", "/documents/preflight", {})
        ok("错误路径/旧格式/非法类型/坏包/空包返回稳定错误码",
           missing.get("code") == "not-found"
           and legacy_res.get("code") == "encrypted-or-legacy-format"
           and invalid_kind.get("code") == "invalid-kind"
           and bad_pkg.get("code") == "invalid-package"
           and empty_res.get("code") == "invalid-package"
           and no_path.get("code") == "invalid-input",
           (missing, legacy_res, invalid_kind, bad_pkg, empty_res, no_path))

        ok("预检前后所有夹具文件字节不变（只读）",
           all(sha(p) == h for p, h in hashes.items())
           and not (work / "rich.docx.bak").exists())
        snap = call("GET", "/panel/snapshot?name=officepreflight")
        ok("officepreflight 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
