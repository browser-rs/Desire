#!/usr/bin/env python3
"""系统邮件撰写 E2E（v0.9.7 件 ④-1）。

只验证**不发送**的草稿路径：dryRun 预览 mailto/校验结果，绝不打开邮件应用，
因此可以在封闭实例上跑，不触发 TCC、不弹 Mail。

覆盖：mailto 编码、收件人解析、头注入/空正文拒绝、缺失/超大附件拒绝、
正常附件计数、Agent 工具（tool-chain composeEmail dryRun）。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/mail-compose-e2e.py
（或 bash tests/run-targeted.sh mail-compose）
"""

import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
TAG = f"mail-e2e-{int(time.time())}"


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


def compose(**fields):
    fields.setdefault("dryRun", True)
    return call("POST", "/mail/compose", fields)


def query_dict(mailto):
    parsed = urllib.parse.urlparse(mailto)
    return parsed.path, {k: v[0] for k, v in urllib.parse.parse_qs(parsed.query).items()}


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    workspace = call("GET", "/state").get("agentWorkspace") or ""
    created = []
    try:
        valid = compose(to=f"{TAG}@example.com, second@example.com",
                        cc="cc@example.com", bcc="bcc@example.com",
                        subject="Hello & 世界", body="line1\nline2 &= x")
        ok("dryRun 成功且不打开应用",
           valid.get("ok") is True and valid.get("composerOpened") is False
           and valid.get("method") == "preview", valid)
        path, query = query_dict(valid.get("mailto") or "")
        ok("mailto 收件人/抄送/密送/主题/正文正确",
           path == f"{TAG}@example.com,second@example.com"
           and query.get("cc") == "cc@example.com"
           and query.get("bcc") == "bcc@example.com"
           and query.get("subject") == "Hello & 世界"
           and query.get("body") == "line1\nline2 &= x", valid.get("mailto"))
        ok("收件人数组回显", valid.get("to") == [f"{TAG}@example.com", "second@example.com"], valid)

        no_to = compose(subject="No recipient", body="draft")
        ok("允许无收件人起草", no_to.get("ok") is True and no_to.get("to") == [], no_to)

        bad = compose(to="not-an-email", subject="x", body="y")
        ok("非法地址拒绝", "invalid e-mail address" in (bad.get("error") or "").lower(), bad)

        injected = compose(to="a@example.com", subject="Hi\nBcc: evil@example.com", body="x")
        ok("头注入拒绝", "line breaks" in (injected.get("error") or "").lower(), injected)

        empty = compose(to="a@example.com", subject="Hi", body="   ")
        ok("空正文拒绝", "body is empty" in (empty.get("error") or "").lower(), empty)

        missing = compose(to="a@example.com", subject="Hi", body="x",
                          attachments=[f"{workspace}/does-not-exist.pdf"])
        ok("缺失附件拒绝", "attachment not found" in (missing.get("error") or "").lower(), missing)

        small = pathlib.Path(workspace) / f"{TAG}-small.txt"
        small.write_text("attachment")
        created.append(small)
        with_attachment = compose(to="a@example.com", subject="Hi", body="x",
                                  attachments=[str(small)])
        ok("正常附件计数",
           with_attachment.get("ok") is True and with_attachment.get("attachmentCount") == 1,
           with_attachment)

        huge = pathlib.Path(workspace) / f"{TAG}-huge.bin"
        with open(huge, "wb") as handle:
            handle.truncate(26 * 1024 * 1024)
        created.append(huge)
        too_big = compose(to="a@example.com", subject="Hi", body="x",
                          attachments=[str(huge)])
        ok("超大附件拒绝", "exceed" in (too_big.get("error") or "").lower(), too_big)

        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "composeEmail",
            "args": {"to": "a@example.com", "subject": "Tool chain",
                     "body": "hello", "dryRun": True},
        }]})
        text = chain.get("text") or ""
        ok("Agent 工具走同一路径",
           chain.get("ok") is True and "composerOpened: false" in text
           and "method: preview" in text and "mailto:" in text, chain)
    finally:
        for path in created:
            try:
                path.unlink(missing_ok=True)
            except Exception:
                pass

    failed = [name for name, good in checks if not good]
    print(f"\n邮件撰写 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
