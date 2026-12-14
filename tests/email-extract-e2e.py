#!/usr/bin/env python3
"""邮件取文 E2E（v0.9.4 可选轨道 ⑫）：readDocument 经随包 Rust 提取器读 .eml
（MIME 折叠头 / encoded-word / base64 正文）；.msg 的 CFB 解析由 Rust 单测覆盖。

走 `/diag/tool-chain` 的 readDocument（不经模型），夹具放在 agent workspace。
用法：python3 tests/email-extract-e2e.py
      （或 bash tests/run-targeted.sh email-extract）
"""

import json
import pathlib
import sys
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

EML = """Subject: =?utf-8?B?5a2j5bqm5oql5ZGKLg==?=
From: =?utf-8?Q?Ada_Lovelace?= <ada@example.com>
To: bob@example.com
Date: Tue, 8 Dec 2026 10:00:00 +0800
MIME-Version: 1.0
Content-Type: multipart/alternative; boundary="b1"

--b1
Content-Type: text/plain; charset=utf-8
Content-Transfer-Encoding: base64

5L2g5aW977yM6L+Z5piv5q2j5paH44CC
--b1
Content-Type: text/html; charset=utf-8

<p>HTML body ignored</p>
--b1
Content-Type: application/pdf
Content-Disposition: attachment; filename="report.pdf"
Content-Transfer-Encoding: base64

SEVMTE8=
--b1--
"""


MBOX = """From alice@example.com Sat Jan  1 00:00:00 2022
Subject: First message
From: Alice <alice@example.com>
Date: Sat, 1 Jan 2022 00:00:00 +0000

body one
>From escaped line

From bob@example.com Sat Jan  1 00:01:00 2022
Subject: Second message
From: Bob <bob@example.com>
Date: Sat, 1 Jan 2022 00:01:00 +0000
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary="m"

--m
Content-Type: text/plain; charset=utf-8

body two
--m
Content-Type: application/pdf; name="note.pdf"
Content-Disposition: attachment; filename="note.pdf"
Content-Transfer-Encoding: base64

SEVMTE8=
--m--
"""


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


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    folder = workspace / f"email-e2e-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    eml = folder / "report.eml"
    eml.write_text(EML, encoding="utf-8")
    rel = str(eml.relative_to(workspace))
    try:
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readDocument", "args": {"path": rel},
        }]})
        text = resp.get("text") or ""
        ok("readDocument 走 .eml 分支", "Email text (eml" in text, text[:240])
        ok("折叠 encoded-word 标题解码", "# 季度报告" in text, text[:240])
        ok("Q 编码发件人解码", "Ada Lovelace <ada@example.com>" in text, text[:240])
        ok("base64 正文解码", "你好，这是正文。" in text, text[:240])
        ok("HTML 备选部分未混入", "HTML body ignored" not in text, text[:240])
        ok("附件清单带文件名", "report.pdf" in text and "Attachments (1)" in text, text[-240:])
        ok("附件大小按解码后字节", "(5 B)" in text, text[-240:])

        mbox = folder / "archive.mbox"
        mbox.write_text(MBOX, encoding="utf-8")
        rel_mbox = str(mbox.relative_to(workspace))
        resp = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readDocument", "args": {"path": rel_mbox},
        }]})
        text = resp.get("text") or ""
        ok("readDocument 走 .mbox 分支", "Email text (mbox" in text, text[:240])
        ok("mbox 两条消息都分出来",
           "## Message 1 — First message" in text and "## Message 2 — Second message" in text,
           text[:400])
        ok("mbox 正文都在", "body one" in text and "body two" in text, text[:400])
        ok("mboxrd 转义还原且不留 >", "From escaped line" in text
           and ">From escaped line" not in text, text[:400])
        ok("mbox 附件清单", "note.pdf" in text and "Attachments (1)" in text, text[-240:])

        # ---- v0.9.23 ⑫-1：附件落盘（桥 + saveEmailAttachments 工具）----
        out_dir = folder / "attachments"
        saved = call("POST", "/documents/email/attachments",
                     {"path": str(eml), "dir": str(out_dir)})
        atts = saved.get("attachments") or []
        saved_path = pathlib.Path((atts[0].get("path") if atts else "") or "")
        ok("桥：eml 附件落盘（report.pdf 5 字节）",
           saved.get("ok") is True and saved.get("count") == 1
           and atts and atts[0].get("name") == "report.pdf"
           and atts[0].get("size") == 5
           and saved_path.is_file() and saved_path.read_bytes() == b"HELLO",
           (saved, saved_path))

        rel_dir = str(out_dir.relative_to(workspace))
        tool = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "saveEmailAttachments",
            "args": {"path": rel, "dir": rel_dir},
        }]})
        tool_text = tool.get("text") or ""
        ok("工具：saveEmailAttachments 保存并列路径",
           "Saved 1 attachment(s)" in tool_text and "report.pdf" in tool_text,
           tool_text[:260])
        ok("工具：重名不覆盖（追加 -1）",
           (out_dir / "report-1.pdf").is_file()
           and (out_dir / "report.pdf").read_bytes() == b"HELLO"
           and (out_dir / "report-1.pdf").read_bytes() == b"HELLO",
           sorted(p.name for p in out_dir.iterdir()))

        mbox_dir = folder / "mbox-attachments"
        mbox_saved = call("POST", "/documents/email/attachments",
                          {"path": str(mbox), "dir": str(mbox_dir)})
        mbox_atts = mbox_saved.get("attachments") or []
        ok("桥：mbox 附件也落盘（note.pdf）",
           mbox_saved.get("ok") is True and mbox_saved.get("count") == 1
           and mbox_atts and mbox_atts[0].get("name") == "note.pdf"
           and pathlib.Path(mbox_atts[0].get("path") or "").is_file(),
           mbox_saved)
    finally:
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\n邮件取文 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
