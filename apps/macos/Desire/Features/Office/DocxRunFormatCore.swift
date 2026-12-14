import Foundation

/// DOCX 词句级格式（v0.9.21 ⑦-2）的纯逻辑：把段落里**一段文字**（按出现序号定位）覆盖到的
/// run 拆成前 / 中 / 后三段，只给中段加/去粗体、斜体或下划线；其余 run 与 rPr 的其它属性
/// 原样保留。
///
/// 口径与段落编辑一致：段落序号 1 起、含表格单元格；含制表符 / 脚注 / 超链接 / 图片 /
/// 域代码 / 修订 / 内容控件 / 文本框的段落只读——那些结构里拆 run 会把文字挪位。
/// 重复设置同一状态返回原 XML、`changedRuns == 0`（幂等）。纯 Foundation，进 harness。
nonisolated enum DocxRunFormatCore {
    enum RunFormat: String, CaseIterable, Equatable {
        case bold
        case italic
        case underline
    }

    struct Outcome: Equatable {
        var xml: String
        /// 改写（或新建）的 run 数；0 = 这次调用没改变任何东西（幂等）。
        var changedRuns: Int
    }

    private struct Run {
        var range: NSRange
        var opening: String
        var rPr: String?
        var text: String
    }

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }

    /// 把第 index 段（1-based）里第 occurrence 次出现的 text 套上/去掉格式。
    /// 段落不可编辑 / 越界 / 找不到 → nil。
    static func applying(xml: String,
                         paragraphIndex: Int,
                         text: String,
                         occurrence: Int = 1,
                         format: RunFormat,
                         on: Bool) -> Outcome? {
        guard paragraphIndex >= 1, !text.isEmpty, occurrence >= 1 else { return nil }
        guard let pRegex = regex(#"<w:p\b[^>]*>.*?</w:p>"#) else { return nil }
        let ns = xml as NSString
        let paragraphs = pRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        guard paragraphs.indices.contains(paragraphIndex - 1) else { return nil }
        // 与段落编辑同一口径的只读边界。
        guard DocxParagraphCore.paragraphs(in: xml)
            .first(where: { $0.index == paragraphIndex })?.editable == true else { return nil }
        let match = paragraphs[paragraphIndex - 1]
        let block = ns.substring(with: match.range)
        guard let rRegex = regex(#"<w:r\b[^>]*>.*?</w:r>"#),
              let tRegex = regex(#"<w:t\b[^>]*>(.*?)</w:t>"#),
              let rPrRegex = regex(#"<w:rPr\b[^>]*>(.*?)</w:rPr>"#) else { return nil }
        let blockNS = block as NSString
        let runs: [Run] = rRegex.matches(in: block, range: NSRange(location: 0, length: blockNS.length))
            .map { runMatch in
                let runXML = blockNS.substring(with: runMatch.range)
                let runNS = runXML as NSString
                let opening = String(runXML.prefix(while: { $0 != ">" })) + ">"
                var rPr: String?
                if let m = rPrRegex.firstMatch(in: runXML, range: NSRange(location: 0, length: runNS.length)) {
                    rPr = runNS.substring(with: m.range(at: 1))
                }
                var text = ""
                for t in tRegex.matches(in: runXML, range: NSRange(location: 0, length: runNS.length)) {
                    text += Self.decodeXML(runNS.substring(with: t.range(at: 1)))
                }
                return Run(range: runMatch.range, opening: opening, rPr: rPr, text: text)
            }
        guard !runs.isEmpty else { return nil }

        let characters = Array(runs.map(\.text).joined())
        let needle = Array(text)
        guard needle.count <= characters.count else { return nil }
        var found: Range<Int>?
        var seen = 0
        var start = 0
        while start + needle.count <= characters.count {
            if Array(characters[start..<start + needle.count]) == needle {
                seen += 1
                if seen == occurrence {
                    found = start..<(start + needle.count)
                    break
                }
            }
            start += 1
        }
        guard let target = found else { return nil }

        var runStarts: [Int] = []
        var cursor = 0
        for run in runs {
            runStarts.append(cursor)
            cursor += run.text.count
        }

        let mutable = NSMutableString(string: block)
        var changedRuns = 0
        // 从后往前改：前面 run 的 range 不受影响。
        for (index, run) in runs.enumerated().reversed() {
            let runStart = runStarts[index]
            let runEnd = runStart + run.text.count
            guard runStart < target.upperBound, runEnd > target.lowerBound else { continue }
            let lower = max(target.lowerBound, runStart) - runStart
            let upper = min(target.upperBound, runEnd) - runStart
            let already = inDesiredState(run.rPr, format: format, on: on)
            if lower == 0, upper == run.text.count, already {
                continue
            }
            let chars = Array(run.text)
            var pieces: [String] = []
            if lower > 0 {
                pieces.append(rebuilt(run, text: String(chars[0..<lower]),
                                      format: format, on: isFormatted(run.rPr, format: format)))
            }
            pieces.append(rebuilt(run, text: String(chars[lower..<upper]),
                                  format: format, on: on))
            if upper < run.text.count {
                pieces.append(rebuilt(run, text: String(chars[upper...]),
                                      format: format, on: isFormatted(run.rPr, format: format)))
            }
            mutable.replaceCharacters(in: run.range, with: pieces.joined())
            changedRuns += 1
        }
        guard changedRuns > 0 else { return Outcome(xml: xml, changedRuns: 0) }
        let newXML = ns.replacingCharacters(in: match.range, with: mutable as String)
        return Outcome(xml: newXML, changedRuns: changedRuns)
    }

    // MARK: - run 重建

    private static func rebuilt(_ run: Run, text: String,
                                format: RunFormat, on: Bool) -> String {
        let rPr = rPrBody(run.rPr, format: format, on: on)
        let prefix = rPr.isEmpty ? "" : "<w:rPr>\(rPr)</w:rPr>"
        return run.opening + prefix
            + #"<w:t xml:space="preserve">"# + escapeXML(text) + "</w:t></w:r>"
    }

    /// 原 rPr 里去掉这一项（粗斜体连同 Cs 变体），再按需要加上；其余属性逐字保留。
    private static func rPrBody(_ original: String?, format: RunFormat, on: Bool) -> String {
        var body = original ?? ""
        switch format {
        case .bold:
            body = removing(body, pattern: #"<w:bCs\b[^>]*/?>"#)
            body = removing(body, pattern: #"<w:b\b[^>]*/?>"#)
            if on { body = "<w:b/><w:bCs/>" + body }
        case .italic:
            body = removing(body, pattern: #"<w:iCs\b[^>]*/?>"#)
            body = removing(body, pattern: #"<w:i\b[^>]*/?>"#)
            if on { body = "<w:i/><w:iCs/>" + body }
        case .underline:
            body = removing(body, pattern: #"<w:u\b[^>]*/?>"#)
            // 关 = 显式 none（删标签等于继承样式，可能仍是下划线）。
            body += on ? #"<w:u w:val="single"/>"# : #"<w:u w:val="none"/>"#
        }
        return body
    }

    private static func removing(_ body: String, pattern: String) -> String {
        guard let re = regex(pattern) else { return body }
        return re.stringByReplacingMatches(in: body,
                                           range: NSRange(location: 0, length: (body as NSString).length),
                                           withTemplate: "")
    }

    /// "已经处于目标状态"：下划线关 = 已经有显式 none（删标签等于继承样式）；
    /// 其余情况 = `isFormatted == on`。
    private static func inDesiredState(_ rPr: String?, format: RunFormat, on: Bool) -> Bool {
        if format == .underline, !on {
            return regex(#"<w:u\b[^>]*w:val="none"[^>]*/?>"#)?.firstMatch(
                in: rPr ?? "",
                range: NSRange(location: 0, length: ((rPr ?? "") as NSString).length)) != nil
        }
        return isFormatted(rPr, format: format) == on
    }

    private static func isFormatted(_ rPr: String?, format: RunFormat) -> Bool {
        let body = rPr ?? ""
        let tag = format == .bold ? "b" : "i"
        let pattern = format == .underline ? #"<w:u\b[^>]*/?>"# : "<w:\(tag)\\b[^>]*/?>"
        guard let re = regex(pattern),
              let m = re.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) else {
            return false
        }
        let element = (body as NSString).substring(with: m.range)
        if format == .underline {
            // 没有 <w:u> 不算"已经是关"——它继承样式，可能仍是下划线；关要写显式 none。
            return !(element.contains(#"w:val="none""#) || element.contains(#"w:val="0""#)
                || element.contains(#"w:val="false""#))
        }
        return !(element.contains(#"w:val="0""#) || element.contains(#"w:val="false""#)
            || element.contains(#"w:val="none""#))
    }

    private static func decodeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
