import Foundation

/// DOCX 批注线程（commentsExtended）的纯逻辑（v0.9.15 ⑦-1，Foundation-only）。
///
/// Word 的回复 = comments.xml 里的另一条 comment + commentsExtended.xml 的
/// `w15:commentEx`（paraId → paraIdParent）。本核心只生成/解析 XML 与 paraId，
/// rels/Content-Types/zip 写入在 `DocxTextPatcher`。
nonisolated enum DocxCommentThreadCore {
    struct Entry: Equatable, Sendable {
        var paraID: String
        var parentID: String?
    }

    /// 解析 `<w15:commentEx w15:paraId=… w15:paraIdParent=…>`。
    static func parseExtended(_ xml: String?) -> [String: String] {
        guard let xml, !xml.isEmpty else { return [:] }
        var result: [String: String] = [:]
        guard let regex = try? NSRegularExpression(
            pattern: #"<w15:commentEx\b([^>]*)/?>"#) else { return [:] }
        let ns = xml as NSString
        for match in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            guard let range = Range(match.range(at: 1), in: xml) else { continue }
            let attrs = String(xml[range])
            guard let para = attribute("w15:paraId", in: attrs) else { continue }
            let parent = attribute("w15:paraIdParent", in: attrs)
            result[para.uppercased()] = parent?.uppercased()
        }
        return result
    }

    /// 生成 8 位大写 hex；不与已有 paraId 冲突。
    static func nextParaID(existing: Set<String>) -> String {
        var value = UInt32.random(in: 0x1000_0000...0xFFFF_FFFF)
        var candidate = String(format: "%08X", value)
        while existing.contains(candidate) {
            value = value &+ 1
            candidate = String(format: "%08X", value)
        }
        return candidate
    }

    /// 给某条 comment 的首个 `<w:p>` 补 `w14:paraId`（已有则不动）。
    /// 返回 nil = comment 未找到。
    static func ensureParaID(inCommentsXML xml: String, commentID: Int,
                             paraID: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"(<w:comment\b[^>]*w:id="\#(commentID)"[^>]*>\s*<w:p)(\s[^>]*)?>"#,
            options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = xml as NSString
        guard let match = regex.firstMatch(in: xml,
                                           range: NSRange(location: 0, length: ns.length)),
              let full = Range(match.range, in: xml) else { return nil }
        let fragment = String(xml[full])
        if fragment.contains("w14:paraId=") { return xml }
        let replacement = fragment.replacingOccurrences(
            of: #"<w:p"#,
            with: #"<w:p xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml" w14:paraId="\#(paraID)""#,
            options: [], range: fragment.range(of: "<w:p"))
        var updated = xml
        updated.replaceSubrange(full, with: replacement)
        return updated
    }

    /// 某条 comment 的 paraId（首个 `<w:p w14:paraId>`；没有返回 nil）。
    static func paraID(inCommentsXML xml: String, commentID: Int) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<w:comment\b[^>]*w:id="\#(commentID)"[^>]*>.*?<w:p\b([^>]*)>"#,
            options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = xml as NSString
        guard let match = regex.firstMatch(in: xml,
                                           range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range(at: 1), in: xml) else { return nil }
        return attribute("w14:paraId", in: String(xml[range]))
    }

    /// 追加 `<w15:commentEx>`；没有根时创建。
    static func appending(_ entries: [Entry],
                          toExtendedXML existing: String?) -> String? {
        guard !entries.isEmpty else { return existing }
        let body = entries.map { entry in
            if let parent = entry.parentID {
                return #"<w15:commentEx w15:paraId="\#(entry.paraID)" w15:paraIdParent="\#(parent)" w15:done="0"/>"#
            }
            return #"<w15:commentEx w15:paraId="\#(entry.paraID)" w15:done="0"/>"#
        }.joined()
        guard let existing, !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w15:commentsEx xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml">\(body)</w15:commentsEx>
            """
        }
        guard let close = existing.range(of: "</w15:commentsEx>") else { return nil }
        var updated = existing
        updated.insert(contentsOf: body, at: close.lowerBound)
        return updated
    }

    /// 删除一条 commentEx（按 paraId）；返回 (更新 XML, 是否找到)。
    static func removing(paraID: String,
                         fromExtendedXML xml: String?) -> (String?, Bool) {
        guard let xml else { return (nil, false) }
        guard let regex = try? NSRegularExpression(
            pattern: #"<w15:commentEx\b[^>]*w15:paraId="\#(paraID)"[^>]*/>"#) else {
            return (xml, false)
        }
        let range = NSRange(xml.startIndex..., in: xml)
        let updated = regex.stringByReplacingMatches(
            in: xml, options: [], range: range, withTemplate: "")
        return (updated, updated != xml)
    }

    private static func attribute(_ name: String, in attrs: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: name + #"\s*=\s*"([^"]*)""#) else { return nil }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(
            in: attrs, range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range(at: 1), in: attrs) else { return nil }
        return String(attrs[range])
    }
}
