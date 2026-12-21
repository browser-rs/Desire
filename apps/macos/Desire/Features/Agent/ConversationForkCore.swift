import Foundation

/// 会话 fork 谱系纯逻辑（v0.9.46 A-18，Foundation-only）。
///
/// 只使用 `Conversation.forkOrigin`（v0.9.46 新增 Optional）；旧版 fork（仅标题
/// 前缀/系统说明）不推断来源。缺父/回收站父/循环坏数据都不崩、不修改数据。
nonisolated enum ConversationForkCore {
    static let maxDepth = 64

    enum Failure: String, Error, Equatable, Sendable {
        case invalidMessage = "message-not-found"
        case invalidInput = "invalid-input"
    }

    struct ParentRef: Equatable, Sendable {
        let id: UUID
        let title: String
    }

    struct SiblingRef: Equatable, Sendable {
        let id: UUID
        let title: String
        let createdAt: Date
        let forkedAt: Date?
    }

    struct LineageSummary: Equatable, Sendable {
        let currentID: UUID
        let parent: ParentRef?
        let parentMissing: Bool
        let rootID: UUID
        let depth: Int
        let truncated: Bool
        let hasCycle: Bool
        let siblingIndex: Int?
        let siblingCount: Int
        let siblings: [SiblingRef]
        let childrenCount: Int
        let isFork: Bool
    }

    /// 从源会话指定消息 fork：复制该消息及之前的历史 + 既有系统说明；写入
    /// `forkOrigin`；不继承归档/用量/计划/审批/指令/工作目录/候选等其它字段。
    static func makeBranch(source: Conversation, messageID: UUID,
                           now: Date = Date(), newID: UUID = UUID())
        -> Result<Conversation, Failure> {
        guard let index = source.messages.firstIndex(where: { $0.id == messageID }) else {
            return .failure(.invalidMessage)
        }
        var messages = Array(source.messages[...index])
        messages.append(AgentMessage(
            role: .system,
            content: String(localized: "Forked from conversation \(source.title) — history above is a copy; new turns continue here.")))
        var branch = Conversation(
            id: newID,
            title: String(localized: "Fork: \(source.title)"),
            createdAt: now,
            updatedAt: now,
            messages: messages)
        branch.forkOrigin = Conversation.ForkOrigin(
            parentConversationID: source.id,
            parentMessageID: messageID,
            forkedAt: now)
        return .success(branch)
    }

    static func parentID(of conversation: Conversation) -> UUID? {
        conversation.forkOrigin?.parentConversationID
    }

    /// 同父分支按 forkedAt（缺省 createdAt）升序、id 字符串稳定 tie-break；
    /// 非 fork 会话返回空数组。
    static func siblings(of id: UUID, in conversations: [Conversation]) -> [Conversation] {
        guard let current = conversations.first(where: { $0.id == id }),
              let origin = current.forkOrigin else { return [] }
        return conversations
            .filter { $0.forkOrigin?.parentConversationID == origin.parentConversationID }
            .sorted { lhs, rhs in
                let a = lhs.forkOrigin?.forkedAt ?? lhs.createdAt
                let b = rhs.forkOrigin?.forkedAt ?? rhs.createdAt
                if a != b { return a < b }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    /// 当前会话的谱系摘要；当前不在活跃列表返回 nil。父缺失（含在回收站）
    /// 标 `parentMissing`；循环/自指/超深有界保护并标 `hasCycle`/`truncated`。
    static func summary(for id: UUID, in conversations: [Conversation]) -> LineageSummary? {
        guard let current = conversations.first(where: { $0.id == id }) else { return nil }
        var byID: [UUID: Conversation] = [:]
        for conversation in conversations where byID[conversation.id] == nil {
            byID[conversation.id] = conversation
        }
        var visited: [UUID] = [current.id]
        var cursor = current
        var hasCycle = false
        var truncated = false
        while let origin = cursor.forkOrigin {
            let nextID = origin.parentConversationID
            if visited.contains(nextID) {
                hasCycle = true
                break
            }
            guard visited.count < maxDepth else {
                truncated = true
                break
            }
            guard let parent = byID[nextID] else { break }
            visited.append(parent.id)
            cursor = parent
        }
        let parentRef = current.forkOrigin
            .flatMap { origin -> Conversation? in
                guard origin.parentConversationID != current.id else { return nil }
                return byID[origin.parentConversationID]
            }
            .map { ParentRef(id: $0.id, title: $0.title) }
        let parentMissing = current.forkOrigin != nil && parentRef == nil && !hasCycle
        let siblingList = siblings(of: current.id, in: conversations)
        let siblingIndex = siblingList.firstIndex(where: { $0.id == current.id })
        let childrenCount = conversations.filter {
            $0.forkOrigin?.parentConversationID == current.id
        }.count
        return LineageSummary(
            currentID: current.id,
            parent: parentRef,
            parentMissing: parentMissing,
            rootID: visited.last ?? current.id,
            depth: max(0, visited.count - 1),
            truncated: truncated,
            hasCycle: hasCycle,
            siblingIndex: siblingIndex,
            siblingCount: siblingList.count,
            siblings: siblingList.map {
                SiblingRef(id: $0.id, title: $0.title, createdAt: $0.createdAt,
                           forkedAt: $0.forkOrigin?.forkedAt)
            },
            childrenCount: childrenCount,
            isFork: current.forkOrigin != nil)
    }

    /// 当前 → 根路径（含当前；有界/环保护）。
    static func pathToRoot(id: UUID, in conversations: [Conversation]) -> [UUID] {
        guard let current = conversations.first(where: { $0.id == id }) else { return [] }
        var byID: [UUID: Conversation] = [:]
        for conversation in conversations where byID[conversation.id] == nil {
            byID[conversation.id] = conversation
        }
        var path: [UUID] = [current.id]
        var cursor = current
        while let origin = cursor.forkOrigin {
            let nextID = origin.parentConversationID
            guard !path.contains(nextID), path.count < maxDepth,
                  let parent = byID[nextID] else { break }
            path.append(parent.id)
            cursor = parent
        }
        return path
    }
}
