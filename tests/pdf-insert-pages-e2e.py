#!/usr/bin/env python3
"""PDF 工作台插入/追加其他 PDF 页面并可撤销 E2E（v0.9.45 O-18）。

本地生成含文本/不同页框/旋转的 3 页目标、2 页源、4 页备用目标与 301 页源；
复制目标后用 `/open-file` 打开并等待工作台就绪，走桥
`GET /pdf/pages`、`POST /pdf/pages/insert`、`POST /pdf/pages/undo`：
- 指定范围/槽位 + `save:true` 后独立 PDFKit 回读文本顺序/页框/旋转；
- 源 PDF 与原始模板 hash+mtime 不变，保存后 dirty=false；
- 撤销只改内存（磁盘不自动回写），重新追加全部页并保存、再独立回读；
- 非法范围/槽位/同源/缺失/非 PDF/超大/加密锁定/超选页拒绝且零改；
- 目标只读时 `save:true` 返回 write-failed 且内存与目标零改；
- `save:false` 只改内存（磁盘 hash 不变、dirty=true、可撤销）；
- 快照 `pdfpageinsert`；关闭 PDF 标签后 `no-open-pdf`；临时目录 finally 清理。
封闭实例、不占前台、不联网。
用法：python3 tests/pdf-insert-pages-e2e.py（run-targeted pdf-insert-pages）
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def mtime_ns(path):
    return pathlib.Path(path).stat().st_mtime_ns


def write_simple_pdf(path, pages):
    """pages: [(text, width, height, rotation)]；生成最小可被 PDFKit 解析的 PDF。"""
    objects = {1: "<< /Type /Catalog /Pages 2 0 R >>",
               3: "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"}
    kids = []
    next_number = 4
    for index, (text, width, height, rotation) in enumerate(pages):
        page_num = next_number
        content_num = next_number + 1
        next_number += 2
        kids.append(f"{page_num} 0 R")
        stream = f"BT /F1 18 Tf 40 220 Td ({text}) Tj ET"
        rot = f"/Rotate {rotation} " if rotation else ""
        objects[page_num] = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {width} {height}] "
            f"{rot}/Resources << /Font << /F1 3 0 R >> >> "
            f"/Contents {content_num} 0 R >>")
        objects[content_num] = (
            f"<< /Length {len(stream.encode())} >>\nstream\n{stream}\nendstream")
    objects[2] = (
        f"<< /Type /Pages /Kids [{' '.join(kids)}] /Count {len(pages)} >>")
    out = bytearray(b"%PDF-1.6\n%\xe2\xe3\xcf\xd3\n")
    offsets = {}
    for number in sorted(objects):
        offsets[number] = len(out)
        out += f"{number} 0 obj\n".encode("latin-1")
        out += objects[number].encode("latin-1")
        out += b"\nendobj\n"
    max_number = max(objects)
    xref = len(out)
    out += b"xref\n0 %d\n" % (max_number + 1)
    out += b"0000000000 65535 f \n"
    for number in range(1, max_number + 1):
        if number in offsets:
            out += b"%010d 00000 n \n" % offsets[number]
        else:
            out += b"0000000000 65535 f \n"
    out += (b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n"
            % (max_number + 1, xref))
    pathlib.Path(path).write_bytes(bytes(out))


def write_many_pages_pdf(path, count):
    stream = b"BT /F1 10 Tf 20 100 Td (MANY-PAGE) Tj ET"
    objects = {
        1: "<< /Type /Catalog /Pages 2 0 R >>",
        3: "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        4: b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream",
    }
    kids = []
    for index in range(count):
        number = 100 + index
        kids.append(f"{number} 0 R")
        objects[number] = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] "
            f"/Resources << /Font << /F1 3 0 R >> >> /Contents 4 0 R >>")
    objects[2] = f"<< /Type /Pages /Kids [{' '.join(kids)}] /Count {count} >>"
    out = bytearray(b"%PDF-1.6\n")
    offsets = {}
    for number in sorted(objects):
        offsets[number] = len(out)
        body = objects[number]
        if isinstance(body, str):
            body = body.encode("latin-1")
        out += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    max_number = max(objects)
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (max_number + 1)
    for number in range(1, max_number + 1):
        if number in offsets:
            out += b"%010d 00000 n \n" % offsets[number]
        else:
            out += b"0000000000 65535 f \n"
    out += (b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n"
            % (max_number + 1, xref))
    pathlib.Path(path).write_bytes(bytes(out))


INSPECT_SWIFT = r'''
import Foundation
import PDFKit

let path = CommandLine.arguments[1]
guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
    print("{\"ok\":false}")
    exit(0)
}
var pages: [[String: Any]] = []
for index in 0..<doc.pageCount {
    guard let page = doc.page(at: index) else { continue }
    let box = page.bounds(for: .mediaBox)
    pages.append([
        "text": page.string ?? "",
        "width": Double(box.width),
        "height": Double(box.height),
        "rotation": page.rotation,
    ])
}
let payload: [String: Any] = ["ok": true, "pageCount": doc.pageCount, "pages": pages]
let data = try! JSONSerialization.data(withJSONObject: payload, options: [])
print(String(data: data, encoding: .utf8)!)
'''

ENC_SWIFT = r'''
import AppKit
import CoreGraphics
import Foundation
import PDFKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let mode = CommandLine.arguments[2]
let data = NSMutableData()
let consumer = CGDataConsumer(data: data as CFMutableData)!
var box = CGRect(x: 0, y: 0, width: 200, height: 120)
let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
let ctx = CGContext(consumer: consumer, mediaBox: nil, nil)!
ctx.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
ctx.endPDFPage()
ctx.closePDF()
let doc = PDFDocument(data: data as Data)!
var options: [PDFDocumentWriteOption: Any] = [
    PDFDocumentWriteOption.ownerPasswordOption: "owner-pw",
]
if mode == "locked" {
    options[PDFDocumentWriteOption.userPasswordOption] = "user-pw"
}
exit(doc.write(to: out, withOptions: options) ? 0 : 1)
'''


def write_helper(work, name, source):
    path = work / name
    if not path.exists():
        path.write_text(source)
    return path


def inspect_pdf(work, pdf, timeout=120):
    helper = write_helper(work, "inspect.swift", INSPECT_SWIFT)
    result = subprocess.run(["xcrun", "swift", str(helper), str(pdf)],
                            capture_output=True, text=True, timeout=timeout)
    lines = [line for line in result.stdout.splitlines() if line.strip()]
    if not lines:
        return {"ok": False, "stderr": result.stderr[-300:]}
    try:
        return json.loads(lines[-1])
    except Exception:
        return {"ok": False, "stdout": result.stdout[-300:]}


def make_encrypted(work, pdf, locked):
    helper = write_helper(work, "encgen.swift", ENC_SWIFT)
    result = subprocess.run(
        ["xcrun", "swift", str(helper), str(pdf), "locked" if locked else "owner"],
        capture_output=True, text=True, timeout=120)
    return result.returncode == 0 and pdf.is_file(), result.stderr[-200:]


def wait_pages(expected_count=None, expected_code=None, timeout=15):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = call("GET", "/pdf/pages")
        if expected_code is not None:
            if last.get("ok") is False and last.get("code") == expected_code:
                return last
        elif last.get("ok") is True:
            if expected_count is None or last.get("pageCount") == expected_count:
                return last
        time.sleep(0.25)
    return last


def page_texts(info):
    return [str((page.get("text") or "")).strip() for page in (info.get("pages") or [])]


def page_sizes(info):
    return [(round(float(page.get("width", 0)), 1),
             round(float(page.get("height", 0)), 1))
            for page in (info.get("pages") or [])]


def page_rotations(info):
    return [int(page.get("rotation", 0)) for page in (info.get("pages") or [])]


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o18-pdf-"))
    opened_tabs = 0
    closed_tabs = 0
    try:
        target_template = work / "target-template.pdf"
        source = work / "source.pdf"
        mem_template = work / "mem-template.pdf"
        write_simple_pdf(target_template, [
            ("TARGET-1", 300, 400, 0),
            ("TARGET-2", 320, 410, 0),
            ("TARGET-3", 340, 420, 0),
        ])
        write_simple_pdf(source, [
            ("SOURCE-1", 360, 430, 0),
            ("SOURCE-2", 380, 440, 90),
        ])
        write_simple_pdf(mem_template, [
            ("MEM-1", 280, 380, 0),
            ("MEM-2", 290, 390, 0),
            ("MEM-3", 300, 400, 0),
            ("MEM-4", 310, 410, 0),
        ])
        target_template_hash, target_template_mtime = sha(target_template), mtime_ns(target_template)
        source_hash, source_mtime = sha(source), mtime_ns(source)
        mem_template_hash, mem_template_mtime = sha(mem_template), mtime_ns(mem_template)

        active = work / "active.pdf"
        shutil.copyfile(target_template, active)
        mem = work / "mem.pdf"
        shutil.copyfile(mem_template, mem)

        many = work / "many.pdf"
        write_many_pages_pdf(many, 301)
        huge = work / "huge.pdf"
        with open(huge, "wb") as handle:
            handle.truncate(101 * 1024 * 1024)
        note = work / "note.txt"
        note.write_text("not a pdf\n")
        enc_owner = work / "encrypted-owner.pdf"
        enc_locked = work / "encrypted-locked.pdf"
        owner_ok, owner_err = make_encrypted(work, enc_owner, locked=False)
        locked_ok, locked_err = make_encrypted(work, enc_locked, locked=True)
        ok("O-18 fixtures: encrypted owner/locked generated",
           owner_ok and locked_ok, f"{owner_err} {locked_err}")

        # ---- Open target copy & initial state ----
        call("POST", "/open-file", {"path": str(active)})
        opened_tabs += 1
        state = wait_pages(expected_count=3)
        ok("O-18 open: GET /pdf/pages reports 3 pages, clean, no undo",
           state.get("ok") is True and state.get("pageCount") == 3
           and isinstance(state.get("pageIndex"), int)
           and state.get("canUndo") is False
           and state.get("hasUnsavedChanges") is False, state)
        empty_undo = call("POST", "/pdf/pages/undo", {})
        ok("O-18 undo with empty stack -> no-undo",
           empty_undo.get("ok") is False and empty_undo.get("code") == "no-undo"
           and empty_undo.get("error") == "Error: no-undo", empty_undo)

        # ---- Insert source 1-2 at slot 3 (after page 2) with save:true ----
        inserted = call("POST", "/pdf/pages/insert", {
            "source": str(source), "spec": "1-2", "at": 3, "save": True})
        ok("O-18 insert 1-2 at slot 3 save:true response",
           inserted.get("ok") is True and inserted.get("inserted") == 2
           and inserted.get("sourcePages") == 2
           and inserted.get("insertionIndex") == 2
           and inserted.get("pageCount") == 5
           and isinstance(inserted.get("pageIndex"), int)
           and inserted.get("saved") is True, inserted)
        active_hash_saved, active_mtime_saved = sha(active), mtime_ns(active)
        ok("O-18 insert save:true changed target copy only; source/template untouched",
           active_hash_saved != target_template_hash
           and sha(source) == source_hash and mtime_ns(source) == source_mtime
           and sha(target_template) == target_template_hash
           and mtime_ns(target_template) == target_template_mtime)
        readback = inspect_pdf(work, active)
        ok("O-18 saved readback text order T1,T2,S1,S2,T3",
           readback.get("ok") is True and readback.get("pageCount") == 5
           and page_texts(readback) ==
           ["TARGET-1", "TARGET-2", "SOURCE-1", "SOURCE-2", "TARGET-3"],
           page_texts(readback))
        ok("O-18 saved readback page sizes and source rotation preserved",
           page_sizes(readback) ==
           [(300.0, 400.0), (320.0, 410.0), (360.0, 430.0),
            (380.0, 440.0), (340.0, 420.0)]
           and page_rotations(readback) == [0, 0, 0, 90, 0],
           f"{page_sizes(readback)} {page_rotations(readback)}")
        status = call("GET", "/pdf/pages")
        ok("O-18 after save: 5 pages, clean, canUndo true",
           status.get("ok") is True and status.get("pageCount") == 5
           and status.get("canUndo") is True
           and status.get("hasUnsavedChanges") is False, status)

        # ---- Undo only edits memory ----
        undone = call("POST", "/pdf/pages/undo", {})
        ok("O-18 undo insert response back to 3 pages",
           undone.get("ok") is True and undone.get("undone") is True
           and undone.get("pageCount") == 3
           and isinstance(undone.get("pageIndex"), int), undone)
        status = call("GET", "/pdf/pages")
        ok("O-18 after undo: 3 pages, canUndo false",
           status.get("ok") is True and status.get("pageCount") == 3
           and status.get("canUndo") is False, status)
        disk_after_undo = inspect_pdf(work, active)
        ok("O-18 undo did not auto-write the file (disk still 5 pages)",
           disk_after_undo.get("pageCount") == 5, disk_after_undo.get("pageCount"))

        # ---- Re-insert all pages at end (default at/spec) save:true ----
        appended = call("POST", "/pdf/pages/insert", {
            "source": str(source), "save": True})
        ok("O-18 append all pages default at response",
           appended.get("ok") is True and appended.get("inserted") == 2
           and appended.get("sourcePages") == 2
           and appended.get("insertionIndex") == 3
           and appended.get("pageCount") == 5
           and appended.get("saved") is True, appended)
        append_readback = inspect_pdf(work, active)
        ok("O-18 appended readback order T1,T2,T3,S1,S2",
           append_readback.get("ok") is True
           and append_readback.get("pageCount") == 5
           and page_texts(append_readback) ==
           ["TARGET-1", "TARGET-2", "TARGET-3", "SOURCE-1", "SOURCE-2"],
           page_texts(append_readback))
        ok("O-18 appended readback sizes/rotation preserved",
           page_sizes(append_readback) ==
           [(300.0, 400.0), (320.0, 410.0), (340.0, 420.0),
            (360.0, 430.0), (380.0, 440.0)]
           and page_rotations(append_readback) == [0, 0, 0, 0, 90],
           f"{page_sizes(append_readback)} {page_rotations(append_readback)}")
        ok("O-18 append save:true source/template untouched",
           sha(source) == source_hash and mtime_ns(source) == source_mtime
           and sha(target_template) == target_template_hash
           and mtime_ns(target_template) == target_template_mtime)
        status = call("GET", "/pdf/pages")
        ok("O-18 append saved: clean, canUndo true",
           status.get("ok") is True and status.get("pageCount") == 5
           and status.get("hasUnsavedChanges") is False
           and status.get("canUndo") is True, status)
        undone = call("POST", "/pdf/pages/undo", {})
        ok("O-18 undo append -> 3 pages",
           undone.get("ok") is True and undone.get("pageCount") == 3
           and call("GET", "/pdf/pages").get("canUndo") is False, undone)

        # ---- Rejections: zero memory/disk change ----
        active_hash_before_reject = sha(active)
        bad_spec = call("POST", "/pdf/pages/insert", {
            "source": str(source), "spec": "bad", "at": 1})
        ok("O-18 bad spec -> invalid-range",
           bad_spec.get("ok") is False and bad_spec.get("code") == "invalid-range"
           and bad_spec.get("error") == "Error: invalid-range", bad_spec)
        out_spec = call("POST", "/pdf/pages/insert", {
            "source": str(source), "spec": "9-99", "at": 1})
        ok("O-18 out-of-range spec -> invalid-range",
           out_spec.get("ok") is False and out_spec.get("code") == "invalid-range", out_spec)
        bad_at_zero = call("POST", "/pdf/pages/insert", {
            "source": str(source), "spec": "1", "at": 0})
        bad_at_high = call("POST", "/pdf/pages/insert", {
            "source": str(source), "spec": "1", "at": 5})
        ok("O-18 at 0 and target+2 -> invalid-index",
           bad_at_zero.get("ok") is False and bad_at_zero.get("code") == "invalid-index"
           and bad_at_high.get("ok") is False
           and bad_at_high.get("code") == "invalid-index",
           f"{bad_at_zero} {bad_at_high}")
        sm = call("POST", "/pdf/pages/insert", {
            "source": str(active), "spec": "1", "at": 1})
        ok("O-18 same-source rejected",
           sm.get("ok") is False and sm.get("code") == "same-source", sm)
        missing = call("POST", "/pdf/pages/insert", {
            "source": str(work / "missing.pdf"), "spec": "1"})
        ok("O-18 missing source -> not-found",
           missing.get("ok") is False and missing.get("code") == "not-found", missing)
        unsupported = call("POST", "/pdf/pages/insert", {
            "source": str(note), "spec": "1"})
        ok("O-18 non-PDF source -> unsupported-type",
           unsupported.get("ok") is False
           and unsupported.get("code") == "unsupported-type", unsupported)
        too_large = call("POST", "/pdf/pages/insert", {
            "source": str(huge), "spec": "1"}, timeout=120)
        ok("O-18 source > 100MB -> too-large",
           too_large.get("ok") is False and too_large.get("code") == "too-large", too_large)
        enc_owner_res = call("POST", "/pdf/pages/insert", {
            "source": str(enc_owner), "spec": "1"})
        enc_locked_res = call("POST", "/pdf/pages/insert", {
            "source": str(enc_locked), "spec": "1"})
        ok("O-18 encrypted owner/locked sources -> encrypted-or-locked",
           enc_owner_res.get("ok") is False
           and enc_owner_res.get("code") == "encrypted-or-locked"
           and enc_locked_res.get("ok") is False
           and enc_locked_res.get("code") == "encrypted-or-locked",
           f"{enc_owner_res} {enc_locked_res}")
        too_many = call("POST", "/pdf/pages/insert", {
            "source": str(many), "spec": None}, timeout=180)
        ok("O-18 301 selected pages -> too-many-pages",
           too_many.get("ok") is False
           and too_many.get("code") == "too-many-pages", too_many)
        state = call("GET", "/pdf/pages")
        ok("O-18 rejections left memory and disk unchanged",
           state.get("ok") is True and state.get("pageCount") == 3
           and state.get("canUndo") is False
           and sha(active) == active_hash_before_reject,
           state)

        # ---- switch to mem copy (4 pages) for save precheck / save:false ----
        call("POST", "/open-file", {"path": str(mem)})
        opened_tabs += 1
        mem_state = wait_pages(expected_count=4)
        ok("O-18 second target opened (4 pages, clean)",
           mem_state.get("ok") is True and mem_state.get("pageCount") == 4
           and mem_state.get("canUndo") is False
           and mem_state.get("hasUnsavedChanges") is False, mem_state)
        mem_hash = sha(mem)
        os.chmod(mem, 0o444)
        try:
            denied = call("POST", "/pdf/pages/insert", {
                "source": str(source), "spec": "1", "at": 1, "save": True})
        finally:
            os.chmod(mem, 0o644)
        denied_state = call("GET", "/pdf/pages")
        ok("O-18 save:true on read-only target -> write-failed zero change",
           denied.get("ok") is False and denied.get("code") == "write-failed"
           and denied.get("error") == "Error: write-failed"
           and denied_state.get("pageCount") == 4
           and denied_state.get("canUndo") is False
           and denied_state.get("hasUnsavedChanges") is False
           and sha(mem) == mem_hash, f"{denied} {denied_state}")

        memory_only = call("POST", "/pdf/pages/insert", {
            "source": str(source), "spec": "1", "at": 1, "save": False})
        ok("O-18 save:false inserts memory only (4 -> 5 pages)",
           memory_only.get("ok") is True and memory_only.get("inserted") == 1
           and memory_only.get("sourcePages") == 2
           and memory_only.get("insertionIndex") == 0
           and memory_only.get("pageCount") == 5
           and memory_only.get("saved") is False, memory_only)
        mem_state = call("GET", "/pdf/pages")
        ok("O-18 save:false leaves file untouched, dirty=true, canUndo=true",
           mem_state.get("ok") is True and mem_state.get("pageCount") == 5
           and mem_state.get("hasUnsavedChanges") is True
           and mem_state.get("canUndo") is True
           and sha(mem) == mem_hash
           and sha(source) == source_hash and mtime_ns(source) == source_mtime,
           mem_state)
        undone_mem = call("POST", "/pdf/pages/undo", {})
        ok("O-18 save:false undo restores memory 4 pages, file still unchanged",
           undone_mem.get("ok") is True and undone_mem.get("pageCount") == 4
           and sha(mem) == mem_hash, undone_mem)

        # ---- Snapshot + final integrity + no leftovers + no-open ----
        snap, png = snapshot_ok("pdfpageinsert")
        ok("O-18 snapshot pdfpageinsert PNG", png, snap)
        ok("O-18 final source/template integrity",
           sha(source) == source_hash and mtime_ns(source) == source_mtime
           and sha(target_template) == target_template_hash
           and mtime_ns(target_template) == target_template_mtime
           and sha(mem_template) == mem_template_hash
           and mtime_ns(mem_template) == mem_template_mtime)
        leftovers = [p.name for p in work.iterdir()
                     if ".o18-" in p.name or ".tmp-" in p.name or ".bak-" in p.name]
        ok("O-18 no backup/temp leftovers", not leftovers, leftovers)

        for _ in range(opened_tabs):
            call("POST", "/close-tab", {})
            closed_tabs += 1
        no_open = wait_pages(expected_code="no-open-pdf", timeout=8)
        ok("O-18 after closing PDF tabs -> no-open-pdf",
           no_open.get("ok") is False and no_open.get("code") == "no-open-pdf"
           and no_open.get("error") == "Error: no-open-pdf", no_open)
        return finish()
    finally:
        remaining = opened_tabs - closed_tabs
        for _ in range(max(0, remaining)):
            try:
                call("POST", "/close-tab", {})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
