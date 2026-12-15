#!/usr/bin/env python3
r"""XLSX 大表支持 E2E（v0.9.26 ⑦-1）：6,000 行可读可编辑写回保尾部、20,001 行截断、CSV 20,001 行。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/xlsx-large-sheet-e2e.py
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def write_xlsx(path, data_rows):
    ct = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '</Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
            '</Relationships>')
    workbook = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
                ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>')
    wb_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
               '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
               '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
               '</Relationships>')
    def cell(ref, text):
        esc = (str(text).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))
        return f'<c r="{ref}" t="inlineStr"><is><t>{esc}</t></is></c>'
    rows = ['<row r="1">' + "".join(cell(f"{chr(65+i)}1", h) for i, h in enumerate(
        ["id", "name", "value", "note", "flag"])) + "</row>"]
    for idx, row in enumerate(data_rows, start=2):
        rows.append(f'<row r="{idx}">' + "".join(
            cell(f"{chr(65+i)}{idx}", value) for i, value in enumerate(row)) + "</row>")
    sheet = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
             '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
             f'<dimension ref="A1:E{len(data_rows) + 1}"/><sheetData>'
             + "".join(rows) + "</sheetData></worksheet>")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", wb_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet)


def spreadsheet(path, max_rows=20000):
    return call("GET", "/spreadsheet?" + urllib.parse.urlencode(
        {"path": str(path), "sheet": 1, "maxRows": max_rows, "maxCols": 100}))


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print("✗ agent workspace 不可用")
        return 2
    folder = workspace / f"xlsx-large-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True)
    try:
        six = folder / "six-thousand.xlsx"
        big = folder / "twenty-thousand.xlsx"
        csv = folder / "twenty-thousand.csv"
        write_xlsx(six, [[f"ROW-{i}", f"name-{i}", str(i), f"note-{i}", "ok"]
                         for i in range(1, 6001)])
        write_xlsx(big, [[f"ROW-{i}", f"name-{i}", str(i), f"note-{i}", "ok"]
                         for i in range(1, 20002)])
        csv.write_text("id,name,value\n" + "".join(
            f"ROW-{i},name-{i},{i}\n" for i in range(1, 20002)), encoding="utf-8")

        started = time.time()
        read6 = spreadsheet(six)
        elapsed = time.time() - started
        rows6 = read6.get("rows") or []
        ok("6,000 行 xlsx 完整读出（6001 行含表头）",
           read6.get("ok") is True and len(rows6) == 6001
           and rows6[-1][0] == "ROW-6000" and rows6[0][0] == "id",
           (read6.get("ok"), len(rows6), rows6[-1][:2] if rows6 else None))
        ok("10k 行级读取性能预算内（6,000 行 < 3s）",
           elapsed < 3.0, f"{elapsed:.2f}s")
        ok("6,000 行第 6,000 行内容完整",
           rows6[-1][:2] == ["ROW-6000", "name-6000"] and len(rows6[-1]) == 5,
           rows6[-1] if rows6 else None)

        viewer_tab = call("POST", "/open-file", {"path": str(six)})
        time.sleep(1.2)
        after_open = call("GET", "/state")
        ok("查看器可打开 6,000 行表（实例存活/标签存在）",
           viewer_tab.get("ok") is not False and after_open.get("tabs") is not None,
           (viewer_tab, len(after_open.get("tabs") or [])))
        try:
            call("POST", "/close-tab", {"index": after_open.get("selected", 0)})
        except Exception:
            pass

        rel = str(six.relative_to(workspace))
        edited = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel, "edits": [{"cell": "A6001", "value": "EDITED-TAIL"}]},
        }]})
        ok("编辑第 6,000 行单元格成功并提示 .bak",
           edited.get("ok") is True and "Edited" in (edited.get("text") or "")
           and ".bak" in (edited.get("text") or ""), (edited.get("text") or "")[:200])
        bak = folder / "six-thousand.xlsx.bak"
        ok("保存生成 .bak 且 zip 完整（unzip -t）",
           bak.is_file() and subprocess.run(["/usr/bin/unzip", "-t", str(six)],
                                            capture_output=True).returncode == 0,
           (bak.is_file(), six.stat().st_size))
        reread = spreadsheet(six)
        rrows = reread.get("rows") or []
        ok("回读：第 1 行/第 6,000 行保留且编辑值写入，尾部不丢",
           len(rrows) == 6001 and rrows[0][0] == "id"
           and rrows[-1][0] == "EDITED-TAIL" and rrows[-1][1] == "name-6000"
           and rrows[-1][2] == "6000", rrows[-1] if rrows else None)
        raw_xml = subprocess.run(["/usr/bin/unzip", "-p", str(six),
                                  "xl/worksheets/sheet1.xml"],
                                 capture_output=True).stdout.decode("utf-8", "replace")
        ok("sheet XML 保留第 6,000 行相邻数据与 EDITED-TAIL",
           "EDITED-TAIL" in raw_xml and "ROW-5999" in raw_xml
           and "name-6000" in raw_xml, raw_xml[-200:])

        read_big = spreadsheet(big)
        big_rows = read_big.get("rows") or []
        ok("20,001 行 xlsx 在 20,000 行上限处截断（不返回第 20,001 行）",
           read_big.get("ok") is True and len(big_rows) == 20000
           and big_rows[-1][0] == "ROW-19999"
           and all(row[0] != "ROW-20001" for row in big_rows[-2:]),
           (len(big_rows), big_rows[-1][:2] if big_rows else None))
        rel_big = str(big.relative_to(workspace))
        edited_big = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel_big, "edits": [{"cell": "B2", "value": "TOP-EDIT"}]},
        }]})
        xml_big = subprocess.run(["/usr/bin/unzip", "-p", str(big),
                                  "xl/worksheets/sheet1.xml"],
                                 capture_output=True).stdout.decode("utf-8", "replace")
        ok("20,001 行 xlsx 编辑第 2 行后未载入尾部原样保留",
           edited_big.get("ok") is True and "TOP-EDIT" in xml_big
           and "ROW-20001" in xml_big and "ROW-20000" in xml_big,
           (edited_big.get("ok"), "ROW-20001" in xml_big))

        read_csv = spreadsheet(csv)
        csv_rows = read_csv.get("rows") or []
        ok("CSV 20,001 行读取同样受 20,000 行上限",
           read_csv.get("ok") is True and len(csv_rows) == 20000
           and csv_rows[-1][0] == "ROW-19999",
           (len(csv_rows), csv_rows[-1][:2] if csv_rows else None))
        csv_tab = call("POST", "/open-file", {"path": str(csv)})
        time.sleep(0.8)
        ok("CSV 大表查看器打开不崩溃",
           csv_tab.get("ok") is not False and call("GET", "/state").get("tabs") is not None,
           csv_tab)
        ok("6,000 行 xlsx 文件仍可被 unzip 校验且大小正常",
           six.stat().st_size > 10000
           and subprocess.run(["/usr/bin/unzip", "-t", str(big)],
                              capture_output=True).returncode == 0,
           (six.stat().st_size, big.stat().st_size))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nXLSX 大表 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
