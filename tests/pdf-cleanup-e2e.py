#!/usr/bin/env python3
"""PDF 文档属性/批注/附件清理副本 E2E（v0.9.43 O-16）。

自生成带哨兵 Info/XMP 元数据、正文、Highlight+Link 批注、Widget 字段、
嵌入附件与大纲的 PDF；断言预览只读计数/不泄露哨兵、默认与组合清理副本
可重新打开（页数/页框/旋转/文本保留）、元数据/批注/附件/大纲清理或保留、
raw 输出哨兵缺席、源 hash+mtime 不变、输出守卫/加密/锁定/坏 PDF/超扫描，
以及快照 pdfcleanup。封闭实例、不占前台、不联网；临时目录 finally 清理。
用法：python3 tests/pdf-cleanup-e2e.py（run-targeted pdf-cleanup）
"""
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

META_SENTINELS = [
    "INFO-TITLE-SENTINEL", "INFO-AUTHOR-SENTINEL", "INFO-SUBJECT-SENTINEL",
    "INFO-KEYWORDS-SENTINEL", "INFO-CREATOR-SENTINEL", "INFO-PRODUCER-SENTINEL",
    "XMP-TITLE-SENTINEL", "XMP-AUTHOR-SENTINEL", "XMP-KEYWORDS-SENTINEL",
    "XMP-CREATOR-SENTINEL",
]
ANNOT_SENTINELS = ["ANNOT-CONTENT-SENTINEL", "ANNOT-URI-SENTINEL"]
ATTACH_SENTINELS = ["secret-attach.txt", "ATTACH-DESC-SENTINEL", "ATTACH-CONTENT-SENTINEL"]
WIDGET_SENTINELS = ["FIELD-VALUE-SENTINEL", "FIELD-AP-SENTINEL"]
OUTLINE_SENTINEL = "OUTLINE-TITLE-SENTINEL"
PAGE_TEXT_SENTINEL = "PAGE-TEXT-SENTINEL"


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def mtime_ns(path):
    return pathlib.Path(path).stat().st_mtime_ns


def raw_bytes(path):
    return pathlib.Path(path).read_bytes()


def hits(blob, tokens):
    return [token for token in tokens if token.encode() in blob]


def write_pdf(path, objects, root=1, info=None):
    out = bytearray(b"%PDF-1.6\n%\xe2\xe3\xcf\xd3\n")
    offsets = {}
    for number in sorted(objects):
        body = objects[number]
        if isinstance(body, str):
            body = body.encode("latin-1")
        offsets[number] = len(out)
        out += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    max_number = max(objects)
    xref = len(out)
    out += b"xref\n0 %d\n" % (max_number + 1)
    out += b"0000000000 65535 f \n"
    for number in range(1, max_number + 1):
        if number in offsets:
            out += b"%010d 00000 n \n" % offsets[number]
        else:
            out += b"0000000000 65535 f \n"
    trailer = b"trailer\n<< /Size %d /Root %d 0 R" % (max_number + 1, root)
    if info is not None:
        trailer += b" /Info %d 0 R" % info
    trailer += b" >>\nstartxref\n%d\n%%%%EOF\n" % xref
    out += trailer
    pathlib.Path(path).write_bytes(bytes(out))


