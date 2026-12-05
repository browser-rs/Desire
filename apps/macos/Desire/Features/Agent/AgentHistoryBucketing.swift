import Foundation

/// 历史列表分组（v0.8.96 件 7 抽成纯逻辑，进 tests/run.sh）：**置顶在最上**，
/// 其余按今天 / 昨天 / 本周 / 更早。历史页与 Agent 窗口侧栏共用同一副口径。
/// 入参须已按 updatedAt 新→旧排序。
struct AgentHistoryGroup: Identifiable {
    let title: String
    let items: [Conversation]
    /// 稳定身份（v0.7.29 批量删除崩溃修复）：此前 `id = UUID()` 每次重建都变，
    /// 批量删除让分组数量收缩时，SwiftUI 的 ForEach diff 拿着旧下标去新数组取值
    /// 直接 SIGTRAP。分组标题就是天然唯一键。
    var id: String { title }
}

enum AgentHistoryBucketing {
    static func buckets(_ conversations: [Conversation],
                        now: Date = Date(),
                        calendar: Calendar = .current) -> [AgentHistoryGroup] {
        let pinned = conversations
            .filter { $0.pinnedAt != nil }
            .sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
        let rest = conversations.filter { $0.pinnedAt == nil }

        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)!
        let startOfWeek = calendar.date(byAdding: .day, value: -7, to: startOfToday)!

        var today: [Conversation] = []
        var yesterday: [Conversation] = []
        var thisWeek: [Conversation] = []
        var older: [Conversation] = []
        for conv in rest {
            if conv.updatedAt >= startOfToday {
                today.append(conv)
            } else if conv.updatedAt >= startOfYesterday {
                yesterday.append(conv)
            } else if conv.updatedAt >= startOfWeek {
                thisWeek.append(conv)
            } else {
                older.append(conv)
            }
        }

        var groups: [AgentHistoryGroup] = []
        if !pinned.isEmpty {
            groups.append(.init(title: String(localized: "Pinned"), items: pinned))
        }
        if !today.isEmpty { groups.append(.init(title: String(localized: "Today"), items: today)) }
        if !yesterday.isEmpty { groups.append(.init(title: String(localized: "Yesterday"), items: yesterday)) }
        if !thisWeek.isEmpty { groups.append(.init(title: String(localized: "This Week"), items: thisWeek)) }
        if !older.isEmpty { groups.append(.init(title: String(localized: "Older"), items: older)) }
        return groups
    }
}
