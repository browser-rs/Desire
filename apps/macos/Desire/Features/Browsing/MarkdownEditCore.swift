import Foundation

/// Markdown 工作台的查找替换与字数（v0.9.20 ⑦-3，纯逻辑进 harness）。
/// 文件读写仍走 `MarkdownDocumentIO`（.bak 语义不变）。
nonisolated enum MarkdownEditCore {
    struct Match: Equatable, Sendable {
        let offset: Int   // 字符偏移（Swift Character 语义）
        let length: Int
        let line: Int     // 1 起
    }

    /// 查找：默认大小写不敏感；wholeWord 只匹配整词（拉丁词边界）。
    /// 在**原文**上用 NSString 的 `.caseInsensitive` 扫（UTF-16 单位），行号按 \n 计。
    /// 别改成"先 lowercased() 再扫"：`İ` 这类字符小写后会多一个码元，偏移落回
    /// 原文就错位，`replacingAll` 会越界抛 NSRangeException（v0.9.21 ⑦-1c 实测）。
    static func matches(text: String, query: String,
                        caseSensitive: Bool = false, wholeWord: Bool = false) -> [Match] {
        guard !query.isEmpty else { return [] }
        let haystack = text as NSString
        let needle = query as NSString
        var out: [Match] = []
        var searchRange = NSRange(location: 0, length: haystack.length)
        while searchRange.location <= haystack.length {
            let options: NSString.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
            let foundRange = haystack.range(of: needle as String,
                                            options: options,
                                            range: searchRange)
            if foundRange.location == NSNotFound || foundRange.length == 0 { break }
            let range = foundRange
            if range.length <= 0 { break }
            let prefix = haystack.substring(to: range.location)
            let line = prefix.components(separatedBy: "\n").count
            var accepted = true
            if wholeWord {
                let before = range.location > 0
                    ? Character(UnicodeScalar(haystack.character(at: range.location - 1)) ?? " ")
                    : " "
                let afterLocation = range.location + range.length
                let after = afterLocation < haystack.length
                    ? Character(UnicodeScalar(haystack.character(at: afterLocation)) ?? " ")
                    : " "
                if before.isLetter || after.isLetter { accepted = false }
            }
            if accepted {
                out.append(Match(offset: range.location, length: range.length, line: line))
            }
            searchRange = NSRange(location: range.location + max(1, range.length),
                                  length: haystack.length - range.location - max(1, range.length))
        }
        return out
    }

    /// 全部替换（沿用查找规则）；返回替换后的文本与次数。
    static func replacingAll(text: String, query: String, replacement: String,
                             caseSensitive: Bool = false,
                             wholeWord: Bool = false) -> (text: String, count: Int) {
        let found = matches(text: text, query: query,
                            caseSensitive: caseSensitive, wholeWord: wholeWord)
        guard !found.isEmpty else { return (text, 0) }
        let ns = text as NSString
        var out = ""
        var cursor = 0
        for match in found {
            out += ns.substring(with: NSRange(location: cursor,
                                              length: match.offset - cursor))
            out += replacement
            cursor = match.offset + match.length
        }
        out += ns.substring(from: cursor)
        return (out, found.count)
    }

    /// 替换第 `index` 个匹配（沿用查找规则）。返回替换后的文本与**新文本里**替换串的
    /// 范围（UTF-16 单位，给编辑器选中用）；没有那个匹配返回 nil。
    static func replacing(text: String, query: String, replacement: String, at index: Int,
                          caseSensitive: Bool = false,
                          wholeWord: Bool = false) -> (text: String, inserted: NSRange)? {
        let found = matches(text: text, query: query,
                            caseSensitive: caseSensitive, wholeWord: wholeWord)
        guard found.indices.contains(index) else { return nil }
        let match = found[index]
        let ns = text as NSString
        let head = ns.substring(to: match.offset)
        let tail = ns.substring(from: match.offset + match.length)
        return (head + replacement + tail,
                NSRange(location: (head as NSString).length,
                        length: (replacement as NSString).length))
    }

    struct Stats: Equatable, Sendable {
        let words: Int        // CJK 按字、拉丁按词
        let characters: Int   // 非空白字符
        let lines: Int
    }

    static func stats(_ text: String) -> Stats {
        var words = 0
        var characters = 0
        var inLatinWord = false
        for scalar in text.unicodeScalars {
            if scalar == "\n" { inLatinWord = false; continue }
            if scalar.properties.isWhitespace { inLatinWord = false; continue }
            characters += 1
            let isIdeographic = scalar.properties.generalCategory == .otherLetter
                && (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF
                    || scalar.value >= 0x3400 && scalar.value <= 0x4DBF)
            if isIdeographic {
                words += 1
                inLatinWord = false
            } else if scalar.properties.generalCategory == .lowercaseLetter
                || scalar.properties.generalCategory == .uppercaseLetter {
                if !inLatinWord { words += 1; inLatinWord = true }
            } else {
                inLatinWord = false
            }
        }
        let lines = text.isEmpty ? 1 : text.components(separatedBy: "\n").count
        return Stats(words: words, characters: characters, lines: lines)
    }
}
