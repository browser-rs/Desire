#!/usr/bin/env python3
"""PDF 打开前只读兼容预检 E2E（v0.9.37 O-10）。

覆盖：普通文本/批注 PDF、表单（无签名）、签名域、无文本层、加密/锁定 PDF 的
features/editLevel/actionRisks；源文件字节不变；不返回正文/表单值；错误码；快照。
用法：python3 tests/pdf-preflight-e2e.py（run-targeted pdf-preflight）
前置：封闭实例。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def run_swift(script, args, timeout=120):
    return subprocess.run(["xcrun", "swift", str(ROOT / script), *args],
                          capture_output=True, text=True, timeout=timeout)


def feature_codes(report):
    return {f.get("code") for f in report.get("features") or []}


def risks(report):
    return {r.get("action"): r for r in report.get("actionRisks") or []}


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o10-pdf-"))
    try:
        text_pdf = work / "text.pdf"
        scanned_pdf = work / "scanned.pdf"
        encrypted_pdf = work / "encrypted.pdf"
        form_pdf = work / "form.pdf"
        signed_pdf = work / "signed.pdf"
        for mode, path in (("text", text_pdf), ("scanned", scanned_pdf),
                           ("encrypted", encrypted_pdf)):
            made = run_swift("tests/tools/pdf-preflight-fixture.swift", [str(path), mode])
            if made.returncode != 0 or not path.is_file():
                ok(f"生成 {mode} PDF 夹具", False, made.stderr[-240:])
                return 1
        form_made = run_swift("tests/tools/pdf-form-fixture.swift",
                              [str(form_pdf), "--no-signature"])
        signed_made = run_swift("tests/tools/pdf-form-fixture.swift", [str(signed_pdf)])
        ok("生成文本/扫描/加密/表单/签名 PDF 夹具",
           form_pdf.is_file() and signed_pdf.is_file()
           and form_made.returncode == 0 and signed_made.returncode == 0,
           (form_made.stderr[-200:], signed_made.stderr[-200:]))
        hashes = {p: sha(p) for p in (text_pdf, scanned_pdf, encrypted_pdf, form_pdf, signed_pdf)}

        text = call("POST", "/documents/pdf/preflight", {"path": str(text_pdf)})
        tr = risks(text)
        ok("文本+批注 PDF：full-editor、text-layer/annotations 且只读",
           text.get("ok") is True and text.get("kind") == "pdf"
           and text.get("readOnly") is True and text.get("editLevel") == "full-editor"
           and {"text-layer", "annotations"} <= feature_codes(text), text)
        ok("文本+批注 PDF：动作风险允许常规操作且不返回正文哨兵",
           tr.get("view", {}).get("allowed") is True
           and tr.get("annotate", {}).get("allowed") is True
           and tr.get("create-forms", {}).get("allowed") is True
           and "PREFLIGHT-SECRET" not in json.dumps(text, ensure_ascii=False)
           and "text layer" not in json.dumps(text, ensure_ascii=False), text)

        scanned = call("POST", "/documents/pdf/preflight", {"path": str(scanned_pdf)})
        ok("扫描 PDF：无文本层提示需要 OCR",
           any(f.get("code") == "no-text-layer" and f.get("status") == "limited"
               and "OCR" in (f.get("detail") or "")
               for f in scanned.get("features") or [])
           and risks(scanned).get("ocr-searchable", {}).get("allowed") is True,
           scanned)
        ok("无文本层扫描 PDF：no-text-layer limited、0 附件不伪造计数",
           scanned.get("ok") is True
           and "no-text-layer" in feature_codes(scanned)
           and any(f.get("code") == "no-text-layer" and f.get("status") == "limited"
                   for f in scanned.get("features") or [])
           and all(f.get("status") != "preserved"
                   for f in scanned.get("features") or [] if f.get("code") == "attachments"),
           scanned)

        form = call("POST", "/documents/pdf/preflight", {"path": str(form_pdf)})
        fr = risks(form)
        ok("表单（无签名）PDF：form-fields 支持并带字段计数",
           form.get("ok") is True and any(
               f.get("code") == "form-fields" and f.get("status") == "supported"
               and "text=" in (f.get("detail") or "")
               for f in form.get("features") or [])
           and "signature-fields" not in feature_codes(form), form)
        ok("表单（无签名）PDF：create/flatten/fill 允许且不返回字段值",
           fr.get("create-forms", {}).get("allowed") is True
           and fr.get("flatten-forms", {}).get("allowed") is True
           and fr.get("fill-forms", {}).get("allowed") is True
           and "Ada" not in json.dumps(form, ensure_ascii=False), form)

        signed = call("POST", "/documents/pdf/preflight", {"path": str(signed_pdf)})
        sr = risks(signed)
        ok("签名域 PDF：limited-edit 且列出 signature-fields 特性",
           signed.get("ok") is True and signed.get("editLevel") == "limited-edit"
           and any(f.get("code") == "signature-fields" and f.get("status") == "limited"
                   for f in signed.get("features") or []), signed)
        ok("签名域 PDF：create/flatten/OCR/redact 阻断，fill 提示签名风险",
           sr.get("create-forms", {}).get("allowed") is False
           and sr.get("create-forms", {}).get("code") == "pdf-signed"
           and sr.get("flatten-forms", {}).get("allowed") is False
           and sr.get("ocr-searchable", {}).get("allowed") is False
           and sr.get("redact", {}).get("allowed") is False
           and sr.get("fill-forms", {}).get("allowed") is True
           and sr.get("fill-forms", {}).get("code") == "signature-risk", sr)

        encrypted = call("POST", "/documents/pdf/preflight", {"path": str(encrypted_pdf)})
        er = risks(encrypted)
        ok("加密/锁定 PDF：encrypted/locked 特性与受限编辑级别",
           encrypted.get("ok") is True and any(
               f.get("code") in ("encrypted", "locked") and f.get("status") in ("limited", "read-only")
               for f in encrypted.get("features") or [])
           and encrypted.get("editLevel") in ("limited-edit", "read-only"), encrypted)
        ok("加密/锁定 PDF：create/flatten/OCR/redact 阻断且不泄露密码",
           er.get("create-forms", {}).get("allowed") is False
           and er.get("flatten-forms", {}).get("allowed") is False
           and er.get("ocr-searchable", {}).get("allowed") is False
           and er.get("redact", {}).get("allowed") is False
           and "preflight-pass" not in json.dumps(encrypted, ensure_ascii=False), encrypted)

        not_found = call("POST", "/documents/pdf/preflight", {"path": str(work / "nope.pdf")})
        txt = work / "note.txt"
        txt.write_text("not a pdf")
        invalid = call("POST", "/documents/pdf/preflight", {"path": str(txt)})
        no_path = call("POST", "/documents/pdf/preflight", {})
        ok("不存在的路径 → not-found", not_found.get("code") == "not-found", not_found)
        ok("非 PDF 文件 → invalid-pdf", invalid.get("code") == "invalid-pdf", invalid)
        ok("缺少 path → invalid-input", no_path.get("code") == "invalid-input", no_path)
        ok("预检前后所有夹具字节不变（只读）",
           all(sha(p) == h for p, h in hashes.items()))

        snap = call("GET", "/panel/snapshot?name=pdfpreflight")
        ok("pdfpreflight 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
