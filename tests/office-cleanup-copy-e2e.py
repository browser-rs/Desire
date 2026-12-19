#!/usr/bin/env python3
"""Office 批注/修订/宏清理副本 E2E（v0.9.42 O-15）。

构造 DOCX/PPTX/XLSX fixture → 预览计数/能力/警告 → apply 清理副本、回读校验、
源不变、输出守卫、现代评论/坏包/旧格式拒绝、快照 officecleanup。封闭实例。
"""
import hashlib
import os
import pathlib
import shutil
import sys
import tempfile
import time
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

SENTINEL = "BODY-SENTINEL-O15-DO-NOT-DROP"


def make_zip(path, files):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in sorted(files.items()):
            if isinstance(data, str):
                data = data.encode("utf-8")
            z.writestr(name, data)


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def read_zip(path):
    with zipfile.ZipFile(path) as z:
        return {name: z.read(name) for name in z.namelist() if not name.endswith("/")}


def docx_files(comment_count=2):
    doc = f'''<w:document xmlns:w="w"><w:body>
<w:p><w:commentRangeStart w:id="1"/><w:r><w:t>{SENTINEL}</w:t></w:r><w:r><w:commentReference w:id="1"/></w:r><w:commentRangeEnd w:id="1"/><w:r><w:t>KEEP-TEXT</w:t></w:r></w:p>
<w:p><w:ins w:id="2" w:author="A"><w:r><w:t>AddedText</w:t></w:r></w:ins><w:del w:id="3" w:author="A"><w:r><w:delText>DeletedText</w:delText></w:r></w:del></w:p>
<w:p><w:ins w:id="10" w:author="A"><w:r><w:t>OuterComplex</w:t></w:r><w:ins w:id="11" w:author="A"><w:r><w:t>InnerComplex</w:t></w:r></w:ins></w:ins></w:p>
</w:body></w:document>'''
    comments = '<w:comments xmlns:w="w">' + "".join(
        f'<w:comment w:id="{i}" w:author="A"><w:p><w:r><w:t>COMMENT-SECRET-{i}</w:t></w:r></w:p></w:comment>'
        for i in range(1, comment_count + 1)) + "</w:comments>"
    ext = '<w:commentsExtended xmlns:w15="w15"><w15:commentEx w15:paraId="AAA"/></w:commentsExtended>'
    ids = '<w:commentsIds xmlns:w16cid="w16cid"><w16cid:commentId w16cid:paraId="AAA"/></w:commentsIds>'
    people = '<w:people xmlns:w15="w15"><w15:person w15:author="A"/></w:people>'
    rels = ('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments" Target="comments.xml"/>'
            '<Relationship Id="rId3" Type="http://schemas.microsoft.com/office/2011/relationships/commentsExtended" Target="commentsExtended.xml"/>'
            '<Relationship Id="rId4" Type="http://schemas.microsoft.com/office/2016/09/relationships/commentsIds" Target="commentsIds.xml"/>'
            '<Relationship Id="rId5" Type="http://schemas.microsoft.com/office/2011/relationships/people" Target="people.xml"/>'
            '<Relationship Id="rId6" Type="http://schemas.microsoft.com/office/2006/relationships/vbaProject" Target="vbaProject.bin"/>'
            '</Relationships>')
    types = ('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Default Extension="xml" ContentType="application/xml"/>'
             '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
             '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
             '<Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>'
             '<Override PartName="/word/commentsExtended.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml"/>'
             '<Override PartName="/word/commentsIds.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.commentsIds+xml"/>'
             '<Override PartName="/word/people.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.people+xml"/>'
             '<Override PartName="/word/vbaProject.bin" ContentType="application/vnd.ms-office.vbaProject"/>'
             '</Types>')
    return {
        "[Content_Types].xml": types,
        "word/document.xml": doc,
        "word/comments.xml": comments,
        "word/commentsExtended.xml": ext,
        "word/commentsIds.xml": ids,
        "word/people.xml": people,
        "word/_rels/document.xml.rels": rels,
        "word/styles.xml": "<w:styles>STYLE-SENTINEL</w:styles>",
        "word/vbaProject.bin": b"FAKE-MACRO-BINARY-SECRET",
        "word/_rels/vbaProject.bin.rels": '<Relationships><Relationship Id="rId1" Type="x" Target="y"/></Relationships>',
        "_xmlsignatures/sig1.xml": "<Signature>ORIGINAL-SIGNATURE</Signature>",
        "docProps/core.xml": "<cp:coreProperties>SENTINEL-CORE</cp:coreProperties>",
    }


