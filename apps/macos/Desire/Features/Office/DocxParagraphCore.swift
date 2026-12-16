import Foundation

/// docx 纯文本段落编辑（v0.9.4 件 7-1；v0.9.24 ⑦-2 增补插入/删除；v0.9.29 ⑦-1 扫描器重写）。
/// 只替换段落自身的直接 `<w:t>` 文字，保留第一个 run 的格式；其余 run 清空。
/// 文本框（`w:txbxContent`）里的纯文本段落可编辑（不能插入/删除）；外层 anchor 与
/// 域/内容控件/修订/表格/图片等保持只读。域指令从 `w:instrText` 只读抽取供展示。
/// 纯 Foundation，进 harness。
nonisolated enum DocxParagraphCore {
    enum Kind: String, Equatable {
        case body
        case tableCell
        case textBox
        case other
    }

    struct Paragraph: Equatable {
        var index: Int          // 1-based（含嵌套段与表格单元格里的段落）
        var text: String
        var editable: Bool
        var reason: String?
        /// 段落所在容器（v0.9.24 ⑦-2）。
        var kind: Kind = .body
        /// 能否作为插入/删除的目标（顶层正文 + 可编辑 + 无书签/批注/分节等）。
        var canInsertDelete: Bool = false
        /// 域指令只读（v0.9.29 ⑦-1）：拼接 `w:instrText`，trim、≤200 字符。
        var fieldInstruction: String? = nil
        /// 是否位于文本框内容里（v0.9.29 ⑦-1）。
        var isTextBox: Bool = false
        /// 文本框嵌套深度（v0.9.29 ⑦-1；0 = 不在文本框内）。
        var textBoxDepth: Int = 0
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

    // MARK: - 轻量 XML 标签扫描器（v0.9.29 ⑦-1）

    private struct TextSpan {
        let tagRange: NSRange
        let openEnd: Int
        let closeStart: Int
    }

    private struct OpenTag {
        let name: String
        let openStart: Int
        let openEnd: Int
        let paragraphID: Int?
        let ownerParagraph: Int?
        let contentStart: Int?
    }

    private final class Builder {
        let index: Int
        let openStart: Int
        let openEnd: Int
        var closeStart: Int = 0
        var end: Int = 0
        var selfClosing = false
        var text = ""
        var spans: [TextSpan] = []
        var instrTexts: [String] = []
        var isTable = false
        var txDepth = 0
        var sawSDT = false
        var sawField = false
        var sawTracked = false
        var sawTabs = false
        var sawFootnote = false
        var sawHyperlink = false
        var sawDrawing = false
        var sawTextBoxContent = false
        var hasNestedParagraph = false
        var sawStructureUnsafe = false

        init(index: Int, openStart: Int, openEnd: Int) {
            self.index = index
            self.openStart = openStart
            self.openEnd = openEnd
        }

        var instruction: String? {
            let joined = instrTexts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else { return nil }
            if joined.count > 200 {
                return String(joined.prefix(200)) + "…"
            }
            return joined
        }

        func paragraph() -> Paragraph {
            var reason: String?
            if sawSDT { reason = "content control" }
            else if sawField { reason = "field" }
            else if sawTracked { reason = "tracked changes" }
            else if hasNestedParagraph || sawTextBoxContent { reason = "text box anchor" }
            else if sawTabs { reason = "tabs or line breaks" }
            else if sawFootnote { reason = "footnote or endnote" }
            else if sawHyperlink { reason = "hyperlink" }
            else if sawDrawing { reason = "inline image" }
            let kind: Kind = isTable ? .tableCell : (txDepth > 0 ? .textBox : .body)
            let canStructure = kind == .body && reason == nil && !sawStructureUnsafe
            return Paragraph(index: index, text: text, editable: reason == nil,
                             reason: reason, kind: kind, canInsertDelete: canStructure,
                             fieldInstruction: instruction,
                             isTextBox: txDepth > 0, textBoxDepth: txDepth)
        }
    }

    private struct ScannedParagraph {
        let paragraph: Paragraph
        let range: NSRange
        let selfClosing: Bool
        let closeTagStart: Int
        let spans: [TextSpan]
    }

    private static let structureUnsafeTagNames: Set<String> = [
        "w:bookmarkStart", "w:bookmarkEnd", "w:commentRangeStart", "w:commentRangeEnd",
        "w:commentReference", "w:sectPr", "w:permStart", "w:permEnd",
    ]

    private static func scan(_ xml: String) -> [ScannedParagraph] {
        let ns = xml as NSString
        let length = ns.length
        var builders: [Builder] = []
        var paragraphStack: [Int] = []
        var elementStack: [OpenTag] = []

        func currentBuilder() -> Builder? {
            guard let index = paragraphStack.last, builders.indices.contains(index) else {
                return nil
            }
            return builders[index]
        }

        func applyFlag(_ name: String, to builder: Builder) {
            switch name {
            case "w:sdt": builder.sawSDT = true
            case "w:fldChar", "w:instrText": builder.sawField = true
            case "w:ins", "w:del": builder.sawTracked = true
            case "w:tab", "w:br": builder.sawTabs = true
            case "w:footnoteReference", "w:endnoteReference": builder.sawFootnote = true
            case "w:hyperlink": builder.sawHyperlink = true
            case "w:drawing", "w:pict": builder.sawDrawing = true
            case "w:txbxContent": builder.sawTextBoxContent = true
            default:
                if structureUnsafeTagNames.contains(name) { builder.sawStructureUnsafe = true }
            }
        }

        func starts(_ marker: String, at position: Int) -> Bool {
            let count = marker.utf16.count
            guard position >= 0, position + count <= length else { return false }
            return ns.substring(with: NSRange(location: position, length: count)) == marker
        }

        var index = 0
        while index < length {
            let code = ns.character(at: index)
            if code != 0x3C { // '<'
                index += 1
                continue
            }
            if starts("<!--", at: index) {
                let search = NSRange(location: index + 4, length: max(0, length - index - 4))
                let end = ns.range(of: "-->", options: [], range: search)
                if end.location != NSNotFound {
                    index = NSMaxRange(end)
                } else {
                    break
                }
                continue
            }
            if starts("<![CDATA[", at: index) {
                let search = NSRange(location: index + 9, length: max(0, length - index - 9))
                let end = ns.range(of: "]]>", options: [], range: search)
                if end.location != NSNotFound {
                    index = NSMaxRange(end)
                } else {
                    break
                }
                continue
            }
            if starts("<?", at: index) {
                let search = NSRange(location: index + 2, length: max(0, length - index - 2))
                let end = ns.range(of: "?>", options: [], range: search)
                if end.location != NSNotFound {
                    index = NSMaxRange(end)
                } else {
                    break
                }
                continue
            }
            if starts("<!", at: index) {
                let search = NSRange(location: index + 2, length: max(0, length - index - 2))
                let end = ns.range(of: ">", options: [], range: search)
                if end.location != NSNotFound {
                    index = NSMaxRange(end)
                } else {
                    break
                }
                continue
            }
            var cursor = index + 1
            var quote: unichar = 0
            while cursor < length {
                let ch = ns.character(at: cursor)
                if quote != 0 {
                    if ch == quote { quote = 0 }
                } else if ch == 0x22 || ch == 0x27 {
                    quote = ch
                } else if ch == 0x3E {
                    break
                }
                cursor += 1
            }
            if cursor >= length { break }
            let raw = ns.substring(with: NSRange(location: index, length: cursor - index + 1))
            var body = raw.dropFirst().dropLast()
            var isClose = false
            if body.hasPrefix("/") {
                isClose = true
                body = body.dropFirst()
            }
            let name = String(body.prefix { !$0.isWhitespace && $0 != "/" })
            let selfClosing = !isClose && raw.hasSuffix("/>")
            let openEnd = cursor + 1

            if !isClose {
                if name == "w:p" {
                    if let parentIndex = paragraphStack.last, builders.indices.contains(parentIndex) {
                        builders[parentIndex].hasNestedParagraph = true
                    }
                    let hasTextBoxAncestor = elementStack.contains { $0.name == "w:txbxContent" }
                    var txDepth = 0
                    var inTable = false
                    var ancSDT = false
                    var ancTracked = false
                    var ancHyperlink = false
                    var ancDrawing = false
                    var ancStructureUnsafe = false
                    for element in elementStack {
                        switch element.name {
                        case "w:txbxContent": txDepth += 1
                        case "w:tbl": inTable = true
                        case "w:sdt": ancSDT = true
                        case "w:ins", "w:del": ancTracked = true
                        case "w:hyperlink": ancHyperlink = true
                        case "w:drawing", "w:pict":
                            if !hasTextBoxAncestor { ancDrawing = true }
                        default:
                            if structureUnsafeTagNames.contains(element.name) {
                                ancStructureUnsafe = true
                            }
                        }
                    }
                    let builder = Builder(index: builders.count + 1,
                                          openStart: index, openEnd: openEnd)
                    builder.isTable = inTable
                    builder.txDepth = txDepth
                    builder.sawSDT = ancSDT
                    builder.sawTracked = ancTracked
                    builder.sawHyperlink = ancHyperlink
                    builder.sawDrawing = ancDrawing
                    builder.sawStructureUnsafe = ancStructureUnsafe
                    let builderID = builders.count
                    builders.append(builder)
                    if selfClosing {
                        builder.selfClosing = true
                        builder.closeStart = index
                        builder.end = openEnd
                    } else {
                        paragraphStack.append(builderID)
                        elementStack.append(OpenTag(name: name, openStart: index,
                                                    openEnd: openEnd, paragraphID: builderID,
                                                    ownerParagraph: nil, contentStart: nil))
                    }
                } else {
                    if let builder = currentBuilder() {
                        applyFlag(name, to: builder)
                    }
                    if (name == "w:t" || name == "w:instrText") && !selfClosing {
                        elementStack.append(OpenTag(name: name, openStart: index,
                                                    openEnd: openEnd, paragraphID: nil,
                                                    ownerParagraph: paragraphStack.last,
                                                    contentStart: openEnd))
                    } else if !selfClosing {
                        elementStack.append(OpenTag(name: name, openStart: index,
                                                    openEnd: openEnd, paragraphID: nil,
                                                    ownerParagraph: nil, contentStart: nil))
                    }
                }
            } else {
                if let match = elementStack.lastIndex(where: { $0.name == name }) {
                    let tag = elementStack[match]
                    if match == elementStack.count - 1 {
                        elementStack.removeLast()
                    } else {
                        elementStack.removeSubrange(match...)
                    }
                    if name == "w:p" {
                        if let builderID = tag.paragraphID, builders.indices.contains(builderID) {
                            let builder = builders[builderID]
                            builder.closeStart = index
                            builder.end = openEnd
                        }
                        if let stackIndex = paragraphStack.lastIndex(of: tag.paragraphID ?? -1) {
                            paragraphStack.remove(at: stackIndex)
                        }
                    } else if name == "w:t" || name == "w:instrText" {
                        if let owner = tag.ownerParagraph,
                           let contentStart = tag.contentStart,
                           builders.indices.contains(owner) {
                            let contentRange = NSRange(location: contentStart,
                                                       length: max(0, index - contentStart))
                            let rawText = ns.substring(with: contentRange)
                            let text = nodeText(rawText)
                            let builder = builders[owner]
                            if name == "w:t" {
                                builder.text += text
                                builder.spans.append(TextSpan(
                                    tagRange: NSRange(location: tag.openStart,
                                                      length: openEnd - tag.openStart),
                                    openEnd: tag.openEnd, closeStart: index))
                            } else {
                                builder.instrTexts.append(text)
                            }
                        }
                    }
                } else if name == "w:p", let builderID = paragraphStack.popLast() {
                    let builder = builders[builderID]
                    builder.closeStart = index
                    builder.end = openEnd
                }
            }
            index = cursor + 1
        }

        return builders.compactMap { builder in
            guard builder.selfClosing || builder.end > builder.openStart else { return nil }
            let range: NSRange
            if builder.selfClosing {
                range = NSRange(location: builder.openStart,
                                length: builder.openEnd - builder.openStart)
            } else {
                guard builder.end > builder.openStart else { return nil }
                range = NSRange(location: builder.openStart,
                                length: builder.end - builder.openStart)
            }
            return ScannedParagraph(paragraph: builder.paragraph(), range: range,
                                    selfClosing: builder.selfClosing,
                                    closeTagStart: builder.closeStart, spans: builder.spans)
        }
    }

    private static func nodeText(_ raw: String) -> String {
        var text = raw
        while let start = text.range(of: "<!--"),
              let end = text.range(of: "-->", range: start.upperBound..<text.endIndex) {
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        guard text.contains("<![CDATA[") else { return decode(text) }
        var out = ""
        var rest = text[...]
        while let start = rest.range(of: "<![CDATA["),
              let end = rest.range(of: "]]>", range: start.upperBound..<rest.endIndex) {
            out += decode(String(rest[..<start.lowerBound]))
            out += String(rest[start.upperBound..<end.lowerBound])
            rest = rest[end.upperBound...]
        }
        out += decode(String(rest))
        return out
    }

    static func paragraphs(in xml: String) -> [Paragraph] {
        scan(xml).map(\.paragraph)
    }

    /// 第 index 段在 XML 中的完整范围（供修订写入等复用同一扫描器）。
    static func paragraphRange(in xml: String, index: Int) -> NSRange? {
        guard index >= 1 else { return nil }
        return scan(xml).first(where: { $0.paragraph.index == index })?.range
    }

    // MARK: - 替换 / 插入 / 删除

    /// 替换第 index 段（1-based）的直接 `<w:t>` 文字；不可编辑/越界返回 nil。
    static func replacing(xml: String, index: Int, text: String) -> String? {
        guard index >= 1 else { return nil }
        let scanned = scan(xml)
        guard let target = scanned.first(where: { $0.paragraph.index == index }),
              target.paragraph.editable else { return nil }
        let ns = xml as NSString
        let escaped = escapeXML(text)
        if !target.spans.isEmpty {
            var edits: [(NSRange, String)] = []
            for (offset, span) in target.spans.enumerated() {
                let raw = ns.substring(with: span.tagRange) as NSString
                let openLength = min(span.openEnd - span.tagRange.location, raw.length)
                let closeRelative = max(0, span.closeStart - span.tagRange.location)
                var open = raw.substring(to: openLength)
                let close = raw.substring(from: min(closeRelative, raw.length))
                if offset == 0, !open.contains("xml:space="), open.hasSuffix(">") {
                    open.removeLast()
                    open += " xml:space=\"preserve\">"
                }
                edits.append((span.tagRange, open + (offset == 0 ? escaped : "") + close))
            }
            var out = xml
            for (range, value) in edits.sorted(by: { $0.0.location > $1.0.location }) {
                out = (out as NSString).replacingCharacters(in: range, with: value)
            }
            return out
        }
        let run = "<w:r><w:t xml:space=\"preserve\">\(escaped)</w:t></w:r>"
        if target.selfClosing {
            var open = ns.substring(with: target.range)
            if let slashRange = open.range(of: "/>", options: .backwards) {
                open.replaceSubrange(slashRange, with: ">")
            }
            let replacement = open + run + "</w:p>"
            return ns.replacingCharacters(in: target.range, with: replacement)
        }
        return ns.replacingCharacters(in: NSRange(location: target.closeTagStart, length: 0),
                                      with: run)
    }

    private static func newParagraphBlock(matching block: String, text: String) -> String {
        let ns = block as NSString
        var pPr = ""
        if let pPrRegex = try? NSRegularExpression(
            pattern: #"<w:pPr\b[^>]*>.*?</w:pPr>|<w:pPr\b[^>]*/>"#,
            options: [.dotMatchesLineSeparators]),
           let match = pPrRegex.firstMatch(in: block, range: NSRange(location: 0, length: ns.length)) {
            pPr = ns.substring(with: match.range)
        }
        return "<w:p>\(pPr)<w:r><w:t xml:space=\"preserve\">\(escapeXML(text))</w:t></w:r></w:p>"
    }

    static func inserting(xml: String, index: Int, position: InsertPosition,
                          text: String) -> String? {
        guard index >= 1 else { return nil }
        let scanned = scan(xml)
        guard let target = scanned.first(where: { $0.paragraph.index == index }),
              target.paragraph.canInsertDelete else { return nil }
        let ns = xml as NSString
        let block = ns.substring(with: target.range)
        let inserted = newParagraphBlock(matching: block, text: text)
        let location = position == .before ? target.range.location : NSMaxRange(target.range)
        return ns.replacingCharacters(in: NSRange(location: location, length: 0),
                                      with: inserted)
    }

    static func removing(xml: String, index: Int) -> String? {
        guard index >= 1 else { return nil }
        let scanned = scan(xml)
        guard let target = scanned.first(where: { $0.paragraph.index == index }),
              target.paragraph.canInsertDelete else { return nil }
        return (xml as NSString).replacingCharacters(in: target.range, with: "")
    }

    /// 批量操作：索引均以调用前原文为准；任一不可行整批拒绝（不半改）。
    static func applying(xml: String, ops: [ParagraphOp])
        -> Result<ApplyOutcome, OpError> {
        guard !ops.isEmpty else { return .success(ApplyOutcome(xml: xml, applied: 0)) }
        let scanned = scan(xml)
        guard !scanned.isEmpty else {
            return .failure(OpError("could not parse document paragraphs"))
        }
        let ns = xml as NSString
        var seen = Set<Int>()
        var edits: [(range: NSRange, replacement: String)] = []
        for op in ops {
            let index: Int
            switch op {
            case .insertBefore(let paragraph, _), .insertAfter(let paragraph, _),
                 .delete(let paragraph):
                index = paragraph
            }
            guard index >= 1, scanned.indices.contains(index - 1) else {
                return .failure(OpError("paragraph \(index) is out of range"))
            }
            guard seen.insert(index).inserted else {
                return .failure(OpError("paragraph \(index) appears more than once in one batch"))
            }
            let target = scanned[index - 1]
            guard target.paragraph.canInsertDelete else {
                return .failure(OpError("paragraph \(index) is not a plain body paragraph"))
            }
            let block = ns.substring(with: target.range)
            switch op {
            case .insertBefore(_, let text):
                edits.append((NSRange(location: target.range.location, length: 0),
                              newParagraphBlock(matching: block, text: text)))
            case .insertAfter(_, let text):
                edits.append((NSRange(location: NSMaxRange(target.range), length: 0),
                              newParagraphBlock(matching: block, text: text)))
            case .delete:
                edits.append((target.range, ""))
            }
        }
        var out = xml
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
