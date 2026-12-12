#!/usr/bin/env python3
"""XLSX 结构读写 E2E（v0.9.19 ⑦-1）。

夹具两表：Data（3×3）与 Calc（带公式）。通过桥：
读取（空结构）→ 合并 A1:C1 / B 列宽 20 / 第 2 行高 30 / 冻结 1 行 1 列 /
A2 超链接 → 新文件；断言 sheet XML 与 rels、另一张表逐字节不变、值仍可读；
再全部清除 → 结构为空；重叠合并被拒；原地写留 .bak。

用法：python3 tests/xlsx-structure-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import sys
import tempfile
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
CT = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"
WT = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def write_fixture(path):
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{CT}"/>'
        f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WT}"/>'
        f'<Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WT}"/>'
        "</Types>"
    )
    rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        "</Relationships>"
    )
    workbook = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
        ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/>'
        '<sheet name="Calc" sheetId="2" r:id="rId2"/></sheets></workbook>'
    )
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
        "</Relationships>"
    )
    sheet1 = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<dimension ref="A1:C3"/><sheetData>'
        '<row r="1"><c r="A1" t="inlineStr"><is><t>name</t></is></c>'
        '<c r="B1" t="inlineStr"><is><t>qty</t></is></c>'
        '<c r="C1" t="inlineStr"><is><t>price</t></is></c></row>'
        '<row r="2"><c r="A2" t="inlineStr"><is><t>apple</t></is></c>'
        '<c r="B2"><v>3</v></c><c r="C2"><v>1.5</v></c></row>'
        '<row r="3"><c r="A3" t="inlineStr"><is><t>pear</t></is></c>'
        '<c r="B3"><v>5</v></c><c r="C3"><v>2</v></c></row>'
        "</sheetData></worksheet>"
    )
    sheet2 = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
        '<row r="1"><c r="A1"><v>1</v></c><c r="B1"><v>2</v></c>'
        '<c r="C1"><f>A1+B1</f><v>3</v></c></row>'
        "</sheetData></worksheet>"
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet1)
        z.writestr("xl/worksheets/sheet2.xml", sheet2)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-xlsx-structure-"))
    source = folder / "report.xlsx"
    structured = folder / "structured.xlsx"
    cleared = folder / "cleared.xlsx"
    inplace = folder / "inplace.xlsx"
    try:
        write_fixture(source)
        with zipfile.ZipFile(source) as z:
            sheet2_before = z.read("xl/worksheets/sheet2.xml")

        read = call("GET", f"/documents/spreadsheet/structure?path={source}")
        structure = read.get("structure") or {}
        ok("读取：初始结构为空", read.get("ok") is True
           and not structure.get("merges") and not structure.get("columns")
           and structure.get("frozenRows") == 0, str(read)[:240])

        edits = [
            {"op": "merge", "firstRow": 1, "firstCol": 1, "lastRow": 1, "lastCol": 3},
            {"op": "columnWidth", "index": 2, "width": 20},
            {"op": "rowHeight", "row": 2, "height": 30},
            {"op": "freeze", "rows": 1, "columns": 1},
            {"op": "hyperlink", "ref": "A2", "target": "https://example.com/x",
             "tooltip": "示例"},
        ]
        applied = call("POST", "/documents/spreadsheet/structure", {
            "path": str(source), "edits": edits, "outPath": str(structured)})
        structure = applied.get("structure") or {}
        ok("写入：新文件生成", applied.get("ok") is True and structured.is_file(),
           str(applied)[:300])
        ok("写入：合并回显", structure.get("merges") == [{
            "ref": "A1:C1", "firstRow": 1, "firstCol": 1,
            "lastRow": 1, "lastCol": 3}], str(structure.get("merges")))
        ok("写入：列宽/行高/冻结",
           any(c.get("index") == 2 and c.get("width") == 20
               for c in structure.get("columns") or [])
           and structure.get("rowHeights") == {"2": 30}
           and structure.get("frozenRows") == 1
           and structure.get("frozenColumns") == 1, str(structure)[:300])
        links = structure.get("hyperlinks") or []
        ok("写入：超链接回显", len(links) == 1 and links[0].get("target") == "https://example.com/x",
           str(links))

        with zipfile.ZipFile(structured) as z:
            sheet1 = z.read("xl/worksheets/sheet1.xml").decode()
            sheet2_after = z.read("xl/worksheets/sheet2.xml")
            rels = z.read("xl/worksheets/_rels/sheet1.xml.rels").decode()
        ok("XML：合并块", '<mergeCell ref="A1:C1"/>' in sheet1
           and 'count="1"' in sheet1, sheet1[:200])
        ok("XML：冻结窗格", 'xSplit="1" ySplit="1"' in sheet1
           and 'state="frozen"' in sheet1)
        ok("XML：列宽与行高", 'min="2" max="2" width="20"' in sheet1
           and 'r="2" ht="30"' in sheet1)
        ok("XML：超链接 rels", '<hyperlink ref="A2" r:id="rId1"' in sheet1
           and 'Target="https://example.com/x"' in rels, rels[:200])
        ok("XML：另一张表逐字节不变", sheet2_after == sheet2_before)

        values = call("GET", f"/spreadsheet?path={structured}&sheet=1")
        ok("值仍可读", values.get("ok") is True
           and (values.get("rows") or [[""]])[1][0] == "apple", str(values)[:220])

        again = call("GET", f"/documents/spreadsheet/structure?path={structured}")
        ok("重新打开：结构一致",
           (again.get("structure") or {}).get("merges")
           == (applied.get("structure") or {}).get("merges"), str(again)[:200])

        overlap = call("POST", "/documents/spreadsheet/structure", {
            "path": str(structured),
            "edits": [{"op": "merge", "firstRow": 1, "firstCol": 2,
                       "lastRow": 2, "lastCol": 2}],
            "outPath": str(folder / "overlap.xlsx")})
        ok("重叠合并被拒绝", overlap.get("ok") is not True
           and "overlap" in (overlap.get("error") or "").lower(), str(overlap)[:240])

        cleared_result = call("POST", "/documents/spreadsheet/structure", {
            "path": str(structured), "outPath": str(cleared),
            "edits": [
                {"op": "unmerge", "row": 1, "col": 2},
                {"op": "freeze", "rows": 0, "columns": 0},
                {"op": "removeHyperlink", "ref": "A2"},
                {"op": "columnWidth", "index": 2, "width": None},
                {"op": "rowHeight", "row": 2, "height": None},
            ]})
        cleared_structure = cleared_result.get("structure") or {}
        ok("清除：结构为空", cleared_result.get("ok") is True
           and not cleared_structure.get("merges")
           and not cleared_structure.get("columns")
           and not cleared_structure.get("hyperlinks")
           and cleared_structure.get("frozenRows") == 0,
           str(cleared_result)[:300])
        with zipfile.ZipFile(cleared) as z:
            sheet1 = z.read("xl/worksheets/sheet1.xml").decode()
            rels = z.read("xl/worksheets/_rels/sheet1.xml.rels").decode()
            sheet2_after = z.read("xl/worksheets/sheet2.xml")
        ok("清除：XML 块消失", "<mergeCells" not in sheet1
           and "<pane " not in sheet1 and "<hyperlinks" not in sheet1
           and "example.com" not in rels)
        ok("清除：另一张表仍不变", sheet2_after == sheet2_before)

        shutil.copyfile(structured, inplace)
        inplace_result = call("POST", "/documents/spreadsheet/structure", {
            "path": str(inplace),
            "edits": [{"op": "freeze", "rows": 2, "columns": 0}]})
        bak = pathlib.Path(str(inplace) + ".bak")
        ok("原地写：留 .bak 且生效",
           inplace_result.get("ok") is True and bak.is_file()
           and (inplace_result.get("structure") or {}).get("frozenRows") == 2,
           str(inplace_result)[:240])
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nXLSX 结构 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
