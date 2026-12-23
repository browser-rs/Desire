import Foundation

/// 侧栏会话全文搜索纯逻辑（v0.9.51 A-22，Foundation-only 进 harness）。
/// 与工具/桥既有 `ConversationStore.search` 不同：返回消息级 `messageID`、
/// 角色、snippet 高亮范围与按会话分组的命中列表，供侧栏直接跳转定位。
nonisolated enum AgentConversationSearchCore {
    static let minQueryChars = 2
    static let maxQueryChars = 120
    static let maxConversations = 30
    static let maxHitsPerConversation = 3
    static let maxHitCountPerConversation = 99
    static let maxTotalMatches = 999
    static let snippetRadius = 60

    enum Failure: Error, Equatable, Sendable {
        case queryTooShort
        case queryTooLong

        var code: String {
            switch self {
            case .queryTooShort: return "query-too-short"
            case .queryTooLong: return "query-too-long"
            }
        }
    }

    struct Message: Equatable, Sendable {
        var id: UUID
        var role: String
        var content: String

        init(id: UUID, role: String, content: String) {
            self.id = id
            self.role = role
            self.content = content
        }
    }

    struct Document: Equatable, Sendable {
        var conversationID: UUID
        var title: String
        var updatedAt: Date
        var messages: [Message]
        var archived: [Message]

        init(conversationID: UUID, title: String, updatedAt: Date,
             messages: [Message], archived: [Message] = []) {
            self.conversationID = conversationID
            self.title = title
            self.updatedAt = updatedAt
            self.messages = messages
            self.archived = archived
        }
    }

    enum MatchKind: String, Equatable, Sendable {
        case title, message, archive
    }

    struct Hit: Equatable, Sendable {
        var messageID: UUID?
        var role: String
        var snippet: String
        var matchKind: MatchKind
        /// UTF-16 offsets into `snippet` for the matched query (safe for highlighting).
        var matchRange: Range<Int>?
    }

    struct ConversationResult: Equatable, Sendable {
        var conversationID: UUID
        var title: String
        var updatedAt: Date
        var titleHit: Bool
        var messageHitCount: Int
        var hits: [Hit]
    }

    struct Outcome: Equatable, Sendable {
        var query: String
        var results: [ConversationResult]
        var totalMatches: Int
        var truncated: Bool
        var scannedConversations: Int
        var archiveUnavailable: Int
    }

    static func cleanQuery(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let compareOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    static func search(query raw: String, documents: [Document],
                       maxConversations limit: Int = maxConversations,
                       excluding excludedID: UUID? = nil,
                       archiveUnavailable: Int = 0) -> Result<Outcome, Failure> {
        let query = cleanQuery(raw)
        guard query.count >= minQueryChars else { return .failure(.queryTooShort) }
        guard query.count <= maxQueryChars else { return .failure(.queryTooLong) }
        let cap = max(1, min(limit, 60))
        var results: [ConversationResult] = []
        var total = 0
        var truncated = false
        var scanned = 0
        for doc in documents {
            if let excludedID, doc.conversationID == excludedID { continue }
            scanned += 1
            let titleHit = !doc.title.isEmpty
                && doc.title.range(of: query, options: compareOptions) != nil
            var hits: [Hit] = []
            var count = 0
            func scan(_ list: [Message], kind: MatchKind) {
                for message in list.reversed() {
                    let content = message.content
                    guard !content.isEmpty,
                          let snippet = makeSnippet(content: content, query: query) else { continue }
                    if count < maxHitCountPerConversation { count += 1 }
                    if hits.count < maxHitsPerConversation {
                        hits.append(Hit(messageID: message.id, role: message.role,
                                        snippet: snippet.text, matchKind: kind,
                                        matchRange: snippet.range))
                    }
                }
            }
            scan(doc.messages, kind: .message)
            if hits.count < maxHitsPerConversation || count < maxHitCountPerConversation {
                scan(doc.archived, kind: .archive)
            }
            if count >= maxHitCountPerConversation { truncated = true }
            guard titleHit || count > 0 else { continue }
            results.append(ConversationResult(conversationID: doc.conversationID,
                                              title: doc.title, updatedAt: doc.updatedAt,
                                              titleHit: titleHit, messageHitCount: count,
                                              hits: hits))
            total = min(maxTotalMatches, total + count)
        }
        results.sort { a, b in
            if a.titleHit != b.titleHit { return a.titleHit }
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            return a.conversationID.uuidString < b.conversationID.uuidString
        }
        if results.count > cap {
            results = Array(results.prefix(cap))
            truncated = true
        }
        return .success(Outcome(query: query, results: results, totalMatches: total,
                                truncated: truncated, scannedConversations: scanned,
                                archiveUnavailable: archiveUnavailable))
    }

    /// Builds a ±radius UTF-16 snippet around the first case/diacritic-insensitive
    /// match, expanding to composed-character boundaries and returning offsets
    /// relative to the final snippet (including any leading ellipsis).
    static func makeSnippet(content: String, query: String,
                            radius: Int = snippetRadius) -> (text: String, range: Range<Int>)? {
        let ns = content as NSString
        let full = NSRange(location: 0, length: ns.length)
        let match = ns.range(of: query, options: compareOptions, range: full)
        guard match.location != NSNotFound, match.length > 0 else { return nil }
        var start = max(0, match.location - radius)
        if start > 0 { start = ns.rangeOfComposedCharacterSequence(at: start).location }
        var end = min(ns.length, NSMaxRange(match) + radius)
        if end < ns.length {
            let seq = ns.rangeOfComposedCharacterSequence(at: max(0, end - 1))
            end = min(ns.length, NSMaxRange(seq))
        }
        if end < start { end = start }
        let core = ns.substring(with: NSRange(location: start, length: end - start))
        let prefix = start > 0 ? "…" : ""
        let suffix = end < ns.length ? "…" : ""
        let text = prefix + core + suffix
        let prefixLen = (prefix as NSString).length
        let rangeStart = prefixLen + (match.location - start)
        let rangeEnd = min((text as NSString).length, rangeStart + match.length)
        guard rangeEnd > rangeStart else { return nil }
        return (text, rangeStart..<rangeEnd)
    }
}
