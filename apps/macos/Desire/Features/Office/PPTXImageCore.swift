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
        return pictures(inSlideXML: slideXML).compactMap { picture in
            guard let media = relations[picture.relID] else { return nil }
            return SlideImage(relationshipID: picture.relID, mediaPath: media,
                              name: picture.name, altText: picture.alt)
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
