#!/usr/bin/env python3
"""v0.9.13 定向 E2E：常驻状态、DPP 事件日志、DOCX 修订、PDF 注释/flatten、关键帧复制。

需要封闭实例（--data-dir）；不真实发信/下单；本地 HTTP fixture 用固定 8878。
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
TMP = pathlib.Path(tempfile.mkdtemp(prefix="v0913-e2e-"))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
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
        time.sleep(0.3)
    return None


def make_docx(path):
    document = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:ins w:id="1" w:author="Ada" w:date="2026-01-01"><w:r><w:t>added</w:t></w:r></w:ins>\
<w:del w:id="2" w:author="Bob" w:date="2026-01-02"><w:r><w:delText>removed</w:delText></w:r></w:del></w:p>
<w:p><w:r><w:t>plain</w:t></w:r></w:p>
</w:body></w:document>"""
    ct = """<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", document)


def test_resident():
    state = call("GET", "/resident/status")
    ok("常驻状态端点", state.get("specs") == 0 and state.get("leases") == 0
       and state.get("needsApproval") == 0, state)
    sim = call("POST", "/resident/simulate", {})
    ok("常驻模拟作业", sim.get("ok") is True
       and (sim.get("state") or {}).get("specs") == 1, sim)
    ok("续跑唤醒时刻", (sim.get("state") or {}).get("nextResume") is not None, sim)
    handed = call("POST", "/resident/handoff", {})
    ok("退出交接", (handed.get("interrupted") or 0) >= 1, handed)
    if sim.get("id"):
        call("POST", "/resident/clear", {"id": sim["id"]})


def test_dpp_events():
    site = TMP / "site"
    site.mkdir()
    (site / "index.html").write_text("""<!doctype html><html><body>