def build_sample_pdf(path, signature=False):
    objects = {}
    objects[1] = (
        "<< /Type /Catalog /Pages 2 0 R /Outlines 10 0 R "
        "/AcroForm << /Fields [8 0 R] /DA (/Helv 0 Tf 0 g) >> "
        "/Names << /EmbeddedFiles << /Names [(secret-attach.txt) 12 0 R] >> >> "
        "/Metadata 14 0 R >>")
    objects[2] = "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"
    objects[3] = (
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 300] "
        "/Resources << /Font << /F1 4 0 R >> /XObject << /Fm1 9 0 R >> >> "
        "/Contents 5 0 R /Annots [6 0 R 7 0 R 8 0 R] /Rotate 0 >>")
    objects[4] = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    stream = f"BT /F1 18 Tf 40 220 Td ({PAGE_TEXT_SENTINEL}) Tj ET".encode()
    objects[5] = b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream"
    objects[6] = (
        "<< /Type /Annot /Subtype /Highlight /Rect [40 210 280 240] "
        "/Contents (ANNOT-CONTENT-SENTINEL) "
        "/QuadPoints [40 240 280 240 40 210 280 210] /C [1 1 0] >>")
    objects[7] = (
        "<< /Type /Annot /Subtype /Link /Rect [40 100 200 130] "
        "/A << /S /URI /URI (https://secret-link.example/ANNOT-URI-SENTINEL) >> >>")
    field_type = "Sig" if signature else "Tx"
    objects[8] = (
        f"<< /Type /Annot /Subtype /Widget /FT /{field_type} /T (field1) "
        "/V (FIELD-VALUE-SENTINEL) /Rect [40 60 200 90] /DA (/Helv 12 Tf 0 g) "
        "/AP << /N 9 0 R >> >>")
    appearance = b"BT /Helv 12 Tf 0 g 5 8 Td (FIELD-AP-SENTINEL) Tj ET"
    objects[9] = (
        b"<< /Type /XObject /Subtype /Form /BBox [0 0 160 30] "
        b"/Resources << /Font << /Helv 4 0 R >> >> /Length %d >>\nstream\n"
        % len(appearance) + appearance + b"\nendstream")
    objects[10] = "<< /Type /Outlines /First 11 0 R /Last 11 0 R /Count 1 >>"
    objects[11] = (
        "<< /Title (OUTLINE-TITLE-SENTINEL) /Parent 10 0 R /Dest [3 0 R /Fit] >>")
    objects[12] = (
        "<< /Type /Filespec /F (secret-attach.txt) /Desc (ATTACH-DESC-SENTINEL) "
        "/EF << /F 13 0 R >> >>")
    attachment = b"ATTACH-CONTENT-SENTINEL"
    objects[13] = (
        b"<< /Type /EmbeddedFile /Length %d >>\nstream\n" % len(attachment)
        + attachment + b"\nendstream")
    xmp = (
        '<?xpacket begin="\xef\xbb\xbf" id="W5M0MpCehiHzreSzNTczkc9d"?>\n'
        '<x:xmpmeta xmlns:x="adobe:ns:meta/">\n'
        ' <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">\n'
        '  <rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:pdf="http://ns.adobe.com/pdf/1.3/" xmlns:xmp="http://ns.adobe.com/xap/1.0/">\n'
        '   <dc:title><rdf:Alt><rdf:li xml:lang="x-default">XMP-TITLE-SENTINEL</rdf:li>'
        '</rdf:Alt></dc:title>\n'
        '   <dc:creator><rdf:Seq><rdf:li>XMP-AUTHOR-SENTINEL</rdf:li></rdf:Seq></dc:creator>\n'
        '   <pdf:Keywords>XMP-KEYWORDS-SENTINEL</pdf:Keywords>\n'
        '   <xmp:CreatorTool>XMP-CREATOR-SENTINEL</xmp:CreatorTool>\n'
        '  </rdf:Description>\n </rdf:RDF>\n</x:xmpmeta>\n<?xpacket end="w"?>')
    xmp_bytes = xmp.encode("utf-8")
    objects[14] = (
        b"<< /Type /Metadata /Subtype /XML /Length %d >>\nstream\n" % len(xmp_bytes)
        + xmp_bytes + b"\nendstream")
    objects[15] = (
        "<< /Title (INFO-TITLE-SENTINEL) /Author (INFO-AUTHOR-SENTINEL) "
        "/Subject (INFO-SUBJECT-SENTINEL) /Keywords (INFO-KEYWORDS-SENTINEL) "
        "/Creator (INFO-CREATOR-SENTINEL) /Producer (INFO-PRODUCER-SENTINEL) >>")
    write_pdf(path, objects, root=1, info=15)


