#!/usr/bin/env python3
"""PDF 涂黑结果自动验证 E2E（v0.9.32 O-04）。

3 页可选文字 PDF（页 1 带矩形批注）：/pdf/redact 涂黑页 1 矩形 → 自动验证
verified（页数/边界/被涂页无可提取文字/暗覆盖/未涂页文字与批注保持）→ 独立
PDFKit 回读输出；源文件不变；只读 /pdf/redaction/verify 复核；伪造输出触发
redacted-text-extractable/redaction-rect-not-dark；同源/覆盖拒绝；报告快照可拍。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/pdf-redaction-verify-e2e.py
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def fixture(args, timeout=120):
    run = subprocess.run(["xcrun", "swift", str(ROOT / "tests/tools/pdf-redact-fixture.swift"), *args],
                         capture_output=True, text=True, timeout=timeout)
    return run


def inspect(path):
    run = fixture([str(path), "--inspect"])
    try:
        return json.loads(run.stdout)
    except Exception:
        return {"error": run.stdout + run.stderr}


def open_pdf(path):
    call("POST", "/open-file", {"path": str(path)})
    end = time.time() + 20
    state = {}
    while time.time() < end:
        state = call("GET", "/pdf/form")
        if state.get("ok") is True:
            return state
        time.sleep(0.25)
    return state


def main() -> int:
    guard_single_dev_instance()
    if (call("GET", "/state").get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-pdf-verify-"))
    source = folder / "source.pdf"
    output = folder / "redacted.pdf"
    fake = folder / "fake.pdf"
    try:
        made = fixture([str(source)])
        ok("生成 3 页文字+批注 PDF 夹具", source.is_file() and made.returncode == 0,
           made.stderr[-240:])
        if not source.is_file():
            return 2
        src_info = inspect(source)
        ok("源夹具可提取文字且页 1 有 Square 批注",
           src_info.get("pageCount") == 3
           and "SECRET-ALPHA" in src_info["pages"][0]["text"]
           and any("Square" in a for a in src_info["pages"][0]["annotations"])
           and "KEEP-PAGE-2" in src_info["pages"][1]["text"]
           and "KEEP-PAGE-3" in src_info["pages"][2]["text"], src_info)
        source_sha = sha(source)
        opened = open_pdf(source)
        ok("PDF 工作台打开源文件", opened.get("ok") is True, opened)

        rect = [[40, 300, 320, 140]]
        redacted = call("POST", "/pdf/redact", {
            "page": 1, "rects": rect, "output": str(output)})
        ver = redacted.get("verification") or {}
        ok("/pdf/redact 成功并返回 verified 报告",
           redacted.get("ok") is True and redacted.get("pages") == 3
           and ver.get("status") == "verified" and ver.get("sourcePages") == 3
           and ver.get("outputPages") == 3 and ver.get("redactedPages") == [1]
           and ver.get("checkedRects") == 1 and ver.get("textRemovedPages") == [1]
           and ver.get("issues") == [], redacted)
        ok("涂黑输出为新文件、源文件逐字节不变",
           output.is_file() and sha(source) == source_sha, str(output))
        out_info = inspect(output)
        ok("独立 PDFKit 回读：页数/边界保持、被涂页文本清空且无批注",
           out_info.get("pageCount") == 3
           and abs(out_info["pages"][0]["width"] - src_info["pages"][0]["width"]) <= 1
           and abs(out_info["pages"][0]["height"] - src_info["pages"][0]["height"]) <= 1
           and out_info["pages"][0]["text"].strip() == ""
           and out_info["pages"][0]["annotations"] == [], out_info)
        ok("独立回读：未涂页 2/3 文字保留",
           "KEEP-PAGE-2" in out_info["pages"][1]["text"]
           and "KEEP-PAGE-3" in out_info["pages"][2]["text"],
           (out_info["pages"][1]["text"], out_info["pages"][2]["text"]))
        raw_payload = json.dumps(redacted, ensure_ascii=False)
        ok("报告/响应不含被涂文字或参数原文",
           "SECRET-ALPHA" not in raw_payload and "KEEP-PAGE" not in raw_payload,
           raw_payload[:240])

        # 只读复核通过
        verify = call("POST", "/pdf/redaction/verify", {
            "source": str(source), "output": str(output),
            "redactedPages": [1], "rectsByPage": {"1": rect}})
        ok("只读 /pdf/redaction/verify 复核输出 verified",
           verify.get("ok") is True
           and (verify.get("verification") or {}).get("status") == "verified"
           and (verify.get("verification") or {}).get("checkedRects") == 1,
           verify)

        # 伪造输出（复制源文件未涂黑）触发失败问题码
        shutil.copyfile(source, fake)
        bad = call("POST", "/pdf/redaction/verify", {
            "source": str(source), "output": str(fake),
            "redactedPages": [1], "rectsByPage": {"1": rect}})
        bad_ver = bad.get("verification") or {}
        bad_codes = {issue.get("code") for issue in bad_ver.get("issues") or []}
        ok("伪造未涂黑输出：报 redacted-text-extractable 与 redaction-rect-not-dark",
           bad.get("ok") is True and bad_ver.get("status") == "failed"
           and "redacted-text-extractable" in bad_codes
           and "redaction-rect-not-dark" in bad_codes, bad)
        same = call("POST", "/pdf/redaction/verify", {
            "source": str(source), "output": str(source), "redactedPages": [1]})
        same_codes = {issue.get("code") for issue in (same.get("verification") or {}).get("issues") or []}
        ok("只读复核同源：报 output-same-as-source",
           same.get("ok") is True and same_codes == {"output-same-as-source"}, same)

        # 拒绝覆盖/同源/坏参数，不留下半成品
        same_out = call("POST", "/pdf/redact", {
            "page": 1, "rects": rect, "output": str(source)})
        ok("涂黑拒绝覆盖/同源源文件",
           same_out.get("ok") is not True and bool(same_out.get("error"))
           and sha(source) == source_sha, same_out)
        exists = call("POST", "/pdf/redact", {
            "page": 1, "rects": rect, "output": str(output)})
        ok("涂黑拒绝写入已存在输出",
           exists.get("ok") is not True and bool(exists.get("error")), exists)
        oob = call("POST", "/pdf/redact", {
            "page": 1, "rects": [[390, 480, 80, 80]],
            "output": str(folder / "oob.pdf")})
        ok("越界涂黑被拒绝且不创建输出",
           oob.get("ok") is not True and not (folder / "oob.pdf").exists(), oob)
        missing = call("POST", "/pdf/redaction/verify", {
            "source": str(folder / "nope.pdf"), "output": str(output)})
        ok("只读复核缺文件返回错误", missing.get("ok") is False, missing)

        # 报告 Sheet 离屏快照（成功/失败）
        snap = call("GET", "/panel/snapshot?name=pdfredactionreport&width=500&height=340")
        snap_fail = call("GET", "/panel/snapshot?name=pdfredactionreportfailed&width=500&height=340")
        ok("pdfredactionreport 成功/失败快照可拍",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("status") == "verified"
           and snap_fail.get("status") == "failed"
           and "redacted-text-extractable" in (snap_fail.get("issues") or []),
           (snap, snap_fail))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nPDF 涂黑自动验证 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
