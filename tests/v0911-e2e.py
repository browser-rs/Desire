#!/usr/bin/env python3
"""v0.9.11 定向 E2E：消费授权 / DPP 撤销 / PSD / 多机位 / DOCX 表格 / 诊断 dry-run。

依赖一个封闭实例（--data-dir）；不启动模型、不碰用户账本/偏好。
页面 fixture 由脚本内 HTTP 服务提供；视频 fixture 需要 ffmpeg（没有则跳过该项）。
"""
import json
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import zipfile
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = "http://127.0.0.1:8799"
WEB_PORT = 8883
TMP = pathlib.Path(tempfile.mkdtemp(prefix="v0911-e2e-"))
checks = []
server = None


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


def wait_until(fn, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def png(path, color=(170, 85, 51), width=64, height=64):
    raw = b"".join(b"\x00" + bytes(color) * width for _ in range(height))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    path.write_bytes(b"\x89PNG\r\n\x1a\n"
                     + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def docx(path):
    document = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:r><w:t>Intro</w:t></w:r></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Name</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Qty</w:t></w:r></w:p></w:tc></w:tr>
<w:tr><w:tc><w:p><w:r><w:t>Apple</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>3</w:t></w:r></w:p></w:tc></w:tr>
</w:tbl></w:body></w:document>"""
    content_types = """<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", document)


CHECKOUT = """<!doctype html><meta charset=utf-8><title>Checkout</title>
<script type="application/x-desire+json">
{"protocolVersion":"desire/1","profile":"checkout",
 "views":{"orderSummary":{"item":"#order","fields":{
   "merchant":".merchant","total":{"selector":".total","type":"price"},
   "currency":".currency","orderId":".order-id"}}},
 "actions":[{"name":"place-order","effects":"outbound","danger":true,
   "run":[{"click":"#place"}],"success":"Order placed"}],
 "signals":{"ready":"#order"}}
</script>
<div id=order><span class=merchant>Demo Store</span><span class=total>¥129.00</span><span class=currency>CNY</span><span class=order-id>D-42</span><button id=place>Place</button></div>
<div id=out>not placed</div>
<script>document.getElementById('place').onclick=function(){document.getElementById('out').textContent='Order placed';}</script>
"""

UNDO = """<!doctype html><meta charset=utf-8><title>Undo</title>
<script type="application/x-desire+json">
{"protocolVersion":"desire/1","profile":"catalog",
 "views":{"summary":{"item":"#box","fields":{"total":{"selector":".total","type":"price"}}}},
 "actions":[{"name":"apply-coupon","effects":"local",
   "run":[{"fill":{"#coupon":"SAVE20"}},{"click":"#apply"}],
   "undo":"[{\\"fill\\":{\\"#coupon\\":\\"\\"}},{\\"click\\":\\"#apply\\"}]",
   "success":"applied"}],
 "signals":{"ready":"#box"}}
</script>
<div id=box><span class=total>100</span><input id=coupon><button id=apply>Apply</button><div id=state>idle</div></div>
<script>function render(){var c=document.getElementById('coupon').value;document.querySelector('.total').textContent=c==='SAVE20'?'80':'100';document.getElementById('state').textContent=c==='SAVE20'?'applied':'idle';}document.getElementById('apply').onclick=render;</script>
"""


class WebHandler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = CHECKOUT if self.path.startswith("/checkout") else UNDO
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def start_server():
    global server
    server = ThreadingHTTPServer(("127.0.0.1", WEB_PORT), WebHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()


def test_purchase():
    call("POST", "/new-tab", {"url": f"http://127.0.0.1:{WEB_PORT}/checkout"})
    intent = wait_until(lambda: (lambda r: r if r.get("ok") else None)(
        call("GET", "/purchases/intent")), 15)
    ok("checkout orderSummary 读取", intent and intent["intent"]["amount"] == "129"
       and intent["intent"]["currency"] == "CNY"
       and intent["intent"]["merchant"] == "Demo Store", intent)

    before = call("GET", "/purchases").get("policy") or {}
    policy = {"enabled": True, "currency": "CNY", "perPurchaseLimit": 100}
    call("POST", "/purchases/policy", policy)
    denied = call("POST", "/purchases/check", {
        "merchant": "Demo Store", "total": 129, "currency": "CNY",
        "host": "127.0.0.1", "profile": "checkout", "actionName": "place-order"})
    ok("超单笔限额拒绝", denied.get("decision") == "deny"
       and "per-purchase" in denied.get("reason", ""), denied)
    call("POST", "/purchases/policy", {**policy, "perPurchaseLimit": 200})
    allowed = call("POST", "/purchases/check", {
        "merchant": "Demo Store", "total": 129, "currency": "CNY",
        "host": "127.0.0.1", "profile": "checkout", "actionName": "place-order"})
    ok("限额内仍要求审批", allowed.get("decision") == "requireApproval", allowed)
    background = call("POST", "/purchases/check", {
        "merchant": "Demo Store", "total": 129, "currency": "CNY",
        "origin": "background"})
    ok("后台回合禁买", background.get("decision") == "deny"
       and "Scheduled" in background.get("reason", ""), background)
    # 恢复测试前的政策（不删记录）。
    call("POST", "/purchases/policy", before)
    page = call("POST", "/execute", {"js": "document.getElementById('out').textContent"})
    ok("只读检查未下单", page.get("result") == "not placed", page)


def ensure_full_access():
    """本地专属用例自己设访问档（AGENTS 硬规矩）：确认档会挂起审批，
    DPP 动作就走不到执行/撤销。封闭实例的偏好是隔离的。"""
    if call("GET", "/agent/messages").get("accessLevel") == 2:
        return
    call("POST", "/agent/send", {"text": "/access full"})
    deadline = time.time() + 3
    while time.time() < deadline:
        if call("GET", "/agent/messages").get("accessLevel") == 2:
            return
        time.sleep(0.1)


def test_undo():
    # 新标签打开夹具（同一实例可能被其它套件留下查看器标签；navigate 落点
    # 不确定时 DPP 解析会挂在不是当前页的 webview 上）。
    call("POST", "/new-tab", {"url": f"http://127.0.0.1:{WEB_PORT}/undo"})
    wait_until(lambda: call("GET", "/protocol/inspect").get("declared"), 15)
    acted = call("POST", "/page/dpp-action", {"name": "apply-coupon"})
    ok("本地 DPP 动作执行", "completed" in acted.get("result", ""), acted)
    state = call("GET", "/dpp/undo")
    ok("撤销状态可读", state.get("undoable") is True
       and state.get("action") == "apply-coupon", state)
    undone = call("POST", "/dpp/undo", {})
    ok("DPP 撤销执行", undone.get("ok") is True, undone)
    after = call("POST", "/execute", {
        "js": "JSON.stringify({total:document.querySelector('.total').textContent,coupon:document.getElementById('coupon').value})"})
    payload = json.loads(after.get("result") or "{}")
    ok("撤销恢复页面状态", payload.get("total") == "100" and payload.get("coupon") == "",
       payload)
    ok("撤销后不可重复", call("GET", "/dpp/undo").get("undoable") is False)


def test_psd():
    source = TMP / "psd-source.png"
    png(source)
    call("POST", "/open-file", {"path": str(source)})
    ready = wait_until(lambda: (lambda s: s if s.get("ok") else None)(
        call("GET", "/image/state")), 15)
    ok("ImagePro 打开 PNG", ready is not None, ready)
    out = TMP / "psd-out.psd"
    exported = call("POST", "/image/edit", {"action": "export",
                                            "path": str(out), "format": "psd"})
    ok("PSD 导出", exported.get("ok") is True and out.exists()
       and out.read_bytes()[:4] == b"8BPS", exported)
    call("POST", "/open-file", {"path": str(out)})
    reimported = wait_until(lambda: (lambda s: s if s.get("ok")
                                     and s.get("layers") else None)(
        call("GET", "/image/state")), 15)
    ok("PSD 重新导入", reimported is not None
       and reimported["layers"][0]["name"] == "psd-source.png", reimported)


def test_multicam():
    if not shutil.which("ffmpeg"):
        print("（跳过多机位：未安装 ffmpeg）")
        return
    a, b = TMP / "mc-a.mp4", TMP / "mc-b.mp4"
    for path, color in ((a, "red"), (b, "blue")):
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi",
                        "-i", f"color=c={color}:s=320x240:d=4", "-pix_fmt", "yuv420p",
                        "-y", str(path)], check=True)
    opened = call("POST", "/creative/handoff",
                  {"source": "file", "path": str(a), "destination": "videoPro"})
    ok("VideoPro 打开素材", opened.get("ok") is True, opened)
    time.sleep(1)
    call("POST", "/video/edit", {"action": "new"})
    call("POST", "/video/edit", {"action": "addmedia", "paths": [str(a), str(b)]})
    call("POST", "/video/edit", {"action": "addclip", "path": str(a), "track": "video", "at": 0})
    created = call("POST", "/video/multicam",
                   {"op": "create", "paths": [str(a), str(b)]})
    angles = (created.get("multicam") or {}).get("angles") or []
    ok("创建多机位", created.get("ok") is True and len(angles) == 2, created)
    if len(angles) != 2:
        return
    bid = angles[1]["id"]
    call("POST", "/video/multicam", {"op": "offset", "angleID": bid, "offset": 0.5})
    call("POST", "/video/multicam", {"op": "cut", "angleID": bid, "at": 2})
    built = call("POST", "/video/multicam", {"op": "build"})
    state = call("GET", "/video/state")
    clips = state.get("clips") or []
    ok("多机位拍平", built.get("ok") is True and len(clips) == 2
       and clips[0]["duration"] == 2 and clips[1]["sourceStart"] == 2.5,
       {"built": built, "clips": clips})
    call("POST", "/video/edit", {"action": "undo"})
    after = (call("GET", "/video/state").get("clips") or [])
    ok("多机位一次 undo", len(after) == 1 and after[0]["duration"] == 4, after)


def test_docx():
    path = TMP / "table.docx"
    docx(path)
    parts = call("GET", f"/documents/docx/parts?path={path}")
    table = (parts.get("tables") or [{}])[0]
    ok("DOCX 表格解析", table and table.get("rows") and
       table["rows"][1]["cells"][1]["text"] == "3", parts)
    edited = call("POST", "/documents/docx/edit", {
        "path": str(path),
        "edits": [{"table": 1, "row": 2, "col": 2, "value": "5"}],
    })
    ok("DOCX 单元格写回", edited.get("ok") is True and edited.get("applied") == 1,
       edited)
    with zipfile.ZipFile(path) as z:
        xml = z.read("word/document.xml").decode()
    ok("DOCX 保留其他单元格", "Apple" in xml and ">5<" in xml and "Name" in xml)


def test_diagnostics():
    dry = call("POST", "/diag/upload", {"dryRun": True})
    ok("诊断 dry-run 打包", dry.get("ok") is True and dry.get("bytes", 0) > 0, dry)
    bad = call("POST", "/diag/upload", {"confirm": True})
    # 没有配置端点时必须明确拒绝，不能静默上传。
    ok("诊断未配置拒绝上传", bad.get("ok") is False, bad)


def main() -> int:
    ensure_full_access()
    if not guard.guard_single_dev_instance():
        return 2
    if not guard.instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    start_server()
    try:
        test_purchase()
        test_undo()
        test_psd()
        test_docx()
        test_diagnostics()
        test_multicam()
    finally:
        if server:
            server.shutdown()
            server.server_close()
        shutil.rmtree(TMP, ignore_errors=True)
    failed = [name for name, good in checks if not good]
    print(f"\nv0.9.11 定向 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
