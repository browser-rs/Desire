#!/usr/bin/env python3
"""XLSX 冻结窗格实际显示 E2E（v0.9.30 ⑦-1）。

真实 Viewer 打开夹具，经 /spreadsheet/panes 注入 viewport/scroll 并读取同一布局帧：
四区固定/滚动几何、原始 CellRef 命中、隐藏列/行高过滤、跨边界合并只读降级、
排序/筛选仅作用非冻结原始行 ID、无冻结 R=0 与 CSV 旧首行、超视口 50% 降级与
放大恢复、命中后经 Viewer 真实编辑/保存并核对 XML 未改合并/pane/另一张表、
离屏快照 PNG。所有动作在封闭实例内，自动清理临时夹具。

用法：python3 tests/sheet-frozen-panes-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh），桥 127.0.0.1:8799。
"""
import hashlib
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.parse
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


def wait_until(fn, timeout=6.0, interval=0.1):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    return last


def panes(path, *, sheet=1, vw=700, vh=420, sx=0, sy=0, hit=None, live_scroll=False):
    params = {"path": str(path), "sheet": sheet,
              "viewportWidth": vw, "viewportHeight": vh,
              "scrollX": sx, "scrollY": sy}
    if hit is not None:
        params["hitX"], params["hitY"] = hit
    if live_scroll:
        params["liveScroll"] = 1
    return call("GET", "/spreadsheet/panes?" + urllib.parse.urlencode(params))


def action(path, body, sheet=1):
    payload = {"path": str(path), "sheet": sheet}
    payload.update(body)
    return call("POST", "/spreadsheet/panes/action", payload)


def wait_viewer(path, expected_rows, sheet=1):
    def probe():
        r = panes(path, sheet=sheet, vw=700, vh=420, sx=0, sy=0)
        if r.get("ok") and r.get("rowCount") == expected_rows:
            return r
        return None
    return wait_until(probe, timeout=10.0, interval=0.15)


def cell_in(payload, row, col):
    for cell in payload.get("cells") or []:
        if cell.get("row") == row and cell.get("col") == col:
            return cell
    return None


def center(cell):
    rect = cell["rect"]
    return rect["x"] + rect["width"] / 2, rect["y"] + rect["height"] / 2


def make_xlsx(path, rows, sheet_xml_extra="", sheet2_xml=None, with_pane=False, cols_xml="",
              row_attrs=None):
    row_attrs = row_attrs or {}
    sheet_rows = []
    for r in range(1, rows + 1):
        attrs = row_attrs.get(r, "")
        cells = []
        for c in range(1, 9):
            if r == 1:
                value = ["Region", "Owner", "Plan", "Q1", "Q2", "Q3", "Q4", "Q5"][c - 1]
            elif r == 2:
                value = ["North", "Ada", "Plus", "120", "135", "150", "160", "170"][c - 1]
            else:
                value = f"R{r}C{c}"
                if r >= 3 and c == 1:
                    value = str(1000 + (r - 1))  # 原始行下标 r-1
                if r == 11 and c == 4:
                    value = "needle-row10"
            cells.append(f'<c r="{chr(64 + c)}{r}" t="inlineStr"><is><t>{value}</t></is></c>')
        sheet_rows.append(f'<row r="{r}"{attrs}>' + "".join(cells) + "</row>")
    pane = ('<pane xSplit="2" ySplit="2" topLeftCell="C3" activePane="bottomRight" state="frozen"/>'
            if with_pane else "")
    sheet1 = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        f'<dimension ref="A1:H{rows}"/>'
        '<sheetViews><sheetView tabSelected="1" workbookViewId="0">'
        f'{pane}</sheetView></sheetViews>'
        '<sheetFormatPr defaultRowHeight="24"/>'
        f'{cols_xml}'
        '<sheetData>' + "".join(sheet_rows) + '</sheetData>'
        f'{sheet_xml_extra}'
        '</worksheet>'
    )
    sheet2 = sheet2_xml or (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>guard-sheet</t></is></c>'
        '</row></sheetData></worksheet>'
    )
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{CT}"/>'
        f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WT}"/>'
        f'<Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WT}"/>'
        '</Types>'
    )
    rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>'
    )
    workbook = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
        ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/>'
        '<sheet name="Other" sheetId="2" r:id="rId2"/></sheets></workbook>'
    )
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
        '</Relationships>'
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet1)
        z.writestr("xl/worksheets/sheet2.xml", sheet2)


