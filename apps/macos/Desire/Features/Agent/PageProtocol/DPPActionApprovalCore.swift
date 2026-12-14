import Foundation

/// DPP 逐动作审批的纯逻辑（v0.9.23 ⑩）：allow/deny 决策表。deny 压过 allow
/// （站点动作 deny 优先于历史 allow；allow 请求遇到 deny 不覆盖）。
/// Foundation-only，进 tests/run.sh；持久化在 `DPPActionApprovals`。
nonisolated enum DPPActionApprovalCore {
    struct Entry: Equatable, Sendable {
        let host: String
        let frameHost: String?
        let actionName: String
        /// "allow" | "deny"
        let decision: String
    }

    static func key(host: String, frameHost: String?, actionName: String) -> String {
        "\(host.lowercased())|\((frameHost ?? "").lowercased())|\(actionName)"
    }

    static func decision(of entries: [Entry], host: String, frameHost: String?,
                         actionName: String) -> String? {
        let target = key(host: host, frameHost: frameHost, actionName: actionName)
        return entries.first {
            key(host: $0.host, frameHost: $0.frameHost, actionName: $0.actionName) == target
        }?.decision
    }

    /// 允许放行：有记录且不是 deny（旧数据 decision 缺失按 allow）。
    static func allows(_ entries: [Entry], host: String, frameHost: String?,
                       actionName: String) -> Bool {
        guard let decision = decision(of: entries, host: host, frameHost: frameHost,
                                      actionName: actionName) else { return false }
        return decision != "deny"
    }

    static func denies(_ entries: [Entry], host: String, frameHost: String?,
                       actionName: String) -> Bool {
        decision(of: entries, host: host, frameHost: frameHost, actionName: actionName) == "deny"
    }

    /// 应用 allow：已有 deny 时保持不变（deny 压过 allow）。
    static func allowing(_ entries: [Entry], host: String, frameHost: String?,
                         actionName: String) -> [Entry] {
        let target = key(host: host, frameHost: frameHost, actionName: actionName)
        if let index = entries.firstIndex(where: {
            key(host: $0.host, frameHost: $0.frameHost, actionName: $0.actionName) == target
        }) {
            if entries[index].decision == "deny" { return entries }
            if entries[index].decision == "allow" { return entries }
            var copy = entries
            copy[index] = Entry(host: host.lowercased(), frameHost: frameHost?.lowercased(),
                                actionName: actionName, decision: "allow")
            return copy
        }
        return entries + [Entry(host: host.lowercased(), frameHost: frameHost?.lowercased(),
                                actionName: actionName, decision: "allow")]
    }

    /// 应用 deny：替换已有记录（即使是 allow）。
    static func denying(_ entries: [Entry], host: String, frameHost: String?,
                        actionName: String) -> [Entry] {
        let target = key(host: host, frameHost: frameHost, actionName: actionName)
        let new = Entry(host: host.lowercased(), frameHost: frameHost?.lowercased(),
                        actionName: actionName, decision: "deny")
        if let index = entries.firstIndex(where: {
            key(host: $0.host, frameHost: $0.frameHost, actionName: $0.actionName) == target
        }) {
            var copy = entries
            copy[index] = new
            return copy
        }
        return entries + [new]
    }

    static func revoking(_ entries: [Entry], host: String, frameHost: String?,
                         actionName: String) -> [Entry] {
        let target = key(host: host, frameHost: frameHost, actionName: actionName)
        return entries.filter {
            key(host: $0.host, frameHost: $0.frameHost, actionName: $0.actionName) != target
        }
    }
}
