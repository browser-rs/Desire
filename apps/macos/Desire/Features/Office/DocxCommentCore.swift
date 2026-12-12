import Foundation

/// DOCX 批注写入的纯逻辑（v0.9.14 ⑦-1，Foundation-only）。
///
/// 只生成/插入 `comments.xml` 与正文锚点；rels/Content-Types/`.bak`/zip 写入在
/// `DocxTextPatcher`。首版只做单段落范围、新 id、作者/日期/文本。
nonisolated struct DocxCommentDraft: Equatable, Sendable {
    var author: String
    var initials: String
    var date: String
    var text: String

    init(author: String, initials: String? = nil, date: String,
         text: String) {
        self.author = author
        self.initials = initials ?? String(author.prefix(1)).uppercased()
        self.date = date
        self.text = text
    }
}

nonisolated enum DocxCommentCore {
    static func nextID(inCommentsXML xml: String?) -> Int {
        guard let xml else { return 1 }
        let pattern = "w:id=\"([0-9]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 1 }
        let ns = xml as NSString
        let ids = regex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
            .compactMap { result -> Int? in
                guard let range = Range(result.range(at: 1), in: xml) else { return nil }
                return Int(xml[range])
            }
        return (ids.max() ?? 0) + 1
    }

    static func commentXML(id: Int, draft: DocxCommentDraft,
                           paraID: String? = nil) -> String {
        let text = escape(draft.text)
        let paragraph: String
        if let paraID {
            paragraph = #"<w:p xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml" w14:paraId="\#(paraID)"><w:r><w:t xml:space="preserve">\#(text)</w:t></w:r></w:p>"#
        } else {
            paragraph = #"<w:p><w:r><w:t xml:space="preserve">\#(text)</w:t></w:r></w:p>"#
        }
        return #"<w:comment w:id="\#(id)" w:author="\#(escape(draft.author))" w:date="\#(escape(draft.date))" w:initials="\#(escape(draft.initials))">\#(paragraph)</w:comment>"#
    }

    /// 追加到已有 comments.xml；没有根节点时创建最小根。
    static func appending(_ drafts: [(id: Int, draft: DocxCommentDraft)],
                          toCommentsXML existing: String?) -> String? {
        guard !drafts.isEmpty else { return existing }
        let body = drafts.map { commentXML(id: $0.id, draft: $0.draft) }.joined()
        guard let existing, !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">\(body)</w:comments>
            """
        }
        guard let range = existing.range(of: "</w:comments>") else { return nil }
        var updated = existing
        updated.insert(contentsOf: body, at: range.lowerBound)
        return updated
    }

    /// 在第 index 个 `<w:p>` 上插入 commentRangeStart/End + commentReference。
    /// 只支持单段落；找不到段落/已存在同一 id 时返回 nil。
    static func insertAnchors(documentXML: String, paragraphIndex: Int,
                              commentID: Int) -> String? {
        guard paragraphIndex >= 0 else { return nil }
        let paragraphs = matches(pattern: "<w:p\\b[^>]*>.*?</w:p>", in: documentXML)
        guard paragraphs.indices.contains(paragraphIndex) else { return nil }
        let target = paragraphs[paragraphIndex]
        guard !target.text.contains("w:commentRangeStart w:id=\"\(commentID)\"") else { return nil }
        guard let openEnd = target.text.range(of: ">"),
              let close = target.text.range(of: "</w:p>", options: .backwards) else {
            return nil
        }
        let start = "<w:commentRangeStart w:id=\"\(commentID)\"/>"
        let end = "<w:commentRangeEnd w:id=\"\(commentID)\"/><w:r><w:commentReference w:id=\"\(commentID)\"/></w:r>"
        var paragraph = target.text
        // `w:pPr` 必须是段落的第一个子元素（schema 顺序）：锚点插在它之后，
        // 没有段落属性才紧跟 `<w:p>`（v0.9.19 F12）。
        var startInsertAt = openEnd.upperBound
        if let pPrEnd = target.text.range(of: "</w:pPr>") {
            startInsertAt = pPrEnd.upperBound
        }
        paragraph.insert(contentsOf: end, at: close.lowerBound)
        paragraph.insert(contentsOf: start, at: startInsertAt)
        var document = documentXML
        document.replaceSubrange(target.range, with: paragraph)
        return document
    }

    /// 生成 Word 可读的日期（UTC，秒级）。
    static func dateString(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private struct Match {
        var text: String
        var range: Range<String.Index>
    }

    private static func matches(pattern: String, in text: String) -> [Match] {
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { result in
                guard let range = Range(result.range, in: text) else { return nil }
                return Match(text: String(text[range]), range: range)
            }
    }
}
