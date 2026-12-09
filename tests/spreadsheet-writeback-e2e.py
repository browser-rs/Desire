#!/usr/bin/env python3
"""表格写回 E2E（v0.9.3 办公 P0）：.xlsx 原地更新只替换编辑表、其余表/公式保留；
.tsv 保存用制表符而不是逗号。

走 DEBUG 桥 `/diag/tool-chain` 直接调用 Agent 工具 `editDocument`（不经模型回合），
因此不依赖假端点；夹具放在封闭实例的 agent-workspace 里（工具的路径白名单）。
前置：封闭实例在跑（run-targeted 默认起）。
用法：python3 tests/spreadsheet-writeback-e2e.py
      （或 bash tests/run-targeted.sh spreadsheet-writeback）
"""

import json
import pathlib
import shutil
import sys
import urllib.request
import uuid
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
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


CT = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"
WT = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"


def write_fixture_xlsx(path: pathlib.Path):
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
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
        '<row r="1"><c r="A1" t="inlineStr"><is><t>name</t></is></c>'
        '<c r="B1" t="inlineStr"><is><t>qty</t></is></c></row>'
        '<row r="2"><c r="A2" t="inlineStr"><is><t>apple</t></is></c><c r="B2"><v>1</v></c></row>'
        '<row r="3"><c r="A3" s="5"><v>1</v></c><c r="B3"><f>SUM(B2:B2)</f><v>1</v></c></row>'
        "</sheetData></worksheet>"
    )
    # sheet2 带公式（<f>1+1</f>）——编辑 sheet1 后必须原样保留。
    sheet2 = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
        '<row r="1"><c r="A1" t="inlineStr"><is><t>calc</t></is></c></row>'
        '<row r="2"><c r="A2"><v>2</v></c><c r="B2"><f>1+1</f><v>2</v></c>'
        '<c r="C2"><f t="shared" ref="C2:C3" si="0">A2*2</f><v>4</v></c>'
        '<c r="D2"><f t="array" ref="D2">A2+1</f><v>3</v></c></row>'
        "</sheetData></worksheet>"
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet1)
        z.writestr("xl/worksheets/sheet2.xml", sheet2)