def pptx_files(modern=False):
    comment = ('<p:cmLst xmlns:p="p"><p:cm authorId="1" idx="1"><p:text>Pptx Comment</p:text></p:cm></p:cmLst>')
    files = {
        "[Content_Types].xml": ('<Types><Override PartName="/ppt/presentation.xml" ContentType="main"/>'
                                '<Override PartName="/ppt/slides/slide1.xml" ContentType="slide"/>'
                                '<Override PartName="/ppt/commentAuthors.xml" ContentType="authors"/>'
                                '<Override PartName="/ppt/comments/comment1.xml" ContentType="comments"/>'
                                '<Override PartName="/ppt/vbaProject.bin" ContentType="vba"/></Types>'),
        "ppt/presentation.xml": "<p:presentation>PPTX-BODY-SENTINEL</p:presentation>",
        "ppt/slides/slide1.xml": "<p:sld>SLIDE-TEXT-SENTINEL</p:sld>",
        "ppt/slides/_rels/slide1.xml.rels": ('<Relationships>'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments" Target="../comments/comment1.xml"/>'
            '</Relationships>'),
        "ppt/commentAuthors.xml": '<p:cmAuthors xmlns:p="p"><p:cmAuthor id="1" name="Author"/></p:cmAuthors>',
        "ppt/comments/comment1.xml": comment,
        "ppt/vbaProject.bin": b"FAKE-PPTX-MACRO",
        "ppt/slideLayouts/slideLayout1.xml": "<p:sldLayout>LAYOUT-SENTINEL</p:sldLayout>",
    }
    if modern:
        files["ppt/comments/modernComment1.xml"] = (
            '<p188:cmLst xmlns:p188="p188"><p188:cm id="1"><p188:txBody>Modern</p188:txBody></p188:cm></p188:cmLst>')
        files["ppt/slides/slide1.xml"] = '<p:sld><p188:cm id="1"/></p:sld>'
    return files


