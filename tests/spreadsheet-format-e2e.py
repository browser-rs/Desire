#!/usr/bin/env python3
"""xlsx 数字格式显示 E2E（v0.9.8 件 ⑦-1）。

样式表 + 日期/百分比/货币/负数分段/内置日期/时间/未知格式回退；桥
`/spreadsheet` 同时返回原始 value 行与 display 行；Agent readSpreadsheet 的
Markdown 使用 display 文本。只读，不改文件。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/spreadsheet-format-e2e.py
（或 bash tests/run-targeted.sh spreadsheet-format）
"""

import json
import pathlib
import sys
import urllib.parse
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

CT = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"
WT = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"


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


def write_fixture(path: pathlib.Path):
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{CT}"/>'
        f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WT}"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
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
        '<sheets><sheet name="Format" sheetId="1" r:id="rId1"/></sheets></workbook>'
    )
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        "</Relationships>"
    )
    # cellXfs: 0 general / 1 yyyy-mm-dd / 2 0.00% / 3 currency /
    # 4 currency+negative parens / 5 builtin 14 / 6 yyyy-mm-dd hh:mm /
    # 7 fraction (unsupported → raw)
    styles = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<numFmts count="5">'
        '<numFmt numFmtId="164" formatCode="yyyy-mm-dd"/>'
        '<numFmt numFmtId="165" formatCode="0.00%"/>'
        '<numFmt numFmtId="166" formatCode="$#,##0.00"/>'
        '<numFmt numFmtId="167" formatCode="$#,##0.00;[Red]($#,##0.00)"/>'
        '<numFmt numFmtId="168" formatCode="yyyy-mm-dd hh:mm"/>'
        '</numFmts>'
        '<fonts count="1"><font/></fonts><fills count="1"><fill/></fills>'
        '<borders count="1"><border/></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="9"/></cellStyleXfs>'
        '<cellXfs count="8"><xf numFmtId="0"/><xf numFmtId="164"/>'
        '<xf numFmtId="165"/><xf numFmtId="166"/><xf numFmtId="167"/>'
        '<xf numFmtId="14"/><xf numFmtId="168"/><xf numFmtId="12"/></cellXfs>'
        '</styleSheet>'
    )
    sheet = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
        '<row r="1">'
        '<c r="A1" t="inlineStr"><is><t>date</t></is></c>'
        '<c r="B1" t="inlineStr"><is><t>percent</t></is></c>'
        '<c r="C1" t="inlineStr"><is><t>currency</t></is></c>'
        '<c r="D1" t="inlineStr"><is><t>negative</t></is></c>'
        '<c r="E1" t="inlineStr"><is><t>builtin</t></is></c>'
        '<c r="F1" t="inlineStr"><is><t>datetime</t></is></c>'
        '<c r="G1" t="inlineStr"><is><t>fraction</t></is></c>'
        '<c r="H1" t="inlineStr"><is><t>text</t></is></c>'
        '</row>'
        '<row r="2">'
        '<c r="A2" s="1"><v>45678</v></c>'
        '<c r="B2" s="2"><v>0.1234</v></c>'
        '<c r="C2" s="3"><v>1234.5</v></c>'
        '<c r="D2" s="4"><v>-1234.5</v></c>'
        '<c r="E2" s="5"><v>45678</v></c>'
        '<c r="F2" s="6"><v>45678.5</v></c>'
        '<c r="G2" s="7"><v>1.25</v></c>'
        '<c r="H2" t="inlineStr" s="2"><is><t>00123</t></is></c>'
        '</row>'
        '</sheetData></worksheet>'
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/styles.xml", styles)
        z.writestr("xl/worksheets/sheet1.xml", sheet)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    run = uuid.uuid4().hex[:8]
    folder = workspace / f"spreadsheet-format-e2e-{run}"
    folder.mkdir(parents=True)
    xlsx = folder / "formats.xlsx"
    csv = folder / "plain.csv"
    try:
        write_fixture(xlsx)
        csv.write_text("name,value\nA,0.5\n", encoding="utf-8")
        query = urllib.parse.urlencode({"path": str(xlsx), "maxRows": 10, "maxCols": 10})
        sheet = call("GET", f"/spreadsheet?{query}")
        rows = sheet.get("rows") or []
        display = sheet.get("displayRows") or []
        ok("表格读取成功", sheet.get("ok") is True and len(rows) == 2, sheet)
        ok("原始值保持数字 serial",
           rows[1][:4] == ["45678", "0.1234", "1234.5", "-1234.5"], rows)
        expect = ["2025-01-21", "12.34%", "$1,234.50", "($1,234.50)",
                  "2025-01-21", "2025-01-21 12:00", "1.25", "00123"]
        ok("日期/百分比/货币/负数/内置/时间",
           display[1] == expect, display[1])
        ok("未知分数格式回退原文",
           display[1][6] == "1.25" and rows[1][6] == "1.25",
           (rows[1][6], display[1][6]))
        ok("文本单元格不套数字格式",
           display[1][7] == "00123", display[1][7])
        ok("标记存在格式化显示", sheet.get("hasDisplay") is True, sheet)
        ok("日期系统默认 1900", sheet.get("date1904") is False, sheet.get("date1904"))

        csv_query = urllib.parse.urlencode({"path": str(csv), "maxRows": 10})
        csv_sheet = call("GET", f"/spreadsheet?{csv_query}")
        ok("CSV 无格式化显示 = 原始值",
           csv_sheet.get("hasDisplay") is False
           and csv_sheet.get("displayRows") == csv_sheet.get("rows"), csv_sheet)

        rel = str(xlsx.relative_to(workspace))
        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readSpreadsheet", "args": {"path": rel, "maxRows": 10},
        }]})
        text = chain.get("text") or ""
        ok("Agent readSpreadsheet 使用显示值",
           chain.get("ok") is True and "2025-01-21" in text
           and "12.34%" in text and "$1,234.50" in text, text[:400])
    finally:
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\nxlsx 数字格式 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
