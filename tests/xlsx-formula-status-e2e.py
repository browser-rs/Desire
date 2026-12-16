#!/usr/bin/env python3
"""XLSX 公式缓存/重算状态 E2E（v0.9.31 O-02）。

夹具含普通/共享/数组公式与缓存值、calcPr auto/manual/fullCalcOnLoad/缺失：/spreadsheet
返回 calcSettings/formulaSummary 且不改原值；查看器编辑 A1 保存后 workbook 标
fullCalcOnLoad=1、公式/旧缓存保持不伪造重算、另一张表不变；CSV 无公式；离屏快照。
前置：封闭实例。用法：python3 tests/xlsx-formula-status-e2e.py
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
CT = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"
WT = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"
SHEET1 = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<dimension ref="A1:D2"/><sheetData>
<row r="1"><c r="A1" t="inlineStr"><is><t>5</t></is></c>
<c r="B1"><f>A1*2</f><v>20</v></c>
<c r="C1"><f t="shared" ref="C1" si="0">A1+1</f><v>10</v></c>
<c r="D1"><f t="array" ref="D1">A1+2</f><v>11</v></c></row>
<row r="2"><c r="A2"><v>1</v></c></row>
</sheetData></worksheet>"""
SHEET2 = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
<row r="1"><c r="A1" t="inlineStr"><is><t>keep-me</t></is></c></row>
</sheetData></worksheet>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {str(detail)[:320]}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=6.0):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = fn()
        if last:
            return last
        time.sleep(0.12)
    return last


def write_xlsx(path, calc):
    workbook = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
                ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                f'{calc}<sheets><sheet name="Formulas" sheetId="1" r:id="rId1"/>'
                '<sheet name="Other" sheetId="2" r:id="rId2"/></sheets></workbook>')
    ctypes = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
              '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
              '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
              '<Default Extension="xml" ContentType="application/xml"/>'
              f'<Override PartName="/xl/workbook.xml" ContentType="{CT}"/>'
              f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WT}"/>'
              f'<Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WT}"/>'
              '</Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
            '</Relationships>')
    wbrels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
              '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
              '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
              '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
              '</Relationships>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ctypes)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", wbrels)
        z.writestr("xl/worksheets/sheet1.xml", SHEET1)
        z.writestr("xl/worksheets/sheet2.xml", SHEET2)


def read_sheet(path):
    q = urllib.parse.urlencode({"path": str(path), "sheet": 1, "maxRows": 10, "maxCols": 10})
    return call("GET", f"/spreadsheet?{q}")


