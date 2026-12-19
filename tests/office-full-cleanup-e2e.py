#!/usr/bin/env python3
"""Office 全故事区清理 + PPTX 现代线程批注 opt-in E2E（v0.9.44 O-17）。

合成多故事 DOCX（document/header/footer/footnotes/endnotes + comments 部件）与
legacy+modern PPTX fixture → preview/apply 计数与选项真值 → 回读 XML/字节校验、
源不变、输出守卫、未知现代结构 fail-closed、快照 officefullcleanup。封闭实例。
"""
import hashlib
import pathlib
import shutil
import sys
import tempfile
import zipfile
import xml.etree.ElementTree as ET

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
W15 = "http://schemas.microsoft.com/office/word/2012/wordml"
W16CID = "http://schemas.microsoft.com/office/word/2016/wordml/cid"
CT = "http://schemas.openxmlformats.org/package/2006/content-types"
RELS = "http://schemas.openxmlformats.org/package/2006/relationships"
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
P = "http://schemas.openxmlformats.org/presentationml/2006/main"
A = "http://schemas.openxmlformats.org/drawingml/2006/main"
P188 = "http://schemas.microsoft.com/office/powerpoint/2018/8/main"
MODERN_REL = "http://schemas.microsoft.com/office/2018/10/relationships/comments"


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


def all_xml_parse(result):
    for name, data in result.items():
        lower = name.lower()
        if lower.endswith(".xml") or lower.endswith(".rels"):
            try:
                ET.fromstring(data)
            except Exception:
                return False
    return True


DOCX_STORIES = [
    "word/document.xml", "word/endnotes.xml", "word/footer2.xml",
    "word/footnotes.xml", "word/header1.xml",
]


