import Foundation

/// PPTX 图片关系/`p:pic` 的纯逻辑（v0.9.15 ⑦-2，Foundation-only）。
///
/// 只解析 slide rels 与 `<p:pic>` 的 `r:embed`；不改 theme/layout。
nonisolated enum PPTXImageCore {
    struct SlideImage: Equatable, Sendable {
        var relationshipID: String
        var mediaPath: String
        var name: String
        var altText: String
        /// 图片裁剪（v0.9.25 ⑦-2；无 srcRect = nil）。
        var crop: PPTXCropCore.Crop? = nil
    }

    static let imageRelationshipSuffix = "/image"

    /// slide rels：rId → 包内归一化 target（例如 `ppt/media/image1.png`）。
    static func imageRelationships(_ relsXML: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<Relationship\b([^>]*)/?>"#) else { return [:] }
        let ns = relsXML as NSString
        var out: [String: String] = [:]
        for match in regex.matches(in: relsXML,
                                   range: NSRange(location: 0, length: ns.length)) {
            guard let range = Range(match.range(at: 1), in: relsXML) else { continue }
            let attrs = String(relsXML[range])
            guard let id = attribute("Id", in: attrs),
                  let type = attribute("Type", in: attrs),
                  type.lowercased().hasSuffix(imageRelationshipSuffix),
                  let target = attribute("Target", in: attrs) else { continue }
            out[id] = normalizedMediaPath(target)
        }
        return out
    }

    /// 解析 `<p:pic>`（name/descr + a:blip r:embed）。所有 rel 未匹配的也返回，
    /// 由调用方决定是否忽略。
    static func pictures(inSlideXML slideXML: String) -> [(relID: String, name: String, alt: String)] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<p:pic\b[^>]*>.*?</p:pic>"#,
            options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = slideXML as NSString
        return regex.matches(in: slideXML,
                             range: NSRange(location: 0, length: ns.length))
            .compactMap { match in
                guard let range = Range(match.range, in: slideXML) else { return nil }
                let pic = String(slideXML[range])
                guard let blip = firstMatch(#"<a:blip\b([^>]*)/?>"#, in: pic),
                      let rel = attribute("r:embed", in: blip) else { return nil }
                let cNvPr = firstMatch(#"<p:cNvPr\b([^>]*)/?>"#, in: pic) ?? ""
                return (rel,
                        attribute("name", in: cNvPr) ?? "",
                        attribute("descr", in: cNvPr) ?? "")
            }
    }

    static func images(slideXML: String, relsXML: String) -> [SlideImage] {
        let relations = imageRelationships(relsXML)
        return pictures(inSlideXML: slideXML).enumerated().compactMap { index, picture in
            guard let media = relations[picture.relID] else { return nil }
            let crop = PPTXCropCore.read(slideXML: slideXML, pictureIndex: index)
            return SlideImage(relationshipID: picture.relID, mediaPath: media,
                              name: picture.name, altText: picture.alt,
                              crop: (crop?.isZero ?? true) ? nil : crop)
        }
    }

    /// `../media/image1.png` → `ppt/media/image1.png`。
    static func normalizedMediaPath(_ target: String) -> String {
        let decoded = unescape(target)
        if decoded.hasPrefix("../") {
            return "ppt/" + decoded.dropFirst(3)
        }
        if decoded.hasPrefix("media/") {
            return "ppt/" + decoded
        }
        return decoded
    }

    /// 新增图片时选未占用的 `imageN.ext`（返回包内路径）。
    static func nextMediaPath(existing: Set<String>, fileExtension: String) -> String {
        let ext = fileExtension.lowercased() == "jpg" ? "jpeg"
            : (fileExtension.lowercased() == "jpeg" ? "jpeg" : "png")
        var index = 1
        while existing.contains("ppt/media/image\(index).\(ext)") { index += 1 }
        return "ppt/media/image\(index).\(ext)"
    }

    static func contentType(forExtension ext: String) -> String {
        ext.lowercased() == "jpeg" || ext.lowercased() == "jpg"
            ? "image/jpeg" : "image/png"
    }

    // MARK: - 插入单图页（v0.9.15 ⑦-2）

    /// 下一个未占用的 `ppt/slides/slideN.xml`。
    static func nextSlidePath(existing: Set<String>) -> String {
        var index = 1
        while existing.contains("ppt/slides/slide\(index).xml") { index += 1 }
        return "ppt/slides/slide\(index).xml"
    }

    /// presentation.xml.rels 里下一个未占用的 rId（数字后缀）。
    static func nextRelationshipID(presentationRelsXML: String) -> String {
        var maxIndex = 0
        if let regex = try? NSRegularExpression(pattern: #"Id="rId(\d+)""#) {
            let ns = presentationRelsXML as NSString
            for match in regex.matches(in: presentationRelsXML,
                                       range: NSRange(location: 0, length: ns.length)) {
                if let range = Range(match.range(at: 1), in: presentationRelsXML),
                   let value = Int(presentationRelsXML[range]) {
                    maxIndex = max(maxIndex, value)
                }
            }
        }
        return "rId\(maxIndex + 1)"
    }

    /// 下一个 `<p:sldId id>`：OOXML 约定从 256 起，取现有最大值 +1。
    static func nextSlideID(presentationXML: String) -> Int {
        var maxID = 255
        if let regex = try? NSRegularExpression(
            pattern: #"<p:sldId\b[^>]*\bid="(\d+)""#) {
            let ns = presentationXML as NSString
            for match in regex.matches(in: presentationXML,
                                       range: NSRange(location: 0, length: ns.length)) {
                if let range = Range(match.range(at: 1), in: presentationXML),
                   let value = Int(presentationXML[range]) {
                    maxID = max(maxID, value)
                }
            }
        }
        return maxID + 1
    }

    /// 画布尺寸（EMU）；读不到时回退 16:9（12192000×6858000）。
    static func slideSize(presentationXML: String) -> (width: Int, height: Int) {
        if let attrs = firstMatch(#"<p:sldSz\b([^>]*)/?>"#, in: presentationXML),
           let width = attribute("cx", in: attrs).flatMap(Int.init),
           let height = attribute("cy", in: attrs).flatMap(Int.init),
           width > 0, height > 0 {
            return (width, height)
        }
        return (12_192_000, 6_858_000)
    }

    /// 把新 slide 关系追加进 presentation.xml.rels。
    static func appendingSlideRelationship(_ relsXML: String,
                                           relationshipID: String,
                                           slidePath: String) -> String {
        let target = slidePath.hasPrefix("ppt/")
            ? String(slidePath.dropFirst(4)) : slidePath
        let entry = "<Relationship Id=\"\(relationshipID)\" "
            + "Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" "
            + "Target=\"\(escapeAttribute(target))\"/>"
        return inserting(entry, before: "</Relationships>", in: relsXML)
    }

    /// 把 `<p:sldId>` 追加到 `p:sldIdLst`（缺失时在 sldSz 前补一个列表）。
    static func appendingSlideID(_ presentationXML: String,
                                 slideID: Int,
                                 relationshipID: String) -> String {
        let entry = "<p:sldId id=\"\(slideID)\" r:id=\"\(relationshipID)\"/>"
        if presentationXML.contains("<p:sldIdLst/>") {
            return presentationXML.replacingOccurrences(
                of: "<p:sldIdLst/>", with: "<p:sldIdLst>\(entry)</p:sldIdLst>")
        }
        if presentationXML.contains("</p:sldIdLst>") {
            return inserting(entry, before: "</p:sldIdLst>", in: presentationXML)
        }
        let list = "<p:sldIdLst>\(entry)</p:sldIdLst>"
        if let range = presentationXML.range(of: "<p:sldSz") {
            var copy = presentationXML
            copy.insert(contentsOf: list, at: range.lowerBound)
            return copy
        }
        return inserting(list, before: "</p:presentation>", in: presentationXML)
    }

    /// `[Content_Types].xml` 增加 slide override 与图片 Default（均已存在则原样返回）。
    static func addingSlideContentType(_ xml: String,
                                       slidePath: String,
                                       mediaExtension: String) -> String {
        var out = xml
        let partName = "/" + slidePath
        if !out.contains("PartName=\"\(partName)\"") {
            let override = "<Override PartName=\"\(partName)\" "
                + "ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
            out = inserting(override, before: "</Types>", in: out)
        }
        let ext = mediaExtension.lowercased() == "jpeg" || mediaExtension.lowercased() == "jpg"
            ? "jpeg" : "png"
        let hasDefault = (try? NSRegularExpression(
            pattern: #"<Default\b[^>]*Extension="\#(ext)""#,
            options: [.caseInsensitive]))?.firstMatch(
                in: out, range: NSRange(location: 0, length: (out as NSString).length)) != nil
        if !hasDefault {
            let entry = "<Default Extension=\"\(ext)\" ContentType=\"\(contentType(forExtension: ext))\"/>"
            out = inserting(entry, before: "</Types>", in: out)
        }
        return out
    }

    /// 新单图页 XML：图片按画布比例居中、留边，rId2 指向图片。
    static func imageSlideXML(relationshipID: String,
                              imageName: String,
                              imageWidth: Int,
                              imageHeight: Int,
                              canvasWidth: Int,
                              canvasHeight: Int) -> String {
        let frame = imageFrame(width: imageWidth, height: imageHeight,
                               canvasWidth: canvasWidth, canvasHeight: canvasHeight)
        let name = escapeAttribute(imageName.isEmpty ? "Picture" : imageName)
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
        <p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\
        <p:pic><p:nvPicPr><p:cNvPr id="2" name="\(name)" descr="\(name)"/><p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr>\
        <p:blipFill><a:blip r:embed="\(relationshipID)"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>\
        <p:spPr><a:xfrm><a:off x="\(frame.x)" y="\(frame.y)"/><a:ext cx="\(frame.cx)" cy="\(frame.cy)"/></a:xfrm>\
        <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>\
        </p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
        """
    }

    /// 新 slide 的关系：rId1 复用现有 layout，rId2 指向新媒资。
    static func imageSlideRelsXML(layoutPath: String, mediaPath: String) -> String {
        let layout = layoutPath.hasPrefix("ppt/")
            ? "../" + layoutPath.dropFirst(4) : layoutPath
        let media = mediaPath.hasPrefix("ppt/")
            ? "../" + mediaPath.dropFirst(4) : mediaPath
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="\(escapeAttribute(layout))"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="\(escapeAttribute(media))"/>\
        </Relationships>
        """
    }

    static func imageFrame(width: Int, height: Int,
                           canvasWidth: Int, canvasHeight: Int)
        -> (x: Int, y: Int, cx: Int, cy: Int) {
        let marginX = max(1, canvasWidth / 20)
        let marginY = max(1, canvasHeight / 20)
        let maxW = max(1, canvasWidth - marginX * 2)
        let maxH = max(1, canvasHeight - marginY * 2)
        guard width > 0, height > 0 else {
            return (marginX, marginY, maxW, maxH)
        }
        let scale = min(Double(maxW) / Double(width), Double(maxH) / Double(height))
        let cx = max(1, Int(Double(width) * scale))
        let cy = max(1, Int(Double(height) * scale))
        return ((canvasWidth - cx) / 2, (canvasHeight - cy) / 2, cx, cy)
    }

    // MARK: - 小工具

    private static func inserting(_ entry: String, before marker: String,
                                  in xml: String) -> String {
        guard let range = xml.range(of: marker) else { return xml }
        var copy = xml
        copy.insert(contentsOf: entry, at: range.lowerBound)
        return copy
    }

    private static func escapeAttribute(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text, range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func attribute(_ name: String, in attrs: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: name + #"\s*=\s*"([^"]*)""#) else { return nil }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(
            in: attrs, range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range(at: 1), in: attrs) else { return nil }
        return unescape(String(attrs[range]))
    }

    private static func unescape(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}
