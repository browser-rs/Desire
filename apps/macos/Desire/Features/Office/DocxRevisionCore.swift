import Foundation

/// DOCX 修订/批注的纯逻辑（v0.9.13 ⑦-1，Foundation-only）。
///
/// 只处理**单段落、非嵌套**的 `w:ins`/`w:del`；嵌套/表格/域/控件一律拒绝。
/// 批注 v1 只读：解析 `comments.xml` 与正文锚点，不新增/删除。
nonisolated struct DocxRevision: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case insertion
        case deletion
    }

    var id: String
    var kind: Kind
    var author: String
    var date: String
    var text: String
    var paragraphIndex: Int
    var isSimple: Bool
}

nonisolated struct DocxComment: Identifiable, Equatable, Sendable {
    var id: String
    var author: String
    var date: String
    var text: String
    var paragraphIndex: Int?
}

nonisolated enum DocxRevisionCore {
    struct ApplyResult: Equatable, Sendable {
        var xml: String
        var applied: Int
        var skipped: Int
    }

    static func parseRevisions(_ documentXML: String) -> [DocxRevision] {
        let paragraphs = matches(pattern: "<w:p\\b[^>]*>.*?</w:p>",
                                 in: documentXML,
                                 options: [.dotMatchesLineSeparators])
        var result: [DocxRevision] = []
        for (index, paragraph) in paragraphs.enumerated() {
            let xml = paragraph.full
            for kind in [DocxRevision.Kind.insertion, .deletion] {
                let tag = kind == .insertion ? "ins" : "del"
                let pattern = "<w:\(tag)\\b([^>]*)>(.*?)</w:\(tag)>"
                for match in matches(pattern: pattern, in: xml,
                                     options: [.dotMatchesLineSeparators]) {
                    let attrs = match.groups.first ?? ""
                    let body = match.groups.count > 1 ? match.groups[1] : ""
                    let id = attribute("w:id", in: attrs) ?? ""
                    let author = attribute("w:author", in: attrs) ?? ""
                    let date = attribute("w:date", in: attrs) ?? ""
                    let text = plainText(body, deletion: kind == .deletion)
                    let nested = body.contains("<w:ins") || body.contains("<w:del")
                    let simple = !nested && !xml.contains("<w:tbl")
                    result.append(DocxRevision(
                        id: id, kind: kind, author: author, date: date,
                        text: text, paragraphIndex: index, isSimple: simple))
                }
            }
        }
        return result
    }

    static func parseComments(commentsXML: String,
                              documentXML: String) -> [DocxComment] {
        let anchors = commentAnchors(documentXML)
        let comments = matches(pattern: "<w:comment\\b([^>]*)>(.*?)</w:comment>",
                               in: commentsXML,
                               options: [.dotMatchesLineSeparators])
        return comments.map { match in
            let attrs = match.groups.first ?? ""
            let body = match.groups.count > 1 ? match.groups[1] : ""
            let id = attribute("w:id", in: attrs) ?? ""
            return DocxComment(
                id: id,
                author: attribute("w:author", in: attrs) ?? "",
                date: attribute("w:date", in: attrs) ?? "",
                text: plainText(body, deletion: false),
                paragraphIndex: anchors[id])
        }
    }

    static func containsTrackedChanges(_ documentXML: String) -> Bool {
        documentXML.contains("<w:ins ") || documentXML.contains("<w:del ")
    }

    static func containsCommentMarkers(_ documentXML: String) -> Bool {
        documentXML.contains("<w:commentRangeStart") || documentXML.contains("<w:commentReference")
    }

    static func accept(_ documentXML: String,
                       ids: Set<String>? = nil) -> ApplyResult {
        var xml = documentXML
        var applied = 0
        var skipped = 0
        xml = replace(pattern: "<w:del\\b([^>]*)>(.*?)</w:del>",
                      in: xml, options: [.dotMatchesLineSeparators]) { match in
            let id = attribute("w:id", in: match.groups.first ?? "") ?? ""
            guard ids == nil || ids!.contains(id) else {
                skipped += 1
                return match.full
            }
            applied += 1
            return ""
        }
        xml = replace(pattern: "<w:ins\\b([^>]*)>(.*?)</w:ins>",
                      in: xml, options: [.dotMatchesLineSeparators]) { match in
            let id = attribute("w:id", in: match.groups.first ?? "") ?? ""
            guard ids == nil || ids!.contains(id) else {
                skipped += 1
                return match.full
            }
            applied += 1
            return match.groups.count > 1 ? match.groups[1] : ""
        }
        return ApplyResult(xml: xml, applied: applied, skipped: skipped)
    }

    static func reject(_ documentXML: String,
                       ids: Set<String>? = nil) -> ApplyResult {
        var xml = documentXML
        var applied = 0
        var skipped = 0
        xml = replace(pattern: "<w:ins\\b([^>]*)>(.*?)</w:ins>",
                      in: xml, options: [.dotMatchesLineSeparators]) { match in
            let id = attribute("w:id", in: match.groups.first ?? "") ?? ""
            guard ids == nil || ids!.contains(id) else {
                skipped += 1
                return match.full
            }
            applied += 1
            return ""
        }
        xml = replace(pattern: "<w:del\\b([^>]*)>(.*?)</w:del>",
                      in: xml, options: [.dotMatchesLineSeparators]) { match in
            let id = attribute("w:id", in: match.groups.first ?? "") ?? ""
            guard ids == nil || ids!.contains(id) else {
                skipped += 1
                return match.full
            }
            applied += 1
            var body = match.groups.count > 1 ? match.groups[1] : ""
            body = body.replacingOccurrences(of: "<w:delText", with: "<w:t")
            body = body.replacingOccurrences(of: "</w:delText>", with: "</w:t>")
            return body
        }
        return ApplyResult(xml: xml, applied: applied, skipped: skipped)
    }

    // MARK: - 正则/属性工具

    private struct Match {
        var full: String
        var groups: [String]
    }

    private static func commentAnchors(_ documentXML: String) -> [String: Int] {
        let paragraphs = matches(pattern: "<w:p\\b[^>]*>.*?</w:p>",
                                 in: documentXML,
                                 options: [.dotMatchesLineSeparators])
        var anchors: [String: Int] = [:]
        for (index, paragraph) in paragraphs.enumerated() {
            for match in matches(pattern: "<w:commentRangeStart\\b([^>]*)/?>",
                                 in: paragraph.full) {
                if let id = attribute("w:id", in: match.groups.first ?? "") {
                    anchors[id] = index
                }
            }
        }
        return anchors
    }

    private static func plainText(_ xml: String, deletion: Bool) -> String {
        let pattern = deletion
            ? "<w:delText\\b[^>]*>(.*?)</w:delText>"
            : "<w:t\\b[^>]*>(.*?)</w:t>"
        let texts = matches(pattern: pattern, in: xml,
                            options: [.dotMatchesLineSeparators])
            .compactMap { $0.groups.first }
        return decodeEntities(texts.joined())
    }

    private static func attribute(_ name: String, in attrs: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = "\(escaped)\\s*=\\s*\"([^\"]*)\""
        guard let match = matches(pattern: pattern, in: attrs).first else { return nil }
        return decodeEntities(match.groups.first ?? "")
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func matches(pattern: String, in text: String,
                                options: NSRegularExpression.Options = []) -> [Match] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return []
        }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { result in
                guard let fullRange = Range(result.range, in: text) else { return nil }
                var groups: [String] = []
                for index in 1..<result.numberOfRanges {
                    guard let range = Range(result.range(at: index), in: text) else {
                        groups.append("")
                        continue
                    }
                    groups.append(String(text[range]))
                }
                return Match(full: String(text[fullRange]), groups: groups)
            }
    }

    private static func replace(pattern: String, in text: String,
                                options: NSRegularExpression.Options = [],
                                transform: (Match) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return text
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var output = text
        for result in matches.reversed() {
            guard let fullRange = Range(result.range, in: output) else { continue }
            var groups: [String] = []
            for index in 1..<result.numberOfRanges {
                if let range = Range(result.range(at: index), in: text) {
                    groups.append(String(text[range]))
                } else {
                    groups.append("")
                }
            }
            let match = Match(full: String(output[fullRange]), groups: groups)
            output.replaceSubrange(fullRange, with: transform(match))
        }
        return output
    }
}
