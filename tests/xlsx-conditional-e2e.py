#!/usr/bin/env python3
r"""XLSX 条件格式 E2E（v0.9.22 ⑦-1）：桥能读出规则（颜色/阈值/操作符/dxf 填充）。

现场造一个最小 .xlsx（色阶 / 数据条 / 图标集 / 大于 100 的 dxf 填充），走
`GET /documents/xlsx/conditional` 断言解析结果。查看器渲染走同一份 Rule 模型，
UI 像素不在本脚本覆盖范围。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/xlsx-conditional-e2e.py
"""

import json
import pathlib
import sys
import tempfile
import urllib.parse
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def build_xlsx(path):
    workbook = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>'''
    workbook_rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
</Relationships>'''
    styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<dxfs count="1"><dxf><fill><patternFill><fgColor rgb="FFC6EFCE"/></patternFill></fill></dxf></dxfs>
</styleSheet>'''
    sheet = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetData>
<row r="1"><c r="A1"><v>0</v></c><c r="B1"><v>0</v></c><c r="C1"><v>0</v></c><c r="D1"><v>50</v></c></row>
<row r="2"><c r="A2"><v>50</v></c><c r="B2"><v>50</v></c><c r="C2"><v>50</v></c><c r="D2"><v>150</v></c></row>
<row r="3"><c r="A3"><v>100</v></c><c r="B3"><v>100</v></c><c r="C3"><v>100</v></c><c r="D3"><v>200</v></c></row>
</sheetData>
<conditionalFormatting sqref="A1:A3"><cfRule type="colorScale" priority="2"><colorScale>
<cfvo type="min"/><cfvo type="percentile" val="50"/><cfvo type="max"/>
<color rgb="FFF8696B"/><color rgb="FFFFEB84"/><color rgb="FF63BE7B"/></colorScale></cfRule></conditionalFormatting>
<conditionalFormatting sqref="B1:B3"><cfRule type="dataBar" priority="3"><dataBar>
<cfvo type="min"/><cfvo type="max"/><color rgb="FF638EC6"/></dataBar></cfRule></conditionalFormatting>
<conditionalFormatting sqref="C1:C3"><cfRule type="iconSet" priority="4"><iconSet iconSet="3Arrows">
<cfvo type="percent" val="0"/><cfvo type="percent" val="33"/><cfvo type="percent" val="67"/></iconSet></cfRule></conditionalFormatting>
<conditionalFormatting sqref="D1:D3"><cfRule type="cellIs" priority="1" operator="greaterThan" dxfId="0">
<formula>100</formula></cfRule></conditionalFormatting>
</worksheet>'''
    content_types = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>'''
    root_rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>'''
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", root_rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet)
        z.writestr("xl/styles.xml", styles)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    work = pathlib.Path(tempfile.mkdtemp(prefix="xlsx-conditional-"))
    book = work / "book.xlsx"
    build_xlsx(book)
    try:
        result = call("GET", "/documents/xlsx/conditional?path="
                      + urllib.parse.quote(str(book)))
        ok("规则读取成功", result.get("ok") is True and result.get("sheet") == "Data", result)
        rules = result.get("rules") or []
        by_type = {r.get("type"): r for r in rules}
        ok("四条规则齐（色阶/数据条/图标/单元格比较）",
           set(by_type) == {"colorscale", "databar", "iconset", "cellis"}, list(by_type))
        scale = by_type.get("colorscale", {})
        ok("色阶：三段颜色与范围",
           scale.get("sqref") == "A1:A3"
           and scale.get("colors") == ["F8696B", "FFEB84", "63BE7B"], scale.get("colors"))
        bar = by_type.get("databar", {})
        ok("数据条：颜色与阈值",
           bar.get("colors") == ["638EC6"] and bar.get("sqref") == "B1:B3", bar)
        icons = by_type.get("iconset", {})
        ok("图标集：类型与阈值", icons.get("iconSet") == "3Arrows"
           and len(icons.get("thresholds") or []) == 3, icons)
        cell = by_type.get("cellis", {})
        ok("单元格比较：操作符 + dxf 填充 + 公式",
           cell.get("operator") == "greaterThan" and cell.get("fill") == "C6EFCE"
           and cell.get("formulas") == ["100"], cell)
        ok("priority 排序（cellIs 第一）", rules and rules[0].get("type") == "cellis", rules[:1])
    finally:
        for item in sorted(work.rglob("*"), reverse=True):
            try:
                item.unlink() if item.is_file() else item.rmdir()
            except OSError:
                pass
        try:
            work.rmdir()
        except OSError:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\nXLSX 条件格式 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
