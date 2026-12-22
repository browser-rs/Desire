import Combine
import Foundation

@MainActor
class ConversationStore: ObservableObject {
    @Published var conversations: [Conversation] = []

    /// Legacy on-disk directory used before this store was routed through
    /// `DiskStore`. Read once at init for migration, then ignored.
    private let legacyDirectory: URL = {
        return StorageRoot.conversationsDirectory
    }()

    init() {
        loadAll()
    }

    /// Rebuilds the in-memory list from disk. Only used at init and after
    /// `delete`; `save` updates the list in place instead (avoids re-reading
    /// every conversation file on every save, which used to stall the AI
    /// agent loop as conversations accumulated).
    func loadAll() {
        trashedCache = [:]
        var result: [Conversation] = []
        let fm = FileManager.default

        // Primary: DiskStore-managed files under Application Support/Desire/storage.
        let dir = DiskStore.directory
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "json" {
                let name = file.deletingPathExtension().lastPathComponent
                guard name.hasPrefix("conversation-"),
                      let data = try? Data(contentsOf: file),
                      let conv = try? JSONDecoder().decode(Conversation.self, from: data) else { continue }
                // 回收站项不进活跃列表（v0.9.4 件 2-1）；过期项在 loadAll 末尾清理。
                if conv.deletedAt != nil {
                    trashedCache[conv.id] = conv
                    continue
                }
                result.append(conv)
            }
        }

        // One-time migration from the legacy directory. If the legacy folder
        // exists and still holds files, import them through DiskStore and then
        // remove the legacy folder so this branch is a no-op next launch.
        if result.isEmpty {
            let migrated = migrateLegacyIfNeeded()
            result.append(contentsOf: migrated)
        }

