#!/usr/bin/env python3
"""v0.9.12 定向 E2E：出站政策 / DOCX 表格结构 / PDF 批量 / 多机位自动同步。

需要封闭实例（--data-dir）；不真实发信。视频 fixture 需要 ffmpeg。
"""
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request
import wave
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
TMP = pathlib.Path(tempfile.mkdtemp(prefix="v0912-e2e-"))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=30):
    end = time.time() + timeout
    while time.time() < end:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.25)
    return None


def docx(path):
    document = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:r><w:t>Intro</w:t></w:r></w:p>
<w:tbl><w:tblPr/><w:tblGrid><w:gridCol w:w="1200"/><w:gridCol w:w="800"/></w:tblGrid>
<w:tr><w:tc><w:p><w:r><w:t>Name</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Qty</w:t></w:r></w:p></w:tc></w:tr>
<w:tr><w:tc><w:p><w:r><w:t>Apple</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>3</w:t></w:r></w:p></w:tc></w:tr>
</w:tbl></w:body></w:document>"""
    ct = """<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", document)


def wave_with_pulses(path, shift):
    rate = 48000
    frames = bytearray()
    for i in range(rate * 4):
        t = i / rate
        value = 0
        for at in (1.0, 2.0, 3.0):
            if abs((t - shift) - at) < 0.06:
                value = 12000
                break
        frames += struct.pack("<h", value)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(bytes(frames))


def test_outbound():
    before = call("GET", "/outbound").get("policy") or {}
    call("POST", "/outbound/policy", {
        "enabled": True, "emailHourlyLimit": 1, "emailDailyLimit": 10,
        "dppHourlyLimit": 1, "dppDailyLimit": 10,
        "blockedDomains": ["blocked.example"],
    })
    normal = call("POST", "/outbound/check", {
        "channel": "email", "to": "a@example.com", "body": "hi"})
    ok("出站：正常仍要求确认", normal.get("decision") == "requireApproval", normal)
    bg = call("POST", "/outbound/check", {
        "channel": "email", "to": "a@example.com", "body": "hi", "origin": "background"})
    ok("出站：后台禁发", bg.get("decision") == "deny"
       and "Scheduled" in bg.get("reason", ""), bg)
    blocked = call("POST", "/outbound/check", {
        "channel": "email", "to": "a@blocked.example", "body": "hi"})
    ok("出站：域名黑名单", blocked.get("decision") == "deny", blocked)
    call("POST", "/outbound/policy", before)


def test_docx():
    path = TMP / "table.docx"
    docx(path)
    inserted = call("POST", "/documents/docx/table/edit", {
        "path": str(path), "table": 1, "op": "insertRow", "row": 2})
    ok("DOCX：插行", inserted.get("ok") is True and inserted.get("applied") == 1,
       inserted)
    parts = call("GET", f"/documents/docx/parts?path={path}")
    table = (parts.get("tables") or [{}])[0]
    ok("DOCX：结构回读", table.get("rows") and len(table["rows"]) == 3, parts)
    deleted = call("POST", "/documents/docx/table/edit", {
        "path": str(path), "table": 1, "op": "deleteColumn", "col": 2})
    ok("DOCX：删列", deleted.get("ok") is True, deleted)
    ok("DOCX：备份存在",
       pathlib.Path(str(path) + ".bak").exists())


def test_pdf():
    pdf = TMP / "form.pdf"
    gen = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"), str(pdf)],
        capture_output=True, text=True, timeout=120)
    ok("PDF fixture 生成", pdf.is_file() and gen.returncode == 0, gen.stderr[-300:])
    if not pdf.is_file():
        return
    call("POST", "/open-file", {"path": str(pdf)})
    state = wait_until(lambda: (lambda s: s if s.get("ok") else None)(
        call("GET", "/pdf/form")), 20)
    ok("PDF 工作台打开", state is not None, state)
    bulk = call("POST", "/pdf/form/bulk", {
        "values": {"name": "Ada", "agree": "on", "plan": "Pro",
                   "size": "Small"},
        "save": False,
    })
    ok("PDF 批量填充", bulk.get("ok") is True and bulk.get("applied", 0) >= 4, bulk)
    state = call("GET", "/pdf/form")
    by_name = {}
    for field in state.get("fields", []):
        by_name.setdefault(field.get("name"), []).append(field)
    ok("PDF 批量值回读",
       by_name.get("name", [{}])[0].get("value") == "Ada"
       and by_name.get("plan", [{}])[0].get("value") == "Pro", by_name)
    bad = call("POST", "/pdf/form/bulk", {
        "values": {"missing": "x"}, "save": False})
    ok("PDF 未知字段拒绝", bad.get("ok") is False, bad)


def test_multicam():
    if not shutil.which("ffmpeg"):
        print("（跳过多机位：未安装 ffmpeg）")
        return
    a_wav, b_wav = TMP / "a.wav", TMP / "b.wav"
    wave_with_pulses(a_wav, 0)
    wave_with_pulses(b_wav, 0.5)
    a_mp4, b_mp4 = TMP / "mc-a.mp4", TMP / "mc-b.mp4"
    for wav, out in ((a_wav, a_mp4), (b_wav, b_mp4)):
        subprocess.run([
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=red:s=320x240:d=4",
            "-i", str(wav), "-c:v", "libx264", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-shortest", "-y", str(out),
        ], check=True)
    opened = call("POST", "/creative/handoff", {
        "source": "file", "path": str(a_mp4), "destination": "videoPro"})
    ok("VideoPro 打开", opened.get("ok") is True, opened)
    time.sleep(1)
    call("POST", "/video/edit", {"action": "new"})
    call("POST", "/video/edit", {"action": "addmedia", "paths": [str(a_mp4), str(b_mp4)]})
    call("POST", "/video/edit", {"action": "addclip", "path": str(a_mp4),
                                 "track": "video", "at": 0})
    created = call("POST", "/video/multicam", {
        "op": "create", "paths": [str(a_mp4), str(b_mp4)]})
    ok("多机位创建", created.get("ok") is True, created)
    synced = call("POST", "/video/multicam/autosync", {})
    angles = (synced.get("multicam") or {}).get("angles") or []
    offsets = [angle.get("syncOffset", 0) for angle in angles]
    ok("多机位自动同步 0.5s", synced.get("ok") is True
       and len(offsets) == 2 and abs(offsets[1] - 0.5) <= 0.08, synced)
    bid = next((angle.get("id") for angle in angles if angle.get("label", "").endswith("mc-b.mp4")), None)
    if bid:
        call("POST", "/video/multicam", {"op": "cut", "angleID": bid, "at": 2})
        built = call("POST", "/video/multicam", {"op": "build"})
        state = call("GET", "/video/state")
        clips = state.get("clips") or []
        ok("多机位拍平", built.get("ok") is True and len(clips) == 2
           and abs(clips[1].get("sourceStart", 0) - 2.5) <= 0.08,
           {"built": built, "clips": clips})


def main() -> int:
    if not guard.guard_single_dev_instance():
        return 2
    if not guard.instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        test_outbound()
        test_docx()
        test_pdf()
        test_multicam()
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    failed = [name for name, value in checks if not value]
    print(f"\nv0.9.12 定向 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
