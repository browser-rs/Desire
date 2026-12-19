import Foundation

/// v0.9.44 O-17：DOCX 全故事区清理 + PPTX 现代线程批注 opt-in 清理的纯逻辑断言。
/// Integration: call `testV0944OfficeFullCleanup()` from `tests/main.swift` and add
/// `OfficeCleanupStoryCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0944OfficeFullCleanup() {
    // MARK: story paths

    check("O-17 story parts: document/header/footer/footnotes/endnotes recognized",
          OfficeCleanupStoryCore.isDocxStoryPart("word/document.xml")
            && OfficeCleanupStoryCore.isDocxStoryPart("word/header1.xml")
            && OfficeCleanupStoryCore.isDocxStoryPart("WORD/Header2.XML")
            && OfficeCleanupStoryCore.isDocxStoryPart("word/footer3.xml")
            && OfficeCleanupStoryCore.isDocxStoryPart("word/footnotes.xml")
            && OfficeCleanupStoryCore.isDocxStoryPart("word/endnotes.xml")
            && !OfficeCleanupStoryCore.isDocxStoryPart("word/comments.xml")
            && !OfficeCleanupStoryCore.isDocxStoryPart("word/styles.xml")
            && !OfficeCleanupStoryCore.isDocxStoryPart("word/_rels/header1.xml.rels")
            && !OfficeCleanupStoryCore.isDocxStoryPart("word/header1.xml.rels"))
    let discovered = OfficeCleanupStoryCore.docxStoryParts(presentParts: [
        "word/header1.xml", "word/styles.xml", "word/document.xml",
        "word/footnotes.xml", "word/footer2.xml", "word/endnotes.xml",
        "word/_rels/document.xml.rels", "word/comments.xml",
    ])
    eq("O-17 story parts: sorted with document first", discovered, [
        "word/document.xml", "word/endnotes.xml", "word/footer2.xml",
        "word/footnotes.xml", "word/header1.xml",
    ])

    let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    let documentXML = """
    <w:document xmlns:w="\(w)"><w:body>
    <w:p><w:commentRangeStart w:id="1"/><w:r><w:t>DOC-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="1"/></w:r><w:commentRangeEnd w:id="1"/></w:p>
    <w:p><w:ins w:id="2" w:author="A"><w:r><w:t>DocInserted</w:t></w:r></w:ins><w:del w:id="3" w:author="A"><w:r><w:delText>DocDeleted</w:delText></w:r></w:del></w:p>
    <w:p><w:ins w:id="10" w:author="A"><w:r><w:t>Outer</w:t></w:r><w:ins w:id="11" w:author="A"><w:r><w:t>Inner</w:t></w:r></w:ins></w:ins></w:p>
    </w:body></w:document>
    """
    let headerXML = """
    <w:hdr xmlns:w="\(w)">
    <w:p><w:commentRangeStart w:id="2"/><w:r><w:t>HEADER-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="2"/></w:r><w:commentRangeEnd w:id="2"/></w:p>
    <w:p><w:ins w:id="4" w:author="A"><w:r><w:t>HeaderAdded</w:t></w:r></w:ins><w:del w:id="5" w:author="A"><w:r><w:delText>HeaderDeleted</w:delText></w:r></w:del></w:p>
    </w:hdr>
    """
    let footerXML = """
    <w:ftr xmlns:w="\(w)"><w:p><w:commentRangeStart w:id="3"/><w:r><w:t>FOOTER-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="3"/></w:r><w:commentRangeEnd w:id="3"/></w:p>
    <w:p><w:del w:id="6" w:author="A"><w:r><w:delText>FooterDeleted</w:delText></w:r></w:del></w:p></w:ftr>
    """
    let footnotesXML = """
    <w:footnotes xmlns:w="\(w)"><w:footnote w:id="1"><w:p><w:commentRangeStart w:id="4"/><w:r><w:t>FOOTNOTE-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="4"/></w:r><w:commentRangeEnd w:id="4"/></w:p>
    <w:p><w:ins w:id="7" w:author="A"><w:r><w:t>FootnoteAdded</w:t></w:r></w:ins></w:p></w:footnote></w:footnotes>
    """
    let endnotesXML = """
    <w:endnotes xmlns:w="\(w)"><w:endnote w:id="1"><w:p><w:commentRangeStart w:id="5"/><w:r><w:t>ENDNOTE-SENTINEL</w:t></w:r><w:r><w:commentReference w:id="5"/></w:r><w:commentRangeEnd w:id="5"/></w:p>
    <w:p><w:del w:id="8" w:author="A"><w:r><w:delText>EndnoteDeleted</w:delText></w:r></w:del></w:p></w:endnote></w:endnotes>
    """
    let storyXMLs = [
        "word/document.xml": documentXML,
        "word/header1.xml": headerXML,
        "word/footer2.xml": footerXML,
        "word/footnotes.xml": footnotesXML,
        "word/endnotes.xml": endnotesXML,
    ]
    let commentsXML = "<w:comments xmlns:w=\"\(w)\">" + (1...5).map {
        "<w:comment w:id=\"\($0)\" w:author=\"A\"><w:p><w:r><w:t>SECRET-\($0)</w:t></w:r></w:p></w:comment>"
    }.joined() + "</w:comments>"

    eq("O-17 docx counts: comment entries once, anchors across all stories",
       OfficeCleanupStoryCore.docxCommentEntryCount(commentsXML: commentsXML), 5)
    eq("O-17 docx counts: anchors aggregate 5 stories",
       OfficeCleanupStoryCore.docxCommentAnchorCount(storyXMLs: storyXMLs), 5)
    let revCounts = OfficeCleanupStoryCore.docxRevisionCounts(storyXMLs: storyXMLs)
    check("O-17 docx counts: simple revisions summed, complex counted",
          revCounts.simple == 7 && revCounts.complex >= 1, "\(revCounts)")

    let storyPreview = OfficeCleanupCore.previewXML(
        kind: "docx", documentXML: documentXML, commentsXML: commentsXML,
        commentsExtendedXML: nil, commentsIdsXML: nil, peopleXML: nil,
        pptxCommentFiles: [:], macroParts: ["word/vbaProject.bin"], hasSignatures: true,
        docxStoryXMLs: storyXMLs)
    eq("O-17 docx preview: story parts list", storyPreview.storyParts, [
        "word/document.xml", "word/endnotes.xml", "word/footer2.xml",
        "word/footnotes.xml", "word/header1.xml",
    ])
    check("O-17 docx preview: aggregated counts + capabilities + warnings",
          storyPreview.commentCount == 5
            && storyPreview.revisionCount == revCounts.simple
            && storyPreview.complexRevisionCount == revCounts.complex
            && storyPreview.warnings.contains("complex-revisions-present")
            && storyPreview.capabilities["removeComments"] == true
            && storyPreview.capabilities["removeRevisions"] == true
            && storyPreview.capabilities["removeModernComments"] == false)
    let fallbackPreview = OfficeCleanupCore.previewXML(
        kind: "docx", documentXML: documentXML, commentsXML: commentsXML,
        commentsExtendedXML: nil, commentsIdsXML: nil, peopleXML: nil,
        pptxCommentFiles: [:], macroParts: [], hasSignatures: false)
    check("O-17 docx preview: legacy call unchanged + document story part",
          fallbackPreview.commentCount == 5
            && fallbackPreview.revisionCount == 2
            && fallbackPreview.complexRevisionCount == 1
            && fallbackPreview.storyParts == ["word/document.xml"])

    // MARK: docx transforms & verification

    let strippedHeader = OfficeCleanupCore.removeAllDocxCommentMarkup(documentXML: headerXML)
    check("O-17 docx comment markup: header anchor removed, text kept",
          !OfficeCleanupCore.hasCommentMarkers(strippedHeader)
            && strippedHeader.contains("HEADER-SENTINEL")
            && strippedHeader.contains("<w:ins "))
    let rejectedHeader = OfficeCleanupCore.applyRevisions(documentXML: headerXML, mode: .reject)
    check("O-17 docx revisions: reject on header restores deletion, drops insertion",
          rejectedHeader.applied == 2
            && rejectedHeader.xml.contains("HeaderDeleted")
            && !rejectedHeader.xml.contains("HeaderAdded"))
    let acceptedFooter = OfficeCleanupCore.applyRevisions(documentXML: footerXML, mode: .accept)
    check("O-17 docx revisions: accept on footer removes deletion",
          acceptedFooter.applied == 1 && !acceptedFooter.xml.contains("FooterDeleted"))
    let acceptedComplex = OfficeCleanupCore.applyRevisions(documentXML: documentXML, mode: .accept)
    check("O-17 docx revisions: complex nested kept unchanged",
          acceptedComplex.xml.contains("<w:ins w:id=\"10\"")
            && acceptedComplex.xml.contains("Inner"))

    let cleanStories = [
        "word/document.xml": OfficeCleanupCore.applyRevisions(
            documentXML: OfficeCleanupCore.removeAllDocxCommentMarkup(documentXML: documentXML),
            mode: .accept).xml,
        "word/header1.xml": OfficeCleanupCore.applyRevisions(
            documentXML: OfficeCleanupCore.removeAllDocxCommentMarkup(documentXML: headerXML),
            mode: .accept).xml,
    ]
    check("O-17 docx verify: clean stories pass",
          OfficeCleanupStoryCore.verifyDocxStories(
            storyXMLs: cleanStories, removeComments: true, revisionsMode: .accept,
            expectedComplexRevisionCount: revCounts.complex))
    check("O-17 docx verify: clean stories pass without revisions mode",
          OfficeCleanupStoryCore.verifyDocxStories(
            storyXMLs: cleanStories, removeComments: true, revisionsMode: nil,
            expectedComplexRevisionCount: 0))
    let dirtyHeader = cleanStories.merging(["word/header1.xml": headerXML]) { _, new in new }
    check("O-17 docx verify: dirty story with markers/simple revisions rejected",
          !OfficeCleanupStoryCore.verifyDocxStories(
            storyXMLs: dirtyHeader, removeComments: true, revisionsMode: .accept,
            expectedComplexRevisionCount: revCounts.complex))
    check("O-17 docx verify: complex count mismatch rejected",
          !OfficeCleanupStoryCore.verifyDocxStories(
            storyXMLs: cleanStories, removeComments: true, revisionsMode: .accept,
            expectedComplexRevisionCount: revCounts.complex + 1))
    check("O-17 docx verify: malformed story rejected",
          !OfficeCleanupStoryCore.verifyDocxStories(
            storyXMLs: ["word/document.xml": "<w:document>"],
            removeComments: false, revisionsMode: nil, expectedComplexRevisionCount: 0))

    // MARK: option truth table

    let legacyPPTXFiles = [
        "ppt/comments/comment1.xml": "<p:cmLst xmlns:p=\"p\"><p:cm authorId=\"1\" idx=\"1\"><p:text>Hi</p:text></p:cm></p:cmLst>",
        "ppt/commentAuthors.xml": "<p:cmAuthors xmlns:p=\"p\"><p:cmAuthor id=\"1\" name=\"A\"/></p:cmAuthors>",
    ]
    let legacyPreview = OfficeCleanupCore.previewXML(
        kind: "pptx", documentXML: nil, commentsXML: nil, commentsExtendedXML: nil,
        commentsIdsXML: nil, peopleXML: nil, pptxCommentFiles: legacyPPTXFiles,
        macroParts: [], hasSignatures: false)
    let modernPreview = OfficeCleanupCore.previewXML(
        kind: "pptx", documentXML: nil, commentsXML: nil, commentsExtendedXML: nil,
        commentsIdsXML: nil, peopleXML: nil,
        pptxCommentFiles: ["ppt/comments/modernComment1.xml":
            "<p188:cmLst xmlns:p188=\"x\"><p188:cm id=\"1\"/></p188:cmLst>"],
        macroParts: [], hasSignatures: false,
        pptxModernParts: ["ppt/comments/modernComment1.xml"],
        pptxModernStructureSupported: true)
    var unsupportedModern = modernPreview
    unsupportedModern.capabilities["removeModernComments"] = false
    check("O-17 validate: empty options invalid",
          OfficeCleanupCore.validateOptions(.init(), kind: "docx", preview: storyPreview)
            == .invalidInput)
    check("O-17 validate: docx modern option invalid even with removeComments",
          OfficeCleanupCore.validateOptions(
            .init(removeComments: true, removeModernComments: true),
            kind: "docx", preview: storyPreview) == .invalidInput)
    check("O-17 validate: xlsx modern option invalid",
          OfficeCleanupCore.validateOptions(
            .init(removeComments: true, removeModernComments: true),
            kind: "xlsx", preview: legacyPreview) == .invalidInput)
    check("O-17 validate: pptx modern opt-in without removeComments invalid",
          OfficeCleanupCore.validateOptions(
            .init(removeModernComments: true), kind: "pptx", preview: modernPreview)
            == .invalidInput)
    check("O-17 validate: pptx modern default still rejected",
          OfficeCleanupCore.validateOptions(
            .init(removeComments: true), kind: "pptx", preview: modernPreview)
            == .modernCommentsUnsupported)
    check("O-17 validate: pptx modern opt-in accepted when supported",
          OfficeCleanupCore.validateOptions(
            .init(removeComments: true, removeModernComments: true),
            kind: "pptx", preview: modernPreview) == nil)
    check("O-17 validate: pptx modern opt-in fail-closed when structure unsupported",
          OfficeCleanupCore.validateOptions(
            .init(removeComments: true, removeModernComments: true),
            kind: "pptx", preview: unsupportedModern) == .modernCommentsUnsupported)
    check("O-17 validate: pptx legacy removeComments unchanged",
          OfficeCleanupCore.validateOptions(
            .init(removeComments: true), kind: "pptx", preview: legacyPreview) == nil)
    check("O-17 validate: pptx revisions still invalid",
          OfficeCleanupCore.validateOptions(
            .init(revisionsMode: .accept), kind: "pptx", preview: legacyPreview)
            == .invalidInput)

    // MARK: PPTX modern paths / markers

    check("O-17 modern paths: recognized only ppt/comments/modernComment*.xml",
          OfficeCleanupStoryCore.isRecognizedModernCommentPart("ppt/comments/modernComment1.xml")
            && OfficeCleanupStoryCore.isRecognizedModernCommentPart("PPT/Comments/MODERNCOMMENT2.XML")
            && !OfficeCleanupStoryCore.isRecognizedModernCommentPart("ppt/comments/comment1.xml")
            && !OfficeCleanupStoryCore.isRecognizedModernCommentPart("ppt/comments/sub/modernComment1.xml")
            && !OfficeCleanupStoryCore.isRecognizedModernCommentPart("ppt/foo/modernComment1.xml")
            && !OfficeCleanupStoryCore.isRecognizedModernCommentPart("ppt/comments/modernComment1.xml.rels"))
    check("O-17 modern paths: broad legacy detector preserved",
          OfficeCleanupCore.isPPTXModernCommentPath("ppt/comments/modernComment1.xml")
            && OfficeCleanupCore.isPPTXModernCommentPath("ppt/foo/modernComment1.xml"))
    check("O-17 modern paths: marker scan covers stories not comments/rels",
          OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/slides/slide1.xml")
            && OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/slideLayouts/slideLayout1.xml")
            && OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/notesSlides/notesSlide1.xml")
            && OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/presentation.xml")
            && !OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/comments/comment1.xml")
            && !OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/comments/modernComment1.xml")
            && !OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/commentAuthors.xml")
            && !OfficeCleanupStoryCore.isModernMarkerScanPart("ppt/slides/_rels/slide1.xml.rels"))

    let pNS = "http://schemas.openxmlformats.org/presentationml/2006/main"
    let p188NS = "http://schemas.microsoft.com/office/powerpoint/2018/8/main"
    let slideMarker = """
    <p:sld xmlns:p="\(pNS)" xmlns:p188="\(p188NS)"><p188:cm id="1"/><p:sp><p:t>SLIDE-SENTINEL</p:t></p:sp></p:sld>
    """
    switch OfficeCleanupStoryCore.stripModernCommentMarkers(from: slideMarker) {
    case .success(let stripped):
        check("O-17 markers: self-closing p188:cm stripped, body preserved",
              !stripped.contains("<p188:cm") && stripped.contains("SLIDE-SENTINEL")
                && !OfficeCleanupStoryCore.hasResidualModernMarkers(stripped)
                && OfficeCleanupCore.isWellFormedXML(stripped))
    case .failure(let failure):
        check("O-17 markers: self-closing p188:cm stripped, body preserved", false, failure.rawValue)
    }
    let pairedMarker = """
    <p:sld xmlns:p="\(pNS)" xmlns:p188="\(p188NS)"><p188:cm id="1">note</p188:cm><p:sp>KEEP</p:sp></p:sld>
    """
    switch OfficeCleanupStoryCore.stripModernCommentMarkers(from: pairedMarker) {
    case .success(let stripped):
        check("O-17 markers: paired p188:cm stripped, sibling kept",
              !stripped.contains("p188:cm") && stripped.contains("KEEP")
                && !OfficeCleanupStoryCore.hasResidualModernMarkers(stripped))
    case .failure(let failure):
        check("O-17 markers: paired p188:cm stripped, sibling kept", false, failure.rawValue)
    }
    let plainSlide = "<p:sld xmlns:p=\"\(pNS)\"><p:sp>PLAIN</p:sp></p:sld>"
    check("O-17 markers: plain XML unchanged + residual detector",
          (try? OfficeCleanupStoryCore.stripModernCommentMarkers(from: plainSlide).get()) == plainSlide
            && !OfficeCleanupStoryCore.hasResidualModernMarkers(plainSlide)
            && OfficeCleanupStoryCore.hasResidualModernMarkers(slideMarker)
            && OfficeCleanupStoryCore.hasResidualModernMarkers("<p:sld>moderncomment</p:sld>"))

    let unknownTag = """
    <p:sld xmlns:p="\(pNS)" xmlns:p188="\(p188NS)"><p188:cmLst><p188:cm id="1"/></p188:cmLst></p:sld>
    """
    let unknownAttr = """
    <p:sld xmlns:p="\(pNS)" xmlns:p188="\(p188NS)"><p:sp p188:cm="1">TEXT</p:sp></p:sld>
    """
    let rawModernText = "<p:sld xmlns:p=\"\(pNS)\">moderncomment</p:sld>"
    let malformedMarker = "<p:sld xmlns:p188=\"\(p188NS)\"><p188:cm id=\"1\">"
    check("O-17 markers: unknown p188 tag fail-closed",
          { if case .failure(.modernCommentsUnsupported) = OfficeCleanupStoryCore.stripModernCommentMarkers(from: unknownTag) { return true }; return false }())
    check("O-17 markers: p188 attribute fail-closed",
          { if case .failure(.modernCommentsUnsupported) = OfficeCleanupStoryCore.stripModernCommentMarkers(from: unknownAttr) { return true }; return false }())
    check("O-17 markers: moderncomment text fail-closed",
          { if case .failure(.modernCommentsUnsupported) = OfficeCleanupStoryCore.stripModernCommentMarkers(from: rawModernText) { return true }; return false }())
    check("O-17 markers: malformed XML fail-closed",
          { if case .failure(.modernCommentsUnsupported) = OfficeCleanupStoryCore.stripModernCommentMarkers(from: malformedMarker) { return true }; return false }())

    check("O-17 modern part: cmLst root required and well-formed",
          OfficeCleanupStoryCore.isValidModernCommentPartXML(
            "<p188:cmLst xmlns:p188=\"\(p188NS)\"><p188:cm id=\"1\"/></p188:cmLst>")
            && !OfficeCleanupStoryCore.isValidModernCommentPartXML(
                "<p:cmLst xmlns:p=\"\(pNS)\"><p:cm id=\"1\"/></p:cmLst>")
            && !OfficeCleanupStoryCore.isValidModernCommentPartXML("<p188:cmLst>"))

    // MARK: modern structure analysis

    let validPresent = [
        "[Content_Types].xml", "ppt/presentation.xml",
        "ppt/slides/slide1.xml", "ppt/slides/_rels/slide1.xml.rels",
        "ppt/comments/modernComment1.xml",
    ]
    let validTexts: [String: String] = [
        "[Content_Types].xml": """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Override PartName="/ppt/presentation.xml" ContentType="main"/>
        <Override PartName="/ppt/comments/modernComment1.xml" ContentType="comments"/>
        </Types>
        """,
        "ppt/presentation.xml": "<p:presentation xmlns:p=\"\(pNS)\">PPTX-SENTINEL</p:presentation>",
        "ppt/slides/slide1.xml": slideMarker,
        "ppt/slides/_rels/slide1.xml.rels": """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.microsoft.com/office/2018/10/relationships/comments" Target="../comments/modernComment1.xml"/>
        </Relationships>
        """,
        "ppt/comments/modernComment1.xml": """
        <p188:cmLst xmlns:p188="\(p188NS)"><p188:cm id="1"><p188:txBody>Note</p188:txBody></p188:cm></p188:cmLst>
        """,
    ]
    let validAnalysis = OfficeCleanupStoryCore.analyzePPTXModern(
        presentParts: validPresent, fileTexts: validTexts)
    check("O-17 modern analysis: valid structure supported",
          validAnalysis.supported && validAnalysis.failure == nil
            && validAnalysis.modernParts == ["ppt/comments/modernComment1.xml"]
            && validAnalysis.markerParts.contains("ppt/slides/slide1.xml"),
          "\(validAnalysis)")
    var unknownPartPresent = validPresent
    unknownPartPresent.append("ppt/foo/modernComment9.xml")
    var unknownPartTexts = validTexts
    unknownPartTexts["ppt/foo/modernComment9.xml"] = validTexts["ppt/comments/modernComment1.xml"]!
    let unknownPart = OfficeCleanupStoryCore.analyzePPTXModern(
        presentParts: unknownPartPresent, fileTexts: unknownPartTexts)
    check("O-17 modern analysis: unknown modern part path fail-closed",
          !unknownPart.supported && unknownPart.failure == .modernCommentsUnsupported)
    var unknownTagTexts = validTexts
    unknownTagTexts["ppt/slides/slide1.xml"] = unknownTag
    let unknownTagAnalysis = OfficeCleanupStoryCore.analyzePPTXModern(
        presentParts: validPresent, fileTexts: unknownTagTexts)
    check("O-17 modern analysis: unknown marker fail-closed",
          !unknownTagAnalysis.supported && unknownTagAnalysis.failure == .modernCommentsUnsupported)
    var missingRelTexts = validTexts
    missingRelTexts["ppt/slides/_rels/slide1.xml.rels"] = missingRelTexts[
        "ppt/slides/_rels/slide1.xml.rels"]!.replacingOccurrences(
            of: "modernComment1.xml", with: "modernComment9.xml")
    let missingRel = OfficeCleanupStoryCore.analyzePPTXModern(
        presentParts: validPresent, fileTexts: missingRelTexts)
    check("O-17 modern analysis: dangling modern rel target fail-closed",
          !missingRel.supported && missingRel.failure == .modernCommentsUnsupported)
    var unknownTypesTexts = validTexts
    unknownTypesTexts["[Content_Types].xml"] = """
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
    <Override PartName="/ppt/presentation.xml" ContentType="main"/>
    <Override PartName="/ppt/weird/modernComment1.xml" ContentType="comments"/>
    </Types>
    """
    let unknownTypes = OfficeCleanupStoryCore.analyzePPTXModern(
        presentParts: validPresent, fileTexts: unknownTypesTexts)
    check("O-17 modern analysis: unknown Content_Types override fail-closed",
          !unknownTypes.supported && unknownTypes.failure == .modernCommentsUnsupported)
    var tooManyPresent = ["[Content_Types].xml"]
    var tooManyTexts: [String: String] = ["[Content_Types].xml": validTexts["[Content_Types].xml"]!]
    for index in 1...201 {
        let path = "ppt/comments/modernComment\(index).xml"
        tooManyPresent.append(path)
        tooManyTexts[path] = validTexts["ppt/comments/modernComment1.xml"]!
    }
    let tooMany = OfficeCleanupStoryCore.analyzePPTXModern(
        presentParts: tooManyPresent, fileTexts: tooManyTexts)
    check("O-17 modern analysis: >200 modern parts invalid-package",
          !tooMany.supported && tooMany.failure == .invalidPackage)

    check("O-17 preview: pptx modern parts/capability/warning additive",
          modernPreview.modernCommentCount > 0
            && modernPreview.modernCommentParts == ["ppt/comments/modernComment1.xml"]
            && modernPreview.capabilities["removeModernComments"] == true
            && modernPreview.warnings.contains("modern-comments-present"))
    let unsupportedPreview = OfficeCleanupCore.previewXML(
        kind: "pptx", documentXML: nil, commentsXML: nil, commentsExtendedXML: nil,
        commentsIdsXML: nil, peopleXML: nil,
        pptxCommentFiles: ["ppt/comments/modernComment1.xml":
            "<p188:cmLst xmlns:p188=\"\(p188NS)\"><p188:cm id=\"1\"/></p188:cmLst>"],
        macroParts: [], hasSignatures: false,
        pptxModernParts: ["ppt/comments/modernComment1.xml"],
        pptxModernStructureSupported: false)
    check("O-17 preview: unsupported modern structure warns + capability false",
          unsupportedPreview.capabilities["removeModernComments"] == false
            && unsupportedPreview.warnings.contains("modern-comments-unsupported-structure")
            && unsupportedPreview.modernCommentCount > 0)

    // MARK: bridge JSON / Codable compatibility

    var counts = OfficeCleanupCore.RemovedCounts(
        comments: 2, revisionsAccepted: 1, revisionsRejected: 0,
        revisionsSkipped: 1, macros: 1)
    let oldCountsJSON = counts.bridgeJSON
    check("O-17 receipt counts: additive keys present, old keys unchanged",
          (oldCountsJSON["comments"] as? Int) == 2
            && (oldCountsJSON["revisionsAccepted"] as? Int) == 1
            && (oldCountsJSON["revisionsSkipped"] as? Int) == 1
            && (oldCountsJSON["macros"] as? Int) == 1
            && (oldCountsJSON["modernComments"] as? Int) == 0
            && (oldCountsJSON["storyPartsCleaned"] as? Int) == 0
            && (try? JSONSerialization.data(withJSONObject: oldCountsJSON)) != nil)
    if let oldData = #"{"comments":1,"revisionsAccepted":0,"revisionsRejected":0,"revisionsSkipped":0,"macros":0}"#.data(using: .utf8),
       let decoded = try? JSONDecoder().decode(OfficeCleanupCore.RemovedCounts.self, from: oldData) {
        check("O-17 receipt counts: old Codable payload decodes (optional new fields)",
              decoded.comments == 1 && decoded.modernComments == nil
                && decoded.storyPartsCleaned == nil)
    } else {
        check("O-17 receipt counts: old Codable payload decodes (optional new fields)", false)
    }
    counts.modernComments = 3
    counts.storyPartsCleaned = 5
    let newCountsJSON = counts.bridgeJSON
    check("O-17 receipt counts: populated additive fields serialize",
          (newCountsJSON["modernComments"] as? Int) == 3
            && (newCountsJSON["storyPartsCleaned"] as? Int) == 5
            && (try? JSONSerialization.data(withJSONObject: newCountsJSON)) != nil)
    let previewJSON = storyPreview.bridgeJSON
    check("O-17 preview JSON: additive story parts + capabilities valid JSON",
          (previewJSON["ok"] as? Bool) == true
            && (previewJSON["commentCount"] as? Int) == 5
            && (previewJSON["storyParts"] as? [String]) == storyPreview.storyParts
            && (previewJSON["modernCommentParts"] as? [String]) == []
            && (try? JSONSerialization.data(withJSONObject: previewJSON)) != nil)

    // MARK: rels / Content_Types helpers still cover stories + modern

    let headerRels = """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments" Target="comments.xml"/>
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
    </Relationships>
    """
    let cleanedHeaderRels = OfficeCleanupCore.removeDocxCommentRelationships(headerRels)
    check("O-17 docx rels: header comment rel removed, styles kept",
          !cleanedHeaderRels.contains("comments.xml")
            && cleanedHeaderRels.contains("styles.xml"))
    let modernRels = """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
    <Relationship Id="rId1" Type="http://schemas.microsoft.com/office/2018/10/relationships/comments" Target="../comments/modernComment1.xml"/>
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
    </Relationships>
    """
    let cleanedModernRels = OfficeCleanupCore.removePPTXCommentRelationships(modernRels)
    check("O-17 pptx rels: modern comment rel removed, layout kept",
          !cleanedModernRels.lowercased().contains("moderncomment")
            && cleanedModernRels.contains("slideLayout1.xml"))
    let modernTypes = """
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
    <Override PartName="/ppt/comments/modernComment1.xml" ContentType="comments"/>
    <Override PartName="/ppt/presentation.xml" ContentType="main"/>
    </Types>
    """
    let cleanedModernTypes = OfficeCleanupCore.removePPTXCommentContentTypes(modernTypes)
    check("O-17 pptx types: modern comment override removed, presentation kept",
          !cleanedModernTypes.lowercased().contains("moderncomment")
            && cleanedModernTypes.contains("presentation.xml"))
}
