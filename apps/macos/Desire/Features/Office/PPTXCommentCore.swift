import Foundation

/// PPTX legacy 批注纯逻辑（v0.9.27 ⑦-1，Foundation-only，进 harness）：
/// `p:cmLst` / `ppt/commentAuthors.xml` 解析与生成、作者表/评论部件/rels/
/// Content_Types 的最小补丁、现代 threaded comments 识别。
nonisolated enum PPTXCommentCore {
    struct Comment: Equatable, Codable, Sendable {
        /// 幻灯片内批注序号（对应 `p:cm/@idx`）。
        var id: Int
        var authorId: Int
        var author: String
        var text: String
        var date: String?
        var slideIndex: Int
    }

    static let defaultAuthor = "Desire User"
    static let maxTextLength = 2000
    static let maxAuthorLength = 80
    static let authorsPartPath = "ppt/commentAuthors.xml"

    enum Failure: Error, Equatable, LocalizedError {
        case invalidText
        case invalidAuthor
        case noSuchComment

        var errorDescription: String? {
            switch self {
            case .invalidText: "Comment text must be 1–2000 characters"
            case .invalidAuthor: "Author name must be at most 80 characters"
            case .noSuchComment: "No such comment on that slide"
            }
        }
    }

    // MARK: - XML 基础

    static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    static func unescapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func matches(_ text: String, pattern: String,
                                options: NSRegularExpression.Options = []) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func capture(_ text: String, match: NSTextCheckingResult, _ group: Int) -> String? {
        guard match.numberOfRanges > group,
              let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    private static func attribute(_ tag: String, _ name: String) -> String? {
        guard let match = matches(tag, pattern: "\\b\(name)=\"([^\"]*)\"").first,
              let raw = capture(tag, match: match, 1) else { return nil }
        return unescapeXML(raw)
    }

    // MARK: - 作者 / 批注解析

    /// `ppt/commentAuthors.xml` → id → 作者名。
    static func parseAuthors(_ xml: String) -> [Int: String] {
        var out: [Int: String] = [:]
        for match in matches(xml, pattern: "<p:cmAuthor\\b[^>]*>") {
            guard let tag = capture(xml, match: match, 0),
                  let rawID = attribute(tag, "id"), let id = Int(rawID),
                  let name = attribute(tag, "name") else { continue }
            out[id] = name
        }
        return out
    }

    /// 幻灯片批注部件 XML → 批注列表 + 下一个可用 idx（从 1 起）。
    static func parseComments(_ xml: String, slideIndex: Int,
                              authors: [Int: String] = [:]) -> (comments: [Comment], nextIdx: Int) {
        var comments: [Comment] = []
        let pattern = "<p:cm\\b([^>]*?)(?:/>|>(.*?)</p:cm>)"
        for match in matches(xml, pattern: pattern, options: [.dotMatchesLineSeparators]) {
            guard let attrs = capture(xml, match: match, 1) else { continue }
            let body = capture(xml, match: match, 2) ?? ""
            let authorId = Int(attribute(attrs, "authorId") ?? "") ?? 0
            let idx = Int(attribute(attrs, "idx") ?? "") ?? (comments.count + 1)
            var text = ""
            if let textMatch = matches(body, pattern: "<p:text\\b[^>]*>(.*?)</p:text>",
                                       options: [.dotMatchesLineSeparators]).first,
               let raw = capture(body, match: textMatch, 1) {
                text = unescapeXML(raw)
            }
            comments.append(Comment(id: idx, authorId: authorId,
                                    author: authors[authorId] ?? "",
                                    text: text,
                                    date: attribute(attrs, "dt"),
                                    slideIndex: slideIndex))
        }
        let maxIdx = comments.map(\.id).max() ?? 0
        return (comments, maxIdx + 1)
    }

    static func commentXML(id: Int, authorId: Int, idx: Int, date: String?, text: String) -> String {
        let stamp = date ?? ISO8601DateFormatter().string(from: Date())
        let effectiveIdx = idx > 0 ? idx : id
        return "<p:cm authorId=\"\(authorId)\" dt=\"\(escapeXML(stamp))\" idx=\"\(effectiveIdx)\">"
            + "<p:pos x=\"10\" y=\"10\"/>"
            + "<p:text>\(escapeXML(text))</p:text>"
            + "</p:cm>"
    }

    static func commentPartXML(comment: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:cmLst xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\(comment)</p:cmLst>
        """
    }

    static func appendComment(to xml: String?, comment: String) -> String {
        guard var existing = xml, existing.contains("</p:cmLst>") else {
            return commentPartXML(comment: comment)
        }
        if let range = existing.range(of: "</p:cmLst>", options: .backwards) {
            existing.insert(contentsOf: comment, at: range.lowerBound)
        } else {
            return commentPartXML(comment: comment)
        }
        return existing
    }

    static func deleteComment(xml: String, idx: Int) -> String? {
        let pattern = "<p:cm\\b(?=[^>]*\\bidx=\"\(idx)\")[^>]*(?:/>|>.*?</p:cm>)"
        guard let match = matches(xml, pattern: pattern, options: [.dotMatchesLineSeparators]).first,
              let range = Range(match.range, in: xml) else { return nil }
        var updated = xml
        updated.removeSubrange(range)
        return updated
    }

    // MARK: - 作者表

    static func normalizedAuthor(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultAuthor : trimmed
    }

    static func validate(text: String, author: String?) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.count > maxTextLength { return Failure.invalidText.errorDescription }
        let rawAuthor = (author ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawAuthor.count > maxAuthorLength { return Failure.invalidAuthor.errorDescription }
        return nil
    }

    /// 增补/复用作者。返回完整 authors.xml、作者 id 与该 XML 是否有变化。
    static func authorsXML(existing: String?, name: String) -> (xml: String, authorID: Int, changed: Bool) {
        let author = normalizedAuthor(name)
        let existingXML = existing ?? ""
        let existingAuthors = parseAuthors(existingXML)
        if let match = existingAuthors.first(where: { $0.value.caseInsensitiveCompare(author) == .orderedSame }) {
            let root = existingXML.isEmpty ? emptyAuthorsXML() : existingXML
            return (root, match.key, existingXML.isEmpty)
        }
        let nextID = (existingAuthors.keys.max() ?? -1) + 1
        let initials = author.split(separator: " ").prefix(2)
            .map { String($0.prefix(1)).uppercased() }.joined()
        let element = "<p:cmAuthor id=\"\(nextID)\" name=\"\(escapeXML(author))\" "
            + "initials=\"\(escapeXML(initials))\" lastIdx=\"0\" clrIdx=\"\(nextID % 6)\"/>"
        if !existingXML.isEmpty,
           let range = existingXML.range(of: "</p:cmAuthors>", options: .backwards) {
            var updated = existingXML
            updated.insert(contentsOf: element, at: range.lowerBound)
            return (updated, nextID, true)
        }
        var body = ""
        for (id, value) in existingAuthors.sorted(by: { $0.key < $1.key }) {
            body += "<p:cmAuthor id=\"\(id)\" name=\"\(escapeXML(value))\" initials=\"\" lastIdx=\"0\" clrIdx=\"\(id % 6)\"/>"
        }
        body += element
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<p:cmAuthors xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" "
            + "xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\">"
            + body + "</p:cmAuthors>"
        return (xml, nextID, true)
    }

    private static func emptyAuthorsXML() -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<p:cmAuthors xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" "
            + "xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\"></p:cmAuthors>"
    }

    // MARK: - 部件路径 / rels / Content_Types

    static func commentPartNumber(_ path: String) -> Int? {
        let lower = path.lowercased()
        guard lower.contains("ppt/comments/comment"),
              let tail = lower.components(separatedBy: "ppt/comments/comment").last else { return nil }
        let digits = String(tail.prefix(while: { $0.isNumber }))
        return digits.isEmpty ? nil : Int(digits)
    }

    /// 新批注部件路径（现有最大编号 + 1）。
    static func commentPartPath(slideIndex: Int, existing: [String]) -> String {
        let maxNumber = existing.compactMap(commentPartNumber).max() ?? 0
        return "ppt/comments/comment\(maxNumber + 1).xml"
    }

    static func isModernCommentPart(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.contains("moderncomment") && lower.hasSuffix(".xml")
    }

    static func hasModernCommentXML(_ xml: String) -> Bool {
        xml.contains("p188:cm") || xml.lowercased().contains("moderncomment")
    }

    /// slide XML 或 slide rels 是否声明现代 threaded 批注。
    static func hasModernComments(slideXML: String, relsXML: String?) -> Bool {
        if slideXML.contains("p188:cm") { return true }
        guard let relsXML else { return false }
        if relsXML.lowercased().contains("moderncomment") { return true }
        if let target = commentsTarget(inRelsXML: relsXML),
           isModernCommentPart(target) { return true }
        return false
    }

    /// slide rels 里的批注关系 Target（legacy 或 modern）。
    static func commentsTarget(inRelsXML xml: String) -> String? {
        for match in matches(xml, pattern: "<Relationship\\b[^>]*>") {
            guard let tag = capture(xml, match: match, 0) else { continue }
            let type = (attribute(tag, "Type") ?? "").lowercased()
            let target = attribute(tag, "Target") ?? ""
            let targetLower = target.lowercased()
            if type.contains("/comments") || type.hasSuffix("comments")
                || targetLower.contains("comments/comment") || targetLower.contains("moderncomment") {
                return target
            }
        }
        return nil
    }

    /// 给 slide rels 加/找批注关系；Target 相对 `ppt/slides` 用 `../comments/...`。
    static func relsPatch(relsXML: String, commentPart: String)
        -> (xml: String, relID: String, added: Bool) {
        if let existingTarget = commentsTarget(inRelsXML: relsXML) {
            for match in matches(relsXML, pattern: "<Relationship\\b[^>]*>") {
                guard let tag = capture(relsXML, match: match, 0),
                      let target = attribute(tag, "Target"),
                      target == existingTarget,
                      let id = attribute(tag, "Id") else { continue }
                return (relsXML, id, false)
            }
        }
        var maxNumber = 0
        for match in matches(relsXML, pattern: "<Relationship\\b[^>]*>") {
            guard let tag = capture(relsXML, match: match, 0),
                  let id = attribute(tag, "Id"), id.hasPrefix("rId"),
                  let n = Int(id.dropFirst(3)) else { continue }
            maxNumber = max(maxNumber, n)
        }
        let relID = "rId\(maxNumber + 1)"
        let file = commentPart.components(separatedBy: "/").last ?? commentPart
        let target = "../comments/\(file)"
        let element = "<Relationship Id=\"\(relID)\" "
            + "Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" "
            + "Target=\"\(target)\"/>"
        var output = relsXML
        if output.isEmpty || !output.contains("</Relationships>") {
            output = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
                + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
                + element + "</Relationships>"
            return (output, relID, true)
        }
        if let range = output.range(of: "</Relationships>", options: .backwards) {
            output.insert(contentsOf: element, at: range.lowerBound)
        }
        return (output, relID, true)
    }

    static func contentType(forPart path: String) -> String? {
        let lower = path.lowercased()
        if lower.hasSuffix("commentauthors.xml") {
            return "application/vnd.openxmlformats-officedocument.presentationml.commentAuthors+xml"
        }
        if lower.contains("ppt/comments/comment") && lower.hasSuffix(".xml") {
            return "application/vnd.openxmlformats-officedocument.presentationml.comments+xml"
        }
        return nil
    }

    /// 给 `[Content_Types].xml` 补缺失的 Override；已存在则保持原样。
    static func contentTypesPatch(xml: String, partPaths: [String]) -> String {
        var output = xml
        for path in partPaths {
            guard let type = contentType(forPart: path) else { continue }
            let partName = "/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if output.contains("PartName=\"\(partName)\"") { continue }
            let element = "<Override PartName=\"\(partName)\" ContentType=\"\(type)\"/>"
            if let range = output.range(of: "</Types>", options: .backwards) {
                output.insert(contentsOf: element, at: range.lowerBound)
            }
        }
        return output
    }
}
