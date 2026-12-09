#!/usr/bin/env python3
"""PPTX 表格单元格编辑 E2E（v0.9.9 件 ⑦-1）。

导出 fixture → 注入 2×2 表（含空 cell / vMerge / 首 run rPr / tcPr 边框）→
桥列表 → 改普通格与空格 → 合并格拒绝 → Agent editDocument 表格编辑；
断言只改目标 `<a:t>`、样式/其他部件保留、`.bak` 与 `unzip -t`。

前置：封闭实例在跑（run-targeted 默认起），agent workspace 可用。
用法：python3 tests/pptx-table-e2e.py
（或 bash tests/run-targeted.sh pptx-table）
"""

import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

OUTLINE = """# 表格测试
## 数据
- 第一行
"""

TABLE = b"""
<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="80" name="Table 80"/><p:nvPr/></p:nvGraphicFramePr>
<p:xfrm><a:off x="0" y="0"/><a:ext cx="400" cy="80"/></p:xfrm><p:graphic>
<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl>
<a:tblGrid><a:gridCol w="200"/><a:gridCol w="200"/></a:tblGrid>
<a:tr h="40"><a:tc><a:txBody><a:bodyPr/><a:p><a:r><a:rPr b="1"/><a:t>R1C1</a:t></a:r></a:p></a:txBody>
<a:tcPr><a:lnL w="12700"/></a:tcPr></a:tc>
<a:tc><a:txBody><a:bodyPr/><a:p><a:endParaRPr/></a:p></a:txBody><a:tcPr/></a:tc></a:tr>
<a:tr h="40"><a:tc><a:txBody><a:bodyPr/><a:p><a:r><a:t>R2C1</a:t></a:r></a:p></a:txBody><a:tcPr/></a:tc>
<a:tc vMerge="1"><a:txBody><a:bodyPr/><a:p/></a:txBody><a:tcPr/></a:tc></a:tr>
</a:tbl></a:graphicData></p:graphic></p:graphicFrame>
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def chain(steps):
    return call("POST", "/diag/tool-chain", {"steps": steps})


def zip_text(path, member):
    with zipfile.ZipFile(path) as z:
        return z.read(member).decode("utf-8", "replace")


def zip_hashes(path):
    with zipfile.ZipFile(path) as z:
        return {name: hashlib.sha256(z.read(name)).hexdigest() for name in z.namelist()}


def table_rows(listing):
    return listing.get("tables") or []


def find_cell(table, row, col):
    return next((c for c in table.get("cells") or []
                 if c.get("row") == row and c.get("col") == col), None)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    run = uuid.uuid4().hex[:8]
    folder = workspace / f"pptx-table-{run}"
    folder.mkdir(parents=True, exist_ok=True)
    rel = f"pptx-table-{run}/table.pptx"
    deck = folder / "table.pptx"
    backup = deck.with_suffix(".pptx.bak")
    try:
        exported = chain([{"tool": "exportPresentation",
                           "args": {"outline": OUTLINE, "path": rel}}])
        ok("fixture 生成", exported.get("ok") is True and deck.is_file(),
           (exported.get("text") or exported)[:300])
        if not deck.is_file():
            raise SystemExit(1)

        with zipfile.ZipFile(deck) as zin:
            items = [(info, zin.read(info.filename)) for info in zin.infolist()]
        with zipfile.ZipFile(deck, "w", zipfile.ZIP_DEFLATED) as zout:
            for info, data in items:
                if info.filename == "ppt/slides/slide1.xml":
                    data = data.replace(b"</p:spTree>", TABLE + b"</p:spTree>")
                zout.writestr(info, data)
        ok("注入 2×2 表格", "R1C1" in zip_text(deck, "ppt/slides/slide1.xml"))

        before = zip_hashes(deck)
        listing = call("GET", "/presentation/tables?path="
                       + urllib.parse.quote(str(deck)))
        tables = table_rows(listing)
        table = tables[0] if tables else {}
        ok("桥列出表格", listing.get("ok") is True and len(tables) == 1
           and table.get("rows") == 2 and table.get("cols") == 2, listing)
        ok("桥标出合并格", (find_cell(table, 2, 2) or {}).get("merged") is True
           and (find_cell(table, 2, 2) or {}).get("editable") is False, table)
        ok("桥列出空 cell", (find_cell(table, 1, 2) or {}).get("text") == ""
           and (find_cell(table, 1, 2) or {}).get("editable") is True, table)

        edited = call("POST", "/presentation/tables/edit", {
            "path": str(deck),
            "edits": [
                {"slide": 1, "table": 1, "row": 1, "col": 1,
                 "value": "New & <Cell>"},
                {"slide": 1, "table": 1, "row": 1, "col": 2, "value": "Filled"},
            ],
        })
        ok("桥写回普通格与空格", edited.get("ok") is True
           and edited.get("applied") == 2, edited)

        slide = zip_text(deck, "ppt/slides/slide1.xml")
        ok("目标文字写入并转义",
           "New &amp; &lt;Cell&gt;" in slide and "Filled" in slide
           and "R1C1" not in slide, slide[:600])
        ok("首 run rPr 与 tcPr 保留",
           '<a:rPr b="1"/>' in slide and '<a:lnL w="12700"/>' in slide)
        ok("合并属性与行列结构保留",
           'vMerge="1"' in slide and slide.count("<a:gridCol") == 2
           and slide.count("<a:tr") == 2)
        ok("其他单元格原样", "R2C1" in slide and "AgentCell" not in slide)
        test = subprocess.run(["/usr/bin/unzip", "-t", "-q", str(deck)],
                              capture_output=True, text=True, check=False)
        ok("重打包通过 unzip -t", test.returncode == 0, test.stdout[-200:])
        ok(".bak 已生成且是旧内容",
           backup.is_file() and "R1C1" in zip_text(backup, "ppt/slides/slide1.xml"))

        after = zip_hashes(deck)
        untouched = [name for name in before if name != "ppt/slides/slide1.xml"]
        ok("其余部件逐字节不变",
           all(after.get(name) == before[name] for name in untouched),
           [n for n in untouched if after.get(n) != before[n]][:5])

        slide_hash = after.get("ppt/slides/slide1.xml")
        merged = call("POST", "/presentation/tables/edit", {
            "path": str(deck), "slide": 1, "table": 1, "row": 2, "col": 2,
            "value": "NOPE",
        })
        ok("合并格明确拒绝", merged.get("ok") is not True
           and "merged" in (merged.get("error") or "").lower(), merged)
        missing = call("POST", "/presentation/tables/edit", {
            "path": str(deck), "slide": 1, "table": 1, "row": 9, "col": 9,
            "value": "NOPE",
        })
        ok("越界格明确拒绝", missing.get("ok") is not True
           and "cell not found" in (missing.get("error") or "").lower(), missing)
        ok("拒绝路径不改文件",
           zip_hashes(deck).get("ppt/slides/slide1.xml") == slide_hash)

        listed_text = chain([{"tool": "readPresentation",
                              "args": {"path": rel, "notes": True, "paragraphs": True}}]).get("text") or ""
        paragraph_part = listed_text.split("Editable paragraphs", 1)[-1].split(
            "Editable table cells", 1)[0]
        table_part = listed_text.split("Editable table cells", 1)[-1]
        ok("readPresentation 分段列出表格",
           "R2C1" not in paragraph_part and "Slide 1 table 1 (2x2)" in table_part
           and "[row 1, col 1]" in table_part,
           {"paragraph": paragraph_part, "table": table_part})

        agent = chain([{"tool": "editDocument", "args": {
            "path": rel,
            "edits": [{"slide": 1, "table": 1, "row": 2, "col": 1,
                       "value": "AgentCell"}],
        }}])
        agent_text = agent.get("text") or ""
        ok("Agent editDocument 写表格",
           agent.get("ok") is True and "Edited 1 table cell(s)" in agent_text,
           agent_text[:300])
        ok("Agent 写入生效",
           "AgentCell" in zip_text(deck, "ppt/slides/slide1.xml")
           and "R2C1" not in zip_text(deck, "ppt/slides/slide1.xml"))
        ok("Agent 路径仍保留 .bak", backup.is_file())

        final = call("GET", "/presentation/tables?path="
                     + urllib.parse.quote(str(deck)))
        final_cell = find_cell((final.get("tables") or [{}])[0], 2, 1)
        ok("回读表格新值", (final_cell or {}).get("text") == "AgentCell", final_cell)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\nPPTX 表格编辑 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
