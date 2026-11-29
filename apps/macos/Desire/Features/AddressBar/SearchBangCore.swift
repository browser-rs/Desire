import Foundation

/// **地址栏搜索引擎关键字（bangs）**（v0.8.87 批 2）：`gh rust async` →
/// GitHub 搜索、`ddg …` → DuckDuckGo、`yt …` → YouTube。
///
/// 与既有"引擎名当关键字"（`baidu 关键词`）共用同一入口：完整引擎名仍有效，
/// 短关键字（bang）另开一张内置表；自定义引擎名本身就是用户自定义 bang。
/// 纯逻辑进 tests/run.sh。
nonisolated struct SearchBang: Equatable, Identifiable, Sendable {
    /// 地址栏第一个词（小写）。
    var id: String
    /// 历史记录/建议里显示的名字。
    var name: String
    /// 搜索 URL 前缀（查询串按 URL 编码后直接拼接，同 SearchEngine）。
    var template: String
}

nonisolated enum SearchBangCore {

    /// 内置短关键字（避免与引擎全名冲突：引擎全名走既有路径）。
    static let builtins: [SearchBang] = [
        SearchBang(id: "gh", name: "GitHub",
                   template: "https://github.com/search?q="),
        SearchBang(id: "ddg", name: "DuckDuckGo",
                   template: "https://duckduckgo.com/?q="),
        SearchBang(id: "bd", name: "Baidu",
                   template: "https://www.baidu.com/s?wd="),
        SearchBang(id: "g", name: "Google",
                   template: "https://www.google.com/search?q="),
        SearchBang(id: "yt", name: "YouTube",
                   template: "https://www.youtube.com/results?search_query="),
        SearchBang(id: "wiki", name: "Wikipedia",
                   template: "https://zh.wikipedia.org/w/index.php?search="),
        SearchBang(id: "npm", name: "npm",
                   template: "https://www.npmjs.com/search?q="),
        SearchBang(id: "so", name: "Stack Overflow",
                   template: "https://stackoverflow.com/search?q="),
    ]

    /// 第一个词命中 bang 且有余下查询 → 返回 (bang, query)；否则 nil
    /// （裸 `gh` 不命中，按普通搜索处理——与引擎关键字同约定）。
    static func match(_ input: String, custom: [SearchBang] = []) -> (bang: SearchBang, query: String)? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = text.firstIndex(where: { $0 == " " }) else { return nil }
        let word = String(text[..<space]).lowercased()
        let query = String(text[text.index(after: space)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, !query.isEmpty else { return nil }
        if let bang = (builtins + custom).first(where: { $0.id == word }) {
            return (bang, query)
        }
        return nil
    }

    /// 自定义 bang 校验（供设置页将来用）：关键字 1–16 位小写字母/数字/-，
    /// 模板必须 http(s) 且不含空白。
    static func validationError(_ bang: SearchBang) -> String? {
        let id = bang.id.lowercased()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard !id.isEmpty, id.count <= 16,
              id.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return "keyword must be 1-16 chars (a-z, 0-9, -)"
        }
        let template = bang.template
        guard (template.hasPrefix("https://") || template.hasPrefix("http://")),
              template.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return "template must start with http(s):// and contain no spaces"
        }
        return nil
    }
}
