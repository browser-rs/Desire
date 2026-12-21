import Foundation

/// 一轮对话（用户消息 + 其后的助手/工具消息）的大纲条目。
///
/// 供聊天消息折叠条与左侧消息条共用；只做派生，不保存/不修改消息。
nonisolated struct AgentConversationTurn: Identifiable, Equatable, Sendable {
    /// 该轮首条消息的 id（通常即用户消息 id；用于滚动锚点与折叠状态键）。
    let id: UUID
    let userMessageID: UUID?
    let messageIDs: [UUID]
    let userPreview: String
    let replyPreview: String
    let replyMessageID: UUID?
    let messageCount: Int
    let toolCallCount: Int
    let startedAt: Date?
    let endedAt: Date?

    /// 该轮耗时（首条到最后一条消息，秒；缺时间戳时为 0）。
    var elapsed: TimeInterval {
        guard let startedAt, let endedAt else { return 0 }
        return max(0, endedAt.timeIntervalSince(startedAt))
    }
}

/// 聊天消息分组 / 预览 / 消息条派生逻辑（Foundation-only，进 harness）。
nonisolated enum AgentConversationOutlineCore {
    static let previewLimit = 240
    /// 预览只扫原文前这么多字符：长回答/长工具结果不因大纲每帧全文扫描。
    static let previewScanLimit = 960

    /// 按用户消息切轮：每条用户消息开启新一轮；最前面若没有用户消息，
    /// 首个助手/工具消息组单列一轮（`userMessageID == nil`）。系统消息不参与。
    static func turns(from messages: [AgentMessage]) -> [AgentConversationTurn] {
        guard !messages.isEmpty else { return [] }
        var groups: [[AgentMessage]] = []
        var current: [AgentMessage] = []
        for message in messages where message.role != .system {
            if message.role == .user, !current.isEmpty {
                groups.append(current)
                current = []
            }
            current.append(message)
        }
        if !current.isEmpty { groups.append(current) }
        return groups.map(makeTurn)
    }

    private static func makeTurn(_ group: [AgentMessage]) -> AgentConversationTurn {
        guard let first = group.first, let last = group.last else {
            return AgentConversationTurn(
                id: UUID(), userMessageID: nil, messageIDs: [],
                userPreview: "", replyPreview: "", replyMessageID: nil,
                messageCount: 0, toolCallCount: 0, startedAt: nil, endedAt: nil)
        }
        var userMessage: AgentMessage?
        var lastAssistantWithText: AgentMessage?
        var lastWithText: AgentMessage?
        var toolResultCount = 0
        var declaredToolCalls = 0
        for message in group {
            if message.role == .user, userMessage == nil { userMessage = message }
            if message.role == .tool { toolResultCount += 1 }
            if let calls = message.toolCalls { declaredToolCalls += calls.count }
            // 回复预览只取非用户消息：仅用户消息的轮没有回复（不能把提问当回答）。
            if message.role != .user, hasVisibleText(message.content) {
                lastWithText = message
                if message.role == .assistant { lastAssistantWithText = message }
            }
        }
        let reply = lastAssistantWithText ?? lastWithText
        return AgentConversationTurn(
            id: first.id,
            userMessageID: userMessage?.id,
            messageIDs: group.map(\.id),
            userPreview: preview(userMessage?.content),
            replyPreview: preview(reply?.content),
            replyMessageID: reply?.id,
            messageCount: group.count,
            toolCallCount: max(toolResultCount, declaredToolCalls),
            startedAt: first.createdAt,
            endedAt: last.createdAt)
    }

    /// 单行预览：折叠空白、截断到 `limit` 字素（超限补省略号）。先截原文扫描窗口，
    /// 避免每帧对超长消息做全文 whitespace split。
    static func preview(_ raw: String?, limit: Int = previewLimit) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        let head = raw.prefix(previewScanLimit)
        let collapsed = head.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !collapsed.isEmpty else { return "" }
        if collapsed.count > limit {
            let cut = String(collapsed.prefix(limit))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return cut + "…"
        }
        return collapsed
    }

    private static func hasVisibleText(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.contains { !$0.isWhitespace }
    }

    /// 消息所属那一轮的首条消息 id（用于查找/跳转前展开折叠的轮）。
    static func turnID(containing messageID: UUID,
                       in turns: [AgentConversationTurn]) -> UUID? {
        turns.first(where: { $0.messageIDs.contains(messageID) })?.id
    }

    /// 耗时文案（1 秒以下返回 nil——由调用方回退为"Response"）。
    static func durationText(_ seconds: TimeInterval) -> String? {
        let total = Int(seconds.rounded(.down))
        guard total >= 1 else { return nil }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: String(localized: "%lldh %lldm"),
                          Int64(hours), Int64(minutes))
        }
        if minutes > 0 {
            return String(format: String(localized: "%lldm %llds"),
                          Int64(minutes), Int64(secs))
        }
        return String(format: String(localized: "%llds"), Int64(secs))
    }
}