def zip_entry(path: pathlib.Path, name: str) -> str:
    with zipfile.ZipFile(path) as z:
        return z.read(name).decode("utf-8")


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2

    run = uuid.uuid4().hex[:8]
    folder = workspace / f"spreadsheet-e2e-{run}"
    folder.mkdir(parents=True)
    xlsx = folder / "book.xlsx"
    tsv = folder / "notes.tsv"
    try:
        write_fixture_xlsx(xlsx)
        tsv.write_text("name\tqty\napple\t1\n", encoding="utf-8")

        rel_xlsx = str(xlsx.relative_to(workspace))
        rel_tsv = str(tsv.relative_to(workspace))

        # 1) .xlsx：编辑 Data 表 A2/B2（值级）。
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel_xlsx, "edits": [
                {"cell": "A2", "value": "banana"},
                {"cell": "B2", "value": "9"},
            ]},
        }]})
        text = resp.get("text") or ""
        ok("xlsx 编辑调用成功", resp.get("ok") is True and "Edited" in text, text[:200])
        ok("xlsx 响应含 .bak 说明", ".bak" in text, text[:200])

        with zipfile.ZipFile(xlsx) as z:
            ok("xlsx 压缩包完整", z.testzip() is None)
        sheet1_xml = zip_entry(xlsx, "xl/worksheets/sheet1.xml")
        sheet2_xml = zip_entry(xlsx, "xl/worksheets/sheet2.xml")
        ok("xlsx 编辑表写入新值", "banana" in sheet1_xml and ">9<" in sheet1_xml, sheet1_xml[:200])
        ok("xlsx 旧值已替换", ">apple<" not in sheet1_xml, sheet1_xml[:200])
        ok("xlsx 未编辑表公式保留", "<f>1+1</f>" in sheet2_xml, sheet2_xml[:200])
        # v0.9.4 件 7-2：编辑表内未编辑格保留公式/样式，workbook 打开重算。
        sheet1_xml = zip_entry(xlsx, "xl/worksheets/sheet1.xml")
        ok("xlsx 编辑表内公式保留", "<f>SUM(B2:B2)</f>" in sheet1_xml, sheet1_xml[:300])
        ok("xlsx 编辑表内样式保留", 'r="A3" s="5"' in sheet1_xml, sheet1_xml[:300])
        ok("xlsx 编辑格已更新", "banana" in sheet1_xml)
        ok("xlsx workbook 打开重算",
           "fullCalcOnLoad=\"1\"" in zip_entry(xlsx, "xl/workbook.xml"))
        workbook_xml = zip_entry(xlsx, "xl/workbook.xml")
        ok("xlsx 工作表名与顺序不变", 'name="Data"' in workbook_xml
           and 'name="Calc"' in workbook_xml)
        ok("xlsx .bak 已生成", (folder / "book.xlsx.bak").exists())

        # 1b) v0.9.5：按名称/序号编辑第二张表，第一张表不动。
        sheet1_before = zip_entry(xlsx, "xl/worksheets/sheet1.xml")
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel_xlsx, "sheet": "Calc", "edits": [
                {"cell": "A2", "value": "changed-calc"},
            ]},
        }]})
        calc_text = resp.get("text") or ""
        ok("xlsx 第二张表按名称编辑", "Edited" in calc_text and "sheet 2" in calc_text,
           calc_text[:240])
        calc_xml = zip_entry(xlsx, "xl/worksheets/sheet2.xml")
        ok("xlsx 第二张表写入新值", "changed-calc" in calc_xml, calc_xml[:240])
        ok("xlsx 第二张表公式保留", "<f>1+1</f>" in calc_xml, calc_xml[:240])
        ok("xlsx 第一张表未被第二次编辑改动",
           zip_entry(xlsx, "xl/worksheets/sheet1.xml") == sheet1_before)

        # 1c) v0.9.6：公式可编辑（前导 = 写成 <f>，不造假缓存值）。
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel_xlsx, "edits": [
                {"cell": "B3", "value": "=SUM(B2:B2)+1"},
            ]},
        }]})
        formula_text = resp.get("text") or ""
        ok("xlsx 公式编辑调用成功", "Edited" in formula_text, formula_text[:240])
        sheet1_xml = zip_entry(xlsx, "xl/worksheets/sheet1.xml")
        ok("xlsx 新公式写成 <f>", "<f>SUM(B2:B2)+1</f>" in sheet1_xml, sheet1_xml[:400])
        ok("xlsx 新公式不写假缓存值",
           "SUM(B2:B2)+1</f><v>" not in sheet1_xml, sheet1_xml[:400])
        ok("xlsx 公式变更后仍要求重算",
           "fullCalcOnLoad=\"1\"" in zip_entry(xlsx, "xl/workbook.xml"))

        # 1d) 共享/数组公式只读：编辑被拒绝且文件不被改写。
        sheet2_before = zip_entry(xlsx, "xl/worksheets/sheet2.xml")
        for cell in ("C2", "D2"):
            rejected = call("POST", "/diag/tool-chain", {"steps": [{
                "tool": "editDocument",
                "args": {"path": rel_xlsx, "sheet": "Calc",
                         "edits": [{"cell": cell, "value": "99"}]},
            }]})
            rejected_text = rejected.get("text") or ""
            ok(f"xlsx {cell} 共享/数组公式拒绝",
               "shared/array formula" in rejected_text, rejected_text[:300])
        ok("xlsx 拒绝后文件未被改写",
           zip_entry(xlsx, "xl/worksheets/sheet2.xml") == sheet2_before)

        # 2) .tsv：编辑后必须仍是制表符分隔（不能写 CSV）。
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel_tsv, "edits": [
                {"cell": "A2", "value": "pear"},
                {"cell": "B2", "value": "2"},
            ]},
        }]})
        ok("tsv 编辑调用成功", "Edited" in (resp.get("text") or ""), (resp.get("text") or "")[:200])
        lines = tsv.read_text(encoding="utf-8").splitlines()
        ok("tsv 保持制表符", lines and lines[0] == "name\tqty", lines)
        ok("tsv 新值写入", lines[1:] == ["pear\t2"], lines)
        ok("tsv .bak 已生成", (folder / "notes.tsv.bak").exists())
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\n表格写回 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
