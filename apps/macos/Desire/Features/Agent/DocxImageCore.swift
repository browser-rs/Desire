import Foundation

/// DOCX 内嵌图片（v0.9.19 ⑦-2，纯逻辑进 harness）：
/// `<w:drawing>` → `a:blip r:embed` → 文档 rels → `word/media/*`；
/// 占位符替换（查看器把图片位置换成文本再走 textutil）；替换计划
/// （同扩展名原地覆盖、异扩展名新增 media + rel + Content-Type）。
///
/// 只认内嵌（`wp:inline`）图片的**显示**；浮动图片（`wp:anchor`）能列出/替换，
/// 但查看器不显示（textutil 本来就丢它们）。
nonisolated enum DocxImageCore {
    struct Image: Equatable, Sendable {
        var relationshipID: String
        var mediaPath: String
        var name: String
        var altText: String?
        var widthEMU: Int
        var heightEMU: Int
        var isInline: Bool

        var pixelWidth: Int { max(1, widthEMU / 9_525) }
        var pixelHeight: Int { max(1, heightEMU / 9_525) }
    }

    struct Plan: Equatable, Sendable {
        var image: Image
        var newMediaPath: String
        var overwrite: Bool
        var newExtension: String
        var updatedRelsXML: String
        /// nil = 不需要改 `[Content_Types].xml`。
        var updatedContentTypesXML: String?
    }

    /// 图片关系：rId → 包内路径（`media/x.png` → `word/media/x.png`）。
    static func imageRelationships(_ relsXML: String) -> [String: String] {
        var out: [String: String] = [:]
        for attrs in attributesBlocks(pattern: #"<Relationship\b([^>]*)/?>"#, in: relsXML) {
            guard let id = attribute("Id", attrs),
                  let target = attribute("Target", attrs),
                  let type = attribute("Type", attrs),
                  type.hasSuffix("/image") else { continue }
            out[id] = normalizedMediaPath(target)
        }
        return out
    }

    /// `media/image1.png` / `../media/image1.png` / `word/media/image1.png`
    /// → `word/media/image1.png`。
    static func normalizedMediaPath(_ target: String) -> String {
        var path = target.replacingOccurrences(of: "&amp;", with: "&")
        while path.hasPrefix("../") { path.removeFirst(3) }
        while path.hasPrefix("/") { path.removeFirst() }
        if path.hasPrefix("media/") { return "word/" + path }
        if path.hasPrefix("word/") { return path }
        return "word/media/" + (path as NSString).lastPathComponent
    }

    /// 文档顺序的图片清单。
    static func images(documentXML: String, relsXML: String) -> [Image] {
        let relations = imageRelationships(relsXML)
        var out: [Image] = []
        for block in drawingBlocks(documentXML) {
            let inline = block.contains("<wp:inline")
            guard let rel = firstMatch(#"<a:blip\b[^>]*\br:embed="([^"]+)""#, in: block),
                  let media = relations[rel] else { continue }
            let name = firstMatch(#"<wp:docPr\b[^>]*\bname="([^"]*)""#, in: block) ?? ""
            let alt = firstMatch(#"<wp:docPr\b[^>]*\bdescr="([^"]*)""#, in: block)
            var width = 0
            var height = 0
            if let extent = firstMatch(#"<wp:extent\b([^>]*)/?>"#, in: block) {
                width = Int(attribute("cx", extent) ?? "") ?? 0
                height = Int(attribute("cy", extent) ?? "") ?? 0
            }
            out.append(Image(relationshipID: rel, mediaPath: media, name: name,
                             altText: alt, widthEMU: width, heightEMU: height,
                             isInline: inline))
        }
        return out
    }

    /// 内嵌图片（查看器能显示的那些），顺序 = 文档顺序。
    static func inlineImages(_ images: [Image]) -> [Image] {
        images.filter(\.isInline)
    }

    /// 把每个内嵌 `<w:drawing>` 换成文本占位符 `__DESIRE_IMG_n__`
    /// （n = `inlineImages(images)` 的下标）；浮动图片原样保留（textutil 丢它）。
    static func replacingInlineDrawingsWithPlaceholders(documentXML: String,
                                                        images: [Image]) -> String {
        _ = images
        let ns = documentXML as NSString
        guard let regex = try? NSRegularExpression(pattern: #"<w:drawing\b.*?</w:drawing>"#,
                                                   options: [.dotMatchesLineSeparators]) else {
            return documentXML
        }
        var result = ""
        var last = 0
        var inlineIndex = 0
        for match in regex.matches(in: documentXML,
                                   range: NSRange(location: 0, length: ns.length)) {
            let block = ns.substring(with: match.range)
            result += ns.substring(with: NSRange(location: last,
                                                 length: match.range.location - last))
            if block.contains("<wp:inline") {
                result += "<w:t>__DESIRE_IMG_\(inlineIndex)__</w:t>"
                inlineIndex += 1
            } else {
                result += block
            }
            last = match.range.location + match.range.length
        }
        result += ns.substring(from: last)
        return result
    }

    /// HTML 后处理：占位符 → `<img>`（src 由调用方按内嵌顺序给）。
    static func htmlReplacingPlaceholders(_ html: String, sources: [String]) -> String {
        var out = html
        for (index, source) in sources.enumerated() {
            let escaped = SpreadsheetXLSXWriter.escapeXML(source)
            let tag = "<a href=\"\(escaped)\"><img src=\"\(escaped)\""
                + " alt=\"Image \(index + 1)\" style=\"max-width:100%;height:auto\"/></a>"
            out = out.replacingOccurrences(of: "__DESIRE_IMG_\(index)__", with: tag)
        }
        return out
    }

    /// 替换计划：imageIndex 1-based（文档顺序，含浮动图）。
    static func replacementPlan(documentXML: String, relsXML: String,
                                contentTypesXML: String, imageIndex: Int,
                                newExtension rawExtension: String,
                                existingPaths: Set<String>) -> Plan? {
        let list = images(documentXML: documentXML, relsXML: relsXML)
        guard list.indices.contains(imageIndex - 1) else { return nil }
        let image = list[imageIndex - 1]
        guard let ext = normalizedImageExtension(rawExtension),
              let contentType = contentType(forExtension: ext) else { return nil }
        let oldExtension = (image.mediaPath as NSString).pathExtension.lowercased()
        if oldExtension == ext || (ext == "jpeg" && oldExtension == "jpg") {
            return Plan(image: image, newMediaPath: image.mediaPath, overwrite: true,
                        newExtension: ext, updatedRelsXML: relsXML,
                        updatedContentTypesXML: nil)
        }
        let newPath = nextMediaPath(existing: existingPaths, fileExtension: ext)
        let target = String(newPath.dropFirst("word/".count))
        guard let updatedRels = replacingTarget(relsXML,
                                                relationshipID: image.relationshipID,
                                                target: target),
              let updatedTypes = addingContentType(contentTypesXML, extension: ext,
                                                   contentType: contentType) else {
            return nil
        }
        return Plan(image: image, newMediaPath: newPath, overwrite: false,
                    newExtension: ext, updatedRelsXML: updatedRels,
                    updatedContentTypesXML: updatedTypes)
    }

    static func normalizedImageExtension(_ raw: String) -> String? {
        switch raw.lowercased() {
        case "png": return "png"
        case "jpg", "jpeg": return "jpeg"
        case "gif": return "gif"
        default: return nil
        }
    }

    static func contentType(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        default: return nil
        }
    }

    static func nextMediaPath(existing: Set<String>, fileExtension ext: String) -> String {
        var index = 1
        while existing.contains("word/media/image\(index).\(ext)") { index += 1 }
        return "word/media/image\(index).\(ext)"
    }

    private static func replacingTarget(_ relsXML: String, relationshipID: String,
                                        target: String) -> String? {
        guard let regex = pattern(#"<Relationship\b[^>]*?/>"#) else { return nil }
        let ns = relsXML as NSString
        for match in regex.matches(in: relsXML,
                                   range: NSRange(location: 0, length: ns.length)).reversed() {
            let tag = ns.substring(with: match.range)
            guard attribute("Id", tag) == relationshipID else { continue }
            let updated = tag.replacingOccurrences(
                of: #"\bTarget="[^"]*""#,
                with: "Target=\"\(SpreadsheetXLSXWriter.escapeXML(target))\"",
                options: .regularExpression)
            return ns.replacingCharacters(in: match.range, with: updated)
        }
        return nil
    }

    private static func addingContentType(_ contentTypesXML: String, extension ext: String,
                                          contentType: String) -> String? {
        if contentTypesXML.contains("Extension=\"\(ext)\"") {
            return contentTypesXML
        }
        guard let closing = contentTypesXML.range(of: "</Types>") else { return nil }
        let entry = "<Default Extension=\"\(ext)\" ContentType=\"\(contentType)\"/>"
        return contentTypesXML.replacingCharacters(in: closing.lowerBound..<closing.lowerBound,
                                                   with: entry)
    }

    // MARK: - XML 小工具

    private static func drawingBlocks(_ xml: String) -> [String] {
        guard let regex = pattern(#"<w:drawing\b.*?</w:drawing>"#) else { return [] }
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range)
        }
    }

    private static func firstMatch(_ patternString: String, in text: String) -> String? {
        guard let regex = pattern(patternString) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text,
                                           range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func attributesBlocks(pattern patternString: String, in text: String) -> [String] {
        guard let regex = pattern(patternString) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private static func attribute(_ name: String, _ attrs: String) -> String? {
        firstMatch("\\b" + NSRegularExpression.escapedPattern(for: name) + "=\"([^\"]*)\"",
                   in: attrs)
    }

    private static func pattern(_ source: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: source, options: [.dotMatchesLineSeparators])
    }
}
