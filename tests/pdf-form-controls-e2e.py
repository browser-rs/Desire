#!/usr/bin/env python3
"""PDF 表单控件 E2E（v0.9.6 件 7-2）：勾选/单选/下拉/文本写入 + 保存后重开。

fixture 由 `tests/tools/pdf-form-fixture.swift` 用 PDFKit 生成；通过桥
`GET/POST /pdf/form` 驱动已打开的工作台（不需要 UI 点击）。
前置：封闭实例（run-targeted 默认起）。
用法：python3 tests/pdf-form-controls-e2e.py
      （或 bash tests/run-targeted.sh pdf-form-controls）
"""

import json
import pathlib
import shutil
import subprocess
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def inspect(pdf):
    out = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
         str(pdf), "--inspect"],
        capture_output=True, text=True, timeout=120)
    for line in reversed(out.stdout.strip().splitlines()):
        try:
            return json.loads(line)
        except Exception:
            continue
    return []


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    run = uuid.uuid4().hex[:8]
    folder = pathlib.Path(data_dir) / "Automation" / f"pdf-form-{run}"
    folder.mkdir(parents=True, exist_ok=True)
    pdf = folder / "form.pdf"
    try:
        generated = subprocess.run(
            ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"), str(pdf)],
            capture_output=True, text=True, timeout=120)
        ok("fixture 生成", pdf.is_file() and generated.returncode == 0,
           generated.stderr[-300:])
        if not pdf.is_file():
            raise SystemExit(1)

        call("POST", "/open-file", {"path": str(pdf)})
        state = {}
        deadline = time.time() + 20
        while time.time() < deadline:
            state = call("GET", "/pdf/form")
            if state.get("ok") is True:
                break
            time.sleep(0.25)
        ok("PDF 工作台打开", state.get("ok") is True, state)
        fields = state.get("fields", [])
        kinds = {f.get("name"): f.get("kind") for f in fields}
        ok("文本字段识别", kinds.get("name") == "text", kinds)
        ok("勾选字段识别", kinds.get("agree") == "checkbox", kinds)
        ok("单选字段识别", kinds.get("size") == "radio", kinds)
        ok("下拉字段识别", kinds.get("plan") == "choice", kinds)
        ok("签名字段识别", kinds.get("sig") == "signature", kinds)
        sig = next((f for f in fields if f.get("name") == "sig"), {})
        ok("签名字段只读", sig.get("readOnly") is True, sig)

        # v0.9.20 H3：表单行 id 稳定——两次读取、值变化后都必须是同一串 id，
        # 否则 SwiftUI 的 ForEach 每次重绘换身份，文本框按一次键就丢焦点。
        ids_before = [f.get("id") for f in fields]
        state2 = call("GET", "/pdf/form")
        ids_again = [f.get("id") for f in state2.get("fields", [])]
        ok("表单行 id 稳定（重读不变）",
           bool(ids_before) and all(ids_before) and ids_before == ids_again,
           f"{ids_before} != {ids_again}")

        # 勾选 / 单选 / 下拉 / 文本依次写入（最后一次顺带保存）。
        ok("勾选写入", call("POST", "/pdf/form",
                           {"name": "agree", "checked": True}).get("applied") == 1)
        radio = call("POST", "/pdf/form", {"name": "size", "value": "Small"})
        ok("单选写入", radio.get("applied") == 1, radio)
        choice = call("POST", "/pdf/form", {"name": "plan", "value": "Pro"})
        ok("下拉写入", choice.get("applied") == 1, choice)
        text = call("POST", "/pdf/form",
                    {"name": "name", "value": "Grace", "save": True})
        ok("文本写入并保存", text.get("applied") == 1 and text.get("saved") is True, text)
        ok("保存后不再脏", text.get("dirty") is False, text)

        saved = inspect(pdf)
        by_name = {}
        for item in saved:
            by_name.setdefault(item.get("name"), []).append(item)
        agree = (by_name.get("agree") or [{}])[0]
        ok("保存后勾选为 on", agree.get("state") == 1, agree)
        # PDFKit 对没有 AP 流的合成单选组重开时读不回状态；直接核对写盘字节。
        raw = pdf.read_bytes()
        ok("保存后单选组写入 Small",
           b"/V (Small)" in raw and b"/AS /Small" in raw, raw[:0])
        ok("保存后单选组另一项 Off", b"/AS /Off" in raw, raw[:0])
        plan = (by_name.get("plan") or [{}])[0]
        ok("保存后下拉为 Pro", plan.get("value") == "Pro", plan)
        name = (by_name.get("name") or [{}])[0]
        ok("保存后文本为 Grace", name.get("value") == "Grace", name)

        # v0.9.20 H4：导出视图里单选是"选中项的状态名"，导出→导入可原样往返。
        values = (call("GET", "/pdf/form").get("values") or {})
        ok("单选导出为状态名", values.get("size") == "Small", values)
        reimport = call("POST", "/pdf/form/bulk", {"values": {"size": "Small"}})
        ok("单选导出值可原样批量填回", reimport.get("applied") == 1, reimport)
        ok("填回后仍是 Small",
           (call("GET", "/pdf/form").get("values") or {}).get("size") == "Small")

        # 只读/非法值拒绝。
        sig_write = call("POST", "/pdf/form", {"name": "sig", "value": "x"})
        ok("签名写入拒绝", bool(sig_write.get("error")), sig_write)
        bad_choice = call("POST", "/pdf/form", {"name": "plan", "value": "Nope"})
        ok("下拉非法值拒绝", bool(bad_choice.get("error")), bad_choice)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\nPDF 表单控件 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
