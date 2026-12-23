import Foundation

/// 侧栏会话全文搜索服务（v0.9.51 A-22）：主线程构造轻量文档快照，后台 detached
/// 执行 `AgentConversationSearchCore`，不持久化索引、不触碰会话归档内容。
@MainActor
enum AgentConversationSearchService {
    static func search(query raw: String, store: ConversationStore,
                       limit: Int = AgentConversationSearchCore.maxConversations)
        async -> Result<AgentConversationSearchCore.Outcome, AgentConversationSearchCore.Failure> {
        let query = AgentConversationSearchCore.cleanQuery(raw)
        if query.count < AgentConversationSearchCore.minQueryChars { return .failure(.queryTooShort) }
        if query.count > AgentConversationSearchCore.maxQueryChars { return .failure(.queryTooLong) }
        var docs: [AgentConversationSearchCore.Document] = []
        docs.reserveCapacity(store.conversations.count)
        for conv in store.conversations {
            let live = conv.messages.compactMap { message -> AgentConversationSearchCore.Message? in
                guard let content = message.content, !content.isEmpty else { return nil }
                return .init(id: message.id, role: message.role.rawValue, content: content)
            }
            let archived = store.archivedMessages(for: conv.id).compactMap { message -> AgentConversationSearchCore.Message? in
                guard let content = message.content, !content.isEmpty else { return nil }
                return .init(id: message.id, role: message.role.rawValue, content: content)
            }
            docs.append(.init(conversationID: conv.id, title: conv.title,
                              updatedAt: conv.updatedAt, messages: live, archived: archived))
        }
        let snapshot = docs
        return await Task.detached(priority: .userInitiated) {
            AgentConversationSearchCore.search(query: query, documents: snapshot,
                                               maxConversations: limit)
        }.value
    }

    static func payload(_ outcome: AgentConversationSearchCore.Outcome) -> [String: Any] {
        [
            "ok": true,
            "query": outcome.query,
            "totalMatches": outcome.totalMatches,
            "truncated": outcome.truncated,
            "scannedConversations": outcome.scannedConversations,
            "archiveUnavailable": outcome.archiveUnavailable,
            "results": outcome.results.map { result -> [String: Any] in
                [
                    "conversationID": result.conversationID.uuidString,
                    "title": result.title,
                    "updatedAt": ISO8601DateFormatter().string(from: result.updatedAt),
                    "titleHit": result.titleHit,
                    "messageHitCount": result.messageHitCount,
                    "hits": result.hits.map { hit -> [String: Any] in
                        var d: [String: Any] = [
                            "role": hit.role,
                            "snippet": hit.snippet,
                            "matchKind": hit.matchKind.rawValue,
                        ]
                        if let id = hit.messageID { d["messageID"] = id.uuidString }
                        if let range = hit.matchRange {
                            d["matchRangeLocation"] = range.lowerBound
                            d["matchRangeLength"] = range.count
                        }
                        return d
                    },
                ]
            },
        ]
    }
}