def main() -> int:
    guard_single_dev_instance()
    if (call("GET", "/state").get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-formula-status-"))
    cached = folder / "cached.xlsx"
    manual = folder / "manual.xlsx"
    recalc = folder / "recalc.xlsx"
    missing = folder / "missing.xlsx"
    edit_copy = folder / "edit.xlsx"
    csv_path = folder / "plain.csv"
    try:
        write_xlsx(cached, '<calcPr calcId="123" calcMode="auto"/>')
        write_xlsx(manual, '<calcPr calcMode="manual" calcId="9"/>')
        write_xlsx(recalc, '<calcPr fullCalcOnLoad="1" calcMode="auto"/>')
        write_xlsx(missing, '')
        shutil.copyfile(cached, edit_copy)
        csv_path.write_text("a,b\n1,2\n", encoding="utf-8")
        source_hash = hashlib.sha256(cached.read_bytes()).hexdigest()

        r = read_sheet(cached)
        summary = r.get("formulaSummary") or {}
        calc = r.get("calcSettings") or {}
        ok("公式夹具：3 个公式（普通/共享/数组）+ 缓存值原样读出",
           r.get("ok") is True and r.get("rows", [[None]])[0][:4] == ["5", "20", "10", "11"]
           and set((r.get("formulas") or {}).keys()) == {"B1", "C1", "D1"},
           r.get("rows"))
        ok("缓存工作簿：cached-only 状态与 calcPr 字段",
           summary.get("formulaCount") == 3 and summary.get("sharedCount") == 1
           and summary.get("arrayCount") == 1 and summary.get("cachedDisplayCount") == 3
           and summary.get("status") == "cached-only" and summary.get("recalcOnOpen") is False
           and calc.get("hasCalcPr") is True and calc.get("fullCalcOnLoad") is False
           and calc.get("calcMode") == "auto" and calc.get("calcId") == "123",
           (summary, calc))
        ok("读取/解析不改源文件", hashlib.sha256(cached.read_bytes()).hexdigest() == source_hash)

        rm = read_sheet(manual)
        sm = rm.get("formulaSummary") or {}
        ok("手动计算工作簿：recalc-manual 且不冒充打开即重算",
           sm.get("status") == "recalc-manual" and sm.get("recalcOnOpen") is False,
           sm)
        rr = read_sheet(recalc)
        sr = rr.get("formulaSummary") or {}
        ok("fullCalcOnLoad 工作簿：recalc-on-open",
           sr.get("status") == "recalc-on-open" and sr.get("recalcOnOpen") is True
           and (rr.get("calcSettings") or {}).get("fullCalcOnLoad") is True,
           (sr, rr.get("calcSettings")))
        rmiss = read_sheet(missing)
        smiss = rmiss.get("formulaSummary") or {}
        ok("缺 calcPr 工作簿：安全降级 cached-only / hasCalcPr=false",
           smiss.get("status") == "cached-only"
           and (rmiss.get("calcSettings") or {}).get("hasCalcPr") is False,
           (smiss, rmiss.get("calcSettings")))
        rcsv = read_sheet(csv_path)
        scsv = rcsv.get("formulaSummary") or {}
        ok("CSV：no-formulas 且不伪称计算",
           scsv.get("formulaCount") == 0 and scsv.get("status") == "no-formulas"
           and (rcsv.get("calcSettings") or {}).get("hasCalcPr") is False,
           scsv)

        # 查看器编辑 A1 → 保存：writer 标 fullCalcOnLoad=1，不伪造公式新值，不改其他表。
        call("POST", "/navigate", {"url": str(edit_copy)})
        base = wait_until(lambda: (lambda p: p if p.get("ok") and p.get("rowCount") == 2 else None)(
            call("GET", f"/spreadsheet/panes?path={urllib.parse.quote(str(edit_copy))}&sheet=1&viewportWidth=620&viewportHeight=360&scrollX=0&scrollY=0")))
        ok("查看器打开公式工作簿", base is not None, base)
        edit = call("POST", "/spreadsheet/panes/action",
                    {"path": str(edit_copy), "sheet": 1, "action": "edit",
                     "row": 0, "col": 0, "value": "7"})
        time.sleep(0.25)
        save = call("POST", "/spreadsheet/panes/action",
                    {"path": str(edit_copy), "sheet": 1, "action": "save"})
        bak = pathlib.Path(str(edit_copy) + ".bak")
        saved = wait_until(lambda: bak.is_file(), timeout=5.0)
        ok("查看器编辑并保存生成 .bak",
           edit.get("ok") is True and save.get("ok") is True and bool(saved), (edit, save))
        with zipfile.ZipFile(edit_copy) as z:
            bad = z.testzip()
            wb = z.read("xl/workbook.xml").decode()
            sh1 = z.read("xl/worksheets/sheet1.xml").decode()
            sh2 = z.read("xl/worksheets/sheet2.xml")
        ok("保存后 workbook 设 fullCalcOnLoad 且 zip/另一表保持",
           bad is None and 'fullCalcOnLoad="1"' in wb
           and sh2 == SHEET2.encode(), (bad, "fullCalcOnLoad" in wb))
        after = read_sheet(edit_copy)
        sa = after.get("formulaSummary") or {}
        ca = after.get("calcSettings") or {}
        ok("保存后重读：recalc-on-open 且 A1=7 而 B1 缓存仍为 20（不伪造新计算值）",
           after.get("ok") is True
           and (after.get("rows") or [[None] * 4])[0][:4] == ["7", "20", "10", "11"]
           and sa.get("status") == "recalc-on-open" and sa.get("recalcOnOpen") is True
           and ca.get("fullCalcOnLoad") is True, (after.get("rows"), sa, ca))
        ok("保存后公式 XML 保留普通/共享/数组公式与旧缓存",
           all(tag in sh1 for tag in ("<f>A1*2</f>", "<v>20</v>", 't="shared"', 't="array"'))
           and (after.get("formulas") or {}).get("B1") == "A1*2",
           (after.get("formulas"), sh1[:200]))

        snap = call("GET", "/panel/snapshot?name=sheetformulastatus&width=520&height=120")
        p = pathlib.Path(snap.get("path") or "")
        ok("sheetformulastatus 离屏快照可拍且状态正确",
           p.is_file() and p.stat().st_size > 500 and snap.get("status") == "recalc-on-open"
           and snap.get("formulaCount") == 3 and snap.get("recalcOnOpen") is True, snap)
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nXLSX 公式状态 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