        result.sort { $0.updatedAt > $1.updatedAt }
        conversations = result
        purgeExpiredTrash()
    }

    /// Saves `conversation` via the debounced off-main `DiskStore`, then upserts
    /// the in-memory list in place — no full reload.
    func save(_ conversation: Conversation) {
        DiskStore.save(conversation, key: "conversation-\(conversation.id.uuidString)")
        if let idx = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[idx] = conversation
        } else {
            conversations.append(conversation)
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
    }

    /// 草稿中心清除（v0.9.49 A-20）：覆盖前留 `.json.bak`，不重排列表。
    func saveWithBackup(_ conversation: Conversation) {
        DiskStore.saveWithBackup(conversation, key: "conversation-\(conversation.id.uuidString)")
        if let idx = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[idx] = conversation
        } else {
            conversations.append(conversation)
        }
    }

    /// 置顶 / 取消置顶（v0.8.96 件 7）：只改 pinnedAt，不推进 updatedAt
    /// （置顶不该把会话伪装成"刚聊过"）。
    @discardableResult
    func setPinned(_ pinned: Bool, conversationID: UUID) -> Bool {
        guard let index = conversations.firstIndex(where: { $0.id == conversationID }) else {
            return false
        }
        var conv = conversations[index]
        conv.pinnedAt = pinned ? Date() : nil
        save(conv)
        return true
    }

    // MARK: - 检索（`searchConversations` / `readConversation` 工具用）

    struct SearchHit {
        let id: UUID
        let title: String
        let updatedAt: Date
        let messageCount: Int
        /// 命中处前后的一小段原文（给模型足够上下文，但不撑爆它的窗口）。
        let snippet: String
        let matchedIn: String
        /// 该会话归档里的消息数（0 = 无归档；v0.9.3 件 2-1）。
        let archivedCount: Int

        init(id: UUID, title: String, updatedAt: Date, messageCount: Int,
             snippet: String, matchedIn: String, archivedCount: Int = 0) {
            self.id = id
            self.title = title
            self.updatedAt = updatedAt
            self.messageCount = messageCount
            self.snippet = snippet
            self.matchedIn = matchedIn
            self.archivedCount = archivedCount
        }
    }

    // MARK: - 归档（v0.9.3 件 2-1）

    /// 归档消息缓存：搜索/转写会反复读同一批伴生归档。10 秒 TTL——
    /// 归档由 AgentSessionStore 经 DiskStore（500ms 防抖）异步落盘，
    /// 空结果不缓存，避免压缩刚发生时的短暂空档被长期记住。
    private var archiveCache: [UUID: (loadedAt: Date, messages: [AgentMessage])] = [:]
    private static let archiveCacheTTL: TimeInterval = 10

    /// 回收站内存表（v0.9.4 件 2-1）：DiskStore 是 500ms 防抖写，trash/restore
    /// 后立刻查回收站/列表时盘上还没变化——内存表保证同一会话内一致。
    private var trashedCache: [UUID: Conversation] = [:]

    /// 读会话的伴生归档（`conversation-<id>.archive.json`）；无归档返回空数组。
    func archivedMessages(for id: UUID) -> [AgentMessage] {
        if let cached = archiveCache[id],
           Date().timeIntervalSince(cached.loadedAt) < Self.archiveCacheTTL {
            return cached.messages
        }
        let messages = DiskStore.load([AgentMessage].self,
                                      key: "conversation-\(id.uuidString).archive") ?? []
        if !messages.isEmpty {
            archiveCache[id] = (Date(), messages)
        }
        return messages
    }

    /// 恢复/清理归档后立刻丢掉 10s 缓存，避免搜索/导出读到旧归档。
    func invalidateArchiveCache(for id: UUID) {
        archiveCache[id] = nil
    }

    /// 关键词检索历史对话（标题 + 正文，大小写不敏感）——与历史面板里的搜索同一口径。
    /// 供 Agent 工具与桥端点共用；`excluding` 用来排除当前对话（它已在模型上下文里）。
    /// 正文命中含压缩归档（v0.9.3 件 2-1），`matchedIn` = "archive" 表示只在归档里命中。
    func search(_ query: String, limit: Int = 5, excluding excludedID: UUID? = nil) -> [SearchHit] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 2 else { return [] }
        var hits: [SearchHit] = []
        for conv in conversations where conv.id != excludedID {
            let archived = archivedMessages(for: conv.id)
            let titleHit = conv.title.localizedCaseInsensitiveContains(key)
            let liveHit = conv.messages.contains { $0.content?.localizedCaseInsensitiveContains(key) == true }
            let archivedHit = !liveHit && archived.contains {
                $0.content?.localizedCaseInsensitiveContains(key) == true
            }
            guard titleHit || liveHit || archivedHit else { continue }
            hits.append(SearchHit(
                id: conv.id,
                title: conv.title,
                updatedAt: conv.updatedAt,
                messageCount: conv.messages.count,
                snippet: snippet(in: conv, archived: archived, key: key),
                matchedIn: titleHit ? "title" : (liveHit ? "message" : "archive"),
                archivedCount: archived.count
            ))
            if hits.count >= limit { break }
        }
        return hits
    }

    /// 命中处前后各留 `radius` 个字符（归档在前，活消息在后）。
    private func snippet(in conv: Conversation, archived: [AgentMessage],
                         key: String, radius: Int = 140) -> String {
        let merged = AgentMessageSearch.merged(archived: archived, live: conv.messages)
        guard let text = merged.first(where: {
                  $0.message.content?.localizedCaseInsensitiveContains(key) == true
              })?.message.content,
              let range = text.range(of: key, options: .caseInsensitive) else {
            return String(conv.title.prefix(120))
        }
        let start = text.index(range.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        let prefix = start > text.startIndex ? "…" : ""
        let suffix = end < text.endIndex ? "…" : ""
        return prefix + text[start..<end].replacingOccurrences(of: "\n", with: " ") + suffix
    }

    /// 把一条对话序列化成紧凑的、带角色标记的文本（长对话按 `maxChars` 截断）。
    /// 有归档时把归档段排在前面，并给这些行加 `[archived]` 标记（v0.9.3 件 2-1）。
    func transcript(id: UUID, maxChars: Int = 12_000) -> String? {
        guard let conv = conversations.first(where: { $0.id == id }) else { return nil }
        let archived = archivedMessages(for: conv.id)
        var lines: [String] = ["# \(conv.title)"]
        if !archived.isEmpty {
            lines.append("… (\(archived.count) earlier message(s) restored from archive)")
        }
        var used = 0
        let merged = AgentMessageSearch.merged(archived: archived, live: conv.messages)
        for entry in merged {
            let message = entry.message
            let role: String
            switch message.role {
            case .user: role = "User"
            case .assistant: role = "Assistant"
            case .tool: role = "Tool"
            case .system: continue
            }
            var body = message.content ?? ""
            if let calls = message.toolCalls, !calls.isEmpty {
                body += (body.isEmpty ? "" : " ") + calls.map { "[\($0.function.name)]" }.joined(separator: " ")
            }
            guard !body.isEmpty else { continue }
            if used + body.count > maxChars {
                lines.append("… (\(merged.count) messages total, truncated)")
                break
            }
            used += body.count
            lines.append("\(role)\(entry.archived ? " [archived]" : ""): \(body)")
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: - 回收站（v0.9.4 件 2-1）

    /// 软删除：写 deletedAt 并移出活跃列表；活档与归档都保留。
    func trash(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            guard var conv = conversation(for: id) else { continue }
            conv.deletedAt = Date()
            trashedCache[id] = conv
            save(conv)
            conversations.removeAll { $0.id == id }
        }
    }

    /// 恢复：清 deletedAt 并放回活跃列表（归档原样保留）。
    func restore(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            guard var conv = trashedCache[id]
                    ?? DiskStore.load(Conversation.self, key: "conversation-\(id.uuidString)"),
                  conv.deletedAt != nil else { continue }
            conv.deletedAt = nil
            trashedCache[id] = nil
            save(conv)
        }
    }

    /// 回收站列表（按删除时间倒序；每次读盘，仅回收站视图/桥调用）。
    func trashed() -> [Conversation] {
        trashedCache.values
            .sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    /// 启动清理：删除超过 30 天的回收站项（活档 + 归档）。
    func purgeExpiredTrash(now: Date = Date()) {
        let expired = trashedCache.values.compactMap { conv -> UUID? in
            guard let deletedAt = conv.deletedAt,
                  ConversationTrashPolicy.expired(deletedAt: deletedAt, now: now) else { return nil }
            return conv.id
        }
        guard !expired.isEmpty else { return }
        delete(Set(expired))
    }

    func delete(_ id: UUID) {
        delete([id])
    }

    /// 批量删除（历史列表多选后用）。
    func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            DiskStore.remove(key: "conversation-\(id.uuidString)")
            // 持久化压缩的归档伴生文件一并清（2026-11-15）——否则删会话
            // 留孤儿归档，占盘且不可达。
            DiskStore.remove(key: "conversation-\(id.uuidString).archive")
            archiveCache[id] = nil
            trashedCache[id] = nil
        }
        conversations.removeAll { ids.contains($0.id) }
    }

    func rename(_ id: UUID, to title: String) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        var conv = conversations[idx]
        conv.title = title
        save(conv)
    }

    /// Returns the conversation for `id`, preferring the in-memory list (which
    /// is always up to date with the latest `save`) and falling back to disk.
    func conversation(for id: UUID) -> Conversation? {
        if let conv = conversations.first(where: { $0.id == id }) {
            return conv
        }
        return DiskStore.load(Conversation.self, key: "conversation-\(id.uuidString)")
    }

    func create(title: String = "New Conversation") -> Conversation {
        Conversation(id: UUID(), title: title, createdAt: Date(), updatedAt: Date(), messages: [])
    }

    /// Reads any conversations from the pre-DiskStore directory, writes them
    /// through DiskStore, and removes the legacy folder. Returns the migrated
    /// conversations so the caller can include them in the initial list.
    private func migrateLegacyIfNeeded() -> [Conversation] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: legacyDirectory, includingPropertiesForKeys: nil) else {
            return []
        }
        var migrated: [Conversation] = []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let conv = try? JSONDecoder().decode(Conversation.self, from: data) else { continue }
            DiskStore.save(conv, key: "conversation-\(conv.id.uuidString)")
            migrated.append(conv)
        }
        if !migrated.isEmpty {
            try? fm.removeItem(at: legacyDirectory)
        }
        return migrated
    }
}
