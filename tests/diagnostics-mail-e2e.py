#!/usr/bin/env python3
"""诊断一键邮件 E2E（v0.9.8 R2）：生成诊断 zip → 复制附件 → 打开/预览草稿。
dryRun 不碰邮件应用；断言附件存在、zip 完整、正文含边界说明、收件人留空。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/diagnostics-mail-e2e.py
（或 bash tests/run-targeted.sh diagnostics-mail）
"""

import json
import os
import pathlib
import shutil
import sys
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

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


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    result = {}
    try:
        result = call("POST", "/diag/email", {"dryRun": True})
        ok("诊断草稿生成成功", result.get("ok") is True, result)
        archive = pathlib.Path(result.get("archive") or "")
        attachment = pathlib.Path(result.get("attachment") or "")
        size = int(result.get("sizeBytes") or 0)
        ok("诊断 zip 与附件存在",
           archive.is_file() and attachment.is_file() and size > 0,
           (str(archive), str(attachment), size))
        if archive.is_file():
            with zipfile.ZipFile(archive) as z:
                bad = z.testzip()
            ok("诊断 zip 完整", bad is None, bad)
        ok("附件是独立副本（或可用的原包）",
           attachment.is_file() and attachment.parent != archive.parent
           or attachment == archive, (str(attachment), str(archive)))
        ok("收件人留空、不自动发送",
           result.get("recipients") == []
           and result.get("composerOpened") is False
           and result.get("method") == "preview", result)
        subject = result.get("subject") or ""
        body = result.get("body") or ""
        ok("主题/正文带版本与内容说明",
           subject.startswith("Desire diagnostics v")
           and "Nothing is sent automatically" in body
           and "Attached:" in body and "MetricKit" in body, subject)
        ok("附件路径进入计划",
           (result.get("attachments") or []) == [str(attachment)],
           result.get("attachments"))
    finally:
        for raw in [result.get("archive"), result.get("attachment")]:
            if not raw:
                continue
            path = pathlib.Path(raw)
            if path.name.startswith("desire-diagnostics-") and path.is_file():
                try:
                    path.unlink()
                except Exception:
                    pass
            parent = path.parent
            if parent.name.startswith("desire-diagnostics-mail-"):
                shutil.rmtree(parent, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\n诊断邮件 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
