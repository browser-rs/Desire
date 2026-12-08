import Foundation

/// PPTX 幻灯片文字就地编辑的纯逻辑（v0.9.5 件 7-1）。
///
/// 只处理普通 `p:sp` 形状里的 `p:txBody/a:p` 段落：
/// - 列出段落（全局 1-based，按文档顺序）与形状角色（标题/正文/其他）；
/// - 组合形状（`p:grpSp`）里的文字只读并注明原因；图表/表格/SmartArt 是
///   `p:graphicFrame`，不在 `p:sp` 扫描范围里，天然不改；
/// - 替换只改段内 `<a:t>` 内容：保留首个 run 的 `a:rPr`，其余 run 清空；
///   空段落插入一个新 run。XML 转义在此统一处理。
nonisolated enum PptxTextCore {
    enum Role: String, Equatable {
        case title
        case body
        case other
    }

    struct Paragraph: Equatable, Sendable {
        /// 1-based，按该部件（slide 或 notesSlide）内文档顺序。
        var index: Int
        var shapeName: String
        var role: Role
        var text: String
        var editable: Bool
        /// 不可编辑原因（目前只有 "group"）。
        var reason: String?
        /// 原 `<a:p>…</a:p>` 子串（供 patcher 写回）。
        var xml: String
        /// 在部件 XML 里的 UTF-16 偏移/长度。
        var location: Int
        var length: Int
    }

    static func paragraphs(inPartXML xml: String) -> [Paragraph] {
        let ns = xml as NSString
        let groups = groupRanges(in: ns)
        var out: [Paragraph] = []
        var index = 0
        for shape in matches(#"<p:sp\b[^>]*>[\s\S]*?</p:sp>"#, in: ns) {
            let shapeXML = ns.substring(with: shape.range)
            let shapeNS = shapeXML as NSString
            guard let txBody = matches(#"<p:txBody\b[^>]*>[\s\S]*?</p:txBody>"#,
                                       in: shapeNS).first else { continue }
            let bodyXML = shapeNS.substring(with: txBody.range)
            let name = firstCapture(#"<p:cNvPr\b[^>]*\bname="([^"]*)""#, in: shapeXML)
                .map(unescape) ?? ""
            let phType = firstCapture(#"<p:ph\b[^>]*\btype="([^"]*)""#, in: shapeXML)?
                .lowercased() ?? ""
            let hasPlaceholder = firstCapture(#"<p:ph\b[^>]*>"#, in: shapeXML) != nil
            let role: Role
            if phType.contains("title") {
                role = .title
            } else if phType.contains("body") || phType.contains("obj")
                        || phType.contains("subtitle")
                        || (hasPlaceholder && phType.isEmpty) {
                role = .body
            } else {
                role = .other
            }
            let inGroup = groups.contains { NSLocationInRange(shape.range.location, $0) }
            let bodyNS = bodyXML as NSString
            for paragraph in matches(#"<a:p\b[^>]*>[\s\S]*?</a:p>"#, in: bodyNS) {
                let paragraphXML = bodyNS.substring(with: paragraph.range)
                let text = matches(#"<a:t\b[^>]*>([\s\S]*?)</a:t>"#,
                                   in: paragraphXML as NSString)
                    .compactMap { match -> String? in
                        guard match.numberOfRanges > 1 else { return nil }
                        return unescape((paragraphXML as NSString).substring(with: match.range(at: 1)))
                    }
                    .joined()
                index += 1
                out.append(Paragraph(
                    index: index,
                    shapeName: name,
                    role: role,
                    text: text,
                    editable: !inGroup,
                    reason: inGroup ? "group" : nil,
                    xml: paragraphXML,
                    location: shape.range.location + txBody.range.location + paragraph.range.location,
                    length: paragraph.range.length))
            }
        }
        return out
    }

    /// 只改段内文字：首个 run 保留其 `a:rPr`（外层 `<a:r>` 原样，只换 `<a:t>`），
    /// 其余 run 的 `<a:t>` 清空；没有 run 时插入一个。
    static func replacing(paragraphXML: String, with text: String) -> String {
        let escaped = escape(text)
        let ns = paragraphXML as NSString
        let runs = matches(#"<a:r\b[^>]*>[\s\S]*?</a:r>"#, in: ns)
        if runs.isEmpty {
            let insert = "<a:r><a:t>\(escaped)</a:t></a:r>"
            let target = matches(#"<a:endParaRPr\b[^>]*/>"#, in: ns).first?.range.location
                ?? matches("</a:p>", in: ns).first?.range.location
                ?? ns.length
            let result = NSMutableString(string: paragraphXML)
            result.insert(insert, at: target)
            return result as String
        }
        let result = NSMutableString(string: paragraphXML)
        // 从后往前替换：前面的 run 偏移不受后面编辑影响。
        for (offset, run) in runs.enumerated().reversed() {
            let runXML = ns.substring(with: run.range)
            result.replaceCharacters(in: run.range,
                                     with: rewriteRun(runXML, escaped: escaped, keepText: offset == 0))
        }
        return result as String
    }

    static func escape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func unescape(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        return text
    }

    // MARK: - 内部

    private static func rewriteRun(_ run: String, escaped: String, keepText: Bool) -> String {
        let ns = run as NSString
        let texts = matches(#"<a:t\b([^>]*)>[\s\S]*?</a:t>"#, in: ns)
        guard !texts.isEmpty else {
            guard keepText, let close = matches("</a:r>", in: ns).first?.range.location else {
                return run
            }
            let result = NSMutableString(string: run)
            result.insert("<a:t>\(escaped)</a:t>", at: close)
            return result as String
        }
        let result = NSMutableString(string: run)
        for (offset, text) in texts.enumerated().reversed() {
            let attrs = text.numberOfRanges > 1
                ? ns.substring(with: text.range(at: 1)) : ""
            let content = keepText && offset == 0 ? escaped : ""
            result.replaceCharacters(in: text.range, with: "<a:t\(attrs)>\(content)</a:t>")
        }
        return result as String
    }

    private static func groupRanges(in ns: NSString) -> [NSRange] {
        let pattern = #"<(/?)p:grpSp\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var stack: [Int] = []
        var ranges: [NSRange] = []
        for match in regex.matches(in: ns as String, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            if tag.hasPrefix("</") {
                if let start = stack.popLast() {
                    ranges.append(NSRange(location: start,
                                          length: NSMaxRange(match.range) - start))
                }
            } else if !tag.hasSuffix("/>") {
                stack.append(match.range.location)
            }
        }
        return ranges
    }

    private static func matches(_ pattern: String, in ns: NSString,
                                options: NSRegularExpression.Options = []) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return []
        }
        return regex.matches(in: ns as String,
                             range: NSRange(location: 0, length: ns.length))
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        let ns = text as NSString
        guard let match = matches(pattern, in: ns).first, match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }
}
