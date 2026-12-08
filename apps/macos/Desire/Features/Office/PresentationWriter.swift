import Foundation

/// 最小 PPTX 写出器（v0.9.3 件 7-2）：deck（标题 / 多级要点 / 备注 / 单图页）
/// → 可打开的 .pptx。纯逻辑 + Foundation；zip 打包走系统 `/usr/bin/zip`。
///
/// 只覆盖最小可用子集：标题/要点/备注/图片页；不含主题色板编辑、动画、复杂版式。
/// OOXML 骨架（master/layout/theme/notesMaster）用内置最小模板——PowerPoint 打开
/// 时按标准包结构解析；自家 `PresentationReader` 回读用于回归。
nonisolated struct PresentationDeck: Equatable {
    struct Bullet: Equatable {
        var level: Int
        var text: String
    }

    struct Slide: Equatable {
        var title: String
        var bullets: [Bullet]
        var notes: [String]
        /// 图片页（可选）：PNG/JPEG 数据 + 原始像素尺寸（按 16:9 画布保比例缩放）。
        var imageData: Data?
        var imageExtension: String?   // "png" | "jpeg"
        var imageWidth: Int?
        var imageHeight: Int?
    }

    var title: String
    var slides: [Slide]
}

nonisolated enum PresentationWriter {
    /// 画布 16:9（EMU）。
    static let slideWidth = 12_192_000
    static let slideHeight = 6_858_000

    // MARK: - 纯逻辑：包内 XML

    static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 全部 XML 部件（不含 media / docProps 之外的二进制）。
    static func xmlParts(_ deck: PresentationDeck) -> [(path: String, xml: String)] {
        var parts: [(String, String)] = []
        parts.append(("[Content_Types].xml", contentTypes(deck)))
        parts.append(("_rels/.rels", rootRels))
        parts.append(("docProps/core.xml", coreProps(deck)))
        parts.append(("docProps/app.xml", appProps(deck)))
        parts.append(("ppt/presentation.xml", presentation(deck)))
        parts.append(("ppt/_rels/presentation.xml.rels", presentationRels(deck)))
        parts.append(("ppt/slideMasters/slideMaster1.xml", slideMaster))
        parts.append(("ppt/slideMasters/_rels/slideMaster1.xml.rels", slideMasterRels))
        parts.append(("ppt/slideLayouts/slideLayout1.xml", slideLayout))
        parts.append(("ppt/slideLayouts/_rels/slideLayout1.xml.rels", slideLayoutRels))
        parts.append(("ppt/theme/theme1.xml", theme))
        parts.append(("ppt/notesMasters/notesMaster1.xml", notesMaster))
        parts.append(("ppt/notesMasters/_rels/notesMaster1.xml.rels", notesMasterRels))
        var imageNumbers: [Int: Int] = [:]
        var nextImage = 1
        for (index, slide) in deck.slides.enumerated() where slide.imageData != nil {
            imageNumbers[index] = nextImage
            nextImage += 1
        }
        for (offset, slide) in deck.slides.enumerated() {
            let n = offset + 1
            parts.append(("ppt/slides/slide\(n).xml", slideXML(slide)))
            parts.append(("ppt/slides/_rels/slide\(n).xml.rels",
                          slideRels(slide, index: n, imageNumber: imageNumbers[offset])))
            parts.append(("ppt/notesSlides/notesSlide\(n).xml", notesSlideXML(slide)))
            parts.append(("ppt/notesSlides/_rels/notesSlide\(n).xml.rels", notesSlideRels(index: n)))
        }
        return parts
    }

    /// 媒体部件（图片）。
    static func mediaParts(_ deck: PresentationDeck) -> [(path: String, data: Data)] {
        var out: [(String, Data)] = []
        var imageIndex = 1
        for slide in deck.slides where slide.imageData != nil {
            let ext = (slide.imageExtension ?? "png").lowercased() == "jpeg" ? "jpeg" : "png"
            out.append(("ppt/media/image\(imageIndex).\(ext)", slide.imageData!))
            imageIndex += 1
        }
        return out
    }

    private static func contentTypes(_ deck: PresentationDeck) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Default Extension="png" ContentType="image/png"/>\
        <Default Extension="jpeg" ContentType="image/jpeg"/>\
        <Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>\
        <Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>\
        <Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>\
        <Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>\
        <Override PartName="/ppt/notesMasters/notesMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml"/>\
        <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>\
        <Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>
        """
        for index in deck.slides.indices {
            let n = index + 1
            xml += "<Override PartName=\"/ppt/slides/slide\(n).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
            xml += "<Override PartName=\"/ppt/notesSlides/notesSlide\(n).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml\"/>"
        }
        return xml + "</Types>"
    }

    private static let rootRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>\
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
    <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>\
    </Relationships>
    """

    private static func coreProps(_ deck: PresentationDeck) -> String {
        let stamp = ISO8601DateFormatter().string(from: Date())
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">\
        <dc:title>\(escapeXML(deck.title))</dc:title><dc:creator>Desire</dc:creator>\
        <dcterms:created xsi:type="dcterms:W3CDTF">\(stamp)</dcterms:created>\
        </cp:coreProperties>
        """
    }

    private static func appProps(_ deck: PresentationDeck) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">\
        <Application>Desire</Application><PresentationFormat>On-screen Show (16:9)</PresentationFormat>\
        <Slides>\(deck.slides.count)</Slides></Properties>
        """
    }

    private static func presentation(_ deck: PresentationDeck) -> String {
        var slideIds = ""
        for index in deck.slides.indices {
            slideIds += "<p:sldId id=\"\(256 + index)\" r:id=\"rId\(2 + index)\"/>"
        }
        let notesMasterID = 2 + deck.slides.count
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
        <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>\
        <p:notesMasterIdLst><p:notesMasterId r:id="rId\(notesMasterID)"/></p:notesMasterIdLst>\
        <p:sldIdLst>\(slideIds)</p:sldIdLst>\
        <p:sldSz cx="\(slideWidth)" cy="\(slideHeight)"/>\
        <p:notesSz cx="6858000" cy="9144000"/>\
        </p:presentation>
        """
    }

    private static func presentationRels(_ deck: PresentationDeck) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>
        """
        for index in deck.slides.indices {
            xml += "<Relationship Id=\"rId\(2 + index)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide\(index + 1).xml\"/>"
        }
        xml += "<Relationship Id=\"rId\(2 + deck.slides.count)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesMaster\" Target=\"notesMasters/notesMaster1.xml\"/>"
        return xml + "</Relationships>"
    }

    private static func slideXML(_ slide: PresentationDeck.Slide) -> String {
        var shapes = """
        <p:sp><p:nvSpPr><p:cNvPr id="2" name="Title 1"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>\
        <p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>\
        <a:p><a:r><a:rPr lang="en-US"/><a:t>\(escapeXML(slide.title))</a:t></a:r></a:p></p:txBody></p:sp>
        """
        if slide.imageData == nil {
            var paragraphs = ""
            if slide.bullets.isEmpty {
                paragraphs = "<a:p><a:r><a:rPr lang=\"en-US\"/><a:t></a:t></a:r></a:p>"
            } else {
                for bullet in slide.bullets {
                    let level = max(0, min(bullet.level, 8))
                    paragraphs += "<a:p><a:pPr lvl=\"\(level)\"/><a:r><a:rPr lang=\"en-US\"/><a:t>\(escapeXML(bullet.text))</a:t></a:r></a:p>"
                }
            }
            shapes += """
            <p:sp><p:nvSpPr><p:cNvPr id="3" name="Content 2"/><p:cNvSpPr/><p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr>\
            <p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>\(paragraphs)</p:txBody></p:sp>
            """
        } else {
            let (x, y, cx, cy) = imageFrame(width: slide.imageWidth, height: slide.imageHeight)
            shapes += """
            <p:pic><p:nvPicPr><p:cNvPr id="4" name="Picture 3"/><p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr>\
            <p:blipFill><a:blip r:embed="rId3"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>\
            <p:spPr><a:xfrm><a:off x="\(x)" y="\(y)"/><a:ext cx="\(cx)" cy="\(cy)"/></a:xfrm>\
            <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>
            """
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
        <p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\(shapes)</p:spTree></p:cSld>\
        <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
        """
    }

    /// 图片在画布上的位置（标题下方、居中、保比例、留边）。
    static func imageFrame(width: Int?, height: Int?) -> (x: Int, y: Int, cx: Int, cy: Int) {
        let top = 1_371_600
        let margin = 838_200
        let maxW = slideWidth - margin * 2
        let maxH = slideHeight - top - 457_200
        guard let width, let height, width > 0, height > 0 else {
            return (margin, top, maxW, maxH)
        }
        let scale = min(Double(maxW) / Double(width), Double(maxH) / Double(height))
        let cx = max(1, Int(Double(width) * scale))
        let cy = max(1, Int(Double(height) * scale))
        return (x: (slideWidth - cx) / 2, y: top + (maxH - cy) / 2, cx: cx, cy: cy)
    }

    private static func slideRels(_ slide: PresentationDeck.Slide, index: Int,
                                  imageNumber: Int?) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide\(index).xml"/>
        """
        if slide.imageData != nil, let imageNumber {
            let ext = (slide.imageExtension ?? "png").lowercased() == "jpeg" ? "jpeg" : "png"
            xml += "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"../media/image\(imageNumber).\(ext)\"/>"
        }
        return xml + "</Relationships>"
    }

    private static func notesSlideXML(_ slide: PresentationDeck.Slide) -> String {
        let paragraphs = (slide.notes.isEmpty ? [""] : slide.notes).map { line in
            "<a:p><a:r><a:rPr lang=\"en-US\"/><a:t>\(escapeXML(line))</a:t></a:r></a:p>"
        }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:notes xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
        <p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\
        <p:sp><p:nvSpPr><p:cNvPr id="2" name="Notes 1"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>\
        <p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>\(paragraphs)</p:txBody></p:sp>\
        </p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>
        """
    }

    private static func notesSlideRels(index: Int) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="../slides/slide\(index).xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesMaster" Target="../notesMasters/notesMaster1.xml"/>\
        </Relationships>
        """
    }

    // MARK: - 模板（master / layout / theme / notesMaster）

    private static let slideMaster = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
    <p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\
    <p:sp><p:nvSpPr><p:cNvPr id="1" name="Title Placeholder 1"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="838200" y="365125"/><a:ext cx="10515600" cy="1325563"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US"/><a:t>Click to edit Master title style</a:t></a:r></a:p></p:txBody></p:sp>\
    <p:sp><p:nvSpPr><p:cNvPr id="2" name="Text Placeholder 2"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="838200" y="1825625"/><a:ext cx="10515600" cy="4351338"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US"/><a:t>Click to edit Master text styles</a:t></a:r></a:p></p:txBody></p:sp>\
    </p:spTree></p:cSld>\
    <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>\
    <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>\
    <p:txStyles><p:titleStyle><a:lvl1pPr><a:defRPr sz="4400"/></a:lvl1pPr></p:titleStyle><p:bodyStyle><a:lvl1pPr><a:defRPr sz="2000"/></a:lvl1pPr></p:bodyStyle><p:otherStyle><a:lvl1pPr><a:defRPr/></a:lvl1pPr></p:otherStyle></p:txStyles>\
    </p:sldMaster>
    """

    private static let slideMasterRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>\
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>\
    </Relationships>
    """

    private static let slideLayout = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="titleAndBody" preserve="1">\
    <p:cSld name="Title and Content"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\
    <p:sp><p:nvSpPr><p:cNvPr id="2" name="Title 1"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="838200" y="365125"/><a:ext cx="10515600" cy="1325563"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="en-US"/></a:p></p:txBody></p:sp>\
    <p:sp><p:nvSpPr><p:cNvPr id="3" name="Content 2"/><p:cNvSpPr/><p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="838200" y="1825625"/><a:ext cx="10515600" cy="4351338"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="en-US"/></a:p></p:txBody></p:sp>\
    </p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>
    """

    private static let slideLayoutRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>\
    </Relationships>
    """

    private static let theme = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Desire"><a:themeElements>\
    <a:clrScheme name="Desire"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="44546A"/></a:dk2><a:lt2><a:srgbClr val="E7E6E6"/></a:lt2><a:accent1><a:srgbClr val="4472C4"/></a:accent1><a:accent2><a:srgbClr val="ED7D31"/></a:accent2><a:accent3><a:srgbClr val="A5A5A5"/></a:accent3><a:accent4><a:srgbClr val="FFC000"/></a:accent4><a:accent5><a:srgbClr val="5B9BD5"/></a:accent5><a:accent6><a:srgbClr val="70AD47"/></a:accent6><a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme>\
    <a:fontScheme name="Desire"><a:majorFont><a:latin typeface="Calibri Light"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>\
    <a:fmtScheme name="Desire"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst>\
    <a:lnStyleLst><a:ln><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>\
    <a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>\
    <a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst>\
    </a:fmtScheme></a:themeElements></a:theme>
    """

    private static let notesMaster = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <p:notesMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
    <p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\
    <p:sp><p:nvSpPr><p:cNvPr id="2" name="Slide Image Placeholder 1"/><p:cNvSpPr/><p:nvPr><p:ph type="sldImg"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="685800" y="1143000"/><a:ext cx="5486400" cy="3086100"/></a:xfrm></p:spPr></p:sp>\
    <p:sp><p:nvSpPr><p:cNvPr id="3" name="Notes Placeholder 2"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="685800" y="4400550"/><a:ext cx="5486400" cy="3600450"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="en-US"/></a:p></p:txBody></p:sp>\
    </p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>\
    <p:notesStyle><a:lvl1pPr><a:defRPr sz="1200"/></a:lvl1pPr></p:notesStyle></p:notesMaster>
    """

    private static let notesMasterRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>\
    </Relationships>
    """

    // MARK: - IO

    /// deck → .pptx（temp 目录摆 parts → zip 封包）。
    @discardableResult
    static func write(_ deck: PresentationDeck, to url: URL) -> Bool {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("pptx-write-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else {
            return false
        }
        for part in xmlParts(deck) {
            let target = dir.appendingPathComponent(part.path)
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try part.xml.write(to: target, atomically: true, encoding: .utf8)
            } catch {
                return false
            }
        }
        for part in mediaParts(deck) {
            let target = dir.appendingPathComponent(part.path)
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try part.data.write(to: target)
            } catch {
                return false
            }
        }
        try? fm.removeItem(at: url)
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
        guard !entries.isEmpty else { return false }
        guard let zip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/zip"),
            arguments: ["-q", "-r", url.path] + entries,
            timeout: 30, workingDirectory: dir), zip.status == 0,
            fm.fileExists(atPath: url.path) else { return false }
        return true
    }
}

extension PresentationDeck {
    /// 读取得到的 `PresentationSlide` 列表 → deck（查看器"导出 PPTX"用）。
    static func from(slides: [PresentationSlide], title: String) -> PresentationDeck {
        PresentationDeck(title: title, slides: slides.map { slide in
            PresentationDeck.Slide(
                title: slide.title,
                bullets: slide.bullets.map { .init(level: $0.level, text: $0.text) },
                notes: slide.notes,
                imageData: nil, imageExtension: nil,
                imageWidth: nil, imageHeight: nil)
        })
    }

    /// Markdown outline → deck（Agent `exportPresentation` 用）。
    ///
    /// 约定：
    /// - 第一个 `# ` 标题 = deck 标题（`fallbackTitle` 为空时用它）；
    /// - `## ` = 新页；`# ` 出现在页开始之后也按新页处理（容错）；
    /// - `- ` / `* ` / `+ ` / `1. ` = 要点，缩进每 2 空格升一级（上限 4 级）；
    /// - `> ` 或 `Notes:` 开头 = 备注行（可多行）；
    /// - 其余非空行：页内出现则追加为 0 级要点，页前出现则开一页无标题页。
    static func fromMarkdownOutline(_ outline: String, title fallbackTitle: String = "") -> PresentationDeck {
        struct Draft {
            var title: String
            var bullets: [Bullet]
            var notes: [String]
        }
        var deckTitle = fallbackTitle
        var sawDeckTitle = false
        var slides: [Draft] = []
        var inNotes = false

        func appendText(_ text: String) {
            if slides.isEmpty {
                slides.append(Draft(title: "", bullets: [], notes: []))
            }
            slides[slides.count - 1].bullets.append(.init(level: 0, text: text))
        }

        for rawLine in outline.components(separatedBy: .newlines) {
            let line = rawLine.replacingOccurrences(of: "\t", with: "  ")
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                inNotes = false
                continue
            }
            if trimmed.hasPrefix("## ") {
                slides.append(Draft(title: String(trimmed.dropFirst(3)), bullets: [], notes: []))
                inNotes = false
                continue
            }
            if trimmed.hasPrefix("# ") {
                let text = String(trimmed.dropFirst(2))
                if slides.isEmpty && !sawDeckTitle {
                    sawDeckTitle = true
                    deckTitle = text
                } else {
                    slides.append(Draft(title: text, bullets: [], notes: []))
                }
                inNotes = false
                continue
            }
            if trimmed.hasPrefix(">") {
                if slides.isEmpty {
                    slides.append(Draft(title: "", bullets: [], notes: []))
                }
                slides[slides.count - 1].notes.append(
                    String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            let lower = trimmed.lowercased()
            if inNotes || lower == "notes:" || lower.hasPrefix("notes: ") || lower.hasPrefix("备注：") || lower.hasPrefix("备注:") {
                var note = trimmed
                if lower == "notes:" {
                    note = ""
                } else if lower.hasPrefix("notes: ") {
                    note = String(trimmed.dropFirst(7))
                } else if lower.hasPrefix("备注：") {
                    note = String(trimmed.dropFirst(3))
                } else if lower.hasPrefix("备注:") {
                    note = String(trimmed.dropFirst(3))
                }
                if slides.isEmpty {
                    slides.append(Draft(title: "", bullets: [], notes: []))
                }
                if !note.isEmpty { slides[slides.count - 1].notes.append(note) }
                inNotes = true
                continue
            }
            // 列表项：-, *, +, 或 "1. "。
            let indent = line.prefix { $0 == " " }.count
            var bulletText: String?
            if trimmed.count >= 2, ["- ", "* ", "+ "].contains(where: { trimmed.hasPrefix($0) }) {
                bulletText = String(trimmed.dropFirst(2))
            } else if let dot = trimmed.firstIndex(of: "."),
                      trimmed[..<dot].allSatisfy({ $0.isNumber }),
                      trimmed[trimmed.index(after: dot)...].hasPrefix(" ") {
                bulletText = String(trimmed[trimmed.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
            }
            if let bulletText, !bulletText.isEmpty {
                if slides.isEmpty {
                    slides.append(Draft(title: "", bullets: [], notes: []))
                }
                let level = min(4, indent / 2)
                slides[slides.count - 1].bullets.append(.init(level: level, text: bulletText))
                inNotes = false
                continue
            }
            appendText(trimmed)
            inNotes = false
        }
        if deckTitle.isEmpty, let first = slides.first?.title, !first.isEmpty {
            deckTitle = first
        }
        return PresentationDeck(title: deckTitle, slides: slides.map {
            PresentationDeck.Slide(title: $0.title, bullets: $0.bullets, notes: $0.notes,
                                   imageData: nil, imageExtension: nil,
                                   imageWidth: nil, imageHeight: nil)
        })
    }
}
