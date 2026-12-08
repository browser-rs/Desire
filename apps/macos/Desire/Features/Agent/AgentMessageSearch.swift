import Foundation

/// 会话内查找的**纯逻辑**（v0.7.21；Foundation-only 进 harness）。
/// 面板的查找条与桥 `/agent/find` 共用——命中口径只有一处。
nonisolated enum AgentMessageSearch {

    /// 命中消息 id（按会话顺序；大小写不敏感子串）。
    /// 只扫 `content`：纯工具调用消息在面板上是卡片、推理是折叠块，
    /// 对"找那句话"没有帮助（也避免命中噪音）。
    static func matches(messages: [AgentMessage], query: String) -> [UUID] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return messages.compactMap { message in
            guard let content = message.content,
                  !content.isEmpty,
                  content.lowercased().contains(q) else { return nil }
            return message.id
        }
    }

    /// 归档回合里的命中（v0.9.2 件 4）：压缩后旧消息不在 `messages` 里，
    /// 但"找那句话"仍应能找到。排除仍活跃的 id，避免同一条显示两次。
    static func archivedMatches(messages: [AgentMessage], query: String,
                                excluding liveIDs: Set<UUID>) -> [AgentMessage] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return messages.filter { message in
            guard !liveIDs.contains(message.id),
                  let content = message.content,
                  !content.isEmpty else { return false }
            return content.lowercased().contains(q)
        }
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
