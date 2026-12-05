#!/usr/bin/env python3
"""产物预览 E2E（v0.8.92 件 4，Mac 端生成）。

一个封闭实例当 Mac，脚本经桥的 /remote/dispatch 以"手机发来的帧"身份请求预览，
再用自己的令牌把 blob 取回来核对：

  1. 产物帧里带预览类型（mp4 / m4a → clip，文件夹 → folder，docx / xlsx → office）。
  2. 视频（1920×1080、75 秒）→ 片段经 blob 送达：SHA-256 一致，ffprobe 量出
     时长 ≤60 秒、高度 ≤720。音频同理。
  3. 文件夹 → 直接子项清单；子项可以逐个预览；孙辈与索引外的路径被拒。
  4. docx / xlsx → 抽出的文本含夹具里的句子 / 单元格。
  5. 带 --no-ffmpeg 重启（模拟没装 ffmpeg 的机器）→ 视频退回首帧（JPEG），音频没有预览。

依赖：本地 API（127.0.0.1:18090，迁移 0023 已跑）、ffmpeg / ffprobe、textutil、swiftc。
只需要桥，实例后台启动、不占前台。测试账号是脚本刚建的，结尾按用户名删除。

用法：python3 tests/remote-preview-e2e.py [--server URL] [--keep]
"""

import argparse
import hashlib
import http.client
import importlib.util
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import uuid
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_SERVER = "http://127.0.0.1:18090"
DATABASE_URL = os.environ.get("DATABASE_URL", "")

# 复用文件中转 E2E 的手机侧工具（API 客户端、注册、加密封装、实例启停）
_spec = importlib.util.spec_from_file_location("remote_blob_e2e", ROOT / "tests/remote-blob-e2e.py")
blob_e2e = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(blob_e2e)
bridge, quit_app, wait_bridge = blob_e2e.bridge, blob_e2e.quit_app, blob_e2e.wait_bridge
API, register, user_id_of = blob_e2e.API, blob_e2e.register, blob_e2e.user_id_of
Phone, mysql = blob_e2e.Phone, blob_e2e.mysql


def run(cmd, **kwargs):
    return subprocess.run(cmd, check=True, capture_output=True, timeout=300, **kwargs)


def dispatch(frame, timeout=240):
    return bridge("POST", "/remote/dispatch", {"json": json.dumps(frame, ensure_ascii=False)}, timeout=timeout).get("frames") or []


def frame_of(frames, kind):
    return next((f for f in frames if f.get("t") == kind), None)


