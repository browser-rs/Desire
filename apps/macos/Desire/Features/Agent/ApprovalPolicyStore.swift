import Combine
import Foundation

/// 审批策略引擎（0.2.6）：持久化的按工具名放行/拒绝规则；0.8.1 起支持
/// 「工具 × 站点」维度（host 为 nil 时仍是全局规则）。与内置白名单
/// （AgentPreferenceStore.allowedTools）的区别：这里支持 deny 规则和
/// 永久拒绝（连 dangerous 工具也会被拒），且规则从桥可管理。
@MainActor
final class ApprovalPolicyStore: ObservableObject {
    static let shared = ApprovalPolicyStore()

    @Published private(set) var rules: [ApprovalPolicy] = []
    @Published private(set) var history: [ApprovalHistoryEntry] = []

    private static let rulesKey = "approval-policy-rules"
    private static let historyKey = "approval-policy-history"
    private static let maxHistory = 200
    private static let log = Log.agent

    private init() {
        loadAll()
    }

    private func loadAll() {
        rules = DiskStore.load([ApprovalPolicy].self, key: Self.rulesKey) ?? []
        history = DiskStore.load([ApprovalHistoryEntry].self, key: Self.historyKey) ?? []
    }

    // MARK: - Rules

    /// Returns the effective decision for a tool on the given page host,
    /// or nil when no rule matches. Host-named rules win over global ones.
    func decision(for toolName: String, host: String? = nil) -> ApprovalPolicy.Decision? {
        ApprovalPolicy.effectiveRule(in: rules, toolName: toolName, host: host)?.decision
    }

    /// The rule that `decision(for:host:)` would use (for UI/bridge display).
    func rule(for toolName: String, host: String? = nil) -> ApprovalPolicy? {
        ApprovalPolicy.effectiveRule(in: rules, toolName: toolName, host: host)
    }

    @discardableResult
    func addRule(toolName: String,
                 decision: ApprovalPolicy.Decision,
                 host: String? = nil) -> ApprovalPolicy? {
        let trimmed = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let site = ApprovalPolicy.normalizeHost(host)
        // 同（工具, 站点）已有规则则更新决策（幂等）。
        if let idx = rules.firstIndex(where: { $0.toolName == trimmed && $0.host == site }) {
            rules[idx].decision = decision
            saveRules()
            return rules[idx]
        }
        let rule = ApprovalPolicy(toolName: trimmed, host: site,
                                  decision: decision, createdAt: Date())
        rules.append(rule)
        saveRules()
        return rule
    }

    func removeRule(id: UUID) {
        rules.removeAll { $0.id == id }
        saveRules()
    }

    /// 桥/设置页按（工具, 站点）吊销；host 省略只删全局规则。
    @discardableResult
    func removeRules(toolName: String, host: String? = nil) -> Bool {
        let trimmed = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        let site = ApprovalPolicy.normalizeHost(host)
        let before = rules.count
        rules.removeAll { $0.toolName == trimmed && $0.host == site }
        guard rules.count != before else { return false }
        saveRules()
        return true
    }

    func clearRules() {
        rules.removeAll()
        saveRules()
    }

    // MARK: - 工具开关（v0.9.21 ②-1）

    /// 被用户关掉的工具（全局 deny 规则点名的）。请求的工具表、提示词索引、`listTools`、
    /// 子代理都按它过滤；在飞的旧请求硬调时，闸门的 deny 前置照旧拒绝。
    var disabledToolNames: Set<String> {
        ToolGateCore.disabledNames(rules: rules)
    }

    /// 开关：关 = 全局规则改成 deny；开 = 还原被顶掉的决策，没有就删掉这条全局规则。
    /// 站点级规则不动。
    func setToolEnabled(_ toolName: String, _ enabled: Bool) {
        let next = ToolGateCore.toggled(rules: rules, toolName: toolName, enabled: enabled)
        guard next != rules else { return }
        rules = next
        saveRules()
    }

    /// 能力页三态（v0.9.22 ②-1）：总是允许 / 询问 / 禁用。
    func setToolMode(_ toolName: String, _ mode: ToolGateCore.Mode) {
        let next = ToolGateCore.settingMode(rules, toolName: toolName, mode: mode)
        guard next != rules else { return }
        rules = next
        saveRules()
    }

    /// 站点 × 工具三态（v0.9.29 ②-1）：只写/删 host 规则，不碰全局模式。
    @discardableResult
    func setSiteMode(_ toolName: String, host: String, mode: ToolGateCore.Mode) -> Bool {
        let next = ToolGateCore.settingSiteMode(rules, toolName: toolName,
                                                host: host, mode: mode)
        guard next != rules else { return false }
        rules = next
        saveRules()
        return true
    }

    /// 站点覆盖读模型（UI/桥校验）：空 toolName 传 nil 列出全部工具。
    func siteOverrides(for toolName: String? = nil) -> [ToolGateCore.SiteOverride] {
        ToolGateCore.siteOverrides(of: toolName, rules: rules)
    }

    // MARK: - History

    func recordHistory(toolName: String, decision: String, source: String,
                       host: String? = nil) {
        let entry = ApprovalHistoryEntry(
            id: UUID(), toolName: toolName,
            host: ApprovalPolicy.normalizeHost(host), decision: decision,
            source: source, createdAt: Date())
        history.insert(entry, at: 0)
        if history.count > Self.maxHistory {
            history = Array(history.prefix(Self.maxHistory))
        }
        saveHistory()
    }

    private func saveHistory() {
        DiskStore.save(history, key: Self.historyKey)
    }

    /// 清空审批历史（v0.9.2 件 3；规则不动）。
    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func saveRules() {
        DiskStore.save(rules, key: Self.rulesKey)
    }

}
