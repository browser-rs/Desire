import Foundation

/// 站点设置总览的纯逻辑（v0.9.25 ①-1，Foundation-only，进 harness）：
/// 把四类站点级存储（浏览覆盖 / Agent 偏好 / 权限规则 / 站点记忆禁用）按 host
/// 合并成一行，输出稳定顺序的徽标 token、搜索过滤与清理计划。
nonisolated enum SiteSettingsOverviewCore {
    struct SiteInput: Equatable, Sendable {
        var host: String
        var zoom: Double = 1.0
        var darkMode: Bool = false
        var blockedSelectorCount: Int = 0
        var autoPlay: String? = nil
        var autoBilingual: Bool = false
        var muted: Bool = false
        var minFontSize: Int? = nil
        var fontFamily: String? = nil
        var javaScript: Bool? = nil
        var adBlockExempt: Bool? = nil
        var textScale: Int? = nil
    }

    struct AgentPrefInput: Equatable, Sendable {
        var host: String
        var autoOperate: Bool
        var requireConfirmation: Bool
        var alwaysIsolate: Bool
    }

    struct PermissionInput: Equatable, Sendable {
        var host: String
        var type: String
        var decision: String
    }

    struct Row: Equatable, Sendable {
        let host: String
        let overrides: [String]
        let agentFlags: [String]
        let permissions: [String]
        let siteMemoryDisabled: Bool
        var hasAnything: Bool {
            !overrides.isEmpty || !agentFlags.isEmpty || !permissions.isEmpty || siteMemoryDisabled
        }
    }

    /// host 归一：去空白、小写、去末尾点；空 = nil。
    static func normalizedHost(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let host = trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed
        return host.isEmpty ? nil : host
    }

    /// 浏览覆盖徽标（顺序固定，便于 UI/桥/测试稳定）。
    static func overrideBadges(_ s: SiteInput) -> [String] {
        var out: [String] = []
        if abs(s.zoom - 1.0) > 0.0001 {
            out.append("zoom:\(Int((s.zoom * 100).rounded()))%")
        }
        if s.darkMode { out.append("dark") }
        if s.blockedSelectorCount > 0 { out.append("blocked:\(s.blockedSelectorCount)") }
        if let auto = s.autoPlay, !auto.isEmpty { out.append("autoplay:\(auto)") }
        if s.autoBilingual { out.append("bilingual") }
        if s.muted { out.append("muted") }
        if let min = s.minFontSize { out.append("min-font:\(min)") }
        if let family = s.fontFamily, !family.isEmpty { out.append("font:\(family)") }
        if let scale = s.textScale { out.append("text-scale:\(scale)%") }
        if let js = s.javaScript { out.append(js ? "js:on" : "js:off") }
        if s.adBlockExempt == true { out.append("adblock-exempt") }
        return out
    }

    static func agentBadges(_ p: AgentPrefInput) -> [String] {
        var out: [String] = []
        if p.autoOperate { out.append("agent-auto") }
        if p.requireConfirmation { out.append("agent-confirm") }
        if p.alwaysIsolate { out.append("agent-isolate") }
        return out
    }

    static func matches(_ row: Row, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if row.host.lowercased().contains(q) { return true }
        return (row.overrides + row.agentFlags + row.permissions).contains {
            $0.lowercased().contains(q)
        } || (row.siteMemoryDisabled && "memory".contains(q))
    }

    /// 合并四类输入；无任何覆盖的 host 不出行。
    static func rows(siteSettings: [SiteInput],
                     agentPreferences: [AgentPrefInput],
                     permissions: [PermissionInput],
                     memoryDisabled: Set<String>,
                     query: String = "") -> [Row] {
        struct Bucket {
            var overrides: [String] = []
            var agentFlags: [String] = []
            var permissions: [String] = []
            var memoryDisabled = false
        }
        var buckets: [String: Bucket] = [:]
        for s in siteSettings {
            guard let host = normalizedHost(s.host) else { continue }
            let badges = overrideBadges(s)
            guard !badges.isEmpty else { continue }
            buckets[host, default: Bucket()].overrides = badges
        }
        for p in agentPreferences {
            guard let host = normalizedHost(p.host) else { continue }
            let flags = agentBadges(p)
            guard !flags.isEmpty else { continue }
            buckets[host, default: Bucket()].agentFlags = flags
        }
        for rule in permissions {
            guard let host = normalizedHost(rule.host) else { continue }
            guard !rule.type.isEmpty, !rule.decision.isEmpty else { continue }
            buckets[host, default: Bucket()].permissions.append("\(rule.type):\(rule.decision)")
        }
        for raw in memoryDisabled {
            guard let host = normalizedHost(raw) else { continue }
            buckets[host, default: Bucket()].memoryDisabled = true
        }
        let rows = buckets.map { host, b -> Row in
            Row(host: host,
                overrides: b.overrides,
                agentFlags: b.agentFlags,
                permissions: b.permissions.sorted(),
                siteMemoryDisabled: b.memoryDisabled)
        }
        return rows.filter { $0.hasAnything && matches($0, query: query) }
            .sorted { $0.host < $1.host }
    }

    /// 清理该站的四类覆盖（按 host 归一后调用各 Store 的清理方法；不碰站点数据）。
    static func normalizedForClear(_ raw: String) -> String? {
        normalizedHost(raw)
    }
}
