#!/usr/bin/env python3
"""DOCX 修订写入 E2E（v0.9.17 ⑦-2）。

生成最小 .docx → /documents/docx/edit trackChanges=true →
GET revisions 看到作者/插入/删除 → accept 后正文为新文本；
另一份 reject 后恢复原文；.bak 存在、zip 完整。

用法：python3 tests/docx-revisions-write-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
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


def make_docx(path, text="Original text"):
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
    document = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:r><w:t>{text}</w:t></w:r></w:p>
<w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p>
</w:body></w:document>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", document)


def paragraph_text(path, index=1):
    parts = call("GET", "/documents/docx/parts?path=" + urllib.parse.quote(str(path)))
    for part in parts.get("parts") or []:
        for paragraph in part.get("paragraphs") or []:
            if paragraph.get("index") == index:
                return paragraph.get("text")
    return None


def revisions(path):
    return call("GET", "/documents/docx/revisions?path="
                + urllib.parse.quote(str(path))).get("revisions") or []


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-docx-revisions-"))
    accept_doc = folder / "accept.docx"
    reject_doc = folder / "reject.docx"
    try:
        make_docx(accept_doc)
        make_docx(reject_doc)

        edited = call("POST", "/documents/docx/edit", {
            "path": str(accept_doc), "paragraph": 1,
            "value": "Revised text", "trackChanges": True,
            "author": "E2E Writer",
        })
        ok("写入修订成功", edited.get("ok") is True
           and edited.get("applied") == 1
           and edited.get("trackChanges") is True, str(edited))
        backup = accept_doc.with_suffix(".docx.bak")
        ok(".bak 生成", backup.exists())
        with zipfile.ZipFile(accept_doc) as z:
            ok("zip 完整性", z.testzip() is None)

        rows = revisions(accept_doc)
        ok("读回两条修订", len(rows) == 2, str(rows)[:400])
        ok("作者正确", all(r.get("author") == "E2E Writer" for r in rows))
        ok("插入文本", any(r.get("kind") == "insertion"
                          and r.get("text") == "Revised text" for r in rows), str(rows))
        ok("删除文本", any(r.get("kind") == "deletion"
                          and r.get("text") == "Original text" for r in rows), str(rows))

        accepted = call("POST", "/documents/docx/revisions",
                        {"path": str(accept_doc), "action": "accept"})
        ok("接受修订", accepted.get("ok") is True, str(accepted))
        ok("接受后正文为新文本", paragraph_text(accept_doc) == "Revised text",
           paragraph_text(accept_doc))
        ok("接受后修订清空", revisions(accept_doc) == [])

        call("POST", "/documents/docx/edit", {
            "path": str(reject_doc), "paragraph": 1,
            "value": "Rejected text", "trackChanges": True,
            "author": "E2E Writer",
        })
        rejected = call("POST", "/documents/docx/revisions",
                        {"path": str(reject_doc), "action": "reject"})
        ok("拒绝修订", rejected.get("ok") is True, str(rejected))
        ok("拒绝后恢复原文", paragraph_text(reject_doc) == "Original text",
           paragraph_text(reject_doc))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nDOCX 修订写入 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
