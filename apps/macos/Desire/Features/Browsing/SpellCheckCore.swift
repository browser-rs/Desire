import Foundation

/// 拼写检查的纯逻辑（v0.9.15 ①-2，Foundation-only）。
///
/// 不直接依赖 AppKit：`NSSpellChecker` 由 UI 以闭包注入，核心只负责分词、
/// 跳过 URL/代码样文本、去重与范围计算。**不做实时下划线**。
nonisolated enum SpellCheckCore {
    struct Misspelling: Equatable, Sendable {
        var word: String
        var range: NSRange
        var suggestions: [String]
        var occurrences: Int
    }

    static let maxResults = 100

    /// - Parameters:
    ///   - isMisspelled: 语言检查器判断（true 才算错词）
    ///   - suggestions: 候选词（通常最多 5 个）
    static func check(text: String,
                      isMisspelled: (String) -> Bool,
                      suggestions: (String) -> [String],
                      limit: Int = maxResults) -> [Misspelling] {
        guard !text.isEmpty else { return [] }
        guard let regex = try? NSRegularExpression(
            pattern: #"[A-Za-z][A-Za-z'’\-]*"#) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text,
                                    range: NSRange(location: 0, length: ns.length))
        var byWord: [String: Misspelling] = [:]
        var order: [String] = []
        for match in matches {
            guard match.range.location != NSNotFound else { continue }
            let word = ns.substring(with: match.range)
            guard shouldCheck(word) else { continue }
            let key = word.lowercased()
            if var existing = byWord[key] {
                existing.occurrences += 1
                byWord[key] = existing
                continue
            }
            guard isMisspelled(word) else { continue }
            byWord[key] = Misspelling(
                word: word, range: match.range,
                suggestions: Array(suggestions(word).prefix(5)),
                occurrences: 1)
            order.append(key)
            if order.count >= limit { break }
        }
        return order.compactMap { byWord[$0] }
            .sorted { $0.range.location < $1.range.location }
    }

    private static let urlTokens: Set<String> = [
        "http", "https", "www", "com", "org", "net", "html", "htm", "php",
    ]

    /// URL、代码标识符、缩写、带数字的词不查。
    static func shouldCheck(_ word: String) -> Bool {
        guard word.count >= 3 else { return false }
        if urlTokens.contains(word.lowercased()) { return false }
        guard word.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        if word.contains("'") || word.contains("’") {
            // don't 这类缩写保留；但首字母缩写不查。
            return !word.split(separator: "'").allSatisfy { $0.count <= 1 }
        }
        if word.count <= 4, word == word.uppercased() { return false }
        return true
    }

    /// 在原文上一次性替换（从后往前，避免位移）；用于测试/替代 UI 的 JS 回写。
    static func replacing(text: String, replacements: [(NSRange, String)]) -> String {
        let ns = NSMutableString(string: text)
        for (range, value) in replacements.sorted(by: { $0.0.location > $1.0.location }) {
            guard range.location != NSNotFound,
                  range.location + range.length <= ns.length else { continue }
            ns.replaceCharacters(in: range, with: value)
        }
        return ns as String
    }
}
