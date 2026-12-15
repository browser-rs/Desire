import Foundation

/// 会话内查找的**纯逻辑**（v0.7.21；v0.9.24 ②-2 扩展字段；v0.9.25 ②-2 正则/全词/
/// 字段筛选）：面板查找条、桥 `/agent/find`、跨会话搜索共用同一口径。
/// 每条消息取最高优先级字段的一条命中（正文/结果 → 思考 → 引用 → 工具调用）。
nonisolated enum AgentMessageSearch {
    struct Hit: Equatable, Sendable {
        enum Field: String, Equatable, Sendable, CaseIterable {
            case content, reasoning, quoted, toolCall, toolResult
        }
        let messageID: UUID
        let field: Field
        let snippet: String
    }

    struct Query: Equatable, Sendable {
        enum Mode: String, Equatable, Sendable {
            case substring, regex
        }
        var text: String
        var mode: Mode = .substring
        var wholeWord: Bool = false
        var caseSensitive: Bool = false
        var fields: Set<Hit.Field>? = nil
    }

    enum QueryError: String, Error, Equatable {
        case empty = "query is empty"
        case patternTooLong = "regular expression is too long (limit 200 characters)"
        case unsafePattern = "regular expression contains nested quantifiers"
        case invalidPattern = "invalid regular expression"

        var message: String { rawValue }
    }

    static let maxPatternLength = 200

    static func snippet(in text: String, query: String, radius: Int = 32) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        guard let range = text.range(of: q, options: [.caseInsensitive]) else { return nil }
        return snippet(in: text, matchedRange: range, radius: radius)
    }

    /// 组合查询校验与编译：非法返回明确错误（桥/UI 不崩）。空 query 返回 .success(nil)。
    static func compiled(_ query: Query) -> Result<NSRegularExpression?, QueryError> {
        let q = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return .success(nil) }
        switch query.mode {
        case .substring:
            return .success(nil)
        case .regex:
            guard q.count <= maxPatternLength else { return .failure(.patternTooLong) }
            if hasNestedQuantifier(q) { return .failure(.unsafePattern) }
            let pattern = query.wholeWord ? "\\b(?:" + q + ")\\b" : q
            let options: NSRegularExpression.Options = query.caseSensitive ? [] : [.caseInsensitive]
            do {
                return .success(try NSRegularExpression(pattern: pattern, options: options))
            } catch {
                return .failure(.invalidPattern)
            }
        }
    }

    /// 简单防灾难性回溯：拒绝 `(…[+*]…)+/*/{` 形态的嵌套量词。
    static func hasNestedQuantifier(_ pattern: String) -> Bool {
        let chars = Array(pattern)
        var i = 0
        while i < chars.count {
            if chars[i] == "(" {
                var depth = 1
                var j = i + 1
                var hasQuantifierInside = false
                while j < chars.count, depth > 0 {
                    if chars[j] == "\\" { j += 2; continue }
                    if chars[j] == "(" { depth += 1 }
                    if chars[j] == ")" { depth -= 1 }
                    if depth > 0, chars[j] == "+" || chars[j] == "*" { hasQuantifierInside = true }
                    j += 1
                }
                if depth == 0, hasQuantifierInside, j < chars.count {
                    let after = chars[j]
                    if after == "+" || after == "*" || after == "{" { return true }
                }
            }
            i += 1
        }
        return false
    }

    /// 在 text 中找 query 的命中范围（内部 NSString 规则，返回 String.Index 范围供 snippet）。
    private static func matchRange(in text: String, query: Query,
                                   regex: NSRegularExpression?) -> Range<String.Index>? {
        let q = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        if query.mode == .regex {
            guard let regex else { return nil }
            guard let m = regex.firstMatch(in: text, options: [], range: full),
                  m.range.location != NSNotFound else { return nil }
            return Range(m.range, in: text)
        }
        var options: String.CompareOptions = []
        if !query.caseSensitive { options.insert(.caseInsensitive) }
        if !query.wholeWord {
            return text.range(of: q, options: options)
        }
        var searchStart = text.startIndex
        while searchStart < text.endIndex {
            guard let found = text.range(of: q, options: options, range: searchStart..<text.endIndex) else {
                return nil
            }
            let beforeOK: Bool = {
                guard found.lowerBound > text.startIndex else { return true }
                let prev = text[text.index(before: found.lowerBound)]
                return !(prev.isLetter || prev.isNumber || prev == "_")
            }()
            let afterOK: Bool = {
                guard found.upperBound < text.endIndex else { return true }
                let next = text[found.upperBound]
                return !(next.isLetter || next.isNumber || next == "_")
            }()
            if beforeOK && afterOK { return found }
            searchStart = text.index(after: found.lowerBound)
        }
        return nil
    }

    private static func snippet(in text: String, matchedRange: Range<String.Index>, radius: Int = 32) -> String {
        let ns = text as NSString
        let range = NSRange(matchedRange, in: text)
        let start = max(0, range.location - radius)
        let end = min(ns.length, NSMaxRange(range) + radius)
        var out = ns.substring(with: NSRange(location: start, length: end - start))
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        if start > 0 { out = "…" + out }
        if end < ns.length { out += "…" }
        return String(out.prefix(120))
    }

    private static func fields(for message: AgentMessage) -> [(Hit.Field, String)] {
        var out: [(Hit.Field, String)] = []
        if let content = message.content, !content.isEmpty {
            out.append((message.role == .tool ? .toolResult : .content, content))
        }
        if let reasoning = message.reasoning, !reasoning.isEmpty {
            out.append((.reasoning, reasoning))
        }
        if let excerpt = message.quoted?.excerpt, !excerpt.isEmpty {
            out.append((.quoted, excerpt))
        }
        if let calls = message.toolCalls, !calls.isEmpty {
            let haystack = calls.map { $0.function.name + " " + $0.function.arguments }
                .joined(separator: "\n")
            if !haystack.isEmpty { out.append((.toolCall, haystack)) }
        }
        return out
    }

    /// 结构化查询：正则/全词/大小写/字段筛选；每条消息最多一条命中。
    static func search(messages: [AgentMessage], query: Query) -> [Hit] {
        let regex: NSRegularExpression?
        switch compiled(query) {
        case .success(let r): regex = r
        case .failure: return []
        }
        let q = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var out: [Hit] = []
        for message in messages {
            for (field, haystack) in fields(for: message) {
                if let allowed = query.fields, !allowed.contains(field) { continue }
                guard let range = matchRange(in: haystack, query: query, regex: regex) else { continue }
                out.append(Hit(messageID: message.id, field: field,
                               snippet: snippet(in: haystack, matchedRange: range)))
                break
            }
        }
        return out
    }

    /// 扩展字段查找（旧签名，子串语义保持不变）。
    static func search(messages: [AgentMessage], query: String) -> [Hit] {
        search(messages: messages, query: Query(text: query))
    }

    static func matches(messages: [AgentMessage], query: String) -> [UUID] {
        search(messages: messages, query: query).map(\.messageID)
    }

    static func matches(messages: [AgentMessage], query: Query) -> [UUID] {
        search(messages: messages, query: query).map(\.messageID)
    }

    static func archivedMatches(messages: [AgentMessage], query: String,
                                excluding liveIDs: Set<UUID>) -> [AgentMessage] {
        let hits = Set(search(messages: messages, query: query)
            .map(\.messageID).filter { !liveIDs.contains($0) })
        return messages.filter { hits.contains($0.id) }
    }

    static func archivedMatches(messages: [AgentMessage], query: Query,
                                excluding liveIDs: Set<UUID>) -> [AgentMessage] {
        let hits = Set(search(messages: messages, query: query)
            .map(\.messageID).filter { !liveIDs.contains($0) })
        return messages.filter { hits.contains($0.id) }
    }

    /// 归档 + 活消息合并（v0.9.3 件 2-1）：归档在前（更早），按消息 id 去重，
    /// 活消息里同 id 的版本优先（它才是最新）。无归档时输出与只传活消息一致。
    static func merged(archived: [AgentMessage], live: [AgentMessage])
        -> [(message: AgentMessage, archived: Bool)] {
        var seen = Set<UUID>(live.map(\.id))
        var out: [(message: AgentMessage, archived: Bool)] = []
        for message in archived where seen.insert(message.id).inserted {
            out.append((message, true))
        }
        out.append(contentsOf: live.map { ($0, false) })
        return out
    }
}
