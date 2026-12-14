import Foundation

/// docx 纯文本段落编辑（v0.9.4 件 7-1；v0.9.24 ⑦-2 增补段落插入/删除）：
/// 只替换段落的文字，保留第一个 run 的格式（字体/字号/粗体），其余 run 的文字
/// 清空但属性保留；未编辑段落、表格、图片、页眉原样不动。**不承诺 run 级样式编辑**。
///
/// 拒绝边界（明确不可编辑）：内容控件（`w:sdt`）、域代码（`w:fldChar`/
/// `w:instrText`）、修订（`w:ins`/`w:del`）、文本框嵌套（`w:txbxContent`）。
/// 段落插入/删除只允许顶层正文的纯文本段（表格内/文本框内/书签/批注/分节等拒绝）。
/// 纯 Foundation，进 harness。
nonisolated enum DocxParagraphCore {
    enum Kind: String, Equatable {
        case body
        case tableCell
        case textBox
        case other
    }

    struct Paragraph: Equatable {
        var index: Int          // 1-based（含表格单元格里的段落）
        var text: String
        var editable: Bool
        var reason: String?
        /// 段落所在容器（v0.9.24 ⑦-2）。
        var kind: Kind = .body
        /// 能否作为插入/删除的目标（顶层正文 + 可编辑 + 无书签/批注/分节等）。
        var canInsertDelete: Bool = false
    }

    enum InsertPosition: Equatable {
        case before
        case after
    }

    enum ParagraphOp: Equatable {
        case insertBefore(paragraph: Int, text: String)
        case insertAfter(paragraph: Int, text: String)
        case delete(paragraph: Int)
    }

    struct OpError: Error, Equatable {
        var message: String
        init(_ message: String) { self.message = message }
    }

    struct ApplyOutcome: Equatable {
        var xml: String
        var applied: Int
    }

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }

    /// 成对标签（`w:tbl` / `w:txbxContent`）的 UTF-16 闭区间范围；支持嵌套。
    private static func enclosedRanges(tag: String, in xml: String) -> [NSRange] {
        guard let tagRegex = regex("</?\(tag)\\b[^>]*>") else { return [] }
        let ns = xml as NSString
        let tokens = tagRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        var stack: [Int] = []
        var ranges: [NSRange] = []
        for token in tokens {
            let text = ns.substring(with: token.range)
            if text.hasPrefix("</") {
                if let start = stack.popLast() {
                    ranges.append(NSRange(location: start, length: NSMaxRange(token.range) - start))
                }
            } else if !text.hasSuffix("/>") {
                stack.append(token.range.location)
            }
        }
        return ranges
    }

    private static let structureUnsafeTags = [
        "<w:bookmarkStart", "<w:bookmarkEnd", "<w:commentRangeStart", "<w:commentRangeEnd",
        "<w:commentReference", "<w:sectPr", "<w:permStart", "<w:permEnd",
    ]

    private static func structureSafe(_ block: String) -> Bool {
        !structureUnsafeTags.contains { block.contains($0) }
    }

    static func paragraphs(in xml: String) -> [Paragraph] {
        guard let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#),
              let tRegex = regex(#"<w:t\b[^>]*>(.*?)</w:t>"#) else { return [] }
        let ns = xml as NSString
        var out: [Paragraph] = []
        let tableRanges = enclosedRanges(tag: "w:tbl", in: xml)
        let textBoxRanges = enclosedRanges(tag: "w:txbxContent", in: xml)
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
            let kind: Kind
            if tableRanges.contains(where: { NSLocationInRange(match.range.location, $0) }) {
                kind = .tableCell
            } else if textBoxRanges.contains(where: { NSLocationInRange(match.range.location, $0) })
                        || block.contains("<w:txbxContent") {
                kind = .textBox
            } else {
                kind = .body
            }
            let canStructure = kind == .body && reason == nil && structureSafe(block)
            out.append(Paragraph(index: offset + 1, text: text,
                                 editable: reason == nil, reason: reason,
                                 kind: kind, canInsertDelete: canStructure))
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

    // MARK: - 段落插入/删除（v0.9.24 ⑦-2）

    private static func newParagraphBlock(matching block: String, text: String) -> String {
        let ns = block as NSString
        var pPr = ""
        if let pPrRegex = regex(#"<w:pPr\b[^>]*>.*?</w:pPr>|<w:pPr\b[^>]*/>"#),
           let match = pPrRegex.firstMatch(in: block, range: NSRange(location: 0, length: ns.length)) {
            pPr = ns.substring(with: match.range)
        }
        return "<w:p>\(pPr)<w:r><w:t xml:space=\"preserve\">\(escapeXML(text))</w:t></w:r></w:p>"
    }

    static func inserting(xml: String, index: Int, position: InsertPosition, text: String) -> String? {
        guard let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#) else { return nil }
        let ns = xml as NSString
        let matches = pRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        guard index >= 1, matches.indices.contains(index - 1) else { return nil }
        guard paragraphs(in: xml).first(where: { $0.index == index })?.canInsertDelete == true else {
            return nil
        }
        let match = matches[index - 1]
        let block = ns.substring(with: match.range)
        let inserted = newParagraphBlock(matching: block, text: text)
        let location = position == .before ? match.range.location : NSMaxRange(match.range)
        return ns.replacingCharacters(in: NSRange(location: location, length: 0), with: inserted)
    }

    static func removing(xml: String, index: Int) -> String? {
        guard let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#) else { return nil }
        let ns = xml as NSString
        let matches = pRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        guard index >= 1, matches.indices.contains(index - 1) else { return nil }
        guard paragraphs(in: xml).first(where: { $0.index == index })?.canInsertDelete == true else {
            return nil
        }
        return ns.replacingCharacters(in: matches[index - 1].range, with: "")
    }

    /// 批量操作：索引均以调用前原文为准；任一不可行整批拒绝（不半改）。
    static func applying(xml: String, ops: [ParagraphOp])
        -> Result<ApplyOutcome, OpError> {
        guard !ops.isEmpty else { return .success(ApplyOutcome(xml: xml, applied: 0)) }
        guard let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#) else {
            return .failure(OpError("could not parse document paragraphs"))
        }
        let ns = xml as NSString
        let matches = pRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        let paragraphs = paragraphs(in: xml)
        var seen = Set<Int>()
        var edits: [(range: NSRange, replacement: String)] = []
        for op in ops {
            let index: Int
            switch op {
            case .insertBefore(let paragraph, _), .insertAfter(let paragraph, _),
                 .delete(let paragraph):
                index = paragraph
            }
            guard index >= 1, matches.indices.contains(index - 1) else {
                return .failure(OpError("paragraph \(index) is out of range"))
            }
            guard seen.insert(index).inserted else {
                return .failure(OpError("paragraph \(index) appears more than once in one batch"))
            }
            guard paragraphs.first(where: { $0.index == index })?.canInsertDelete == true else {
                return .failure(OpError("paragraph \(index) is not a plain body paragraph"))
            }
            let match = matches[index - 1]
            let block = ns.substring(with: match.range)
            switch op {
            case .insertBefore(_, let text):
                edits.append((NSRange(location: match.range.location, length: 0),
                              newParagraphBlock(matching: block, text: text)))
            case .insertAfter(_, let text):
                edits.append((NSRange(location: NSMaxRange(match.range), length: 0),
                              newParagraphBlock(matching: block, text: text)))
            case .delete:
                edits.append((match.range, ""))
            }
        }
        var out = xml
        // 同一位置（insertAfter N 与 delete N+1 共享边界）时删除（长度 > 0）先做，
        // 再插入；先插入会让后续删除按旧长度吃掉刚插入的段落。
        for edit in edits.sorted(by: {
            if $0.range.location != $1.range.location {
                return $0.range.location > $1.range.location
            }
            return $0.range.length > $1.range.length
        }) {
            out = (out as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        }
        return .success(ApplyOutcome(xml: out, applied: edits.count))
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
