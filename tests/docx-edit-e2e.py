#!/usr/bin/env python3
"""docx 段落编辑 E2E（v0.9.4 件 7-1）：只改指定段落文字，保留首个 run 格式、
表格/图片/未编辑段落，写 .bak；内容控件段落跳过。

走 `/diag/tool-chain` 的 editDocument（不经模型），夹具放在 agent workspace。
用法：python3 tests/docx-edit-e2e.py
      （或 bash tests/run-targeted.sh docx-edit）
"""

import hashlib
import json
import pathlib
import subprocess
import sys
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


DOC = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<w:body>
<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:rPr><w:b/></w:rPr><w:t>季度汇报</w:t></w:r></w:p>
<w:p><w:r><w:t>旧正文</w:t></w:r></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r><w:t>表格单元格</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
<w:p><w:r><w:t>图片段落</w:t></w:r><w:r><w:drawing/></w:r></w:p>
<w:p><w:sdt><w:sdtContent><w:r><w:t>锁定内容</w:t></w:r></w:sdtContent></w:sdt></w:p>
<w:p><w:r><w:t>制表段落</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>尾部</w:t></w:r></w:p>
<w:p><w:hyperlink r:id="rId9"><w:r><w:t>链接段落</w:t></w:r></w:hyperlink></w:p>
<w:p><w:r><w:t>Hello </w:t></w:r><w:r><w:t>World</w:t></w:r></w:p>
</w:body></w:document>"""


def make_docx(path):
    content_types = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", DOC)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    folder = workspace / f"docx-e2e-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    doc = folder / "report.docx"
    make_docx(doc)
    rel = str(doc.relative_to(workspace))
    try:
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel, "edits": [
                {"paragraph": 1, "value": "季度汇报（新）"},
                {"paragraph": 2, "value": "新正文"},
                {"paragraph": 5, "value": "不应写入"},
            ]},
        }]})
        text = resp.get("text") or ""
        # v0.9.5 起消息是 "Edited N docx item(s)"（旧断言停在 v0.9.4 的 "Edited N paragraph"，
        # 该定向区从那时起一直红着——2026-12-12 复核修正）。
        ok("编辑调用成功", resp.get("ok") is True and "Edited 2 docx" in text, text[:240])
        ok("只读段落注明跳过", "skipped 1" in text, text[:240])

        with zipfile.ZipFile(doc) as z:
            xml = z.read("word/document.xml").decode("utf-8")
            ok("压缩包完整", z.testzip() is None)
        ok("段落 1 已更新", "季度汇报（新）" in xml)
        ok("段落 2 已更新", "新正文" in xml)
        ok("锁定段落未写入", "不应写入" not in xml and "锁定内容" in xml)
        ok("首 run 粗体保留", "<w:b/>" in xml)
        ok("表格段落未动", "表格单元格" in xml)
        ok("图片结构保留", "<w:drawing/>" in xml)
        ok("旧正文已消失", "旧正文" not in xml)
        backup = doc.with_suffix(".docx.bak")
        ok(".bak 已生成", backup.is_file())
        if backup.is_file():
            old = zipfile.ZipFile(backup).read("word/document.xml").decode("utf-8")
            ok(".bak 是旧内容", "旧正文" in old and "新正文" not in old)

        read = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readDocument", "args": {"path": rel},
        }]})
        read_text = read.get("text") or ""
        ok("readDocument 回读新文本", "新正文" in read_text, read_text[:240])

        # v0.9.5 动作账本：Office 写回也可撤销（整文件快照 + hash 守卫）。
        actions = call("GET", "/agent/actions?limit=50").get("actions") or []
        record = next((a for a in actions
                       if a.get("path") == str(doc) and a.get("kind") == "officeEdit"), None)
        ok("docx 写回进入动作账本", record is not None and record.get("canUndo") is True,
           actions[:2])
        if record:
            undone = call("POST", "/agent/actions/undo", {"id": record["id"]})
            ok("docx 动作账本可撤销", undone.get("ok") is True, undone)
            with zipfile.ZipFile(doc) as z:
                restored = z.read("word/document.xml").decode("utf-8")
            ok("撤销恢复旧正文", "旧正文" in restored and "新正文" not in restored)

        # ---- v0.9.19 F11：制表符/超链接段落只读 ----
        second = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "editDocument",
            "args": {"path": rel, "edits": [
                {"paragraph": 6, "value": "不应写入制表"},
                {"paragraph": 7, "value": "不应写入链接"},
            ]},
        }]})
        text2 = second.get("text") or ""
        ok("护栏：制表符/超链接段落被跳过", "skipped 2" in text2, text2[:240])
        with zipfile.ZipFile(doc) as z:
            guarded = z.read("word/document.xml").decode("utf-8")
        ok("护栏：制表符段落原样", "不应写入制表" not in guarded and "制表段落" in guarded)
        ok("护栏：超链接文字原样", "不应写入链接" not in guarded and "链接段落" in guarded)

        # ---- v0.9.19 F12：批注锚点在 w:pPr 之后，comments 关系存在 ----
        commented = call("POST", "/documents/docx/comment",
                         {"path": str(doc), "paragraph": 0, "text": "审阅意见"})
        ok("批注：写入成功", commented.get("ok") is True, str(commented)[:200])
        with zipfile.ZipFile(doc) as z:
            anchors = z.read("word/document.xml").decode("utf-8")
            names = z.namelist()
            rels = (z.read("word/_rels/document.xml.rels").decode("utf-8")
                    if "word/_rels/document.xml.rels" in names else "")
        ppr = anchors.find("</w:pPr>")
        anchor = anchors.find("<w:commentRangeStart")
        ok("批注：锚点插在段落属性之后", ppr >= 0 and anchor > ppr,
           f"pPr={ppr} anchor={anchor}")
        ok("批注：锚点在正文之前", 0 < anchor < anchors.find("<w:t>季度汇报"),
           f"anchor={anchor} text={anchors.find('<w:t>季度汇报')}")
        ok("批注：comments 关系存在", '/relationships/comments"' in rels)

        # ---- v0.9.21 ⑦-2：词句级格式（粗 / 斜 / 下划线） ----
        def docx_xml(target=doc):
            with zipfile.ZipFile(target) as z:
                return z.read("word/document.xml").decode("utf-8")

        def count_bold(text):
            return text.count("<w:b/>")

        before_xml = docx_xml()
        first = call("POST", "/documents/docx/format",
                     {"path": str(doc), "paragraph": 2, "text": "正文",
                      "format": "bold", "on": True})
        after_xml = docx_xml()
        ok("词句格式：给一个词加粗",
           first.get("ok") is True and first.get("changedRuns", 0) >= 1
           and count_bold(after_xml) == count_bold(before_xml) + 1
           and '<w:t xml:space="preserve">正文</w:t>' in after_xml,
           f"{first} bold {count_bold(before_xml)}→{count_bold(after_xml)}")
        ok("词句格式：同段落相邻文字不带粗体",
           '<w:t xml:space="preserve">旧</w:t>' in after_xml, after_xml[:400])

        repeat = call("POST", "/documents/docx/format",
                      {"path": str(doc), "paragraph": 2, "text": "正文",
                       "format": "bold", "on": True})
        ok("词句格式：重复设置幂等（changedRuns 0）",
           repeat.get("ok") is True and repeat.get("changedRuns") == 0, str(repeat)[:200])

        off = call("POST", "/documents/docx/format",
                   {"path": str(doc), "paragraph": 2, "text": "正文",
                    "format": "bold", "on": False})
        ok("词句格式：关掉粗体",
           off.get("ok") is True and count_bold(docx_xml()) == count_bold(before_xml),
           f"{off} bold={count_bold(docx_xml())}")

        across = call("POST", "/documents/docx/format",
                      {"path": str(doc), "paragraph": 8, "text": "lo Wor",
                       "format": "underline", "on": True})
        ok("词句格式：跨 run 选区",
           across.get("ok") is True and across.get("changedRuns") == 2
           and '<w:u w:val="single"/>' in docx_xml(), f"{across} {docx_xml()[-400:]}")

        guarded_hash = hashlib.sha256(docx_xml().encode()).hexdigest()
        refused = call("POST", "/documents/docx/format",
                       {"path": str(doc), "paragraph": 7, "text": "链接",
                        "format": "bold", "on": True})
        guarded_after = hashlib.sha256(docx_xml().encode()).hexdigest()
        ok("词句格式：只读段落被拒且不改文件",
           refused.get("ok") is False and guarded_hash == guarded_after,
           str(refused)[:240])

        backup = doc.with_suffix(".docx.bak")
        intact = subprocess.run(["unzip", "-t", "-q", str(doc)],
                                capture_output=True).returncode == 0
        ok("词句格式：.bak 存在、压缩包完整", backup.is_file() and intact)
    finally:
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\ndocx 段落编辑 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