def build_many_pages_pdf(path, count):
    objects = {}
    objects[1] = "<< /Type /Catalog /Pages 2 0 R >>"
    kids = []
    content = 3
    font = 4
    base = 100
    for index in range(count):
        number = base + index
        kids.append(f"{number} 0 R")
        objects[number] = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] "
            f"/Resources << /Font << /F1 {font} 0 R >> >> /Contents {content} 0 R >>")
    objects[2] = f"<< /Type /Pages /Kids [{' '.join(kids)}] /Count {count} >>"
    stream = b"BT /F1 10 Tf 20 100 Td (SCAN-PAGE) Tj ET"
    objects[content] = b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream"
    objects[font] = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    write_pdf(path, objects, root=1, info=None)


INSPECT_SWIFT = r'''
import AppKit
import CoreGraphics
import Foundation
import PDFKit

let path = CommandLine.arguments[1]
let url = URL(fileURLWithPath: path)
guard let doc = PDFDocument(url: url) else {
    print("{\"ok\":false}")
    exit(0)
}
var pages: [[String: Any]] = []
var annotations: [[String]] = []
for index in 0..<doc.pageCount {
    guard let page = doc.page(at: index) else { continue }
    let box = page.bounds(for: .mediaBox)
    pages.append([
        "width": Double(box.width),
        "height": Double(box.height),
        "rotation": page.rotation,
        "text": page.string ?? "",
    ])
    annotations.append(page.annotations.map { $0.type ?? "" })
}
var outlines: [String] = []
func walk(_ node: PDFOutline) {
    for index in 0..<node.numberOfChildren {
        guard let child = node.child(at: index) else { continue }
        outlines.append(child.label ?? "")
        walk(child)
    }
}
if let root = doc.outlineRoot { walk(root) }
let metadataKeys = (doc.documentAttributes ?? [:]).keys.map { "\($0)" }.sorted()
var attachmentCount = -1
if let cg = CGPDFDocument(url as CFURL), let catalog = cg.catalog {
    attachmentCount = 0
    var names: CGPDFDictionaryRef?
    var embedded: CGPDFDictionaryRef?
    var array: CGPDFArrayRef?
    if CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names,
       CGPDFDictionaryGetDictionary(names, "EmbeddedFiles", &embedded), let embedded,
       CGPDFDictionaryGetArray(embedded, "Names", &array), let array {
        attachmentCount = CGPDFArrayGetCount(array) / 2
    }
}
let payload: [String: Any] = [
    "ok": true,
    "pageCount": doc.pageCount,
    "pages": pages,
    "annotations": annotations,
    "outlines": outlines,
    "metadataKeys": metadataKeys,
    "attachmentCount": attachmentCount,
]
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


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o16-pdf-"))
    try:
        sample = work / "sample.pdf"
        sig_pdf = work / "signed.pdf"
        build_sample_pdf(sample)
        build_sample_pdf(sig_pdf, signature=True)
        source_hash, source_mtime = sha(sample), mtime_ns(sample)

        # ---- Preview (read-only, counts only) ----
        prev = call("POST", "/documents/pdf/cleanup/preview", {"path": str(sample)})
        ok("O-16 preview: page/annotation/widget/field/attachment/metadata counts",
           prev.get("ok") is True and prev.get("pageCount") == 1
           and prev.get("scannedPages") == 1
           and prev.get("annotationCounts") == {"Highlight": 1, "Link": 1}
           and prev.get("widgetCount") == 1
           and prev.get("fieldCounts") == {"text": 1}
           and prev.get("attachmentCount") == 1
           and prev.get("metadataKeyCount") == 6
           and (prev.get("metadataValueBytes") or 0) > 0
           and prev.get("hasOutline") is True
           and prev.get("hasSignatureFields") is False
           and prev.get("scanLimited") is False, prev)
        ok("O-16 preview: default warnings include remove-metadata only",
           "remove-metadata" in (prev.get("warnings") or [])
           and "signature-invalidated" not in (prev.get("warnings") or [])
           and "scan-limited" not in (prev.get("warnings") or []), prev.get("warnings"))
        dumped = json.dumps(prev, ensure_ascii=False)
        leaks = [token for token in META_SENTINELS + ANNOT_SENTINELS + ATTACH_SENTINELS
                 + WIDGET_SENTINELS + [OUTLINE_SENTINEL, PAGE_TEXT_SENTINEL, "field1"]
                 if token in dumped]
        ok("O-16 preview: no metadata values/text/attachment names/annotation contents leaked",
           not leaks and "metadataKeyNames" not in dumped, leaks)
        ok("O-16 preview: source bytes and mtime unchanged",
           sha(sample) == source_hash and mtime_ns(sample) == source_mtime)

        # ---- Default apply: clean metadata + non-widget annotations + attachments ----
        out_default = work / "default-clean.pdf"
        applied = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(out_default)})
        removed = applied.get("removed") or {}
        verification = applied.get("verification") or {}
        ok("O-16 default apply: ok, removed counts, verified, sourceUnchanged",
           applied.get("ok") is True and applied.get("path") == str(out_default)
           and applied.get("output") == str(out_default)
           and applied.get("bytes") == out_default.stat().st_size
           and applied.get("pageCount") == 1
           and applied.get("sourceUnchanged") is True
           and removed.get("metadataKeys") == 6 and removed.get("annotations") == 2
           and removed.get("widgets") == 0 and removed.get("attachments") == 1
           and removed.get("outline") == 0
           and verification.get("ok") is True
           and verification.get("issues") == [], applied)
        ok("O-16 default apply: source bytes and mtime unchanged",
           sha(sample) == source_hash and mtime_ns(sample) == source_mtime)
        ok("O-16 default apply: no temp/backup files left in output directory",
           not [p.name for p in work.iterdir() if ".tmp-" in p.name or ".bak-" in p.name])
        info_default = inspect_pdf(work, out_default)
        pages = info_default.get("pages") or []
        ok("O-16 default output reopens: pages/bounds/rotation/text preserved",
           info_default.get("ok") is True and info_default.get("pageCount") == 1
           and len(pages) == 1 and pages[0].get("width") == 400
           and pages[0].get("height") == 300 and pages[0].get("rotation") == 0
           and PAGE_TEXT_SENTINEL in (pages[0].get("text") or ""), info_default)
        annots = info_default.get("annotations") or []
        ok("O-16 default output: non-widget annotations gone, widget/unoutlined state correct",
           len(annots) == 1 and set(annots[0]) == {"Widget"}
           and info_default.get("metadataKeys") == []
           and info_default.get("attachmentCount") == 0
           and OUTLINE_SENTINEL in (info_default.get("outlines") or []), info_default)
        raw_default = raw_bytes(out_default)
        ok("O-16 default output raw: no metadata/XMP/annotation/attachment sentinels",
           not hits(raw_default, META_SENTINELS + ANNOT_SENTINELS + ATTACH_SENTINELS),
           hits(raw_default, META_SENTINELS + ANNOT_SENTINELS + ATTACH_SENTINELS))
        ok("O-16 default output raw: preserved widget value and outline remain",
           b"FIELD-VALUE-SENTINEL" in raw_default and OUTLINE_SENTINEL.encode() in raw_default)
        out_prev = call("POST", "/documents/pdf/cleanup/preview", {"path": str(out_default)})
        ok("O-16 default output preview: metadata/annotations/attachments zero, widget+outline kept",
           out_prev.get("ok") is True and out_prev.get("metadataKeyCount") == 0
           and out_prev.get("metadataValueBytes") == 0
           and out_prev.get("annotationCounts") == {}
           and out_prev.get("widgetCount") == 1
           and out_prev.get("attachmentCount") == 0
           and out_prev.get("hasOutline") is True
           and "remove-metadata" not in (out_prev.get("warnings") or []), out_prev)

        # ---- Only metadata removed: annotations/widgets/attachments/outline preserved ----
        out_meta = work / "meta-only.pdf"
        meta_applied = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(out_meta),
            "removeMetadata": True, "removeAnnotations": False,
            "removeFormFields": False, "removeAttachments": False,
            "removeOutline": False})
        meta_removed = meta_applied.get("removed") or {}
        ok("O-16 only-metadata apply: ok and zero non-metadata removals",
           meta_applied.get("ok") is True
           and meta_removed.get("metadataKeys") == 6
           and meta_removed.get("annotations") == 0
           and meta_removed.get("widgets") == 0
           and meta_removed.get("attachments") == 0
           and meta_removed.get("outline") == 0
           and (meta_applied.get("verification") or {}).get("ok") is True, meta_applied)
        info_meta = inspect_pdf(work, out_meta)
        meta_annots = info_meta.get("annotations") or []
        ok("O-16 only-metadata output: annotations/widget/attachments/outline preserved, metadata gone",
           info_meta.get("ok") is True
           and len(meta_annots) == 1
           and {"Highlight", "Link", "Widget"}.issubset(set(meta_annots[0]))
           and info_meta.get("metadataKeys") == []
           and info_meta.get("attachmentCount") == 1
           and OUTLINE_SENTINEL in (info_meta.get("outlines") or [])
           and PAGE_TEXT_SENTINEL in ((info_meta.get("pages") or [{}])[0].get("text") or ""),
           info_meta)
        raw_meta = raw_bytes(out_meta)
        ok("O-16 only-metadata raw output: metadata sentinels gone, retained items still present",
           not hits(raw_meta, META_SENTINELS)
           and hits(raw_meta, ANNOT_SENTINELS)
           and hits(raw_meta, ATTACH_SENTINELS)
           and OUTLINE_SENTINEL.encode() in raw_meta,
           {"meta": hits(raw_meta, META_SENTINELS),
            "annot": hits(raw_meta, ANNOT_SENTINELS),
            "attach": hits(raw_meta, ATTACH_SENTINELS)})

        # ---- Remove form fields + outline ----
        out_forms = work / "forms-outline.pdf"
        forms_applied = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(out_forms),
            "removeFormFields": True, "removeOutline": True})
        forms_removed = forms_applied.get("removed") or {}
        ok("O-16 form+outline apply: ok with widget/outline removed counts",
           forms_applied.get("ok") is True
           and forms_removed.get("widgets") == 1
           and forms_removed.get("outline") == 1
           and forms_removed.get("annotations") == 2
           and forms_removed.get("attachments") == 1
           and forms_removed.get("metadataKeys") == 6
           and (forms_applied.get("verification") or {}).get("ok") is True, forms_applied)
        info_forms = inspect_pdf(work, out_forms)
        ok("O-16 form+outline output: no annotations/outline/attachments/metadata, text kept",
           info_forms.get("ok") is True
           and all(len(row) == 0 for row in (info_forms.get("annotations") or []))
           and info_forms.get("outlines") == []
           and info_forms.get("attachmentCount") == 0
           and info_forms.get("metadataKeys") == []
           and PAGE_TEXT_SENTINEL in ((info_forms.get("pages") or [{}])[0].get("text") or ""),
           info_forms)
        raw_forms = raw_bytes(out_forms)
        ok("O-16 form+outline raw output: widget/outline and removed sentinels absent",
           not hits(raw_forms, META_SENTINELS + ANNOT_SENTINELS + ATTACH_SENTINELS
                    + WIDGET_SENTINELS + [OUTLINE_SENTINEL]),
           hits(raw_forms, WIDGET_SENTINELS + [OUTLINE_SENTINEL]))

        # ---- Signature field warning (not blocking) ----
        sig_prev = call("POST", "/documents/pdf/cleanup/preview", {"path": str(sig_pdf)})
        ok("O-16 signed preview: signature field detected with signature-invalidated warning",
           sig_prev.get("ok") is True and sig_prev.get("hasSignatureFields") is True
           and "signature-invalidated" in (sig_prev.get("warnings") or [])
           and sig_prev.get("fieldCounts") == {"signature": 1}, sig_prev)
        out_sig = work / "signed-clean.pdf"
        sig_applied = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sig_pdf), "output": str(out_sig)})
        sig_verification = sig_applied.get("verification") or {}
        ok("O-16 signed apply: succeeds with verification warning, not error",
           sig_applied.get("ok") is True and sig_verification.get("ok") is True
           and sig_verification.get("issues") == []
           and "signature-invalidated" in (sig_verification.get("warnings") or []),
           sig_applied)

        # ---- Output overwrite / guards ----
        over = work / "over.pdf"
        over.write_bytes(b"OLD-OUTPUT-SENTINEL")
        over_hash = sha(over)
        exists_res = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(over)})
        ok("O-16 guard: existing output without overwrite rejected output-exists",
           exists_res.get("ok") is False and exists_res.get("code") == "output-exists"
           and exists_res.get("error") == "Error: output-exists"
           and sha(over) == over_hash, exists_res)
        overwritten = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(over), "overwrite": True})
        ok("O-16 guard: overwrite replaces old output with verified copy",
           overwritten.get("ok") is True and over.stat().st_size == overwritten.get("bytes")
           and b"OLD-OUTPUT-SENTINEL" not in raw_bytes(over)
           and (overwritten.get("verification") or {}).get("ok") is True, overwritten)
        same = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(sample), "overwrite": True})
        ok("O-16 guard: output equals source rejected even with overwrite",
           same.get("ok") is False and same.get("code") == "source-equals-output"
           and sha(sample) == source_hash, same)
        missing = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(work / "no-dir" / "out.pdf")})
        ok("O-16 guard: missing output parent invalid-input",
           missing.get("ok") is False and missing.get("code") == "invalid-input"
           and not (work / "no-dir" / "out.pdf").exists(), missing)
        target_file = work / "link-target.pdf"
        target_file.write_bytes(b"LINK-TARGET-KEEP")
        link_out = work / "link-out.pdf"
        os.symlink(str(target_file), str(link_out))
        link_res = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(link_out), "overwrite": True})
        ok("O-16 guard: symlink output invalid-input, target untouched",
           link_res.get("ok") is False and link_res.get("code") == "invalid-input"
           and target_file.read_bytes() == b"LINK-TARGET-KEEP", link_res)
        dir_out = work / "outdir.pdf"
        dir_out.mkdir()
        dir_res = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(dir_out), "overwrite": True})
        ok("O-16 guard: directory output invalid-input even with overwrite",
           dir_res.get("ok") is False and dir_res.get("code") == "invalid-input", dir_res)
        real_parent = work / "real-parent"
        real_parent.mkdir()
        link_parent = work / "link-parent"
        os.symlink(str(real_parent), str(link_parent))
        link_parent_res = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(link_parent / "out.pdf")})
        ok("O-16 guard: symlink output parent invalid-input",
           link_parent_res.get("ok") is False
           and link_parent_res.get("code") == "invalid-input"
           and not (real_parent / "out.pdf").exists(), link_parent_res)
        ext_res = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(sample), "output": str(work / "out.txt")})
        ok("O-16 guard: non-PDF output extension invalid-input",
           ext_res.get("ok") is False and ext_res.get("code") == "invalid-input", ext_res)

        # ---- Invalid / secured inputs ----
        missing_prev = call("POST", "/documents/pdf/cleanup/preview", {
            "path": str(work / "missing.pdf")})
        ok("O-16 input: missing source not-found",
           missing_prev.get("ok") is False and missing_prev.get("code") == "not-found",
           missing_prev)
        src_dir = work / "srcdir.pdf"
        src_dir.mkdir()
        dir_src = call("POST", "/documents/pdf/cleanup/preview", {"path": str(src_dir)})
        ok("O-16 input: directory source not-found",
           dir_src.get("ok") is False and dir_src.get("code") == "not-found", dir_src)
        txt = work / "note.txt"
        txt.write_text("not a pdf")
        txt_res = call("POST", "/documents/pdf/cleanup/preview", {"path": str(txt)})
        ok("O-16 input: non-PDF extension not-pdf",
           txt_res.get("ok") is False and txt_res.get("code") == "not-pdf", txt_res)
        bad_pdf = work / "bad.pdf"
        bad_pdf.write_bytes(b"not a real pdf body")
        bad_res = call("POST", "/documents/pdf/cleanup/preview", {"path": str(bad_pdf)})
        ok("O-16 input: malformed PDF invalid-pdf",
           bad_res.get("ok") is False and bad_res.get("code") == "invalid-pdf", bad_res)
        src_link = work / "source-link.pdf"
        os.symlink(str(sample), str(src_link))
        sym_src = call("POST", "/documents/pdf/cleanup/preview", {"path": str(src_link)})
        ok("O-16 input: symlink source invalid-input",
           sym_src.get("ok") is False and sym_src.get("code") == "invalid-input", sym_src)
        empty_res = call("POST", "/documents/pdf/cleanup/preview", {"path": "   "})
        ok("O-16 input: empty path invalid-input",
           empty_res.get("ok") is False and empty_res.get("code") == "invalid-input", empty_res)

        locked_pdf = work / "locked.pdf"
        owner_pdf = work / "owner-encrypted.pdf"
        locked_made, locked_err = make_encrypted(work, locked_pdf, locked=True)
        owner_made, owner_err = make_encrypted(work, owner_pdf, locked=False)
        ok("O-16 fixture: encrypted/locked PDFs generated",
           locked_made and owner_made, (locked_err, owner_err))
        locked_prev = call("POST", "/documents/pdf/cleanup/preview", {"path": str(locked_pdf)})
        ok("O-16 secured: locked PDF preview locked-input",
           locked_prev.get("ok") is False and locked_prev.get("code") == "locked-input",
           locked_prev)
        owner_prev = call("POST", "/documents/pdf/cleanup/preview", {"path": str(owner_pdf)})
        ok("O-16 secured: encrypted PDF preview encrypted-input",
           owner_prev.get("ok") is False and owner_prev.get("code") == "encrypted-input",
           owner_prev)
        locked_out = work / "locked-out.pdf"
        locked_apply = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(locked_pdf), "output": str(locked_out)})
        ok("O-16 secured: locked apply rejected, zero output",
           locked_apply.get("ok") is False
           and locked_apply.get("code") == "locked-input"
           and not locked_out.exists(), locked_apply)
        keep_out = work / "keep-on-fail.pdf"
        keep_out.write_bytes(b"EXISTING-OUTPUT-KEEP")
        enc_fail = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(owner_pdf), "output": str(keep_out), "overwrite": True})
        ok("O-16 secured: encrypted overwrite failure keeps existing output intact",
           enc_fail.get("ok") is False and enc_fail.get("code") == "encrypted-input"
           and keep_out.read_bytes() == b"EXISTING-OUTPUT-KEEP", enc_fail)

        # ---- Scan-limited rejection ----
        many = work / "many.pdf"
        build_many_pages_pdf(many, 301)
        many_prev = call("POST", "/documents/pdf/cleanup/preview", {"path": str(many)},
                         timeout=180)
        ok("O-16 scan limit: preview reports scanLimited at 301 pages",
           many_prev.get("ok") is True and many_prev.get("pageCount") == 301
           and many_prev.get("scannedPages") == 300
           and many_prev.get("scanLimited") is True
           and "scan-limited" in (many_prev.get("warnings") or []), many_prev)
        many_out = work / "many-clean.pdf"
        many_apply = call("POST", "/documents/pdf/cleanup/apply", {
            "path": str(many), "output": str(many_out)}, timeout=180)
        ok("O-16 scan limit: apply rejected scan-limited, zero output",
           many_apply.get("ok") is False and many_apply.get("code") == "scan-limited"
           and not many_out.exists(), many_apply)

        # ---- Snapshot fixture ----
        snap, png = snapshot_ok("pdfcleanup")
        ok("O-16 snapshot pdfcleanup PNG", png, snap)

        # ---- Final source integrity ----
        ok("O-16 source still unchanged after all operations",
           sha(sample) == source_hash and mtime_ns(sample) == source_mtime)
        leftovers = [p.name for p in work.iterdir() if ".tmp-" in p.name or ".bak-" in p.name]
        ok("O-16 no temp/backup leftovers", not leftovers, leftovers)
        return finish()
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
