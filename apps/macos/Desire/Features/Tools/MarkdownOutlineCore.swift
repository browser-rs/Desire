import Foundation

/// Markdown 大纲/锚点（v0.9.7 件 ⑦-1，Foundation-only）。
///
/// 扫描 ATX `#`～`######`（跳过代码围栏内的 `#`），产出 `(level,title,line,anchor)`。
/// 锚点规则与 `MarkdownHTMLCore` 的标题 id 共用：小写、空白转 `-`、只保留字母/
/// 数字/连字符（CJK 原样保留）、同名追加 `-1`/`-2`。标题展示前去掉行内标记
/// （链接/强调/行内代码/HTML 标签），预览与大纲看到的是同一段文字。
nonisolated enum MarkdownOutlineCore {
    struct Heading: Identifiable, Equatable, Sendable {
        var level: Int
        var title: String
        var line: Int
        var anchor: String

        var id: String { anchor + "@\(line)" }
    }

    struct ParsedHeading: Equatable, Sendable {
        var level: Int
        /// 原始标题文本（保留 `**`/链接等行内标记，交给 HTML 渲染）。
        var rawContent: String
        /// 纯文本标题（大纲展示）。
        var title: String
    }

    static func outline(_ markdown: String) -> [Heading] {
        let lines = markdown.components(separatedBy: "\n")
        var headings: [Heading] = []
        var used = Set<String>()
        var fence: (character: Character, count: Int)?
        for (index, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if let current = fence {
                if isClosingFence(trimmed, matching: current) { fence = nil }
                continue
            }
            if let opening = openingFence(trimmed) {
                fence = opening
                continue
            }
            guard let parsed = parseATX(trimmed) else { continue }
            headings.append(Heading(level: parsed.level, title: parsed.title, line: index,
                                    anchor: uniqueSlug(parsed.title, used: &used)))
        }
        return headings
    }

    /// ATX 标题解析（输入可按需 trim 前导空白）。`#` 后必须是空格或行尾；
    /// 结尾的 `###` 关闭序列会被剥掉。
    static func parseATX(_ line: String) -> ParsedHeading? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let hashes = trimmed.prefix { $0 == "#" }
        let level = hashes.count
        guard (1...6).contains(level) else { return nil }
        let afterHashes = trimmed.dropFirst(level)
        guard afterHashes.isEmpty || afterHashes.first == " " else { return nil }
        var content = String(afterHashes).trimmingCharacters(in: .whitespaces)
        // 关闭序列："## 标题 ##" → 去掉尾部 #（要求前面有空白，避免误伤 "C#"）。
        content = content.replacingOccurrences(
            of: #"\s+#+\s*$"#, with: "", options: .regularExpression)
        return ParsedHeading(level: level, rawContent: content, title: plainText(content))
    }

    /// 行内标记 → 纯文本（链接保留文字、图片保留 alt、去掉强调/代码/HTML）。
    static func plainText(_ raw: String) -> String {
        var text = raw
        // ![alt](url) / [text](url) → alt/text
        let linkPattern = try? NSRegularExpression(
            pattern: #"!?\[([^\]]*)\]\([^)]*\)"#)
        if let linkPattern {
            text = linkPattern.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text),
                withTemplate: "$1")
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for marker in ["**", "__", "~~", "`", "*", "_"] {
            text = text.replacingOccurrences(of: marker, with: "")
        }
        return text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// GitHub 风格锚点 + 同页去重。只产出 `[a-z0-9-]` 与 CJK 等字母/数字。
    static func uniqueSlug(_ title: String, used: inout Set<String>) -> String {
        var slug = String(title.lowercased().map { character -> Character in
            if character.isLetter || character.isNumber { return character }
            return "-"
        })
        while slug.contains("--") {
            slug = slug.replacingOccurrences(of: "--", with: "-")
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if slug.isEmpty { slug = "section" }
        var candidate = slug
        var suffix = 1
        while used.contains(candidate) {
            candidate = "\(slug)-\(suffix)"
            suffix += 1
        }
        used.insert(candidate)
        return candidate
    }

    // MARK: - 围栏

    private static func openingFence(_ trimmed: String) -> (Character, Int)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        // 反引号围栏的 info string 里不能再有反引号（CommonMark 规则）。
        if first == "`" {
            let rest = trimmed.dropFirst(count)
            if rest.contains("`") { return nil }
        }
        return (first, count)
    }

    private static func isClosingFence(_ trimmed: String,
                                       matching fence: (character: Character, count: Int)) -> Bool {
        let count = trimmed.prefix { $0 == fence.character }.count
        guard count >= fence.count else { return false }
        let rest = trimmed.dropFirst(count)
        return rest.trimmingCharacters(in: .whitespaces).isEmpty
    }
}
