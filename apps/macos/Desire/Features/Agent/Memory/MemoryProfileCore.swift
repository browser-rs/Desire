import Foundation

/// 记忆按浏览器档案隔离的纯逻辑（v0.9.7 件 ②-1，Foundation-only）。
///
/// nil 档案 = Default；旧数据没有 profileID，全部归 Default。其它档案只看
/// 自己标签的事实/摘要，避免工作与个人档案互相泄露。站点记忆开关按 host
/// 归一化匹配（worldwide web 前缀不参与）。
nonisolated enum MemoryProfileCore {
    static func matches(itemProfileID: UUID?, active profileID: UUID?) -> Bool {
        itemProfileID == profileID
    }

    static func visibleFacts(_ facts: [MemoryFact], profileID: UUID?) -> [MemoryFact] {
        facts.filter { matches(itemProfileID: $0.profileID, active: profileID) }
    }

    static func visibleSummaries(_ summaries: [ConversationSummary],
                                 profileID: UUID?) -> [ConversationSummary] {
        summaries.filter { matches(itemProfileID: $0.profileID, active: profileID) }
    }

    /// "WWW.Example.com:443" → "example.com"；空/非法 → ""。
    static func normalizedHost(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty else { return "" }
        if host.hasPrefix("http://") { host.removeFirst(7) }
        if host.hasPrefix("https://") { host.removeFirst(8) }
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if let colon = host.lastIndex(of: ":") { host = String(host[..<colon]) }
        while host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    static func isSiteDisabled(_ host: String, disabledSites: Set<String>) -> Bool {
        let normalized = normalizedHost(host)
        guard !normalized.isEmpty else { return false }
        return disabledSites.contains(normalized)
    }

    /// 站点开关的归一化集合（丢弃空值，避免 "" 命中一切）。
    static func normalizedSites(_ raw: [String]) -> Set<String> {
        Set(raw.map(normalizedHost).filter { !$0.isEmpty })
    }
}
