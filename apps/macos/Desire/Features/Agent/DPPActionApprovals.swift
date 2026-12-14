import Foundation

/// DPP 逐动作放行（0.6.7）：用户对「某站点 × 某动作」的显式授权。
///
/// 与访问等级/白名单正交——outbound/danger 升级挡的是**访问等级与白名单的
/// 静默放行**；用户在审批卡上点「本站始终允许」是对该 (host, action) 组合的
/// 点名授权，优先级最高（deny 策略仍前置）。
/// 例外：run 含 mcp 步骤的动作（页面请求宿主侧能力）不参与本表——每次仍
/// 逐次审批（gate 侧跳过）。
/// 持久化 DiskStore（key `dpp-action-approvals`）；设置页/桥可吊销。
/// 既有调用方（gate/resolve）都在 MainActor——直接标 @MainActor 免并发标注。
@MainActor
final class DPPActionApprovals {
    static let shared = DPPActionApprovals()

    /// key 带 frame host 维度（设计评审 P0#2）：跨源 iframe 声明的动作授权
    /// 记在**声明来源 frame** 上——与审批卡亮出的来源一致，同名页面动作互不影响。
    /// pageFrameHost 为 nil = 页面级声明（既有行为）。
    struct Rule: Codable, Identifiable, Equatable {
        let id: UUID
        var host: String
        var actionName: String
        var createdAt: Date
        var frameHost: String?
        /// "allow" | "deny"（v0.9.23 ⑩）；旧数据缺键 = nil（按 allow 处理）。
        var decision: String? = nil

        var key: String { Self.key(host: host, frameHost: frameHost, actionName: actionName) }

        static func key(host: String, frameHost: String?, actionName: String) -> String {
            let frame = (frameHost ?? "").lowercased()
            return "\(host.lowercased())|\(frame)|\(actionName)"
        }
    }

    private static let storageKey = "dpp-action-approvals"
    private var rulesByKey: [String: Rule] = [:]

    private init() {
        let saved = DiskStore.load([Rule].self, key: Self.storageKey) ?? []
        for r in saved { rulesByKey[r.key] = r }
    }

    private var ordered: [Rule] {
        rulesByKey.values.sorted { $0.createdAt < $1.createdAt }
    }

    func all() -> [Rule] { ordered }

    private func entries() -> [DPPActionApprovalCore.Entry] {
        ordered.map {
            .init(host: $0.host, frameHost: $0.frameHost, actionName: $0.actionName,
                  decision: $0.decision ?? "allow")
        }
    }

    /// 允许放行：deny 压过 allow（v0.9.23 ⑩）。
    func allows(host: String, frameHost: String?, actionName: String) -> Bool {
        DPPActionApprovalCore.allows(entries(), host: host, frameHost: frameHost,
                                     actionName: actionName)
    }

    /// 是否有显式 per-action deny。
    func denies(host: String, frameHost: String?, actionName: String) -> Bool {
        DPPActionApprovalCore.denies(entries(), host: host, frameHost: frameHost,
                                     actionName: actionName)
    }

    func allow(host: String, frameHost: String?, actionName: String) {
        let key = Rule.key(host: host, frameHost: frameHost, actionName: actionName)
        // deny 压过 allow：已有 deny 时不做任何改动。
        if let existing = rulesByKey[key] {
            if existing.decision == "deny" { return }
            return
        }
        rulesByKey[key] = Rule(id: UUID(), host: host.lowercased(),
                               actionName: actionName, createdAt: Date(),
                               frameHost: frameHost?.lowercased(), decision: "allow")
        save()
    }

    /// 逐动作拒绝（v0.9.23 ⑩）：替换已有 allow；闸门在 allow 之前检查。
    func deny(host: String, frameHost: String?, actionName: String) {
        let key = Rule.key(host: host, frameHost: frameHost, actionName: actionName)
        let existing = rulesByKey[key]
        rulesByKey[key] = Rule(id: existing?.id ?? UUID(), host: host.lowercased(),
                               actionName: actionName,
                               createdAt: existing?.createdAt ?? Date(),
                               frameHost: frameHost?.lowercased(), decision: "deny")
        save()
    }

    func revoke(host: String, frameHost: String?, actionName: String) {
        if rulesByKey.removeValue(forKey: Rule.key(host: host, frameHost: frameHost, actionName: actionName)) != nil {
            save()
        }
    }

    func revoke(ruleID: UUID) {
        if let r = ordered.first(where: { $0.id == ruleID }) {
            revoke(host: r.host, frameHost: r.frameHost, actionName: r.actionName)
        }
    }

    func revokeAll() {
        guard !rulesByKey.isEmpty else { return }
        rulesByKey.removeAll()
        save()
    }

    private func save() {
        DiskStore.save(ordered, key: Self.storageKey)
    }
}
