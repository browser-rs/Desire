import Foundation

/// **术语占位保护**（v0.8.87 批 1）：系统翻译（Apple Translation）没有术语表
/// 参数，只能把术语先替换成不可译标记，译完再回填固定译法。纯逻辑进
/// tests/run.sh。
///
/// 标记格式 `⟦T0⟧`：全角括号 + 单字母 + 数字，系统翻译通常原样保留（数字/符号
/// 不改写）；回填时用宽松正则容错（允许引擎插空格：`⟦ T0 ⟧`）。
///
/// 边界规则：纯 ASCII 词形术语（如 "Cat"）要求前后不是字母/数字（避免把
/// "Category" 里的片段换掉）；含非 ASCII 的术语（中文/日文等）不做词边界
/// （CJK 无空格分词，强判会把"苹果手机"里的"苹果"漏掉）。
nonisolated enum TranslationTermProtection {

    struct Masked {
        var text: String
        /// (占位符, 固定译法)；同一术语的所有出现共用一个占位符。
        var terms: [(placeholder: String, translation: String)]
    }

    /// 把文本里命中的术语替换为占位符。
    /// - Parameters:
    ///   - entries: (原文, 固定译法)，长术语优先（防短词先吃掉长词片段）。
    ///   - limit: 单块最多保护多少个术语（防模型/引擎对大量标记不友好）。
    static func mask(_ text: String,
                     entries: [(term: String, translation: String)],
                     limit: Int = 20) -> Masked {
        guard !text.isEmpty, !entries.isEmpty else {
            return Masked(text: text, terms: [])
        }
        var masked = text
        var used: [(placeholder: String, translation: String)] = []
        let ordered = entries
            .filter { !$0.term.isEmpty && !$0.translation.isEmpty }
            .sorted { $0.term.count != $1.term.count ? $0.term.count > $1.term.count
                                                     : $0.term < $1.term }
        for entry in ordered {
            guard used.count < limit else { break }
            let placeholder = "⟦T\(used.count)⟧"
            var searchStart = masked.startIndex
            var replaced = false
            while let range = masked.range(of: entry.term,
                                           options: [.caseInsensitive],
                                           range: searchStart..<masked.endIndex) {
                guard boundaryOK(masked, range: range, term: entry.term) else {
                    searchStart = range.upperBound
                    continue
                }
                masked.replaceSubrange(range, with: placeholder)
                searchStart = masked.index(range.lowerBound,
                                           offsetBy: placeholder.count)
                replaced = true
            }
            if replaced {
                used.append((placeholder, entry.translation))
            }
        }
        return Masked(text: masked, terms: used)
    }

    /// 回填：把译文里的占位符换回固定译法；容忍引擎插入的空白与大小写。
    static func restore(_ translated: String,
                        terms: [(placeholder: String, translation: String)]) -> String {
        guard !translated.isEmpty, !terms.isEmpty else { return translated }
        var out = translated
        for (placeholder, translation) in terms {
            let digits = placeholder.filter(\.isNumber)
            guard !digits.isEmpty else { continue }
            let pattern = "⟦\\s*[Tt]?\\s*\(digits)\\s*⟧"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            out = regex.stringByReplacingMatches(in: out, range: range,
                                                 withTemplate: NSRegularExpression
                                                    .escapedTemplate(for: translation))
        }
        return out
    }

    /// ASCII 词形才判边界；CJK 等无空格语言直接放行。
    private static func boundaryOK(_ text: String, range: Range<String.Index>,
                                   term: String) -> Bool {
        let asciiWord = term.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_"
                           || $0 == "-" || $0 == " ")
        }
        guard asciiWord else { return true }
        if range.lowerBound > text.startIndex {
            let before = text[text.index(before: range.lowerBound)]
            if before.isLetter || before.isNumber { return false }
        }
        if range.upperBound < text.endIndex {
            let after = text[range.upperBound]
            if after.isLetter || after.isNumber { return false }
        }
        return true
    }
}
