#!/usr/bin/env python3
"""对话文件附件 E2E（v0.9.19 ②-1）。

`/agent/send` 的 attachments 走与面板相同的抽取管道（PDF/Office/文本，12k 字符
上限），只把**抽出的文本**随消息带走；桥只回元数据、不回显正文。

用法：python3 tests/agent-attachments-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import sys
import time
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
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def last_user_message():
    rows = call("GET", "/agent/messages").get("messages") or []
    for row in reversed(rows):
        if row.get("role") == "user":
            return row
    return None


def make_docx(path, text):
    document = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                f'<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                f'<w:body><w:p><w:r><w:t>{text}</w:t></w:r></w:p></w:body></w:document>')
    types = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
             '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
             '<Default Extension="xml" ContentType="application/xml"/>'
             '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-'
             'officedocument.wordprocessingml.document.main+xml"/></Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/'
            'relationships/officeDocument" Target="word/document.xml"/></Relationships>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", document)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    folder = workspace / f"attach-e2e-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    note = folder / "note.txt"
    note.write_text("附件正文：项目代号 ORION，交付日期 12 月 20 日。", encoding="utf-8")
    long_note = folder / "long.md"
    long_note.write_text("# 长文\n\n" + ("这一段用来把附件撑到截断上限以上。" * 900), encoding="utf-8")
    docx = folder / "report.docx"
    make_docx(docx, "季度报告正文 UNIQUE-DOCX-MARKER")
    binary = folder / "data.bin"
    binary.write_bytes(b"\x00\x01\x02\x03")
    rel = lambda p: str(p.relative_to(workspace))
    try:
        sent = call("POST", "/agent/send", {"text": "", "attachments": [rel(note)]})
        ok("纯附件消息可发送", sent.get("ok") is True, str(sent)[:240])
        meta = (sent.get("attachments") or [{}])[0]
        ok("桥只回元数据", meta.get("name") == "note.txt" and meta.get("kind") == "text"
           and meta.get("chars", 0) > 0, str(meta))
        deadline = time.time() + 8
        message = None
        while time.time() < deadline:
            message = last_user_message()
            if message and message.get("attachments"):
                break
            time.sleep(0.2)
        files = (message or {}).get("attachments") or []
        ok("消息带上附件元数据", bool(files) and files[0].get("name") == "note.txt",
           str(files))
        ok("桥不回显附件正文", "ORION" not in json.dumps(message or {}, ensure_ascii=False),
           str(message)[:240])

        truncated = call("POST", "/agent/send", {"text": "看看长文", "attachments": [rel(long_note)]})
        meta = (truncated.get("attachments") or [{}])[0]
        ok("超限附件被截断", meta.get("truncated") is True and meta.get("chars") == 12000,
           str(meta))

        docx_sent = call("POST", "/agent/send", {"text": "", "attachments": [rel(docx)]})
        meta = (docx_sent.get("attachments") or [{}])[0]
        ok("DOCX 抽取为文档附件", meta.get("kind") == "document" and meta.get("chars", 0) > 0,
           str(meta))

        ignored = call("POST", "/agent/send", {"text": "二进制略过", "attachments": [rel(binary)]})
        ok("不支持的二进制被忽略", ignored.get("ok") is True and not ignored.get("attachments"),
           str(ignored)[:240])
        empty = call("POST", "/agent/send", {"text": "", "attachments": [rel(binary)]})
        ok("没有任何可用内容时拒绝", empty.get("ok") is not True, str(empty)[:200])
        call("POST", "/agent/cancel", {})
    finally:
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n对话文件附件 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