def write_unfrozen(path):
    rows = [
        ("Name", "Kind", "Score", "Note"),
        ("Row 1", "alpha", "10", "first"),
        ("Row 2", "beta", "20", "second"),
        ("Row 3", "gamma", "30", "third"),
        ("Row 4", "delta", "40", "fourth"),
        ("Row 5", "epsilon", "50", "fifth"),
    ]
    row_xml = []
    for r, row in enumerate(rows, start=1):
        cells = "".join(
            f'<c r="{chr(64 + c)}{r}" t="inlineStr"><is><t>{value}</t></is></c>'
            for c, value in enumerate(row, start=1))
        row_xml.append(f'<row r="{r}">{cells}</row>')
    sheet = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<dimension ref="A1:D6"/><sheetData>' + "".join(row_xml) + '</sheetData></worksheet>'
    )
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{CT}"/>'
        f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WT}"/>'
        '</Types>'
    )
    rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>'
    )
    workbook = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
        ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Plain" sheetId="1" r:id="rId1"/></sheets></workbook>'
    )
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>'
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet)


def png_size(path):
    data = pathlib.Path(path).read_bytes()
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    width, height = struct.unpack(">II", data[16:24])
    return width, height, len(data)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-sheet-panes-"))
    source = folder / "frozen-rich.xlsx"
    work = folder / "frozen-work.xlsx"
    unfrozen = folder / "unfrozen.xlsx"
    csv_path = folder / "legacy.csv"
    try:
        # 冻结 2 行/2 列；隐藏第 2 列；行高 28/34；跨行/跨列合并各一 + 主区普通合并。
        cols_xml = (
            '<cols>'
            '<col min="1" max="1" width="14" customWidth="1"/>'
            '<col min="2" max="2" width="9" hidden="1"/>'
            '<col min="3" max="3" width="14" customWidth="1"/>'
            '<col min="4" max="4" width="14" customWidth="1"/>'
            '<col min="5" max="5" width="16" customWidth="1"/>'
            '<col min="6" max="8" width="12" customWidth="1"/>'
            '</cols>'
        )
        merge_xml = (
            '<mergeCells count="3">'
            '<mergeCell ref="A1:C1"/><mergeCell ref="C2:C3"/><mergeCell ref="E4:F4"/>'
            '</mergeCells>'
        )
        row_attrs = {1: ' ht="28" customHeight="1"', 3: ' ht="34" customHeight="1"'}
        make_xlsx(source, 32, sheet_xml_extra=merge_xml, with_pane=True,
                  cols_xml=cols_xml, row_attrs=row_attrs)
        shutil.copyfile(source, work)
        source_hash = hashlib.sha256(source.read_bytes()).hexdigest()
        with zipfile.ZipFile(source) as z:
            other_before = z.read("xl/worksheets/sheet2.xml")
        write_unfrozen(unfrozen)
        csv_path.write_text("Name,Value\nOne,1\nTwo,2\nThree,3\n", encoding="utf-8")

        nav = call("POST", "/navigate", {"url": str(work)})
        ok("打开 XLSX 进入表格查看器", nav.get("ok") is True and nav.get("viewer") is True, str(nav)[:200])
        base = wait_viewer(work, 32)
        ok("实时 Viewer 布局就绪", bool(base and base.get("ok")), str(base)[:160] if base else "timeout")

        ok("四区原始坐标：R=2/C=2 钳制并在主体从原始行 2 开始",
           base.get("frozenRows") == 2 and base.get("frozenColumns") == 2
           and base.get("topRowIndices") == [0, 1]
           and base.get("bodyRowIndices") == list(range(2, 32))
           and base.get("fallbackReason") is None
           and base.get("legacyHeaderPinned") is False,
           str({k: base.get(k) for k in ["frozenRows", "frozenColumns", "topRowIndices", "bodyRowIndices", "fallbackReason"]})[:240])

        reg = base["regions"]
        ok("行号栏独立不计列：topLeft/main 几何与冻结宽高一致",
           base["rowHeaderWidth"] == 34
           and reg["topLeft"]["width"] > 0 and reg["left"]["width"] == reg["topLeft"]["width"]
           and reg["main"]["x"] == base["rowHeaderWidth"] + base["frozenWidth"]
           and reg["top"]["x"] == reg["main"]["x"]
           and reg["topLeft"]["y"] == 0 and reg["main"]["y"] == base["topHeight"]
           and reg["rowHeaderTop"]["width"] == 34 and reg["rowHeaderBody"]["width"] == 34,
           str(reg)[:260])

        ok("隐藏列按原索引过滤尺寸且边界仍为原始 C=2",
           base.get("hiddenColumns") == [1]
           and 1 not in base.get("visibleColumnIndices", [])
           and all(c["col"] != 1 for c in base.get("cells", []))
           and base.get("frozenWidth", 0) > 0
           and cell_in(base, 0, 0) is not None
           and cell_in(base, 0, 2) is not None,
           str({k: base.get(k) for k in ["hiddenColumns", "visibleColumnIndices", "frozenWidth"]})[:240])

        h0 = cell_in(base, 0, 0)
        h2 = cell_in(base, 2, 2)
        ok("行高原始映射：首行 28*4/3、原始第 3 行 34*4/3",
           abs(h0["rect"]["height"] - 28 * 4 / 3) < 0.02
           and abs(h2["rect"]["height"] - 34 * 4 / 3) < 0.02,
           f"{h0['rect'] if h0 else None} {h2['rect'] if h2 else None}")

        dm = base.get("degradedMerges", [])
        a1 = cell_in(base, 0, 0)
        c1 = cell_in(base, 0, 2)
        c2 = cell_in(base, 1, 2)
        c3 = cell_in(base, 2, 2)
        e4 = cell_in(base, 3, 4)
        f4 = cell_in(base, 3, 5)
        ok("跨冻结边界合并只读降级：A1:C1 / C2:C3 整范围只读且仅 anchor 显示值",
           len(dm) == 2
           and all(c is not None for c in [a1, c1, c2, c3])
           and a1["degradedMerge"] and a1["readOnly"] and a1["showsValue"]
           and c1["degradedMerge"] and c1["readOnly"] and not c1["showsValue"]
           and c2["degradedMerge"] and c2["readOnly"] and c2["showsValue"]
           and c3["degradedMerge"] and c3["readOnly"] and not c3["showsValue"],
           str({"dm": dm, "a1": a1, "c1": c1, "c2": c2, "c3": c3})[:360])

        ok("主体内普通合并保留跨列渲染、覆盖格不显示值",
           e4 is not None and f4 is not None
           and not e4["degradedMerge"] and not e4["readOnly"]
           and e4["showsValue"] and e4["mergeSpanColumns"] == 2
           and f4["coveredByMerge"] and f4["readOnly"] and not f4["showsValue"]
           and e4["rect"]["width"] > f4["rect"]["width"],
           str({"e4": e4, "f4": f4})[:260])

        scrolled = panes(work, sx=70, sy=90)
        ok("滚动后仍无降级", scrolled.get("fallbackReason") is None, str(scrolled.get("fallbackReason")))
        s00 = cell_in(scrolled, 0, 0)
        s03 = cell_in(scrolled, 0, 3)
        s50 = cell_in(scrolled, 5, 0)
        s53 = cell_in(scrolled, 5, 3)
        ok("四区滚动关系：固定格 rect 不变，顶只横移、左只纵移、主体双移",
           s00 is not None and s03 is not None and s50 is not None and s53 is not None
           and s00["rect"] == cell_in(base, 0, 0)["rect"]
           and abs(s03["rect"]["x"] - (cell_in(base, 0, 3)["rect"]["x"] - 70)) < 1e-6
           and abs(s03["rect"]["y"] - cell_in(base, 0, 3)["rect"]["y"]) < 1e-6
           and abs(s50["rect"]["x"] - cell_in(base, 5, 0)["rect"]["x"]) < 1e-6
           and abs(s50["rect"]["y"] - (cell_in(base, 5, 0)["rect"]["y"] - 90)) < 1e-6
           and abs(s53["rect"]["x"] - (cell_in(base, 5, 3)["rect"]["x"] - 70)) < 1e-6
           and abs(s53["rect"]["y"] - (cell_in(base, 5, 3)["rect"]["y"] - 90)) < 1e-6,
           str({"s00": s00 and s00["rect"], "s03": s03 and s03["rect"],
                "s50": s50 and s50["rect"], "s53": s53 and s53["rect"]})[:360])

        hit_expect = []
        for cell in [s00, s03, s50, s53]:
            hx, hy = center(cell)
            hit_expect.append((cell, panes(work, sx=70, sy=90, hit=(hx, hy)).get("hit")))
        ok("命中测试返回原始 CellRef（固定/顶/左/主体中心点）",
           all(hit and hit["row"] == cell["row"] and hit["col"] == cell["col"]
               for cell, hit in hit_expect)
           and hit_expect[0][1]["zone"] == "top-left"
           and hit_expect[0][1]["readOnly"] is True
           and hit_expect[3][1]["zone"] == "main",
           str([(c["row"], c["col"], h) for c, h in hit_expect])[:360])

        # 排序/筛选：冻结行不参与，主体按原始行下标映射。
        act = action(work, {"action": "sort", "column": 0, "ascending": False})
        sorted_frame = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == list(range(31, 1, -1)) else None)(
                panes(work)), timeout=4.0)
        ok("排序仅作用非冻结行：降序 body 原始下标 31→2、顶部仍 [0,1]",
           act.get("ok") is True and sorted_frame is not None
           and sorted_frame.get("topRowIndices") == [0, 1]
           and cell_in(sorted_frame, 0, 0) is not None,
           str(act)[:160])

        action(work, {"action": "filter", "text": "needle-row10"})
        filtered = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == [10] else None)(panes(work)),
            timeout=4.0)
        ok("筛选仅保留匹配主体原始行，冻结行仍显示",
           filtered is not None and filtered.get("topRowIndices") == [0, 1]
           and cell_in(filtered, 10, 3) is not None
           and cell_in(filtered, 0, 0) is not None
           and 0 in filtered.get("visibleRowIndices", [])
           and 1 in filtered.get("visibleRowIndices", []),
           str(filtered.get("bodyRowIndices") if filtered else None))

        action(work, {"action": "filter", "text": "zzz-no-such-row"})
        empty = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == [] else None)(panes(work)),
            timeout=4.0)
        ok("过滤无匹配：冻结行保留、主体为空且不显示任何非冻结行",
           empty is not None and empty.get("topRowIndices") == [0, 1]
           and all(c["row"] < 2 for c in empty.get("cells", []))
           and cell_in(empty, 0, 0) is not None,
           str(empty.get("visibleRowIndices") if empty else None))

        action(work, {"action": "filter", "text": ""})
        kept_sort = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == list(range(31, 1, -1)) else None)(
                panes(work)), timeout=4.0)
        ok("清除筛选保留当前排序映射", kept_sort is not None)
        action(work, {"action": "sort", "column": None, "ascending": True})
        restored_order = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == list(range(2, 32)) else None)(
                panes(work)), timeout=4.0)
        ok("清除排序后恢复主体原始顺序映射", restored_order is not None)

        # 命中主体格 → 经 Viewer 真实编辑路径写 buffer → save 写回原始坐标 XML。
        scrolled = panes(work, sx=70, sy=90)
        target = cell_in(scrolled, 5, 3)
        hx, hy = center(target)
        hit = panes(work, sx=70, sy=90, hit=(hx, hy)).get("hit")
        edit = action(work, {"action": "edit", "row": hit["row"], "col": hit["col"],
                             "value": "D1-EDIT-42"})
        time.sleep(0.35)
        save = action(work, {"action": "save"})
        bak = pathlib.Path(str(work) + ".bak")
        saved = wait_until(lambda: bak.is_file(), timeout=4.0, interval=0.12)
        ok("命中原始 CellRef 后经 Viewer 编辑并保存为 .bak + 原子写",
           hit is not None and hit["row"] == 5 and hit["col"] == 3
           and edit.get("ok") is True and save.get("ok") is True
           and bool(saved) and bak.is_file(),
           str({"hit": hit, "edit": edit, "save": save, "bak": bak.is_file()})[:260])

        with zipfile.ZipFile(work) as z:
            bad = z.testzip()
            sheet1_after = z.read("xl/worksheets/sheet1.xml").decode()
            sheet2_after = z.read("xl/worksheets/sheet2.xml")
        import re
        d6 = re.search(r'<c r="D6"[^>]*>.*?</c>', sheet1_after)
        ok("写回坐标 D6 且原合并/pane XML 不变、另一张表逐字节不变、zip 完好",
           bad is None
           and d6 is not None and "D1-EDIT-42" in d6.group(0)
           and '<mergeCell ref="A1:C1"/>' in sheet1_after
           and '<mergeCell ref="C2:C3"/>' in sheet1_after
           and '<mergeCell ref="E4:F4"/>' in sheet1_after
           and 'xSplit="2" ySplit="2"' in sheet1_after
           and sheet2_after == other_before,
           str({"d6": d6.group(0) if d6 else None, "zip": bad})[:260])
        ok(".bak 等于保存前的源副本，浏览/诊断未改源夹具",
           bak.read_bytes() == source.read_bytes()
           and hashlib.sha256(source.read_bytes()).hexdigest() == source_hash)

        readback = call("GET", f"/spreadsheet?path={urllib.parse.quote(str(work))}&sheet=1&maxRows=6&maxCols=5")
        ok("保存后重读原始坐标值一致",
           readback.get("ok") is True
           and (readback.get("rows") or [[None] * 5] * 6)[5][3] == "D1-EDIT-42",
           str(readback)[:300])

        struct = call("GET", f"/documents/spreadsheet/structure?path={urllib.parse.quote(str(work))}&sheet=1")
        st = struct.get("structure") or {}
        ok("结构回读冻结 2/2 与 3 个合并保持不变",
           struct.get("ok") is True and st.get("frozenRows") == 2
           and st.get("frozenColumns") == 2 and len(st.get("merges") or []) == 3,
           str(st)[:240])

        # 超视口 50% 降级与窗口放大恢复。
        small = panes(work, vw=220, vh=90, sx=0, sy=0)
        small_cells = small.get("cells") or []
        ok("冻结区超 50% → frozen-layout-fallback 普通滚动并保留原冻结计数",
           small.get("fallbackReason") == "frozen-layout-fallback"
           and bool(small.get("fallbackDetail"))
           and small.get("frozenRows") == 2 and small.get("frozenColumns") == 2
           and small["regions"]["topLeft"]["width"] == 0
           and small["regions"]["top"]["width"] == 0
           and small["regions"]["left"]["width"] == 0
           and small["regions"]["main"]["x"] == 34
           and small_cells and all(c["zone"] == "main" for c in small_cells)
           and 0 in small.get("visibleRowIndices", [])
           and len(small_cells) <= 12,
           str({k: small.get(k) for k in ["fallbackReason", "fallbackDetail", "visibleRowIndices"]})[:260])

        enlarged = panes(work, vw=700, vh=420, sx=0, sy=0)
        ok("放大视口重新评估自动恢复四区",
           enlarged.get("fallbackReason") is None
           and enlarged["regions"]["topLeft"]["width"] > 0
           and cell_in(enlarged, 0, 0) is not None
           and cell_in(enlarged, 0, 0)["zone"] == "top-left",
           str(enlarged.get("fallbackReason")))

        # R=0 XLSX：首行随内容滚动、编辑不受影响、排序/筛选仍排除首行。
        nav2 = call("POST", "/navigate", {"url": str(unfrozen)})
        base_un = wait_viewer(unfrozen, 6)
        ok("R=0 XLSX 打开：无顶部固定区、首行在主体最前",
           nav2.get("ok") is True and base_un is not None
           and base_un.get("frozenRows") == 0 and base_un.get("frozenColumns") == 0
           and base_un.get("topRowIndices") == []
           and base_un.get("bodyRowIndices") == [0, 1, 2, 3, 4, 5]
           and base_un.get("legacyHeaderPinned") is False
           and cell_in(base_un, 0, 0)["zone"] == "main",
           str({k: base_un.get(k) for k in ["frozenRows", "frozenColumns", "topRowIndices", "bodyRowIndices"]}) if base_un else "none")

        scrolled_un = panes(unfrozen, vw=500, vh=96, sx=0, sy=60)
        ok("R=0 首行随内容滚动：scrollY=60 后原首行移出视口",
           scrolled_un.get("fallbackReason") is None
           and 0 not in scrolled_un.get("visibleRowIndices", [])
           and cell_in(scrolled_un, 0, 0) is None,
           str(scrolled_un.get("visibleRowIndices")))

        action(unfrozen, {"action": "sort", "column": 0, "ascending": False})
        sorted_un = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == [0, 5, 4, 3, 2, 1] else None)(
                panes(unfrozen, vw=500, vh=160)), timeout=4.0)
        ok("R=0 排序排除首行且首行仍排主体第一位",
           sorted_un is not None and sorted_un.get("topRowIndices") == [],
           str(sorted_un.get("bodyRowIndices") if sorted_un else None))

        action(unfrozen, {"action": "filter", "text": "Row 3"})
        filtered_un = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == [0, 3] else None)(
                panes(unfrozen, vw=500, vh=160)), timeout=4.0)
        ok("R=0 筛选同样保留首行，仅对数据行匹配原始 ID",
           filtered_un is not None, str(filtered_un.get("bodyRowIndices") if filtered_un else None))

        action(unfrozen, {"action": "filter", "text": "zzz-no-such"})
        empty_un = wait_until(
            lambda: (lambda r: r if r.get("bodyRowIndices") == [0] else None)(
                panes(unfrozen, vw=500, vh=160)), timeout=4.0)
        ok("R=0 无匹配仍保留首行 (原始 ID 0)",
           empty_un is not None and cell_in(empty_un, 0, 0) is not None)

        # CSV/TSV：沿用旧首行固定，不伪装 XLSX 冻结元数据。
        nav3 = call("POST", "/navigate", {"url": str(csv_path)})
        csv_frame = wait_viewer(csv_path, 4)
        ok("CSV 旧首行固定：legacyHeaderPinned=true、topRows=[0]、主体从 1 开始",
           nav3.get("ok") is True and csv_frame is not None
           and csv_frame.get("legacyHeaderPinned") is True
           and csv_frame.get("frozenRows") == 1
           and csv_frame.get("topRowIndices") == [0]
           and csv_frame.get("bodyRowIndices") == [1, 2, 3]
           and cell_in(csv_frame, 0, 0)["zone"] == "top",
           str({k: csv_frame.get(k) for k in ["legacyHeaderPinned", "frozenRows", "topRowIndices", "bodyRowIndices"]}) if csv_frame else "none")

        csv_scrolled = panes(csv_path, vw=500, vh=72, sx=0, sy=12)
        csv_top = cell_in(csv_scrolled, 0, 0)
        csv_body = cell_in(csv_scrolled, 1, 0)
        ok("CSV 纵向滚动固定首行行不变、主体行上移",
           csv_top is not None and csv_body is not None
           and csv_top["rect"] == cell_in(csv_frame, 0, 0)["rect"]
           and abs(csv_body["rect"]["y"] - (cell_in(csv_frame, 1, 0)["rect"]["y"] - 12)) < 1e-6,
           str({"top": csv_top, "body": csv_body})[:240])

        # 离屏渲染快照：不依赖启用屏幕，输出 PNG + 同一 Core 帧统计。
        snap = call("GET", "/panel/snapshot?name=sheetfrozenpanes&width=580&height=360")
        snap_info = png_size(snap.get("path") or "") if snap.get("path") else None
        ok("离屏冻结四区快照 PNG 生成（含跨边界合并降级）",
           snap.get("width", 0) > 0 and snap.get("height", 0) > 0
           and snap.get("frozenRows") == 2 and snap.get("frozenColumns") == 2
           and snap.get("degradedMerges", 0) >= 2
           and snap.get("fallbackReason") in (None, "")
           and snap_info is not None and snap_info[2] > 3000
           and snap_info[0] == snap.get("width") and snap_info[1] == snap.get("height"),
           str({"snap": {k: v for k, v in snap.items() if k != "path"}, "png": snap_info})[:280])
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n冻结窗格 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
