import Foundation

/// 跨会话草稿/排队消息集中管理纯逻辑（v0.9.49 A-20，Foundation-only 进 harness）。
/// 只输出截断文本与计数；不读取/输出图片 base64 或附件正文。
nonisolated enum AgentConversationDraftCenterCore {
    static let maxItems = 200
    static let maxDraftPreview = 120
    static let maxQueuedPreview = 80
    static let maxQueuedItemsPerConversation = 3

    enum ClearMode: String, Equatable, Sendable {
        case draft, queue, all
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidMode
        case noDraft

        var code: String {
            switch self {
            case .invalidMode: return "invalid-mode"
            case .noDraft: return "no-draft"
            }
        }
    }

    struct QueuedPreview: Equatable, Sendable {
        var textPreview: String
        var imageCount: Int
        var attachmentCount: Int
        var hasQuote: Bool
        var origin: String
    }

    struct Summary: Identifiable, Equatable, Sendable {
        var id: UUID { conversationID }
        var conversationID: UUID
        var title: String
        var updatedAt: Date
        var draftUpdatedAt: Date?
        var hasDraft: Bool
        var draftPreview: String?
        var draftImageCount: Int
        var draftAttachmentCount: Int
        var queuedCount: Int
        var queued: [QueuedPreview]
        var hasAnything: Bool { hasDraft || queuedCount > 0 }
    }

    struct Cleared: Sendable {
        var conversationID: UUID
        var draftCleared: Bool
        var queuedCleared: Int
        var updated: Conversation
    }

    private static func clipped(_ raw: String, _ maxChars: Int) -> String {
        let cleaned = raw.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.count <= maxChars ? cleaned : String(cleaned.prefix(maxChars))
    }

    private static func draftNonEmpty(_ draft: AgentInputDraft?) -> Bool {
        guard let draft else { return false }
        if !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if draft.quoted != nil { return true }
        if !(draft.images ?? []).isEmpty { return true }
        if !(draft.attachments ?? []).isEmpty { return true }
        return false
    }

    private static func draftPreview(_ draft: AgentInputDraft) -> String? {
        let text = clipped(draft.text, maxDraftPreview)
        if !text.isEmpty { return text }
        var flags: [String] = []
        if !(draft.images ?? []).isEmpty { flags.append("[image]") }
        if !(draft.attachments ?? []).isEmpty { flags.append("[attachment]") }
        if draft.quoted != nil { flags.append("[quoted]") }
        return flags.isEmpty ? nil : flags.joined(separator: " ")
    }

    private static func queuedPreview(records: [AgentQueuedDraft], legacy: [String]) -> [QueuedPreview] {
        if !records.isEmpty {
            return records.prefix(maxQueuedItemsPerConversation).map { r in
                QueuedPreview(textPreview: clipped(r.text, maxQueuedPreview),
                              imageCount: (r.images ?? []).count,
                              attachmentCount: (r.attachments ?? []).count,
                              hasQuote: r.quote != nil, origin: r.origin)
            }
        }
        return legacy.prefix(maxQueuedItemsPerConversation).map { text in
            QueuedPreview(textPreview: clipped(text, maxQueuedPreview),
                          imageCount: 0, attachmentCount: 0,
                          hasQuote: false, origin: "user")
        }
    }

    static func summary(for conversation: Conversation) -> Summary? {
        let hasDraft = draftNonEmpty(conversation.inputDraft)
        let records = conversation.queuedDraftRecords ?? []
        let legacy = conversation.queuedMessages ?? []
        let queuedCount = !records.isEmpty ? records.count : legacy.count
        guard hasDraft || queuedCount > 0 else { return nil }
        let preview = conversation.inputDraft.map(draftPreview) ?? nil
        let queuedPreviews = queuedCount > 0 ? queuedPreview(records: records, legacy: legacy) : []
        let draftTime = conversation.inputDraft?.updatedAt
        let queueTime = records.compactMap(\.createdAt).max()
        let draftUpdated = [draftTime, queueTime].compactMap { $0 }.max()
        return Summary(conversationID: conversation.id, title: conversation.title,
                       updatedAt: conversation.updatedAt, draftUpdatedAt: draftUpdated,
                       hasDraft: hasDraft, draftPreview: preview,
                       draftImageCount: (conversation.inputDraft?.images ?? []).count,
                       draftAttachmentCount: (conversation.inputDraft?.attachments ?? []).count,
                       queuedCount: queuedCount, queued: queuedPreviews)
    }

    static func summaries(from conversations: [Conversation], query: String = "",
                          profileID: UUID? = nil, allProfiles: Bool = false) -> [Summary] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let scoped = conversations.filter { conv in
            guard conv.deletedAt == nil else { return false }
            if allProfiles { return true }
            return conv.profileID == profileID
        }
        var out: [Summary] = []
        for conv in scoped {
            guard let item = summary(for: conv) else { continue }
            if !key.isEmpty {
                var hay = item.title + "\n" + (item.draftPreview ?? "")
                hay += "\n" + item.queued.map(\.textPreview).joined(separator: "\n")
                guard hay.lowercased().contains(key) else { continue }
            }
            out.append(item)
        }
        out.sort {
            let a = $0.draftUpdatedAt ?? $0.updatedAt
            let b = $1.draftUpdatedAt ?? $1.updatedAt
            if a != b { return a > b }
            return $0.conversationID.uuidString < $1.conversationID.uuidString
        }
        return Array(out.prefix(maxItems))
    }

    static func clear(_ conversation: Conversation, mode: ClearMode) -> Result<Cleared, Failure> {
        var updated = conversation
        var draftCleared = false
        var queuedCleared = 0
        switch mode {
        case .draft:
            guard draftNonEmpty(conversation.inputDraft) else { return .failure(.noDraft) }
            updated.inputDraft = nil
            draftCleared = true
        case .queue:
            let records = conversation.queuedDraftRecords ?? []
            let legacy = conversation.queuedMessages ?? []
            let count = !records.isEmpty ? records.count : legacy.count
            guard count > 0 else { return .failure(.noDraft) }
            updated.queuedDraftRecords = nil
            updated.queuedMessages = nil
            queuedCleared = count
        case .all:
            let records = conversation.queuedDraftRecords ?? []
            let legacy = conversation.queuedMessages ?? []
            let count = !records.isEmpty ? records.count : legacy.count
            let hadDraft = draftNonEmpty(conversation.inputDraft)
            guard hadDraft || count > 0 else { return .failure(.noDraft) }
            updated.inputDraft = nil
            updated.queuedDraftRecords = nil
            updated.queuedMessages = nil
            draftCleared = hadDraft
            queuedCleared = count
        }
        return .success(Cleared(conversationID: conversation.id, draftCleared: draftCleared,
                                queuedCleared: queuedCleared, updated: updated))
    }
}