def docx_files():
    document = f'''<w:document xmlns:w="{W}"><w:body>
<w:p><w:commentRangeStart w:id="1"/><w:r><w:t>DOC-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="1"/></w:r><w:commentRangeEnd w:id="1"/><w:r><w:t>KEEP-DOC</w:t></w:r></w:p>
<w:p><w:ins w:id="2" w:author="A"><w:r><w:t>DocIns</w:t></w:r></w:ins><w:del w:id="3" w:author="A"><w:r><w:delText>DocDel</w:delText></w:r></w:del></w:p>
<w:p><w:ins w:id="10" w:author="A"><w:r><w:t>OuterComplex</w:t></w:r><w:ins w:id="11" w:author="A"><w:r><w:t>InnerComplex</w:t></w:r></w:ins></w:ins></w:p>
</w:body></w:document>'''
    header = f'''<w:hdr xmlns:w="{W}">
<w:p><w:commentRangeStart w:id="2"/><w:r><w:t>HEADER-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="2"/></w:r><w:commentRangeEnd w:id="2"/></w:p>
<w:p><w:ins w:id="4" w:author="A"><w:r><w:t>HeaderIns</w:t></w:r></w:ins><w:del w:id="5" w:author="A"><w:r><w:delText>HeaderDel</w:delText></w:r></w:del></w:p>
</w:hdr>'''
    footer = f'''<w:ftr xmlns:w="{W}">
<w:p><w:commentRangeStart w:id="3"/><w:r><w:t>FOOTER-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="3"/></w:r><w:commentRangeEnd w:id="3"/></w:p>
<w:p><w:del w:id="6" w:author="A"><w:r><w:delText>FooterDel</w:delText></w:r></w:del></w:p>
</w:ftr>'''
    footnotes = f'''<w:footnotes xmlns:w="{W}"><w:footnote w:id="1">
<w:p><w:commentRangeStart w:id="4"/><w:r><w:t>FOOTNOTE-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="4"/></w:r><w:commentRangeEnd w:id="4"/></w:p>
<w:p><w:ins w:id="7" w:author="A"><w:r><w:t>FootnoteIns</w:t></w:r></w:ins></w:p>
</w:footnote></w:footnotes>'''
    endnotes = f'''<w:endnotes xmlns:w="{W}"><w:endnote w:id="1">
<w:p><w:commentRangeStart w:id="5"/><w:r><w:t>ENDNOTE-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="5"/></w:r><w:commentRangeEnd w:id="5"/></w:p>
<w:p><w:del w:id="8" w:author="A"><w:r><w:delText>EndnoteDel</w:delText></w:r></w:del></w:p>
</w:endnote></w:endnotes>'''
    comments = f'<w:comments xmlns:w="{W}">' + "".join(
        f'<w:comment w:id="{i}" w:author="A"><w:p><w:r><w:t>COMMENT-SECRET-{i}</w:t></w:r></w:p></w:comment>'
        for i in range(1, 6)) + "</w:comments>"
    extended = f'<w15:commentsExtended xmlns:w15="{W15}"><w15:commentEx w15:paraId="AAA"/></w15:commentsExtended>'
    ids = f'<w16cid:commentsIds xmlns:w16cid="{W16CID}"><w16cid:commentId w16cid:paraId="AAA"/></w16cid:commentsIds>'
    people = f'<w15:people xmlns:w15="{W15}"><w15:person w15:author="A"/></w15:people>'
    doc_rels = f'''<Relationships xmlns="{RELS}">
<Relationship Id="rId1" Type="{REL}/styles" Target="styles.xml"/>
<Relationship Id="rId2" Type="{REL}/comments" Target="comments.xml"/>
<Relationship Id="rId3" Type="http://schemas.microsoft.com/office/2011/relationships/commentsExtended" Target="commentsExtended.xml"/>
<Relationship Id="rId4" Type="http://schemas.microsoft.com/office/2016/09/relationships/commentsIds" Target="commentsIds.xml"/>
<Relationship Id="rId5" Type="http://schemas.microsoft.com/office/2011/relationships/people" Target="people.xml"/>
<Relationship Id="rId6" Type="{REL}/header" Target="header1.xml"/>
<Relationship Id="rId7" Type="{REL}/footer" Target="footer2.xml"/>
<Relationship Id="rId8" Type="{REL}/footnotes" Target="footnotes.xml"/>
<Relationship Id="rId9" Type="{REL}/endnotes" Target="endnotes.xml"/>
<Relationship Id="rId10" Type="http://schemas.microsoft.com/office/2006/relationships/vbaProject" Target="vbaProject.bin"/>
</Relationships>'''
    header_rels = f'''<Relationships xmlns="{RELS}">
<Relationship Id="rId1" Type="{REL}/comments" Target="comments.xml"/>
<Relationship Id="rId2" Type="{REL}/styles" Target="styles.xml"/>
</Relationships>'''
    types = f'''<Types xmlns="{CT}">
<Default Extension="xml" ContentType="application/xml"/>
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
<Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>
<Override PartName="/word/commentsExtended.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml"/>
<Override PartName="/word/commentsIds.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.commentsIds+xml"/>
<Override PartName="/word/people.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.people+xml"/>
<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>
<Override PartName="/word/footer2.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>
<Override PartName="/word/footnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml"/>
<Override PartName="/word/endnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.endnotes+xml"/>
<Override PartName="/word/vbaProject.bin" ContentType="application/vnd.ms-office.vbaProject"/>
</Types>'''
    return {
        "[Content_Types].xml": types,
        "word/document.xml": document,
        "word/header1.xml": header,
        "word/footer2.xml": footer,
        "word/footnotes.xml": footnotes,
        "word/endnotes.xml": endnotes,
        "word/comments.xml": comments,
        "word/commentsExtended.xml": extended,
        "word/commentsIds.xml": ids,
        "word/people.xml": people,
        "word/_rels/document.xml.rels": doc_rels,
        "word/_rels/header1.xml.rels": header_rels,
        "word/_rels/comments.xml.rels": f'<Relationships xmlns="{RELS}"><Relationship Id="rId1" Type="{REL}/styles" Target="styles.xml"/></Relationships>',
        "word/styles.xml": f'<w:styles xmlns:w="{W}">STYLE-SENTINEL</w:styles>',
        "word/vbaProject.bin": b"FAKE-DOCX-MACRO",
        "_xmlsignatures/sig1.xml": "<Signature>ORIGINAL-SIGNATURE</Signature>",
        "docProps/core.xml": '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties">SENTINEL-CORE</cp:coreProperties>',
    }


