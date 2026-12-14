import Foundation

/// 会话内查找的**纯逻辑**（v0.7.21；v0.9.24 ②-2 扩展字段）：面板查找条与桥
/// `/agent/find` 共用——命中口径只有一处。
/// 搜索范围：消息正文、思考过程、引用摘录、工具调用名/参数、工具结果；每条消息取
/// 最高优先级字段的一条命中（正文/结果 → 思考 → 引用 → 工具调用）。
nonisolated enum AgentMessageSearch {
    struct Hit: Equatable, Sendable {
        enum Field: String, Equatable, Sendable {
            case content, reasoning, quoted, toolCall, toolResult
        }
        let messageID: UUID
        let field: Field
        let snippet: String
    }

    static func snippet(in text: String, query: String, radius: Int = 32) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        let ns = text as NSString
        guard let swiftRange = text.range(of: q, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(swiftRange, in: text)
        let start = max(0, range.location - radius)
        let end = min(ns.length, NSMaxRange(range) + radius)
        var out = ns.substring(with: NSRange(location: start, length: end - start))
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        if start > 0 { out = "…" + out }
        if end < ns.length { out += "…" }
        return String(out.prefix(120))
    }

    /// 扩展字段查找：每条消息最多一条（按字段优先级）。
    static func search(messages: [AgentMessage], query: String) -> [Hit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var out: [Hit] = []
        for message in messages {
            let toolResult = message.role == .tool
            if let content = message.content, !content.isEmpty,
               let snippet = snippet(in: content, query: q) {
                out.append(Hit(messageID: message.id,
                               field: toolResult ? .toolResult : .content,
                               snippet: snippet))
                continue
            }
            if let reasoning = message.reasoning, !reasoning.isEmpty,
               let snippet = snippet(in: reasoning, query: q) {
                out.append(Hit(messageID: message.id, field: .reasoning, snippet: snippet))
                continue
            }
            if let excerpt = message.quoted?.excerpt, !excerpt.isEmpty,
               let snippet = snippet(in: excerpt, query: q) {
                out.append(Hit(messageID: message.id, field: .quoted, snippet: snippet))
                continue
            }
            if let calls = message.toolCalls, !calls.isEmpty {
                for call in calls {
                    let haystack = call.function.name + " " + call.function.arguments
                    if let snippet = snippet(in: haystack, query: q) {
                        out.append(Hit(messageID: message.id, field: .toolCall, snippet: snippet))
                        break
                    }
                }
            }
        }
        return out
    }

    /// 命中消息 id（按会话顺序；大小写不敏感子串）。
    static func matches(messages: [AgentMessage], query: String) -> [UUID] {
        search(messages: messages, query: query).map(\.messageID)
    }

    /// 归档回合里的命中（v0.9.2 件 4；v0.9.24 ②-2 同口径扩字段）。
    static func archivedMatches(messages: [AgentMessage], query: String,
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
