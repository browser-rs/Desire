#!/usr/bin/env python3
"""PPTX 幻灯片文字就地编辑 E2E（v0.9.5 件 7-1）：按 slide/备注页段落写回，
保留首 run 格式；主题/版式/图片逐字节不变；表格/组合形状只读；.bak 与动作账本。

前置：封闭实例在跑（run-targeted 默认起）。fixture 由 exportPresentation 工具
生成到 agent workspace，再注入图片探针/表格/组合形状。
用法：python3 tests/pptx-edit-e2e.py
      （或 bash tests/run-targeted.sh pptx-edit）
"""

import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

OUTLINE = """# 季度汇报
## 概览
- 收入 +12%
> 先讲增长
## 趋势
- 曲线向上
"""

INJECT = b"""
<p:grpSp><p:nvGrpSpPr><p:cNvPr id="90" name="Group 90"/></p:nvGrpSpPr><p:grpSpPr/>
<p:sp><p:nvSpPr><p:cNvPr id="91" name="Grouped Text"/><p:nvPr/></p:nvSpPr><p:spPr/>
<p:txBody><a:bodyPr/><a:p><a:r><a:t>GROUPED-TEXT</a:t></a:r></a:p></p:txBody></p:sp></p:grpSp>
<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="92" name="Table 92"/><p:nvPr/></p:nvGraphicFramePr>
<p:xfrm><a:off x="0" y="0"/><a:ext cx="100" cy="100"/></p:xfrm><a:graphic>
<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl>
<a:tblGrid><a:gridCol w="100"/></a:tblGrid><a:tr h="20"><a:tc><a:txBody><a:bodyPr/>
<a:p><a:r><a:t>TABLE-CELL-SHOULD-SKIP</a:t></a:r></a:p></a:txBody><a:tcPr/></a:tc></a:tr>
</a:tbl></a:graphicData></a:graphic></p:graphicFrame>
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


def zip_text(path, member):
    with zipfile.ZipFile(path) as z:
        return z.read(member).decode("utf-8", "replace")


def zip_hashes(path):
    with zipfile.ZipFile(path) as z:
        return {name: hashlib.sha256(z.read(name)).hexdigest() for name in z.namelist()}


def chain(steps):
    return call("POST", "/diag/tool-chain", {"steps": steps})


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2

    run = uuid.uuid4().hex[:8]
    folder = workspace / f"pptx-edit-{run}"
    folder.mkdir(parents=True, exist_ok=True)
    rel = f"pptx-edit-{run}/deck.pptx"
    deck = folder / "deck.pptx"
    try:
        # 1) 用自家 writer 生成带备注的 fixture，再注入探针图片/表格/组合形状。
        exported = chain([{"tool": "exportPresentation",
                           "args": {"outline": OUTLINE, "path": rel}}])
        ok("fixture 生成", exported.get("ok") is True and deck.is_file(),
           (exported.get("text") or exported)[:300] if isinstance(exported, dict) else exported)
        if not deck.is_file():
            raise SystemExit(1)

        with zipfile.ZipFile(deck) as zin:
            items = [(info, zin.read(info.filename)) for info in zin.infolist()]
        with zipfile.ZipFile(deck, "w", zipfile.ZIP_DEFLATED) as zout:
            for info, data in items:
                if info.filename == "ppt/slides/slide1.xml":
                    data = data.replace(b"</p:spTree>", INJECT + b"</p:spTree>")
                zout.writestr(info, data)
            zout.writestr("ppt/media/probe.bin", b"PROBE-BYTES-123")
        ok("注入 fixture 成功", "TABLE-CELL-SHOULD-SKIP" in zip_text(deck, "ppt/slides/slide1.xml"))

        before = zip_hashes(deck)
        layout_names = [n for n in before if n.startswith("ppt/slideLayouts/")
                        or n.startswith("ppt/theme/") or n == "ppt/presentation.xml"]
        ok("fixture 含版式/主题部件", len(layout_names) > 3)
        backup = deck.with_suffix(".pptx.bak")

        # 2) 段落清单：slide1 = 标题[1] / 要点[2] / 组合形状[3]；备注[1]；表格不入列。
        listing = chain([{"tool": "readPresentation",
                          "args": {"path": rel, "notes": True, "paragraphs": True}}])
        text = listing.get("text") or ""
        ok("清单包含可编辑段落索引", "Editable paragraphs" in text and "[1] title" in text, text[:400])
        ok("清单列出备注页", "Slide 1 notes" in text, text[:500])
        ok("组合形状标注只读", "GROUPED-TEXT" in text and "read-only: group" in text, text[:600])
        paragraph_listing = text.split("Editable paragraphs", 1)[-1].split(
            "Editable table cells", 1)[0]
        ok("表格文字不入段落清单", "TABLE-CELL-SHOULD-SKIP" not in paragraph_listing,
           paragraph_listing[:600])
        table_listing = text.split("Editable table cells", 1)[-1]
        ok("表格进入表格清单", "TABLE-CELL-SHOULD-SKIP" in table_listing,
           table_listing[:400])

        # 3) 改标题/要点/备注各一段。
        edited = chain([{"tool": "editDocument", "args": {
            "path": rel,
            "edits": [
                {"slide": 1, "paragraph": 1, "value": "新标题"},
                {"slide": 1, "paragraph": 2, "value": "新要点"},
                {"slide": 1, "paragraph": 1, "notes": True, "value": "新备注"},
            ],
        }}])
        edited_text = edited.get("text") or ""
        ok("工具写回成功", edited.get("ok") is True and "Edited 3 slide paragraph(s)" in edited_text,
           edited_text[:300])

        slide1 = zip_text(deck, "ppt/slides/slide1.xml")
        note_xml = zip_text(deck, "ppt/notesSlides/notesSlide1.xml")
        ok("标题写入", "新标题" in slide1 and "概览" not in slide1, slide1[:400])
        ok("要点写入", "新要点" in slide1 and "收入 +12%" not in slide1, slide1[:400])
        ok("备注写入", "新备注" in note_xml and "先讲增长" not in note_xml, note_xml[:400])
        ok("首 run 格式保留", '<a:rPr lang="en-US"/>' in slide1)
        ok("表格原样保留", "TABLE-CELL-SHOULD-SKIP" in slide1)
        ok("组合形状文字原样保留", "GROUPED-TEXT" in slide1)

        test = subprocess.run(["/usr/bin/unzip", "-t", "-q", str(deck)],
                              capture_output=True, text=True, check=False)
        ok("重打包通过 unzip -t", test.returncode == 0, test.stdout[-200:])

        after = zip_hashes(deck)
        untouched = [name for name in before
                     if name not in ("ppt/slides/slide1.xml",
                                     "ppt/notesSlides/notesSlide1.xml")]
        ok("其余部件逐字节不变",
           all(after.get(name) == before[name] for name in untouched),
           [n for n in untouched if after.get(n) != before[n]][:5])
        ok("媒体探针保留", after.get("ppt/media/probe.bin") == before.get("ppt/media/probe.bin"))

        back = call("POST", "/documents/presentation", {"path": str(deck), "notes": True})
        markdown = back.get("markdown") or ""
        ok("回读新文字", "新标题" in markdown and "新要点" in markdown and "新备注" in markdown,
           markdown[:400])
        ok("回读旧文字消失", "概览" not in markdown and "收入 +12%" not in markdown)

        ok(".bak 已生成", backup.is_file())
        if backup.is_file():
            old = zip_text(backup, "ppt/slides/slide1.xml")
            ok(".bak 是旧内容", "概览" in old and "新标题" not in old)

        # 4) 组合形状/越界段落跳过，不再写文件。
        skipped = chain([{"tool": "editDocument", "args": {
            "path": rel,
            "edits": [
                {"slide": 1, "paragraph": 3, "value": "不应写入"},
                {"slide": 1, "paragraph": 99, "value": "也不应写入"},
            ],
        }}])
        skipped_text = skipped.get("text") or ""
        ok("只读/越界报告 skipped", "Edited 0 slide paragraph(s)" in skipped_text
           and "skipped 2" in skipped_text, skipped_text[:300])
        ok("组合形状未被改写", "GROUPED-TEXT" in zip_text(deck, "ppt/slides/slide1.xml")
           and "不应写入" not in zip_text(deck, "ppt/slides/slide1.xml"))

        # 5) 动作账本：pptx 写回可撤销，撤销后旧文字回来。
        actions = call("GET", "/agent/actions?limit=50").get("actions") or []
        record = next((a for a in actions
                       if a.get("path") == str(deck) and a.get("kind") == "officeEdit"), None)
        ok("pptx 写回进入动作账本", record is not None and record.get("canUndo") is True,
           actions[:2])
        if record:
            undone = call("POST", "/agent/actions/undo", {"id": record["id"]})
            ok("pptx 动作账本可撤销", undone.get("ok") is True, undone)
            restored = zip_text(deck, "ppt/slides/slide1.xml")
            ok("撤销恢复旧标题", "概览" in restored and "新标题" not in restored)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\nPPTX 文字编辑 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
