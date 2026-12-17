import Foundation

/// 会话归档（被压缩/裁剪挪进伴生 `.archive.json` 的早期轮次）的纯逻辑：
/// 过滤、统计、预览清洗、恢复合并计划与归档 key 校验。v0.9.27 ②-1。
enum AgentArchiveCore {
    static let maxPreview = 200
    static let maxBridgeMessages = 200

    struct Stats: Equatable, Sendable {
        let total: Int
        let user: Int
        let assistant: Int
        let tool: Int
        let oldest: Date?
        let newest: Date?
    }

    struct RestorePlan: Sendable {
        let messages: [AgentMessage]
        /// 归档里真正新增进当前会话的条数（已存在于 live 的同 id 条目不重复计）。
        let restoredCount: Int
        let skippedDuplicateIDs: [UUID]
    }

    /// 大小写不敏感匹配正文/思考/工具名/工具参数/工具调用参数。
    static func filter(_ messages: [AgentMessage], query: String) -> [AgentMessage] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return messages }
        let lowered = key.lowercased()
        return messages.filter { message in
            if let content = message.content, content.lowercased().contains(lowered) { return true }
            if let reasoning = message.reasoning, reasoning.lowercased().contains(lowered) { return true }
            if let toolName = message.toolName, toolName.lowercased().contains(lowered) { return true }
            if let calls = message.toolCalls {
                for call in calls {
                    if call.function.name.lowercased().contains(lowered)
                        || call.function.arguments.lowercased().contains(lowered) {
                        return true
                    }
                }
            }
            return false
        }
    }

    static func stats(_ messages: [AgentMessage]) -> Stats {
        var user = 0
        var assistant = 0
        var tool = 0
        var oldest: Date?
        var newest: Date?
        for message in messages {
            switch message.role {
            case .user: user += 1
            case .assistant: assistant += 1
            case .tool: tool += 1
            case .system: break
            }
            if oldest == nil || message.createdAt < oldest! { oldest = message.createdAt }
            if newest == nil || message.createdAt > newest! { newest = message.createdAt }
        }
        return Stats(total: messages.count, user: user, assistant: assistant, tool: tool,
                     oldest: oldest, newest: newest)
    }

    /// 归档条目的可读正文（正文优先，其次思考/工具调用/工具名）。仅供预览与复制，
    /// 不含任何持久化字段。
    static func messageText(_ message: AgentMessage) -> String {
        if let content = message.content,
           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return content
        }
        if let reasoning = message.reasoning,
           !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return reasoning
        }
        if let calls = message.toolCalls, !calls.isEmpty {
            return calls.map { "\($0.function.name)(\($0.function.arguments))" }
                .joined(separator: " ")
        }
        return message.toolName ?? ""
    }

    /// 清洗换行/连续空白并截断到 `maxChars`（含省略号）。
    static func preview(_ message: String, maxChars: Int = maxPreview) -> String {
        guard maxChars > 0 else { return "" }
        let collapsed = message.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard collapsed.count > maxChars else { return collapsed }
        return String(collapsed.prefix(max(0, maxChars - 1))) + "…"
    }

    /// 归档在前按 createdAt 稳定升序、live 按原顺序在后；同 id 只留首次出现
    /// （归档优先），被跳过的重复 id 记入 skippedDuplicateIDs。
    static func restorePlan(archived: [AgentMessage], live: [AgentMessage]) -> RestorePlan {
        var seen = Set<UUID>()
        var skipped: [UUID] = []
        var skippedSet = Set<UUID>()
        func noteSkip(_ id: UUID) {
            if skippedSet.insert(id).inserted { skipped.append(id) }
        }
        let liveIDs = Set(live.map(\.id))
        let sortedArchived = archived.enumerated().sorted { lhs, rhs in
            if lhs.element.createdAt != rhs.element.createdAt {
                return lhs.element.createdAt < rhs.element.createdAt
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
        var merged: [AgentMessage] = []
        var restored = 0
        for message in sortedArchived {
            if seen.insert(message.id).inserted {
                merged.append(message)
                if !liveIDs.contains(message.id) { restored += 1 }
            } else {
                noteSkip(message.id)
            }
        }
        for message in live {
            if seen.insert(message.id).inserted {
                merged.append(message)
            } else {
                noteSkip(message.id)
            }
        }
        return RestorePlan(messages: merged, restoredCount: restored, skippedDuplicateIDs: skipped)
    }

    static func archiveKey(for id: UUID) -> String {
        "conversation-\(id.uuidString).archive"
    }

    static func isArchiveKey(_ key: String) -> Bool {
        let prefix = "conversation-"
        let suffix = ".archive"
        guard key.hasPrefix(prefix), key.hasSuffix(suffix) else { return false }
        let start = key.index(key.startIndex, offsetBy: prefix.count)
        let end = key.index(key.endIndex, offsetBy: -suffix.count)
        guard start < end else { return false }
        return UUID(uuidString: String(key[start..<end])) != nil
    }

    /// 归档备份文件在 `DiskStore.directory` 下的文件名（主文件是 `<key>.json`，
    /// 备份是 `<key>.json.bak`）。非归档 key 返回 nil。
    static func backupKey(for key: String) -> String? {
        guard isArchiveKey(key) else { return nil }
        return key + ".json.bak"
    }
}

/// 归档恢复/清理失败原因（面向 UI 与桥的稳定错误文案）。
enum ArchiveRestoreError: LocalizedError, Equatable {
    case noConversation
    case noArchive
    case writeFailed
    case staleSelection
    case noRoom
    case restoreOverBudget

    var code: String {
        switch self {
        case .noConversation: "no-conversation"
        case .noArchive: "archive-empty"
        case .writeFailed: "write-failed"
        case .staleSelection: "stale-selection"
        case .noRoom: "no-room"
        case .restoreOverBudget: "restore-over-budget"
        }
    }

    var errorDescription: String? {
        switch self {
        case .noConversation: String(localized: "No active conversation")
        case .noArchive: String(localized: "No archived turns for this conversation")
        case .writeFailed: String(localized: "Could not write the archive backup")
        case .staleSelection:
            CompactionContinuityCore.RestorePlanError.staleSelection.message
        case .noRoom:
            CompactionContinuityCore.RestorePlanError.noRoom.message
        case .restoreOverBudget:
            CompactionContinuityCore.RestorePlanError.restoreOverBudget.message
        }
    }
}