def make_fixtures(work):
    """夹具：1080p / 75 秒的视频与音频（都要被切成 ≤60 秒）、文件夹、docx、xlsx。"""
    video, audio = work / "video.mp4", work / "audio.m4a"
    run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
         "-f", "lavfi", "-i", "testsrc=size=1920x1080:rate=30",
         "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
         "-t", "75", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p",
         "-c:a", "aac", str(video)])
    run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
         "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
         "-t", "75", "-c:a", "aac", str(audio)])
    folder = work / "bundle"
    (folder / "sub").mkdir(parents=True)
    shutil.copy(video, folder / "clip.mp4")
    (folder / "notes.txt").write_text("first frame is a test pattern\n")
    (folder / "sub" / "deep.txt").write_text("grandchild\n")
    # 大 PDF：自己写一份不压缩的，保证超过中转 32KB 单帧上限（cupsfilter 会压缩）
    def make_pdf(path, lines):
        content = b"BT /F1 9 Tf 40 780 Td 12 TL\n"
        for i in range(lines):
            content += f"(Desire preview fixture line {i:05d} 0123456789abcdef) Tj T*\n".encode()
        content += b"ET\n"
        objects = [
            b"<< /Type /Catalog /Pages 2 0 R >>",
            b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R "
            b"/Resources << /Font << /F1 5 0 R >> >> >>",
            b"<< /Length " + str(len(content)).encode() + b" >>\nstream\n" + content + b"endstream",
            b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ]
        out = b"%PDF-1.4\n"
        offsets = []
        for index, body in enumerate(objects, start=1):
            offsets.append(len(out))
            out += f"{index} 0 obj\n".encode() + body + b"\nendobj\n"
        xref = len(out)
        out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode()
        for offset in offsets:
            out += f"{offset:010d} 00000 n \n".encode()
        out += (f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n").encode()
        path.write_bytes(out)

    big_pdf = work / "big.pdf"
    make_pdf(big_pdf, 4000)          # 约 300KB，远超单帧
    # 大 PNG：纯 Python 写随机像素（ffmpeg 的 testsrc 压缩后太小，撑不到一帧上限）
    def make_png(path, width, height):
        import struct, zlib, random
        random.seed(7)
        raw = b"".join(b"\x00" + bytes(random.getrandbits(8) for _ in range(width * 3))
                       for _ in range(height))
        def chunk(kind, data):
            body = kind + data
            return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)
        path.write_bytes(b"\x89PNG\r\n\x1a\n"
                         + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                         + chunk(b"IDAT", zlib.compress(raw, 9))
                         + chunk(b"IEND", b""))

    big_png = work / "big.png"
    make_png(big_png, 900, 500)      # 随机像素 → 约 1.3MB
    big_txt = work / "big.txt"
    big_txt.write_text("Desire inline preview fixture. " * 2000)      # 约 64KB
    small_txt = work / "small.txt"
    small_txt.write_text("small preview text\n")                       # 内联
    sentence = "Quarterly revenue grew 12 percent while costs stayed flat."
    (work / "report.txt").write_text(sentence + "\n")
    run(["textutil", "-convert", "docx", "-output", str(work / "report.docx"), str(work / "report.txt")])
    # 最小可读的 xlsx：一张表、两个共享字符串
    sheet = work / "sheet.xlsx"
    with zipfile.ZipFile(sheet, "w") as archive:
        archive.writestr("[Content_Types].xml", '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/></Types>')
        archive.writestr("_rels/.rels", '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        archive.writestr("xl/workbook.xml", '<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>')
        archive.writestr("xl/_rels/workbook.xml.rels", '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/></Relationships>')
        archive.writestr("xl/sharedStrings.xml", '<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="2"><si><t>Widget</t></si><si><t>Gadget</t></si></sst>')
        archive.writestr("xl/worksheets/sheet1.xml", '<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1"><v>42</v></c></row><row r="2"><c r="A2" t="s"><v>1</v></c></row></sheetData></worksheet>')
    return {"video": str(video), "audio": str(audio), "folder": str(folder),
            "docx": str(work / "report.docx"), "xlsx": str(sheet), "sentence": sentence,
            "bigPDF": str(big_pdf), "bigPNG": str(big_png), "bigTXT": str(big_txt),
            "smallTXT": str(small_txt)}


def probe(path):
    """ffprobe：时长与第一条视频流的宽高。"""
    out = run(["ffprobe", "-v", "error", "-show_entries", "stream=width,height",
               "-show_entries", "format=duration", "-of", "json", str(path)])
    info = json.loads(out.stdout)
    stream = next((s for s in info.get("streams") or [] if s.get("height")), {})
    return {"duration": float(info["format"]["duration"]), "width": stream.get("width"), "height": stream.get("height")}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", default=DEFAULT_SERVER)
    parser.add_argument("--keep", action="store_true", help="keep the data dir for debugging")
    args = parser.parse_args()
    for tool in ("ffmpeg", "ffprobe"):
        if shutil.which(tool) is None:
            print(f"SKIP: {tool} not installed")
            return 0
    try:
        health = blob_e2e.fetch_json("GET", args.server + "/health", timeout=3)
        if not (health.get("data") or {}).get("db"):
            print(f"SKIP: sync API has no DB at {args.server}")
            return 0
    except Exception as exc:
        print(f"SKIP: sync API unavailable at {args.server} ({exc})")
        return 0

    tag = uuid.uuid4().hex[:8]
    username, password = f"PreviewE2E{tag}", f"PreviewE2E{tag}9"
    checks = []

    def ok(label, condition, detail=""):
        checks.append((label, bool(condition)))
        print(("✓ " if condition else "✗ ") + label + (f"  {detail}" if detail and not condition else ""))

    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-remote-preview-work-"))
    data_dir = tempfile.mkdtemp(prefix="desire-remote-preview-")
    fixture = work / "remote-blob-fixture"
    api = API(args.server)
    token = None
    outcome = 1
    try:
        subprocess.run(["swiftc", "-O", str(ROOT / "tools/remote-blob-fixture.swift"), "-o", str(fixture)],
                       check=True, capture_output=True, timeout=300)
        paths = make_fixtures(work)
        status, token = register(api, username, password)
        ok("手机：测试账号注册成功", status == 200 and bool(token), f"status={status}")
        if not token:
            return 1

        def launch(extra=()):
            # 两轮都经脚本起（它只结束开发实例、必带 --data-dir）；第二轮追加 --no-ffmpeg。
            command = [str(ROOT / "tools/launch-hermetic.sh"), data_dir]
            for value in extra:
                command += ["--arg", value]
            subprocess.run(command, check=True, stdout=subprocess.DEVNULL)
            return wait_bridge(data_dir)

        state = launch()
        startup = state.get("startup") or {}
        ok("Mac：封闭实例就绪（存储 / 偏好 / 密钥三项隔离）",
           startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file", str(startup))
        bridge("POST", "/sync/server", {"baseURL": args.server})
        logged_in = bridge("POST", "/sync/login", {"username": username, "password": password}, timeout=90)
        ok("Mac：登录同一账号", not logged_in.get("error") and logged_in.get("auth") == username, str(logged_in))
        bridge("POST", "/remote/toggle", {"enabled": True})
        bridge("POST", "/remote/pair", {})
        status_payload, pairing = {}, {}
        deadline = time.time() + 20
        while time.time() < deadline:
            status_payload = bridge("GET", "/remote/status")
            pairing = status_payload.get("pairing") or {}
            if pairing.get("code") and pairing.get("sessionKey"):
                break
            time.sleep(0.5)
        key, mac_device = pairing.get("sessionKey"), status_payload.get("deviceID")
        ok("Mac：配对码 + 会话密钥 + 设备 id 就绪", bool(key) and bool(mac_device) and bool(pairing.get("code")),
           str(status_payload)[:300])
        if not (key and mac_device):
            return 1
        claim = api.call("POST", "/remote/pairing/claim",
                         {"code": pairing.get("code"), "controller_name": "Preview E2E Phone"}, token=token)
        ok("手机：认领配对", claim[0] == 200, str(claim)[:200])
        phone = Phone(str(fixture), key, mac_device, token, api)

        for label in ("video", "audio", "folder", "docx", "xlsx", "bigPDF", "bigPNG", "bigTXT", "smallTXT"):
            path = paths[label]
            registered = bridge("POST", "/artifacts/register", {"path": path, "title": f"preview-{label}"})
            ok(f"登记夹具产物：{label}", not registered.get("error"), str(registered))

        # ---------- 1. 产物帧带预览类型 ----------
        art = frame_of(dispatch({"t": "artifacts"}), "artifacts") or {}
        previews = {row.get("jobTitle"): row.get("preview") for row in art.get("artifacts") or []}
        ok("产物帧：mp4 / m4a → clip，文件夹 → folder，docx / xlsx → office，图 / PDF → inline，文本 → none",
           previews == {"preview-video": "clip", "preview-audio": "clip", "preview-folder": "folder",
                        "preview-docx": "office", "preview-xlsx": "office",
                        "preview-bigPDF": "inline", "preview-bigPNG": "inline",
                        "preview-bigTXT": "none", "preview-smallTXT": "none"}, str(previews))

        def preview(path):
            return frame_of(dispatch({"t": "artifactPreview", "text": path}), "artifactPreview") or {}

        def take(frame, name):
            """手机取走 blob：下载 → 解密 → 落盘 → 删除。返回（明文, HTTP 状态, 取之前给手机的列表）。"""
            blob = frame.get("blob")
            if not blob:
                raise AssertionError(f"frame carries no blob reference: {frame}")
            listed_before = phone.pending("controller")
            conn = http.client.HTTPConnection(api.host, api.port, timeout=60)
            conn.request("GET", f"/remote/blobs/{blob}", headers={"Authorization": "Bearer " + token})
            response = conn.getresponse()
            cipher, status = response.read(), response.status
            conn.close()
            plain = phone._run("open", key, "-", stdin=cipher)
            (work / name).write_bytes(plain)
            api.call("DELETE", f"/remote/blobs/{blob}", token=token)
            return plain, status, listed_before

        # ---------- 2. 视频 / 音频片段 ----------
        frame = preview(paths["video"])
        ok("视频：回帧带 blob 引用（mp4、名字不带路径）",
           frame.get("ok") is True and frame.get("preview") == "clip" and frame.get("mime") == "video/mp4"
           and len(frame.get("blob") or "") == 32 and frame.get("name") == "video-clip.mp4", str(frame)[:300])
        plain, status, listed = take(frame, "video-clip.mp4")
        ok("视频：手机取回片段，SHA-256 与回帧一致",
           status == 200 and hashlib.sha256(plain).hexdigest() == frame.get("sha256")
           and len(plain) == frame.get("sizeBytes") and listed == [frame.get("blob")],
           f"status={status} listed={listed}")
        info = probe(work / "video-clip.mp4")
        ok("视频：片段 ≤60 秒、1080p 源压到 ≤720", 59 <= info["duration"] <= 60.5 and info["height"] == 720,
           str(info))
        frame = preview(paths["audio"])
        ok("音频：片段 audio/mp4", frame.get("preview") == "clip" and frame.get("mime") == "audio/mp4"
           and frame.get("name") == "audio-clip.m4a", str(frame)[:300])
        plain, _, _ = take(frame, "audio-clip.m4a")
        ok("音频：片段 ≤60 秒、SHA-256 一致",
           probe(work / "audio-clip.m4a")["duration"] <= 60.5
           and hashlib.sha256(plain).hexdigest() == frame.get("sha256"))

        # ---------- 3. 文件夹展开 ----------
        frame = preview(paths["folder"])
        entries = {row.get("name"): row.get("kind") for row in frame.get("entries") or []}
        ok("文件夹：直接子项清单（含子目录）",
           frame.get("preview") == "folder" and entries == {"clip.mp4": "video", "notes.txt": "data", "sub": "folder"}
           and frame.get("truncated") is False, str(entries))
        ok("文件夹：子项带字节数", all(row.get("sizeBytes") for row in frame.get("entries") or [] if row["name"] != "sub"))
        child = preview(paths["folder"] + "/clip.mp4")
        ok("文件夹：子项可以逐个预览（子视频 → 片段）", child.get("ok") is True and child.get("preview") == "clip", str(child)[:200])
        if child.get("blob"):
            api.call("DELETE", f"/remote/blobs/{child['blob']}", token=token)
        ok("文件夹：孙辈被拒", preview(paths["folder"] + "/sub/deep.txt").get("ok") is False)
        ok("文件夹：索引外的路径被拒", preview("/etc/hosts").get("ok") is False)
        ok("文件夹：notes.txt 的预览类型是没有（文本不走抽文）", preview(paths["folder"] + "/notes.txt").get("preview") == "none")

        # ---------- 4. Office 抽文 ----------
        frame = preview(paths["docx"])
        ok("docx：抽出的文本含夹具句子", frame.get("preview") == "office" and paths["sentence"] in (frame.get("content") or ""), str(frame)[:200])
        frame = preview(paths["xlsx"])
        ok("xlsx：抽出的文本含单元格", frame.get("preview") == "office" and "Widget" in (frame.get("content") or "")
           and "Gadget" in (frame.get("content") or ""), str(frame)[:300])

        # ---------- 5. 产物内联预览的大负载（v0.8.93 件 1） ----------
        def read_artifact(path):
            return frame_of(dispatch({"t": "artifactRead", "text": path}), "artifactContent") or {}

        def take_blob(frame, name):
            blob = frame.get("blob")
            if not blob:
                raise AssertionError(f"frame carries no blob reference: {str(frame)[:300]}")
            conn = http.client.HTTPConnection(api.host, api.port, timeout=60)
            conn.request("GET", f"/remote/blobs/{blob}", headers={"Authorization": "Bearer " + token})
            response = conn.getresponse()
            cipher, status = response.read(), response.status
            conn.close()
            plain = phone._run("open", key, "-", stdin=cipher)
            (work / name).write_bytes(plain)
            api.call("DELETE", f"/remote/blobs/{blob}", token=token)
            return plain, status

        sizes = {key: os.path.getsize(paths[key]) for key in ("bigPDF", "bigPNG", "bigTXT")}
        ok("大负载：夹具都超过一帧（PDF / PNG / 文本）",
           sizes["bigPDF"] > 60_000 and sizes["bigPNG"] > 100_000 and sizes["bigTXT"] > 32_000, str(sizes))
        frame = read_artifact(paths["bigPDF"])
        ok("大负载：PDF 回帧改为 blob 引用（不再内联 dataURI）",
           frame.get("ok") is True and frame.get("mime") == "application/pdf"
           and bool(frame.get("blob")) and frame.get("dataURI") is None, str(frame)[:260])
        plain, status = take_blob(frame, "big.pdf")
        ok("大负载：PDF 取回后 SHA-256 一致、是 PDF",
           status == 200 and hashlib.sha256(plain).hexdigest() == frame.get("sha256")
           and plain[:5] == b"%PDF-" and len(plain) == frame.get("sizeBytes"), f"{status} {len(plain)}")
        frame = read_artifact(paths["bigPNG"])
        plain, _ = take_blob(frame, "big.png")
        ok("大负载：PNG 取回后 SHA-256 一致、是 PNG",
           frame.get("mime") == "image/png" and hashlib.sha256(plain).hexdigest() == frame.get("sha256")
           and plain[:8] == b"\x89PNG\r\n\x1a\n")
        frame = read_artifact(paths["bigTXT"])
        plain, _ = take_blob(frame, "big.txt")
        ok("大负载：大文本走 blob、正文与文件一致",
           frame.get("mime") == "text/plain" and frame.get("content") is None
           and plain == (work / "big.txt").read_bytes()
           and hashlib.sha256(plain).hexdigest() == frame.get("sha256"), str(frame)[:200])
        frame = read_artifact(paths["smallTXT"])
        ok("大负载：小文本仍内联（不发 blob）",
           frame.get("content") == "small preview text\n" and frame.get("blob") is None, str(frame)[:200])

        # ---------- 5b. 整份产物下发（v0.8.93） ----------
        def read_file(path):
            return frame_of(dispatch({"t": "artifactFile", "text": path}), "artifactFile") or {}

        frame = read_file(paths["bigPDF"])
        ok("整份下发：PDF 回帧带 blob 与名字",
           frame.get("ok") is True and frame.get("mime") == "application/pdf"
           and bool(frame.get("blob")) and frame.get("name") == "big.pdf", str(frame)[:240])
        plain, status = take_blob(frame, "big-full.pdf")
        ok("整份下发：取回后与磁盘上的文件逐字节一致",
           status == 200 and plain == (work / "big.pdf").read_bytes()
           and hashlib.sha256(plain).hexdigest() == frame.get("sha256"))
        ok("整份下发：文件夹被拒", read_file(paths["folder"]).get("ok") is False)
        ok("整份下发：索引外路径被拒", read_file("/etc/hosts").get("ok") is False)

        # 帧预算护栏：真发一帧超限的（经中转），手机应当收到一条 error 而不是干等
        oversized = json.dumps({"t": "ping", "text": "x" * 40_000})
        bridge("POST", "/remote/send-inner", {"json": oversized})
        deadline = time.time() + 15
        guard_frame = None
        while time.time() < deadline and guard_frame is None:
            for receipt in phone.receipts():
                if receipt.get("t") == "error" and "too large" in (receipt.get("message") or ""):
                    guard_frame = receipt
            time.sleep(0.4)
        ok("帧预算：超限帧被拦下并明确回错（不再静默超时）",
           guard_frame is not None and "ping" in (guard_frame.get("message") or ""), str(guard_frame))

        # ---------- 5. 没有 ffmpeg：退回首帧 ----------
        quit_app()
        launch(extra=("--no-ffmpeg",))
        # 凭据、配对与开关都落在 data-dir 和隔离偏好里：重启后仍是登录 + 已配对状态
        time.sleep(2)
        art = frame_of(dispatch({"t": "artifacts"}), "artifacts") or {}
        previews = {row.get("jobTitle"): row.get("preview") for row in art.get("artifacts") or []}
        ok("无 ffmpeg：产物帧里视频 → thumbnail、音频 → none",
           previews.get("preview-video") == "thumbnail" and previews.get("preview-audio") == "none", str(previews))
        frame = preview(paths["video"])
        ok("无 ffmpeg：视频退回首帧（JPEG 经 blob）",
           frame.get("ok") is True and frame.get("preview") == "thumbnail" and frame.get("mime") == "image/jpeg"
           and bool(frame.get("blob")), str(frame)[:300])
        plain, _, _ = take(frame, "video-thumbnail.jpg")
        ok("无 ffmpeg：首帧是 JPEG（魔数 FF D8）且 SHA-256 一致",
           plain[:2] == b"\xff\xd8" and hashlib.sha256(plain).hexdigest() == frame.get("sha256"))
        ok("无 ffmpeg：音频没有预览", preview(paths["audio"]).get("preview") == "none")
        ok("收尾：服务器上给手机的 blob 都已取走", phone.pending("controller") == [], str(phone.pending("controller")))
        outcome = 1 if any(result is False for _, result in checks) else 0
    finally:
        try:
            bridge("POST", "/remote/toggle", {"enabled": False})
        except Exception:
            pass
        try:
            quit_app()
        except Exception:
            pass
        if args.keep:
            print(f"kept data dir: {data_dir}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
        failed = [label for label, result in checks if result is False]
        passed = sum(1 for _, result in checks if result is True)
        print(f"\n产物预览 E2E：{passed}/{len(checks)} 通过")
        for label in failed:
            print("  ✗", label)
        if token and DATABASE_URL:
            try:
                mysql(f"DELETE FROM users WHERE username = '{username}'")
            except Exception as exc:
                print(f"△ 测试账号 {username} 没清掉：{exc}")
    return outcome


if __name__ == "__main__":
    sys.exit(main())
