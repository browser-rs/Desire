#!/usr/bin/env python3
"""XLSX 原生图表写入 E2E（v0.9.17 ⑦-1）。

生成 2 张表的 .xlsx（无 drawing）→ POST /spreadsheet/chart 插入 bar →
/spreadsheet/charts 读回类型/标题；输出是新文件、源未变、sheet2 字节保留、
zip 完整性通过；不支持的 3D 类型明确报错。

用法：python3 tests/xlsx-chart-write-e2e.py
"""
import hashlib
import json
import pathlib
import shutil
import sys
import tempfile
import urllib.request
import urllib.parse
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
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


def make_workbook(path):
    ns = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
    rel_ns = 'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
    content_types = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>"""
    workbook = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {ns} {rel_ns}><sheets>
<sheet name="Sheet1" sheetId="1" r:id="rId1"/>
<sheet name="Sheet2" sheetId="2" r:id="rId2"/>
</sheets></workbook>"""
    workbook_rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
</Relationships>"""
    shared = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="4" uniqueCount="4">
<si><t>Month</t></si><si><t>Sales</t></si><si><t>Jan</t></si><si><t>Feb</t></si></sst>"""
    sheet1 = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {ns}><sheetData>
<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>
<row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>10</v></c></row>
<row r="3"><c r="A3" t="s"><v>3</v></c><c r="B3"><v>20</v></c></row>
</sheetData></worksheet>"""
    sheet2 = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {ns}><sheetData><row r="1"><c r="A1"><f>SUM(Sheet1!B2:B3)</f><v>30</v></c><c r="B1"><v>7</v></c></row><row r="2"><c r="A2"><v>1</v></c><c r="B2"><v>2</v></c></row></sheetData><extLst><ext uri="{{E2E-EXT}}"/></extLst></worksheet>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/sharedStrings.xml", shared)
        z.writestr("xl/worksheets/sheet1.xml", sheet1)
        z.writestr("xl/worksheets/sheet2.xml", sheet2)
    return sheet1, sheet2


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-xlsx-chart-write-"))
    source = folder / "report.xlsx"
    output = folder / "report-chart.xlsx"
    try:
        make_workbook(source)
        source_hash = hashlib.sha256(source.read_bytes()).hexdigest()
        with zipfile.ZipFile(source) as z:
            sheet2_before = z.read("xl/worksheets/sheet2.xml")

        result = call("POST", "/spreadsheet/chart", {
            "path": str(source), "range": "A1:B3", "type": "bar",
            "title": "Sales 2026", "outPath": str(output),
        })
        ok("插入图表成功", result.get("ok") is True and output.exists(), str(result))
        ok("源文件未变", hashlib.sha256(source.read_bytes()).hexdigest() == source_hash)
        ok("输出含 chart1", result.get("chartPath") == "xl/charts/chart1.xml",
           str(result))

        with zipfile.ZipFile(output) as z:
            names = set(z.namelist())
            ok("zip 完整性", z.testzip() is None)
            ok("新增 chart/drawing",
               "xl/charts/chart1.xml" in names
               and "xl/drawings/drawing1.xml" in names)
            ok("sheet1 挂上 drawing",
               b"<drawing" in z.read("xl/worksheets/sheet1.xml"))
            ok("sheet2 字节保留", z.read("xl/worksheets/sheet2.xml") == sheet2_before)

        # v0.9.19 F17：含 extLst 的工作表上，<drawing> 必须排在 <extLst> 之前。
        second_out = folder / "report-chart-sheet2.xlsx"
        second = call("POST", "/spreadsheet/chart", {
            "path": str(source), "sheet": "Sheet2", "range": "A1:B2", "type": "bar",
            "title": "Sheet2", "outPath": str(second_out),
        })
        ok("表 2 插入图表成功", second.get("ok") is True and second_out.exists(),
           str(second)[:240])
        if second_out.exists():
            with zipfile.ZipFile(second_out) as z:
                sheet2_after = z.read("xl/worksheets/sheet2.xml").decode("utf-8")
            drawing_at = sheet2_after.find("<drawing")
            ext_at = sheet2_after.find("<extLst")
            ok("drawing 排在 extLst 之前", 0 <= drawing_at < ext_at,
               f"drawing={drawing_at} extLst={ext_at}")

        charts = call("GET", "/spreadsheet/charts?path=" + urllib.parse.quote(str(output)))
        cards = charts.get("charts") or []
        ok("读回 bar 图表", bool(cards) and cards[0].get("type") == "bar", str(charts)[:400])
        ok("读回标题", bool(cards) and cards[0].get("title") == "Sales 2026",
           str(cards)[:400])

        bad = call("POST", "/spreadsheet/chart", {
            "path": str(source), "range": "A1:B3", "type": "bar3D",
            "outPath": str(folder / "bad.xlsx"),
        })
        ok("3D 类型明确拒绝", bad.get("ok") is False
           and "Unsupported chart type" in (bad.get("error") or ""), str(bad))

        existing = call("POST", "/spreadsheet/chart", {
            "path": str(source), "range": "A1:B3", "type": "bar",
            "outPath": str(output),
        })
        ok("输出已存在拒绝", existing.get("ok") is False, str(existing))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nXLSX 图表写入 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