def xlsx_files():
    return {
        "[Content_Types].xml": ('<Types><Override PartName="/xl/workbook.xml" ContentType="workbook"/>'
                                '<Override PartName="/xl/vbaProject.bin" ContentType="vba"/></Types>'),
        "xl/workbook.xml": "<workbook>XLSX-BODY-SENTINEL</workbook>",
        "xl/_rels/workbook.xml.rels": ('<Relationships><Relationship Id="rId1" '
            'Type="http://schemas.microsoft.com/office/2006/relationships/vbaProject" Target="vbaProject.bin"/>'
            '<Relationship Id="rId2" Type="styles" Target="styles.xml"/></Relationships>'),
        "xl/vbaProject.bin": b"FAKE-XLSX-MACRO",
        "xl/styles.xml": "<styleSheet>STYLES-SENTINEL</styleSheet>",
    }


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o15-"))
    try:
        docx = work / "report.docx"
        make_zip(docx, docx_files())
        src_hash, src_mtime = sha(docx), docx.stat().st_mtime_ns

        prev = call("POST", "/documents/cleanup/preview", {"path": str(docx)})
        ok("O-15 preview: docx counts/capabilities/warnings",
           prev.get("ok") is True and prev.get("kind") == "docx"
           and prev.get("commentCount") == 2 and prev.get("revisionCount") == 2
           and prev.get("complexRevisionCount", 0) >= 1
           and prev.get("hasSignatures") is True
           and prev.get("macroParts") == ["word/vbaProject.bin"]
           and next((w for w in prev.get("warnings", []) if w == "complex-revisions-present"), None)
           and prev.get("capabilities", {}).get("removeComments") is True
           and prev.get("capabilities", {}).get("removeRevisions") is True
           and prev.get("capabilities", {}).get("removeMacros") is True, prev)
        sniff = call("POST", "/documents/cleanup/preview", {"path": str(docx)})
        ok("O-15 preview: zero writes when repeated",
           sniff.get("commentCount") == 2 and sha(docx) == src_hash)

        out = work / "report-clean.docx"
        applied = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out),
            "removeComments": True, "revisionsMode": "reject", "removeMacros": True})
        ok("O-15 apply: ok with removed counts/warnings",
           applied.get("ok") is True and applied.get("output") == str(out)
           and applied.get("removed", {}).get("comments") == 2
           and applied.get("removed", {}).get("revisionsRejected") == 2
           and applied.get("removed", {}).get("revisionsAccepted") == 0
           and applied.get("removed", {}).get("revisionsSkipped")
               == prev.get("complexRevisionCount")
           and applied.get("removed", {}).get("macros") == 1
           and "complex-revisions-kept" in applied.get("warnings", [])
           and "signature-invalidated" in applied.get("warnings", []), applied)
        ok("O-15 source: bytes and mtime unchanged",
           sha(docx) == src_hash and docx.stat().st_mtime_ns == src_mtime)
        ok("O-15 output: exists, sha/size match receipt",
           out.is_file() and out.stat().st_size == applied.get("bytes")
           and sha(out) == applied.get("sha256"))
        with zipfile.ZipFile(out) as z:
            ok("O-15 output: zip integrity ok", z.testzip() is None)
        orig = read_zip(docx)
        result = read_zip(out)
        ok("O-15 docx cleanup: comment parts/rels/types/macro removed",
           not any(k.lower().startswith("word/comments") or k.lower() == "word/people.xml"
                   for k in result)
           and "word/vbaProject.bin" not in result
           and "word/_rels/vbaProject.bin.rels" not in result
           and "comments" not in result["word/_rels/document.xml.rels"].decode()
           and "vbaProject" not in result["word/_rels/document.xml.rels"].decode()
           and "vbaProject" not in result["[Content_Types].xml"].decode()
           and "comments" not in result["[Content_Types].xml"].decode().lower(), sorted(result))
        doc_xml = result["word/document.xml"].decode()
        ok("O-15 docx cleanup: body preserved, comment markers/simple revisions gone",
           SENTINEL in doc_xml and "KEEP-TEXT" in doc_xml
           and "commentRangeStart" not in doc_xml and "commentReference" not in doc_xml
           and "commentRangeEnd" not in doc_xml
           and ">DeletedText<" in doc_xml and ">AddedText<" not in doc_xml
           and 'w:ins w:id="2"' not in doc_xml and 'w:del w:id="3"' not in doc_xml
           and "InnerComplex" in doc_xml and 'w:ins w:id="10"' in doc_xml, doc_xml[:400])
        ok("O-15 docx cleanup: unmodified parts byte-equal (styles/core/signature)",
           result["word/styles.xml"] == orig["word/styles.xml"]
           and result["docProps/core.xml"] == orig["docProps/core.xml"]
           and result["_xmlsignatures/sig1.xml"] == orig["_xmlsignatures/sig1.xml"]
           and result["word/styles.xml"] == b"<w:styles>STYLE-SENTINEL</w:styles>")

        out_accept = work / "report-accept.docx"
        accepted = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out_accept), "revisionsMode": "accept"})
        ra = read_zip(out_accept)
        ok("O-15 accept mode: insertion kept, deletion removed, comments retained",
           accepted.get("ok") is True and accepted.get("removed", {}).get("revisionsAccepted") == 2
           and ">AddedText<" in ra["word/document.xml"].decode()
           and ">DeletedText<" not in ra["word/document.xml"].decode()
           and "word/comments.xml" in ra)

        # Output guards.
        same = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(docx), "removeComments": True})
        ok("O-15 guard: output=same source invalid-output",
           same.get("ok") is False and same.get("code") == "invalid-output", same)
        bad_ext = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(work / "out.zip"), "removeComments": True})
        ok("O-15 guard: wrong extension invalid-output",
           bad_ext.get("ok") is False and bad_ext.get("code") == "invalid-output", bad_ext)
        missing_parent = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(work / "no-dir/out.docx"), "removeComments": True})
        ok("O-15 guard: missing parent invalid-output",
           missing_parent.get("ok") is False and missing_parent.get("code") == "invalid-output",
           missing_parent)
        exists = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out), "removeComments": True})
        ok("O-15 guard: existing output requires overwrite",
           exists.get("ok") is False and exists.get("code") == "output-exists", exists)
        overwritten = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out), "removeComments": True, "overwrite": True})
        ok("O-15 guard: overwrite succeeds atomically",
           overwritten.get("ok") is True and out.is_file(), overwritten)
        dir_out = work / "dir.docx"
        dir_out.mkdir()
        dir_res = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(dir_out), "removeComments": True, "overwrite": True})
        ok("O-15 guard: directory output invalid even with overwrite",
           dir_res.get("ok") is False and dir_res.get("code") == "invalid-output", dir_res)
        link_out = work / "link.docx"
        os.symlink(str(out), str(link_out))
        link_res = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(link_out), "removeComments": True, "overwrite": True})
        ok("O-15 guard: symlink output invalid",
           link_res.get("ok") is False and link_res.get("code") == "invalid-output", link_res)
        no_opts = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(work / "noopts.docx")})
        ok("O-15 guard: no cleanup options invalid-input",
           no_opts.get("ok") is False and no_opts.get("code") == "invalid-input", no_opts)

        # PPTX legacy comments + macros.
        pptx = work / "deck.pptx"
        make_zip(pptx, pptx_files(modern=False))
        pprev = call("POST", "/documents/cleanup/preview", {"path": str(pptx)})
        ok("O-15 pptx preview: legacy comment + macro capabilities",
           pprev.get("ok") is True and pprev.get("commentCount") == 1
           and pprev.get("modernCommentCount") == 0
           and pprev.get("capabilities", {}).get("removeComments") is True
           and pprev.get("capabilities", {}).get("removeRevisions") is False
           and pprev.get("macroParts") == ["ppt/vbaProject.bin"], pprev)
        pout = work / "deck-clean.pptx"
        papplied = call("POST", "/documents/cleanup/apply", {
            "path": str(pptx), "output": str(pout),
            "removeComments": True, "removeMacros": True})
        ok("O-15 pptx apply: comments/macros removed, warnings",
           papplied.get("ok") is True and papplied.get("removed", {}).get("comments") == 1
           and papplied.get("removed", {}).get("macros") == 1, papplied)
        pr = read_zip(pout)
        ok("O-15 pptx output: comment parts/rels/types/macro removed, slide kept",
           "ppt/commentAuthors.xml" not in pr and "ppt/comments/comment1.xml" not in pr
           and "ppt/vbaProject.bin" not in pr
           and "comment" not in pr["ppt/slides/_rels/slide1.xml.rels"].decode().lower()
           and "slideLayout1.xml" in pr["ppt/slides/_rels/slide1.xml.rels"].decode()
           and "vbaProject" not in pr["[Content_Types].xml"].decode()
           and "ppt/commentAuthors" not in pr["[Content_Types].xml"].decode()
           and pr["ppt/slides/slide1.xml"] == read_zip(pptx)["ppt/slides/slide1.xml"]
           and pr["ppt/slideLayouts/slideLayout1.xml"]
               == read_zip(pptx)["ppt/slideLayouts/slideLayout1.xml"], sorted(pr))
        pptx_rev = call("POST", "/documents/cleanup/apply", {
            "path": str(pptx), "output": str(work / "rev.pptx"), "revisionsMode": "accept"})
        ok("O-15 pptx revisions mode rejected invalid-input",
           pptx_rev.get("ok") is False and pptx_rev.get("code") == "invalid-input", pptx_rev)

        # Modern threaded comments.
        modern = work / "modern.pptx"
        make_zip(modern, pptx_files(modern=True))
        mprev = call("POST", "/documents/cleanup/preview", {"path": str(modern)})
        ok("O-15 modern pptx preview: warning and count",
           mprev.get("ok") is True and mprev.get("modernCommentCount", 0) > 0
           and "modern-comments-present" in mprev.get("warnings", []), mprev)
        mblocked = call("POST", "/documents/cleanup/apply", {
            "path": str(modern), "output": str(work / "modern-clean.pptx"),
            "removeComments": True})
        ok("O-15 modern pptx removeComments rejected unsupported-modern-comments",
           mblocked.get("ok") is False
           and mblocked.get("code") == "unsupported-modern-comments"
           and not (work / "modern-clean.pptx").exists(), mblocked)
        mmacro = call("POST", "/documents/cleanup/apply", {
            "path": str(modern), "output": str(work / "modern-macro.pptx"),
            "removeMacros": True})
        ok("O-15 modern pptx removeMacros still works",
           mmacro.get("ok") is True and mmacro.get("removed", {}).get("macros") == 1
           and "ppt/vbaProject.bin" not in read_zip(work / "modern-macro.pptx"), mmacro)

        # XLSX macros only.
        xlsx = work / "book.xlsx"
        make_zip(xlsx, xlsx_files())
        xprev = call("POST", "/documents/cleanup/preview", {"path": str(xlsx)})
        ok("O-15 xlsx preview: macros only capabilities",
           xprev.get("ok") is True
           and xprev.get("capabilities", {}).get("removeComments") is False
           and xprev.get("capabilities", {}).get("removeRevisions") is False
           and xprev.get("capabilities", {}).get("removeMacros") is True
           and xprev.get("macroParts") == ["xl/vbaProject.bin"], xprev)
        xbad = call("POST", "/documents/cleanup/apply", {
            "path": str(xlsx), "output": str(work / "book-bad.xlsx"), "removeComments": True})
        ok("O-15 xlsx removeComments rejected invalid-input",
           xbad.get("ok") is False and xbad.get("code") == "invalid-input", xbad)
        xout = work / "book-clean.xlsx"
        xapplied = call("POST", "/documents/cleanup/apply", {
            "path": str(xlsx), "output": str(xout), "removeMacros": True})
        xr = read_zip(xout)
        ok("O-15 xlsx macro cleanup preserves styles/workbook",
           xapplied.get("ok") is True and "xl/vbaProject.bin" not in xr
           and "vbaProject" not in xr["xl/_rels/workbook.xml.rels"].decode()
           and "vbaProject" not in xr["[Content_Types].xml"].decode()
           and xr["xl/styles.xml"] == read_zip(xlsx)["xl/styles.xml"]
           and xr["xl/workbook.xml"] == read_zip(xlsx)["xl/workbook.xml"], xapplied)

        # Invalid inputs/packages.
        old = work / "old.doc"
        old.write_bytes(b"\xd0\xcf\x11\xe0legacy")
        r_old = call("POST", "/documents/cleanup/preview", {"path": str(old)})
        ok("O-15 legacy .doc rejected encrypted-or-legacy-format",
           r_old.get("ok") is False and r_old.get("code") == "encrypted-or-legacy-format", r_old)
        bad = work / "bad.docx"
        bad.write_text("not a zip")
        r_bad = call("POST", "/documents/cleanup/preview", {"path": str(bad)})
        ok("O-15 bad zip rejected invalid-package",
           r_bad.get("ok") is False and r_bad.get("code") == "invalid-package", r_bad)
        missing = call("POST", "/documents/cleanup/preview", {"path": str(work / "missing.docx")})
        ok("O-15 missing source not-found",
           missing.get("ok") is False and missing.get("code") == "not-found", missing)
        rtxt = work / "note.txt"
        rtxt.write_text("x")
        unsupported = call("POST", "/documents/cleanup/preview", {"path": str(rtxt)})
        ok("O-15 unsupported type rejected",
           unsupported.get("ok") is False and unsupported.get("code") == "unsupported-type",
           unsupported)

        snap, png = snapshot_ok("officecleanup")
        ok("O-15 snapshot officecleanup PNG", png, snap)
        return finish()
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