def pptx_files(modern=True, marker_override=None, extra=None, types_override=None,
               rel_target_override=None):
    slide1 = (f'<p:sld xmlns:p="{P}" xmlns:p188="{P188}">'
              f'<p188:cm id="1"/><p:sp><p:t>SLIDE1-SENTINEL</p:t></p:sp></p:sld>')
    layout = (f'<p:sldLayout xmlns:p="{P}" xmlns:p188="{P188}">'
              f'<p188:cm id="2"/><p:sp><p:t>LAYOUT-SENTINEL</p:t></p:sp></p:sldLayout>')
    notes = (f'<p:notes xmlns:p="{P}" xmlns:p188="{P188}">'
             f'<p188:cm id="3"/><p:sp><p:t>NOTES-SENTINEL</p:t></p:sp></p:notes>')
    if marker_override is not None:
        slide1 = marker_override
    modern1 = (f'<p188:cmLst xmlns:p188="{P188}">'
               f'<p188:cm id="1"><p188:txBody><a:p xmlns:a="{A}"><a:r><a:t>MODERN-SECRET-1</a:t></a:r></a:p></p188:txBody></p188:cm>'
               f'<p188:cm id="2"><p188:txBody><a:p xmlns:a="{A}"><a:r><a:t>MODERN-SECRET-2</a:t></a:r></a:p></p188:txBody></p188:cm>'
               f'</p188:cmLst>')
    modern2 = (f'<p188:cmLst xmlns:p188="{P188}">'
               f'<p188:cm id="3"><p188:txBody>MODERN-SECRET-3</p188:txBody></p188:cm></p188:cmLst>')
    modern1_target = (rel_target_override or "../comments/modernComment1.xml")
    slide1_rels = f'''<Relationships xmlns="{RELS}">
<Relationship Id="rId1" Type="{REL}/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
<Relationship Id="rId2" Type="{REL}/comments" Target="../comments/comment1.xml"/>
<Relationship Id="rId3" Type="{MODERN_REL}" Target="{modern1_target}"/>
</Relationships>'''
    slide2_rels = f'''<Relationships xmlns="{RELS}">
<Relationship Id="rId1" Type="{REL}/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
<Relationship Id="rId2" Type="{MODERN_REL}" Target="../comments/modernComment2.xml"/>
</Relationships>'''
    modern_overrides = ""
    if modern:
        modern_overrides = (
            '<Override PartName="/ppt/comments/modernComment1.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.presentationml.comments+xml"/>\n'
            '<Override PartName="/ppt/comments/modernComment2.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.presentationml.comments+xml"/>\n')
    types = f'''<Types xmlns="{CT}">
<Default Extension="xml" ContentType="application/xml"/>
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
<Override PartName="/ppt/slides/slide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>
<Override PartName="/ppt/slides/slide2.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>
<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>
<Override PartName="/ppt/notesSlides/notesSlide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml"/>
<Override PartName="/ppt/commentAuthors.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.commentAuthors+xml"/>
<Override PartName="/ppt/comments/comment1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.comments+xml"/>
{modern_overrides}<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>
<Override PartName="/ppt/vbaProject.bin" ContentType="application/vnd.ms-office.vbaProject"/>
</Types>'''
    if types_override is not None:
        types = types_override
    files = {
        "[Content_Types].xml": types,
        "ppt/presentation.xml": f'<p:presentation xmlns:p="{P}">PRESENTATION-SENTINEL</p:presentation>',
        "ppt/slides/slide1.xml": slide1,
        "ppt/slides/slide2.xml": f'<p:sld xmlns:p="{P}"><p:sp><p:t>SLIDE2-SENTINEL</p:t></p:sp></p:sld>',
        "ppt/slideLayouts/slideLayout1.xml": layout,
        "ppt/notesSlides/notesSlide1.xml": notes,
        "ppt/slides/_rels/slide1.xml.rels": slide1_rels,
        "ppt/slides/_rels/slide2.xml.rels": slide2_rels,
        "ppt/_rels/presentation.xml.rels": f'<Relationships xmlns="{RELS}"><Relationship Id="rId1" Type="{REL}/slide" Target="slides/slide1.xml"/></Relationships>',
        "ppt/commentAuthors.xml": f'<p:cmAuthors xmlns:p="{P}"><p:cmAuthor id="1" name="Author" initials="A" lastIdx="1" clrIdx="0"/></p:cmAuthors>',
        "ppt/comments/comment1.xml": f'<p:cmLst xmlns:p="{P}"><p:cm authorId="1" idx="1"><p:text>Legacy comment</p:text></p:cm></p:cmLst>',
        "ppt/theme/theme1.xml": f'<a:theme xmlns:a="{A}">THEME-SENTINEL</a:theme>',
        "ppt/vbaProject.bin": b"FAKE-PPTX-MACRO",
        "_xmlsignatures/sig1.xml": "<Signature>PPTX-SIGNATURE</Signature>",
    }
    if modern:
        files["ppt/comments/modernComment1.xml"] = modern1
        files["ppt/comments/modernComment2.xml"] = modern2
        files["ppt/comments/_rels/modernComment1.xml.rels"] = (
            f'<Relationships xmlns="{RELS}"><Relationship Id="rId1" Type="{REL}/theme" Target="../../theme/theme1.xml"/></Relationships>')
    if extra:
        files.update(extra)
    return files


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o17-"))
    try:
        # ---------- DOCX all stories ----------
        docx = work / "multi-story.docx"
        make_zip(docx, docx_files())
        src_hash, src_mtime = sha(docx), docx.stat().st_mtime_ns

        prev = call("POST", "/documents/cleanup/preview", {"path": str(docx)})
        ok("O-17 docx preview: aggregated counts across all story parts",
           prev.get("ok") is True and prev.get("kind") == "docx"
           and prev.get("commentCount") == 5 and prev.get("revisionCount") == 7
           and prev.get("complexRevisionCount") == 1
           and prev.get("modernCommentCount") == 0
           and prev.get("hasSignatures") is True
           and prev.get("macroParts") == ["word/vbaProject.bin"]
           and prev.get("warnings", []).count("complex-revisions-present") == 1, prev)
        ok("O-17 docx preview: story parts + capabilities (modern false)",
           prev.get("storyParts") == DOCX_STORIES
           and prev.get("modernCommentParts") == []
           and prev.get("capabilities", {}).get("removeComments") is True
           and prev.get("capabilities", {}).get("removeRevisions") is True
           and prev.get("capabilities", {}).get("removeMacros") is True
           and prev.get("capabilities", {}).get("removeModernComments") is False, prev)
        sniff = call("POST", "/documents/cleanup/preview", {"path": str(docx)})
        ok("O-17 docx preview: zero writes and source unchanged",
           sniff.get("commentCount") == 5 and sha(docx) == src_hash
           and docx.stat().st_mtime_ns == src_mtime)

        out = work / "multi-story-clean.docx"
        applied = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out),
            "removeComments": True, "revisionsMode": "reject", "removeMacros": True})
        removed = applied.get("removed", {})
        ok("O-17 docx apply: aggregated removed counts + additive fields",
           applied.get("ok") is True and applied.get("output") == str(out)
           and removed.get("comments") == 5 and removed.get("revisionsRejected") == 7
           and removed.get("revisionsAccepted") == 0 and removed.get("revisionsSkipped") == 1
           and removed.get("macros") == 1 and removed.get("modernComments") == 0
           and removed.get("storyPartsCleaned") == 5, applied)
        ok("O-17 docx apply: story parts/warnings/signature receipt",
           applied.get("storyParts") == DOCX_STORIES
           and applied.get("modernCommentParts") == []
           and "complex-revisions-kept" in applied.get("warnings", [])
           and "signature-invalidated" in applied.get("warnings", []), applied)
        ok("O-17 docx source: bytes and mtime unchanged",
           sha(docx) == src_hash and docx.stat().st_mtime_ns == src_mtime)
        ok("O-17 docx output: exists, sha/size match receipt",
           out.is_file() and out.stat().st_size == applied.get("bytes")
           and sha(out) == applied.get("sha256"))
        with zipfile.ZipFile(out) as z:
            ok("O-17 docx output: zip integrity ok", z.testzip() is None)
        orig = read_zip(docx)
        result = read_zip(out)
        ok("O-17 docx output: all story/comment parts cleaned + rels/types",
           not any(k.lower().startswith("word/comments") or k.lower() == "word/people.xml"
                   for k in result)
           and "word/_rels/comments.xml.rels" not in result
           and "word/vbaProject.bin" not in result
           and "word/_rels/vbaProject.bin.rels" not in result
           and "comments" not in result["word/_rels/document.xml.rels"].decode().lower()
           and "people" not in result["word/_rels/document.xml.rels"].decode().lower()
           and "vbaProject" not in result["word/_rels/document.xml.rels"].decode()
           and "header1.xml" in result["word/_rels/document.xml.rels"].decode()
           and "footer2.xml" in result["word/_rels/document.xml.rels"].decode()
           and "footnotes.xml" in result["word/_rels/document.xml.rels"].decode()
           and "endnotes.xml" in result["word/_rels/document.xml.rels"].decode()
           and "comments" not in result["word/_rels/header1.xml.rels"].decode().lower()
           and "styles.xml" in result["word/_rels/header1.xml.rels"].decode()
           and "vbaProject" not in result["[Content_Types].xml"].decode()
           and "comments" not in result["[Content_Types].xml"].decode().lower()
           and "people" not in result["[Content_Types].xml"].decode().lower(), sorted(result))
        story_text = {name: result[name].decode() for name in DOCX_STORIES}
        ok("O-17 docx output: every story has no comment markers",
           all("commentRangeStart" not in x and "commentRangeEnd" not in x
               and "commentReference" not in x for x in story_text.values()),
           story_text)
        ok("O-17 docx output: simple revisions rejected across all stories, complex kept",
           all(["DocIns" not in story_text["word/document.xml"],
               "HeaderIns" not in story_text["word/header1.xml"],
               "FootnoteIns" not in story_text["word/footnotes.xml"]])
           and "DocDel" in story_text["word/document.xml"]
           and "HeaderDel" in story_text["word/header1.xml"]
           and "FooterDel" in story_text["word/footer2.xml"]
           and "EndnoteDel" in story_text["word/endnotes.xml"]
           and 'w:ins w:id="2"' not in story_text["word/document.xml"]
           and 'w:del w:id="3"' not in story_text["word/document.xml"]
           and 'w:ins w:id="4"' not in story_text["word/header1.xml"]
           and 'w:del w:id="5"' not in story_text["word/header1.xml"]
           and 'w:del w:id="6"' not in story_text["word/footer2.xml"]
           and 'w:ins w:id="7"' not in story_text["word/footnotes.xml"]
           and 'w:del w:id="8"' not in story_text["word/endnotes.xml"]
           and "OuterComplex" in story_text["word/document.xml"]
           and "InnerComplex" in story_text["word/document.xml"]
           and 'w:ins w:id="10"' in story_text["word/document.xml"], story_text)
        ok("O-17 docx output: story sentinels preserved",
           all(s in story_text["word/document.xml"] for s in ["DOC-SENTINEL", "KEEP-DOC"])
           and "HEADER-SENTINEL" in story_text["word/header1.xml"]
           and "FOOTER-SENTINEL" in story_text["word/footer2.xml"]
           and "FOOTNOTE-SENTINEL" in story_text["word/footnotes.xml"]
           and "ENDNOTE-SENTINEL" in story_text["word/endnotes.xml"])
        ok("O-17 docx output: non-target parts byte-equal, all XML well-formed",
           result["word/styles.xml"] == orig["word/styles.xml"]
           and result["docProps/core.xml"] == orig["docProps/core.xml"]
           and result["_xmlsignatures/sig1.xml"] == orig["_xmlsignatures/sig1.xml"]
           and all_xml_parse(result), sorted(result))

        accept_out = work / "multi-story-accept.docx"
        accepted = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(accept_out), "revisionsMode": "accept"})
        ra = read_zip(accept_out)
        accept_story = {name: ra[name].decode() for name in DOCX_STORIES}
        ok("O-17 docx accept mode: insertions kept/deletions removed in all stories",
           accepted.get("ok") is True
           and accepted.get("removed", {}).get("revisionsAccepted") == 7
           and accepted.get("removed", {}).get("revisionsSkipped") == 1
           and accepted.get("removed", {}).get("comments") == 0
           and "DocIns" in accept_story["word/document.xml"]
           and "DocDel" not in accept_story["word/document.xml"]
           and "HeaderIns" in accept_story["word/header1.xml"]
           and "HeaderDel" not in accept_story["word/header1.xml"]
           and "FooterDel" not in accept_story["word/footer2.xml"]
           and "FootnoteIns" in accept_story["word/footnotes.xml"]
           and "EndnoteDel" not in accept_story["word/endnotes.xml"]
           and "word/comments.xml" in ra, accepted)

        # DOCX option rejections / guards.
        bad_modern = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(work / "docx-bad-modern.docx"),
            "removeComments": True, "removeModernComments": True})
        ok("O-17 docx removeModernComments true rejected invalid-input",
           bad_modern.get("ok") is False and bad_modern.get("code") == "invalid-input"
           and not (work / "docx-bad-modern.docx").exists(), bad_modern)
        only_modern = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(work / "docx-only-modern.docx"),
            "removeModernComments": True})
        ok("O-17 docx removeModernComments without removeComments invalid-input",
           only_modern.get("ok") is False and only_modern.get("code") == "invalid-input",
           only_modern)
        no_opts = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(work / "docx-noopts.docx")})
        ok("O-17 docx empty cleanup options invalid-input",
           no_opts.get("ok") is False and no_opts.get("code") == "invalid-input", no_opts)
        exists = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out), "removeComments": True})
        ok("O-17 docx guard: existing output requires overwrite",
           exists.get("ok") is False and exists.get("code") == "output-exists", exists)
        overwritten = call("POST", "/documents/cleanup/apply", {
            "path": str(docx), "output": str(out), "removeComments": True,
            "overwrite": True})
        ok("O-17 docx guard: overwrite succeeds atomically",
           overwritten.get("ok") is True and out.is_file()
           and sha(docx) == src_hash, overwritten)

        # ---------- PPTX legacy + modern ----------
        pptx = work / "modern-deck.pptx"
        make_zip(pptx, pptx_files(modern=True))
        pptx_hash, pptx_mtime = sha(pptx), pptx.stat().st_mtime_ns
        pprev = call("POST", "/documents/cleanup/preview", {"path": str(pptx)})
        ok("O-17 pptx preview: legacy + modern counts/parts/capabilities",
           pprev.get("ok") is True and pprev.get("kind") == "pptx"
           and pprev.get("commentCount") == 1
           and pprev.get("modernCommentCount") == 6
           and pprev.get("modernCommentParts") == [
               "ppt/comments/modernComment1.xml", "ppt/comments/modernComment2.xml"]
           and pprev.get("storyParts") == []
           and pprev.get("hasSignatures") is True
           and pprev.get("macroParts") == ["ppt/vbaProject.bin"]
           and pprev.get("capabilities", {}).get("removeComments") is True
           and pprev.get("capabilities", {}).get("removeRevisions") is False
           and pprev.get("capabilities", {}).get("removeModernComments") is True
           and "modern-comments-present" in pprev.get("warnings", []), pprev)
        ok("O-17 pptx preview: zero writes and source unchanged",
           sha(pptx) == pptx_hash and pptx.stat().st_mtime_ns == pptx_mtime)

        blocked = call("POST", "/documents/cleanup/apply", {
            "path": str(pptx), "output": str(work / "modern-default.pptx"),
            "removeComments": True})
        ok("O-17 pptx modern default: unsupported-modern-comments preserved",
           blocked.get("ok") is False
           and blocked.get("code") == "unsupported-modern-comments"
           and not (work / "modern-default.pptx").exists(), blocked)
        modern_only = call("POST", "/documents/cleanup/apply", {
            "path": str(pptx), "output": str(work / "modern-only.pptx"),
            "removeModernComments": True})
        ok("O-17 pptx removeModernComments without removeComments invalid-input",
           modern_only.get("ok") is False and modern_only.get("code") == "invalid-input",
           modern_only)
        pptx_rev = call("POST", "/documents/cleanup/apply", {
            "path": str(pptx), "output": str(work / "modern-rev.pptx"),
            "removeComments": True, "removeModernComments": True,
            "revisionsMode": "accept"})
        ok("O-17 pptx revisions mode still invalid-input",
           pptx_rev.get("ok") is False and pptx_rev.get("code") == "invalid-input", pptx_rev)

        pout = work / "modern-clean.pptx"
        papplied = call("POST", "/documents/cleanup/apply", {
            "path": str(pptx), "output": str(pout),
            "removeComments": True, "removeModernComments": True,
            "removeMacros": True})
        premoved = papplied.get("removed", {})
        ok("O-17 pptx modern apply: legacy + modern + macro counts aggregated",
           papplied.get("ok") is True and papplied.get("output") == str(pout)
           and premoved.get("comments") == 1 and premoved.get("modernComments") == 6
           and premoved.get("macros") == 1 and premoved.get("storyPartsCleaned") == 0
           and papplied.get("modernCommentParts") == [
               "ppt/comments/modernComment1.xml", "ppt/comments/modernComment2.xml"]
           and "modern-comments-present" in papplied.get("warnings", [])
           and "signature-invalidated" in papplied.get("warnings", []), papplied)
        ok("O-17 pptx source: bytes and mtime unchanged",
           sha(pptx) == pptx_hash and pptx.stat().st_mtime_ns == pptx_mtime)
        ok("O-17 pptx output: exists, sha/size match receipt",
           pout.is_file() and pout.stat().st_size == papplied.get("bytes")
           and sha(pout) == papplied.get("sha256"))
        with zipfile.ZipFile(pout) as z:
            ok("O-17 pptx output: zip integrity ok", z.testzip() is None)
        porig = read_zip(pptx)
        presult = read_zip(pout)
        ok("O-17 pptx output: modern/legacy parts + rels + types + macro removed",
           not any("moderncomment" in k.lower() for k in presult)
           and "ppt/comments/comment1.xml" not in presult
           and "ppt/commentAuthors.xml" not in presult
           and "ppt/vbaProject.bin" not in presult
           and "comments" not in presult["ppt/slides/_rels/slide1.xml.rels"].decode().lower()
           and "modern" not in presult["ppt/slides/_rels/slide1.xml.rels"].decode().lower()
           and "slideLayout1.xml" in presult["ppt/slides/_rels/slide1.xml.rels"].decode()
           and "modern" not in presult["ppt/slides/_rels/slide2.xml.rels"].decode().lower()
           and "slideLayout1.xml" in presult["ppt/slides/_rels/slide2.xml.rels"].decode()
           and "comment" not in presult["ppt/_rels/presentation.xml.rels"].decode().lower()
           and "comments" not in presult["[Content_Types].xml"].decode().lower()
           and "moderncomment" not in presult["[Content_Types].xml"].decode().lower()
           and "commentAuthors" not in presult["[Content_Types].xml"].decode()
           and "vbaProject" not in presult["[Content_Types].xml"].decode(), sorted(presult))
        pslide1 = presult["ppt/slides/slide1.xml"].decode()
        pslide2 = presult["ppt/slides/slide2.xml"].decode()
        playout = presult["ppt/slideLayouts/slideLayout1.xml"].decode()
        pnotes = presult["ppt/notesSlides/notesSlide1.xml"].decode()
        ok("O-17 pptx output: p188 markers stripped, story text preserved",
           "p188:cm" not in pslide1 and "SLIDE1-SENTINEL" in pslide1
           and "p188:cm" not in playout and "LAYOUT-SENTINEL" in playout
           and "p188:cm" not in pnotes and "NOTES-SENTINEL" in pnotes
           and pslide2 == porig["ppt/slides/slide2.xml"].decode())
        ok("O-17 pptx output: non-target parts byte-equal, all XML well-formed",
           presult["ppt/theme/theme1.xml"] == porig["ppt/theme/theme1.xml"]
           and presult["_xmlsignatures/sig1.xml"] == porig["_xmlsignatures/sig1.xml"]
           and presult["ppt/presentation.xml"] == porig["ppt/presentation.xml"]
           and all_xml_parse(presult), sorted(presult))

        # Legacy-only fixture keeps O-15 default behavior.
        legacy_pptx = work / "legacy-deck.pptx"
        legacy_files = pptx_files(modern=False)
        # Remove p188 markers from story XML for a clean legacy-only package.
        legacy_files["ppt/slides/slide1.xml"] = (
            f'<p:sld xmlns:p="{P}"><p:sp><p:t>SLIDE1-SENTINEL</p:t></p:sp></p:sld>')
        legacy_files["ppt/slideLayouts/slideLayout1.xml"] = (
            f'<p:sldLayout xmlns:p="{P}"><p:sp><p:t>LAYOUT-SENTINEL</p:t></p:sp></p:sldLayout>')
        legacy_files["ppt/notesSlides/notesSlide1.xml"] = (
            f'<p:notes xmlns:p="{P}"><p:sp><p:t>NOTES-SENTINEL</p:t></p:sp></p:notes>')
        legacy_files["ppt/slides/_rels/slide1.xml.rels"] = (
            f'<Relationships xmlns="{RELS}">'
            f'<Relationship Id="rId1" Type="{REL}/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
            f'<Relationship Id="rId2" Type="{REL}/comments" Target="../comments/comment1.xml"/>'
            f'</Relationships>')
        legacy_files["ppt/slides/_rels/slide2.xml.rels"] = (
            f'<Relationships xmlns="{RELS}">'
            f'<Relationship Id="rId1" Type="{REL}/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
            f'</Relationships>')
        make_zip(legacy_pptx, legacy_files)
        lprev = call("POST", "/documents/cleanup/preview", {"path": str(legacy_pptx)})
        ok("O-17 pptx legacy-only preview unchanged (no modern parts)",
           lprev.get("ok") is True and lprev.get("commentCount") == 1
           and lprev.get("modernCommentCount") == 0
           and lprev.get("modernCommentParts") == []
           and lprev.get("capabilities", {}).get("removeModernComments") is True, lprev)
        lout = work / "legacy-clean.pptx"
        lapplied = call("POST", "/documents/cleanup/apply", {
            "path": str(legacy_pptx), "output": str(lout), "removeComments": True})
        lr = read_zip(lout)
        ok("O-17 pptx legacy-only apply keeps O-15 behavior",
           lapplied.get("ok") is True
           and lapplied.get("removed", {}).get("comments") == 1
           and "ppt/comments/comment1.xml" not in lr
           and "ppt/commentAuthors.xml" not in lr
           and "comments" not in lr["[Content_Types].xml"].decode().lower(), lapplied)

        # Unknown modern structures fail closed.
        unknown_marker = (f'<p:sld xmlns:p="{P}" xmlns:p188="{P188}">'
                          f'<p188:cmLst><p188:cm id="1"/></p188:cmLst>'
                          f'<p:sp><p:t>SLIDE1-SENTINEL</p:t></p:sp></p:sld>')
        unknown = work / "unknown-marker.pptx"
        make_zip(unknown, pptx_files(modern=True, marker_override=unknown_marker))
        uprev = call("POST", "/documents/cleanup/preview", {"path": str(unknown)})
        ublocked = call("POST", "/documents/cleanup/apply", {
            "path": str(unknown), "output": str(work / "unknown-marker-clean.pptx"),
            "removeComments": True, "removeModernComments": True})
        ok("O-17 pptx unknown p188 marker: preview capability false, apply fail-closed",
           uprev.get("ok") is True
           and uprev.get("capabilities", {}).get("removeModernComments") is False
           and "modern-comments-unsupported-structure" in uprev.get("warnings", [])
           and ublocked.get("ok") is False
           and ublocked.get("code") == "unsupported-modern-comments"
           and not (work / "unknown-marker-clean.pptx").exists(), (uprev, ublocked))

        unknown_part = work / "unknown-part.pptx"
        make_zip(unknown_part, pptx_files(modern=True, extra={
            "ppt/foo/modernComment9.xml":
                f'<p188:cmLst xmlns:p188="{P188}"><p188:cm id="9"/></p188:cmLst>'}))
        up2 = call("POST", "/documents/cleanup/preview", {"path": str(unknown_part)})
        ub2 = call("POST", "/documents/cleanup/apply", {
            "path": str(unknown_part), "output": str(work / "unknown-part-clean.pptx"),
            "removeComments": True, "removeModernComments": True})
        ok("O-17 pptx unknown modern part path: fail-closed",
           up2.get("ok") is True
           and up2.get("capabilities", {}).get("removeModernComments") is False
           and ub2.get("ok") is False
           and ub2.get("code") == "unsupported-modern-comments"
           and not (work / "unknown-part-clean.pptx").exists(), (up2, ub2))

        bad_types = f'''<Types xmlns="{CT}">
<Override PartName="/ppt/presentation.xml" ContentType="main"/>
<Override PartName="/ppt/weird/modernComment1.xml" ContentType="comments"/>
</Types>'''
        unknown_types = work / "unknown-types.pptx"
        make_zip(unknown_types, pptx_files(modern=True, types_override=bad_types))
        ut_prev = call("POST", "/documents/cleanup/preview", {"path": str(unknown_types)})
        ut_app = call("POST", "/documents/cleanup/apply", {
            "path": str(unknown_types), "output": str(work / "unknown-types-clean.pptx"),
            "removeComments": True, "removeModernComments": True})
        ok("O-17 pptx unknown Content_Types modern override: fail-closed",
           ut_prev.get("ok") is True
           and ut_prev.get("capabilities", {}).get("removeModernComments") is False
           and ut_app.get("ok") is False
           and ut_app.get("code") == "unsupported-modern-comments"
           and not (work / "unknown-types-clean.pptx").exists(), (ut_prev, ut_app))

        bad_rel = work / "dangling-modern-rel.pptx"
        make_zip(bad_rel, pptx_files(modern=True,
                                     rel_target_override="../comments/modernComment9.xml"))
        br_prev = call("POST", "/documents/cleanup/preview", {"path": str(bad_rel)})
        br_app = call("POST", "/documents/cleanup/apply", {
            "path": str(bad_rel), "output": str(work / "dangling-clean.pptx"),
            "removeComments": True, "removeModernComments": True})
        ok("O-17 pptx dangling modern rel target: fail-closed",
           br_prev.get("ok") is True
           and br_prev.get("capabilities", {}).get("removeModernComments") is False
           and br_app.get("ok") is False
           and br_app.get("code") == "unsupported-modern-comments"
           and not (work / "dangling-clean.pptx").exists(), (br_prev, br_app))

        # Bad packages / missing / unsupported (O-15 contract).
        bad = work / "bad.docx"
        bad.write_text("not a zip")
        bad_prev = call("POST", "/documents/cleanup/preview", {"path": str(bad)})
        ok("O-17 bad package rejected invalid-package",
           bad_prev.get("ok") is False and bad_prev.get("code") == "invalid-package", bad_prev)
        missing = call("POST", "/documents/cleanup/preview", {
            "path": str(work / "missing.docx")})
        ok("O-17 missing source not-found",
           missing.get("ok") is False and missing.get("code") == "not-found", missing)
        legacy_doc = work / "old.doc"
        legacy_doc.write_bytes(b"\xd0\xcf\x11\xe0legacy")
        old_res = call("POST", "/documents/cleanup/preview", {"path": str(legacy_doc)})
        ok("O-17 legacy .doc rejected encrypted-or-legacy-format",
           old_res.get("ok") is False
           and old_res.get("code") == "encrypted-or-legacy-format", old_res)

        snap, png = snapshot_ok("officefullcleanup")
        ok("O-17 snapshot officefullcleanup PNG", png, snap)
        return finish()
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
