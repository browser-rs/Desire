import Foundation

/// PPTX 既有图片替换 + 主题色的纯逻辑（v0.9.18 ⑦-1，Foundation-only）。
///
/// 只改媒体字节 / rel Target / Content-Types；slide XML（`<p:pic>` 的 xfrm、
/// crop、圆角）逐字节保留。同扩展名直接覆盖原 media；不同扩展名新增
/// `imageN.ext` 并改 rel。
nonisolated enum PPTXImageReplaceCore {
    struct Plan: Equatable, Sendable {
        var slidePath: String
        var relsPath: String
        var relationshipID: String
        var oldMediaPath: String
        var newMediaPath: String
        var newExtension: String
        var overwrite: Bool
    }

    struct ThemeColor: Codable, Equatable, Sendable {
        var name: String
        var hex: String
    }

    /// 选第 `pictureIndex` 个 `<p:pic>`（0-based）或按名称。
    /// `sharedMediaPaths`：被多个 slide 引用的 media（v0.9.19 F17）——这些路径
    /// 即使扩展名相同也**不覆盖**，改为新增 media 并只改本页 rel；否则换一页的
    /// 图会改到所有共用页（PowerPoint 复制的同一张图只存一份）。
    static func plan(slideIndex: Int, pictureIndex: Int, pictureName: String?,
                     imageExtension: String, slideXML: String, relsXML: String,
                     existingPaths: Set<String>,
                     sharedMediaPaths: Set<String> = []) -> Plan? {
        guard slideIndex >= 1 else { return nil }
        let images = PPTXImageCore.images(slideXML: slideXML, relsXML: relsXML)
        let picture: PPTXImageCore.SlideImage?
        if let pictureName, !pictureName.isEmpty {
            picture = images.first { $0.name == pictureName }
        } else {
            picture = images.indices.contains(pictureIndex) ? images[pictureIndex] : nil
        }
        guard let picture else { return nil }
        let ext = normalizedExtension(imageExtension)
        guard ext == "png" || ext == "jpeg" else { return nil }
        let oldExt = normalizedExtension(
            (picture.mediaPath as NSString).pathExtension)
        let overwrite = oldExt == ext && !sharedMediaPaths.contains(picture.mediaPath)
        let media = overwrite
            ? picture.mediaPath
            : PPTXImageCore.nextMediaPath(existing: existingPaths, fileExtension: ext)
        return Plan(slidePath: "ppt/slides/slide\(slideIndex).xml",
                    relsPath: "ppt/slides/_rels/slide\(slideIndex).xml.rels",
                    relationshipID: picture.relationshipID,
                    oldMediaPath: picture.mediaPath,
                    newMediaPath: media,
                    newExtension: ext,
                    overwrite: overwrite)
    }

    /// 把指定 Relationship 的 Target 换成新相对路径（`../media/imageN.ext`）。
    static func replacingTarget(_ relsXML: String, relationshipID: String,
                                mediaPath: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"<Relationship\b[^>]*/?>"#) else { return relsXML }
        let ns = relsXML as NSString
        var result = relsXML
        let matches = regex.matches(in: relsXML,
                                    range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let tag = ns.substring(with: match.range)
            guard tag.contains("Id=\"\(relationshipID)\"") else { continue }
            let updated = replaceAttribute("Target", in: tag, value: relativeMedia(mediaPath))
            result = (result as NSString).replacingCharacters(in: match.range, with: updated)
            break
        }
        return result
    }

    /// 媒体扩展名缺 Content-Types 时补一条 `<Default>`（已有则原样返回）。
    static func addingMediaContentType(_ contentTypesXML: String,
                                       extension ext: String) -> String {
        let normalized = normalizedExtension(ext)
        let lower = contentTypesXML.lowercased()
        if lower.contains("extension=\"\(normalized)\"") { return contentTypesXML }
        let type = PPTXImageCore.contentType(forExtension: normalized)
        let entry = "<Default Extension=\"\(escape(normalized))\" ContentType=\"\(type)\"/>"
        return inserting(entry, before: "</Types>", in: contentTypesXML)
    }

    // MARK: - 主题色

    /// `ppt/theme/theme1.xml` 的 clrScheme：dk1/lt1/dk2/lt2/accent1-6。
    static func themeColors(themeXML: String) -> [ThemeColor] {
        let order = ["dk1", "lt1", "dk2", "lt2",
                     "accent1", "accent2", "accent3", "accent4",
                     "accent5", "accent6", "hlink", "folHlink"]
        var out: [ThemeColor] = []
        for name in order {
            guard let block = firstMatch(
                #"<a:\#(name)>([\s\S]*?)</a:\#(name)>"#, in: themeXML) else { continue }
            guard let hex = firstMatch(#"srgbClr\b[^>]*val="([0-9A-Fa-f]{6})""#, in: block)
                ?? firstMatch(#"sysClr\b[^>]*lastClr="([0-9A-Fa-f]{6})""#, in: block)
            else { continue }
            out.append(ThemeColor(name: name, hex: hex.uppercased()))
        }
        return out
    }

    // MARK: - 内部

    private static func normalizedExtension(_ raw: String) -> String {
        let ext = raw.lowercased()
        return ext == "jpg" ? "jpeg" : ext
    }

    private static func relativeMedia(_ path: String) -> String {
        path.hasPrefix("ppt/") ? "../" + String(path.dropFirst(4)) : path
    }

    private static func replaceAttribute(_ name: String, in tag: String,
                                         value: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"\#(name)="[^"]*""#) else { return tag }
        let ns = tag as NSString
        let range = NSRange(location: 0, length: ns.length)
        return regex.stringByReplacingMatches(
            in: tag, range: range,
            withTemplate: "\(name)=\"\(escape(value))\"")
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func inserting(_ entry: String, before marker: String,
                                  in text: String) -> String {
        guard let range = text.range(of: marker) else { return text }
        return text.replacingCharacters(in: range, with: entry + marker)
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