<div id="host"></div>
<script type="application/x-desire+json">{"events":{"ping":{"watch":".ping"}}}</script>
<script>setTimeout(function(){document.getElementById('host').innerHTML='<div class="ping">new</div>'},3000)</script>
</body></html>""")
    server = subprocess.Popen(
        [sys.executable, "-m", "http.server", "8878", "--bind", "127.0.0.1"],
        cwd=site, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(0.5)
        call("POST", "/dpp/mode", {"host": "127.0.0.1", "mode": "off"})
        added = call("POST", "/watches/add", {
            "name": "v0913-dpp", "url": "http://127.0.0.1:8878/index.html",
            "minutes": 5, "dppEventsEnabled": True})
        ok("事件型 watch 创建", added.get("ok") is True, added)
        call("POST", "/watches/check", {"name": "v0913-dpp"})
        pending = wait_until(
            lambda: (lambda s: s if s.get("pending", 0) > 0 else None)(
                call("GET", "/dpp/events/journal")), 30)
        ok("离屏事件写入 journal", pending is not None, pending)
        if pending:
            event = pending["events"][0]
            ok("事件内容", event.get("event") == "ping"
               and str(event.get("host", "")).startswith("127.0.0.1"), event)
        call("POST", "/dpp/events/drain", {})
        drained = wait_until(
            lambda: (lambda s: s if s.get("pending", 0) == 0 else None)(
                call("GET", "/dpp/events/journal")), 20)
        ok("journal 可交付", drained is not None, drained)
    finally:
        server.terminate()
        try:
            server.wait(timeout=5)
        except Exception:
            server.kill()
        call("POST", "/watches/remove", {"name": "v0913-dpp"})


def test_docx_revisions():
    path = TMP / "rev.docx"
    make_docx(path)
    listed = call("GET", f"/documents/docx/revisions?path={path}")
    ok("DOCX 修订列表", listed.get("ok") is True and len(listed.get("revisions", [])) == 2,
       listed)
    accepted = call("POST", "/documents/docx/revisions", {
        "path": str(path), "action": "accept"})
    ok("DOCX 接受修订", accepted.get("ok") is True and accepted.get("applied") == 2,
       accepted)
    ok("DOCX 写前备份", pathlib.Path(str(path) + ".bak").exists())
    after = call("GET", f"/documents/docx/revisions?path={path}")
    ok("DOCX 修订已清", after.get("ok") is True and len(after.get("revisions", [])) == 0,
       after)
    parts = call("GET", f"/documents/docx/parts?path={path}")
    texts = [p.get("text") for part in parts.get("parts", []) for p in part.get("paragraphs", [])]
    ok("DOCX 接受后文本", any("added" in (t or "") for t in texts)
       and not any("removed" in (t or "") for t in texts), texts)


def test_pdf_annotations():
    pdf = TMP / "form.pdf"
    generated = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"), str(pdf)],
        capture_output=True, text=True, timeout=120)
    if not pdf.is_file():
        ok("PDF fixture 生成", False, generated.stderr[-300:])
        return
    call("POST", "/open-file", {"path": str(pdf)})
    wait_until(lambda: (lambda s: s if s.get("ok") else None)(call("GET", "/pdf/form")), 20)
    added = call("POST", "/pdf/annotations", {
        "action": "addInk", "page": 0,
        "points": [[20, 20], [40, 40], [60, 30]]})
    ok("PDF 墨迹注释", added.get("ok") is True, added)
    listed = call("GET", "/pdf/annotations")
    ok("PDF 注释列表", listed.get("ok") is True and listed.get("count", 0) >= 1, listed)
    output = TMP / "flattened.pdf"
    flattened = call("POST", "/pdf/flatten", {
        "output": str(output), "confirm": True})
    ok("PDF flatten 副本", flattened.get("ok") is True and output.is_file()
       and output.stat().st_size > 0, flattened)
    call("POST", "/open-file", {"path": str(output)})
    wait_until(lambda: (lambda s: s if s.get("ok") else None)(call("GET", "/pdf/form")), 20)
    flat = call("GET", "/pdf/annotations")
    ok("flatten 后无注释对象", flat.get("ok") is True and flat.get("count", -1) == 0, flat)


def test_image_smart_object():
    if not shutil.which("ffmpeg"):
        print("（跳过智能对象：未安装 ffmpeg）")
        return
    first = TMP / "smart-red.png"
    second = TMP / "smart-green.png"
    for color, path in (("red", first), ("green", second)):
        subprocess.run([
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", f"color=c={color}:s=64x64:d=1",
            "-frames:v", "1", "-y", str(path),
        ], check=True)
    opened = call("POST", "/creative/handoff", {
        "source": "file", "path": str(first), "destination": "imagePro"})
    ok("ImagePro 打开", opened.get("ok") is True, opened)
    time.sleep(1)
    placed = call("POST", "/image/edit", {
        "action": "place", "path": str(first), "smart": True})
    ok("智能对象置入", placed.get("ok") is True and placed.get("smart") is True, placed)
    styled = call("POST", "/image/edit", {
        "action": "layer", "op": "style",
        "innerShadow": True, "colorOverlay": True, "bevel": True})
    ok("图层效果开关", styled.get("ok") is True and styled.get("innerShadow") is True,
       styled)
    replaced = call("POST", "/image/edit", {
        "action": "layer", "op": "smart", "mode": "replace", "path": str(second)})
    ok("智能对象替换", replaced.get("ok") is True and replaced.get("smart") is True,
       replaced)
    from urllib.parse import quote
    state = call("GET", f"/image/state?file={quote(str(first))}")
    active = next((l for l in state.get("layers", [])
                   if l.get("smartName") == "smart-green.png"), {})
    ok("智能对象状态回读", active.get("smart") is True, active)


def test_video_keyframes():
    if not shutil.which("ffmpeg"):
        print("（跳过关关键帧：未安装 ffmpeg）")
        return
    clip = TMP / "key.mp4"
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", "color=c=blue:s=320x240:d=4",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-y", str(clip),
    ], check=True)
    opened = call("POST", "/creative/handoff", {
        "source": "file", "path": str(clip), "destination": "videoPro"})
    ok("VideoPro 打开", opened.get("ok") is True, opened)
    time.sleep(1)
    call("POST", "/video/edit", {"action": "new"})
    call("POST", "/video/edit", {"action": "addmedia", "paths": [str(clip)]})
    call("POST", "/video/edit", {"action": "addclip", "path": str(clip),
                                 "track": "video", "at": 0})
    state = call("GET", "/video/state")
    clip_id = (state.get("clips") or [{}])[0].get("id")
    if not clip_id:
        ok("关键帧：找不到片段", False, state)
        return
    call("POST", "/video/edit", {"action": "keyframe", "op": "add", "id": clip_id,
                                 "property": "scale", "time": 0, "value": 1})
    call("POST", "/video/edit", {"action": "keyframe", "op": "add", "id": clip_id,
                                 "property": "scale", "time": 2, "value": 1.5,
                                 "easing": "easeInOut"})
    copied = call("POST", "/video/edit", {"action": "keyframe", "op": "copy",
                                          "id": clip_id, "property": "scale"})
    ok("关键帧复制", copied.get("ok") is True and copied.get("points") == 2, copied)
    pasted = call("POST", "/video/edit", {"action": "keyframe", "op": "paste",
                                          "id": clip_id, "at": 1})
    ok("关键帧粘贴", pasted.get("ok") is True, pasted)
    listed = call("POST", "/video/edit", {"action": "keyframe", "op": "list",
                                          "id": clip_id})
    curves = listed.get("curves") or []
    points = next((c.get("points", []) for c in curves
                   if c.get("property") == "scale"), [])
    ok("关键帧曲线回读", len(points) >= 2, listed)


def main():
    if not guard.guard_single_dev_instance():
        return 2
    if not guard.instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        test_resident()
        test_dpp_events()
        test_docx_revisions()
        test_pdf_annotations()
        test_image_smart_object()
        test_video_keyframes()
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    failed = [name for name, value in checks if not value]
    print(f"\nv0.9.13 定向 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
