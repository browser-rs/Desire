import Foundation

/// 悬浮球打开形式面板的纯逻辑（排序 / 过滤），Foundation-only，进 harness。
nonisolated enum BallOpenModeCore {
    struct WebAppItem: Equatable, Sendable, Identifiable {
        let id: UUID
        let name: String
        let host: String
        let isSharedSession: Bool
        let createdAt: Date
        let lastVisitedAt: Date?
        let manualOrder: Int?

        init(id: UUID, name: String, host: String, isSharedSession: Bool,
             createdAt: Date, lastVisitedAt: Date?, manualOrder: Int? = nil) {
            self.id = id
            self.name = name
            self.host = host
            self.isSharedSession = isSharedSession
            self.createdAt = createdAt
            self.lastVisitedAt = lastVisitedAt
            self.manualOrder = manualOrder
        }
    }

    struct TabItem: Equatable, Sendable, Identifiable {
        let id: UUID
        let title: String
        let host: String
        let urlString: String
        let isActive: Bool
        let isIncognito: Bool
        let isNewTab: Bool
    }

    struct CommandItem: Equatable, Sendable, Identifiable {
        let id: String
        let title: String
        let category: String
        let icon: String
    }

    /// 多词 AND 匹配：大小写 / 变音符号折叠；空查询匹配全部。
    static func matches(_ query: String, fields: [String]) -> Bool {
        let tokens = folded(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return true }
        let haystack = folded(fields.joined(separator: " "))
        return tokens.allSatisfy { haystack.contains($0) }
    }

    /// Web Apps：有手动次序时先按手动次序（其余无手动次序的按最近访问），否则最近访问优先。
    static func sortedWebApps(_ items: [WebAppItem]) -> [WebAppItem] {
        guard items.contains(where: { $0.manualOrder != nil }) else {
            return recentlyUsedWebApps(items)
        }
        let manual = items.enumerated().filter { $0.element.manualOrder != nil }
            .sorted { lhs, rhs in
                let left = lhs.element.manualOrder ?? 0
                let right = rhs.element.manualOrder ?? 0
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
        let unmentioned = recentlyUsedWebApps(items.filter { $0.manualOrder == nil })
        return manual + unmentioned
    }

    private static func recentlyUsedWebApps(_ items: [WebAppItem]) -> [WebAppItem] {
        items.sorted { lhs, rhs in
            switch (lhs.lastVisitedAt, rhs.lastVisitedAt) {
            case (let l?, let r?) where l != r:
                return l > r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                let byName = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if byName != .orderedSame { return byName == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    /// 把 moving 移到 target 前/后（向下移动插到 target 之后，向上移动到 target 之前）。
    /// 返回 nil 表示前后相同或任一 id 不在列表里。
    static func movingWebAppIDs(_ ids: [UUID], moving: UUID, to target: UUID) -> [UUID]? {
        guard let from = ids.firstIndex(of: moving),
              let to = ids.firstIndex(of: target), from != to else { return nil }
        var result = ids
        result.remove(at: from)
        guard let targetIndex = result.firstIndex(of: target) else { return nil }
        let insertion = from < to ? min(result.count, targetIndex + 1) : targetIndex
        result.insert(moving, at: insertion)
        return result
    }

    static func filterWebApps(_ items: [WebAppItem], query: String) -> [WebAppItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { matches(trimmed, fields: [$0.name, $0.host]) }
    }

    /// 标签页：保持窗口标签顺序；过滤按标题 / 域名 / URL。
    static func filterTabs(_ items: [TabItem], query: String) -> [TabItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { matches(trimmed, fields: [$0.title, $0.host, $0.urlString]) }
    }

    /// 命令：最近使用按 recents 顺序前置，其余保持目录顺序（显式稳定排序）。
    static func orderedCommands(_ items: [CommandItem], recents: [String]) -> [CommandItem] {
        var rank: [String: Int] = [:]
        for (index, id) in recents.enumerated() where rank[id] == nil {
            rank[id] = index
        }
        return items.enumerated()
            .sorted { lhs, rhs in
                let lRank = rank[lhs.element.id] ?? Int.max
                let rRank = rank[rhs.element.id] ?? Int.max
                if lRank != rRank { return lRank < rRank }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    static func filterCommands(_ items: [CommandItem], query: String) -> [CommandItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            matches(trimmed, fields: [$0.title, $0.category, $0.id])
        }
    }

    /// 快捷搜索提交门槛：去空白后非空。
    static func canSubmitQuickSearch(_ query: String) -> Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
