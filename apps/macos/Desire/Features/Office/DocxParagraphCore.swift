import Foundation

/// docx 纯文本段落编辑（v0.9.4 件 7-1）：只替换段落的文字，保留第一个 run 的
/// 格式（字体/字号/粗体），其余 run 的文字清空但属性保留；未编辑段落、表格、
/// 图片、页眉原样不动。**不承诺 run 级样式编辑**。
///
/// 拒绝边界（明确不可编辑）：内容控件（`w:sdt`）、域代码（`w:fldChar`/
/// `w:instrText`）、修订（`w:ins`/`w:del`）、文本框嵌套（`w:txbxContent`）。
/// 纯 Foundation，进 harness。
nonisolated enum DocxParagraphCore {
    struct Paragraph: Equatable {
        var index: Int          // 1-based（含表格单元格里的段落）
        var text: String
        var editable: Bool
        var reason: String?
    }

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }

    static func paragraphs(in xml: String) -> [Paragraph] {
        guard let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#),
              let tRegex = regex(#"<w:t\b[^>]*>(.*?)</w:t>"#) else { return [] }
        let ns = xml as NSString
        var out: [Paragraph] = []
        let matches = pRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        for (offset, match) in matches.enumerated() {
            let block = ns.substring(with: match.range)
            var text = ""
            let blockNS = block as NSString
            for t in tRegex.matches(in: block,
                                    range: NSRange(location: 0, length: blockNS.length)) {
                text += decode(blockNS.substring(with: t.range(at: 1)))
            }
            var reason: String?
            if block.contains("<w:sdt") { reason = "content control" }
            else if block.contains("<w:fldChar") || block.contains("<w:instrText") { reason = "field" }
            else if block.contains("<w:ins ") || block.contains("<w:del ") { reason = "tracked changes" }
            else if block.contains("<w:txbxContent") { reason = "text box" }
            // v0.9.19 F11：整段替换会把文字并进第一个 run——制表符/换行/脚注/
            // 超链接/内嵌图片会被挤到段尾或清空，这四类段落一律只读。
            else if block.contains("<w:tab ") || block.contains("<w:tab/>")
                        || block.contains("<w:br") { reason = "tabs or line breaks" }
            else if block.contains("<w:footnoteReference")
                        || block.contains("<w:endnoteReference") { reason = "footnote or endnote" }
            else if block.contains("<w:hyperlink") { reason = "hyperlink" }
            else if block.contains("<w:drawing") || block.contains("<w:pict") { reason = "inline image" }
            out.append(Paragraph(index: offset + 1, text: text,
                                 editable: reason == nil, reason: reason))
        }
        return out
    }

    /// 替换第 index 段（1-based）的文字；不可编辑/越界返回 nil。
    static func replacing(xml: String, index: Int, text: String) -> String? {
        guard index >= 1,
              let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#),
              let tRegex = regex(#"<w:t\b[^>]*>(.*?)</w:t>"#) else { return nil }
        let ns = xml as NSString
        let matches = pRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        guard matches.indices.contains(index - 1) else { return nil }
        let match = matches[index - 1]
        var block = ns.substring(with: match.range)
        // 拒绝边界与 paragraphs(in:) 同一口径：逐个段落核对。
        guard paragraphs(in: xml).first(where: { $0.index == index })?.editable == true else {
            return nil
        }
        let escaped = escapeXML(text)
        let blockNS = block as NSString
        let tMatches = tRegex.matches(in: block,
                                      range: NSRange(location: 0, length: blockNS.length))
        if !tMatches.isEmpty {
            // 从后往前替换：先清空其余 run，再改第一个（保持第一个 run 的格式）。
            var ranges: [(NSRange, String)] = []
            for (offset, t) in tMatches.enumerated() {
                ranges.append((t.range, offset == 0 ? escaped : ""))
            }
            for (range, value) in ranges.reversed() {
                let tagRange = NSRange(location: range.location,
                                       length: NSMaxRange(range) - range.location)
                var tag = blockNS.substring(with: tagRange)
                if offset(of: range) == tMatches[0].range.location && !tag.contains("xml:space=") {
                    tag = tag.replacingOccurrences(of: "<w:t", with: "<w:t xml:space=\"preserve\"", options: .literal)
                }
                let openEnd = tag.range(of: ">")?.upperBound ?? tag.endIndex
                let closeStart = tag.range(of: "</w:t>", options: .backwards)?.lowerBound ?? tag.endIndex
                let open = String(tag[..<openEnd])
                let close = String(tag[closeStart...])
                tag = open + value + close
                block = (block as NSString).replacingCharacters(in: range, with: tag)
            }
        } else {
            // 空段落：在 </w:p> 前补一个 run（沿用段落级 rPr 由 Word 处理）。
            block = block.replacingOccurrences(of: "</w:p>",
                                               with: "<w:r><w:t xml:space=\"preserve\">\(escaped)</w:t></w:r></w:p>",
                                               options: .backwards)
        }
        return ns.replacingCharacters(in: match.range, with: block)
    }

    private static func offset(of range: NSRange) -> Int { range.location }

    static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
