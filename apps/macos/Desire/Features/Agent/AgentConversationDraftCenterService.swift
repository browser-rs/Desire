import Foundation

/// 草稿中心服务（v0.9.49 A-20）：只读汇总 + 活跃会话保护 + 非活跃会话安全丢弃。
@MainActor
enum AgentConversationDraftCenterService {
    struct LiveInfo: Equatable {
        var window: String
        var busy: Bool
    }

    enum Failure: LocalizedError, Equatable {
        case confirmRequired
        case conversationNotFound
        case conversationActive(String)
        case noDraft
        case invalidMode
        case writeFailed

        var code: String {
            switch self {
            case .confirmRequired: return "confirm-required"
            case .conversationNotFound: return "conversation-not-found"
            case .conversationActive: return "conversation-active"
            case .noDraft: return "no-draft"
            case .invalidMode: return "invalid-mode"
            case .writeFailed: return "write-failed"
            }
        }

        var errorDescription: String? {
            switch self {
            case .confirmRequired: return String(localized: "Confirmation is required to discard a draft.")
            case .conversationNotFound: return String(localized: "That conversation no longer exists.")
            case .conversationActive(let window): return String(format: String(localized: "This conversation is open in %@ — clear it there."), window)
            case .noDraft: return String(localized: "That conversation has no matching draft or queued messages.")
            case .invalidMode: return String(localized: "Invalid discard mode.")
            case .writeFailed: return String(localized: "Could not save the conversation.")
            }
        }
    }

    struct SnapshotRow: Equatable {
        var summary: AgentConversationDraftCenterCore.Summary
        var live: LiveInfo?
    }

    static func liveInfo(for conversationID: UUID) -> LiveInfo? {
        for entry in AgentScheduler.shared.liveSessions() {
            guard let store = entry.store, store.conversationId == conversationID else { continue }
            let label = entry.windowTitle?.isEmpty == false ? entry.windowTitle! : entry.displayLabel
            return LiveInfo(window: label, busy: store.isProcessing)
        }
        return nil
    }

    static func snapshot(conversationStore: ConversationStore, query: String = "",
                         profileID: UUID? = nil, allProfiles: Bool = false) -> [SnapshotRow] {
        let items = AgentConversationDraftCenterCore.summaries(
            from: conversationStore.conversations, query: query,
            profileID: profileID, allProfiles: allProfiles)
        return items.map { SnapshotRow(summary: $0, live: liveInfo(for: $0.conversationID)) }
    }

    static func discard(conversationStore: ConversationStore, conversationID: UUID,
                        modeRaw: String, confirm: Bool) -> Result<AgentConversationDraftCenterCore.Cleared, Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let mode = AgentConversationDraftCenterCore.ClearMode(rawValue: modeRaw) else {
            return .failure(.invalidMode)
        }
        guard let conv = conversationStore.conversation(for: conversationID) else {
            return .failure(.conversationNotFound)
        }
        if let live = liveInfo(for: conversationID) {
            return .failure(.conversationActive(live.window))
        }
        switch AgentConversationDraftCenterCore.clear(conv, mode: mode) {
        case .failure(.noDraft): return .failure(.noDraft)
        case .failure(.invalidMode): return .failure(.invalidMode)
        case .success(let cleared):
            conversationStore.saveWithBackup(cleared.updated)
            DiskStore.flushSync()
            guard let readBack = DiskStore.load(Conversation.self, key: "conversation-\(conversationID.uuidString)"),
                  readBack.inputDraft == cleared.updated.inputDraft,
                  readBack.queuedDraftRecords == cleared.updated.queuedDraftRecords,
                  readBack.queuedMessages == cleared.updated.queuedMessages else {
                // 回读失败：内存保持完整旧值（下一次保存前不破坏磁盘旧有效数据/.bak）。
                conversationStore.save(conv)
                return .failure(.writeFailed)
            }
            return .success(cleared)
        }
    }
}
