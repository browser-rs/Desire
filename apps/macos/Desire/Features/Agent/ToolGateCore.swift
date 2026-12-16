import Foundation

/// 工具开关（v0.9.21 ②-1）的纯逻辑：哪些工具被用户关掉了、关哪些要先确认。
///
/// 开关落在既有的审批规则上：关 = 一条**全局** deny 规则（`ApprovalPolicy`，host 为 nil），
/// 开 = 删掉这条规则。好处是兜底天然成立——在飞的旧请求里还带着这个工具时，审批闸的
/// deny 前置照旧拒绝。站点级规则不参与判定：那是"这个站点上问不问"，不是开关。
/// 进 tests/run.sh。
nonisolated enum ToolGateCore {

    /// 关掉会断掉沟通 / 断掉工具加载的：关之前要确认。
    /// `useTools`：精简回合里按需加载工具的加载口——关了它，精简出去的工具就回不来了。
    static let criticalTools: Set<String> = ["askUser", "useTools"]

    /// 被全局 deny 规则点名的工具名（站点级规则、allow 规则都不算）。
    static func disabledNames(rules: [ApprovalPolicy]) -> Set<String> {
        Set(rules.filter { $0.host == nil && $0.decision == .deny }.map(\.toolName))
    }

    static func isDisabled(_ toolName: String, rules: [ApprovalPolicy]) -> Bool {
        rules.contains { $0.toolName == toolName && $0.host == nil && $0.decision == .deny }
    }

    /// 开关落到规则上（站点级规则不动）。关 = 全局规则改成 deny——原本是"总是允许"的记在
    /// `suspendedDecision` 里；开 = 还原它，没记的就删掉这条规则（回到"每次询问"）。
    /// 与 `ApprovalPolicy.effectiveRule` 同口径：同名多条时最后一条生效。
    static func toggled(rules: [ApprovalPolicy], toolName: String, enabled: Bool) -> [ApprovalPolicy] {
        var next = rules
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return next }
        guard let index = next.lastIndex(where: { $0.toolName == name && $0.host == nil }) else {
            return enabled ? next : next + [ApprovalPolicy(toolName: name, decision: .deny)]
        }
        if enabled {
            if let restore = next[index].suspendedDecision {
                next[index].decision = restore
                next[index].suspendedDecision = nil
            } else {
                next.remove(at: index)
            }
        } else if next[index].decision != .deny {
            next[index].suspendedDecision = next[index].decision
            next[index].decision = .deny
        }
        return next
    }

    /// 按名字剔除关掉的工具（保序）。
    static func enabled(_ names: [String], excluding disabled: Set<String>) -> [String] {
        names.filter { !disabled.contains($0) }
    }

    /// 能力页上的三态（v0.9.22 ②-1）：总是允许 / 询问 / 禁用。
    /// "询问" = 没有全局规则；站点级规则不参与这里的显示。
    enum Mode: String, CaseIterable, Hashable {
        case allow
        case ask
        case deny
    }

    /// 当前全局模式（同名多条时最后一条生效，与 `effectiveRule` 同口径）。
    static func mode(of toolName: String, rules: [ApprovalPolicy]) -> Mode {
        guard let rule = rules.last(where: { $0.toolName == toolName && $0.host == nil }) else {
            return .ask
        }
        switch rule.decision {
        case .allow: return .allow
        case .deny: return .deny
        }
    }

    /// 三态落到全局规则上（站点级规则不动）。ask = 删除全局规则（回到每次询问）。
    static func settingMode(_ rules: [ApprovalPolicy], toolName: String,
                            mode: Mode) -> [ApprovalPolicy] {
        var next = rules
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return next }
        if mode == .ask {
            next.removeAll { $0.toolName == name && $0.host == nil }
            return next
        }
        let decision: ApprovalPolicy.Decision = mode == .allow ? .allow : .deny
        if let index = next.lastIndex(where: { $0.toolName == name && $0.host == nil }) {
            guard next[index].decision != decision || next[index].suspendedDecision != nil else {
                return next
            }
            next[index].decision = decision
            next[index].suspendedDecision = nil
        } else {
            next.append(ApprovalPolicy(toolName: name, decision: decision))
        }
        return next
    }

    // MARK: - 站点 × 工具三态（v0.9.29 ②-1）

    struct SiteOverride: Equatable, Identifiable, Sendable {
        var toolName: String
        var host: String
        var mode: Mode
        var id: String { toolName + "|" + host }
    }

    /// 站点 host 归一化：复用 ApprovalPolicy.normalizeHost，额外拒绝路径/端口/
    /// 空白，避免把 URL 整串当 host 写进规则。
    static func normalizedSiteHost(_ raw: String?) -> String? {
        guard let site = ApprovalPolicy.normalizeHost(raw), !site.isEmpty else { return nil }
        guard site.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !site.contains("/"), !site.contains(":") else { return nil }
        return site
    }

    /// 全局三态之外，显式查站点覆盖（不看全局）：无站点规则 = ask。
    static func siteMode(of toolName: String, host: String?, rules: [ApprovalPolicy]) -> Mode {
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let site = normalizedSiteHost(host) else { return .ask }
        guard let rule = rules.last(where: { $0.toolName == name && $0.host == site }) else {
            return .ask
        }
        return rule.decision == .allow ? .allow : .deny
    }

    /// 该工具（或全部工具）的站点覆盖清单；同 (tool, host) 以最后一条为准，
    /// 按 host、tool 排序方便 UI/桥稳定展示。
    static func siteOverrides(of toolName: String? = nil,
                              rules: [ApprovalPolicy]) -> [SiteOverride] {
        let filter = toolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        var table: [String: SiteOverride] = [:]
        for rule in rules {
            guard let rawHost = rule.host, let site = normalizedSiteHost(rawHost) else { continue }
            if let filter, !filter.isEmpty, rule.toolName != filter { continue }
            table[rule.toolName + "|" + site] = SiteOverride(
                toolName: rule.toolName, host: site,
                mode: rule.decision == .allow ? .allow : .deny)
        }
        return table.values.sorted {
            $0.host != $1.host ? $0.host < $1.host : $0.toolName < $1.toolName
        }
    }

    /// 站点三态落到 host 规则：ask = 删除该 (tool, host) 规则回落到全局；
    /// allow/deny = upsert 最后一条 host 规则；全局规则（host=nil）绝不动。
    static func settingSiteMode(_ rules: [ApprovalPolicy], toolName: String,
                                host: String, mode: Mode) -> [ApprovalPolicy] {
        var next = rules
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let site = normalizedSiteHost(host) else { return next }
        if mode == .ask {
            next.removeAll { $0.toolName == name && $0.host == site }
            return next
        }
        let decision: ApprovalPolicy.Decision = mode == .allow ? .allow : .deny
        if let index = next.lastIndex(where: { $0.toolName == name && $0.host == site }) {
            guard next[index].decision != decision || next[index].suspendedDecision != nil else {
                return next
            }
            next[index].decision = decision
            next[index].suspendedDecision = nil
        } else {
            next.append(ApprovalPolicy(toolName: name, host: site, decision: decision))
        }
        return next
    }

    /// 关掉它之前要不要先问一句。
    static func needsConfirmation(_ toolName: String) -> Bool {
        criticalTools.contains(toolName)
    }

    /// 关掉 `useTools` 时回合不再精简工具：没有加载口，精简出去的就回不来了。
    static func allowsToolScoping(disabled: Set<String>) -> Bool {
        !disabled.contains("useTools")
    }
}
