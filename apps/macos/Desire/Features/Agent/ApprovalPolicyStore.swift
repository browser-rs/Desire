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
    /// v0.9.30 ②-1：策略规则版本（预览计划绑定；任何规则保存都递增）。
    private(set) var policyRevision = 0
    private struct StoredPolicyPlan {
        let kind: ApprovalPolicyTransferCore.Kind
        let manifest: ApprovalPolicyTransferCore.Manifest?
        let before: [ApprovalPolicyTransferCore.Rule]
        let after: [ApprovalPolicyTransferCore.Rule]
        let preview: ApprovalPolicyTransferCore.Preview
    }
    private var policyPlans: [String: StoredPolicyPlan] = [:]
    private var policyAppliedPlans: [String] = []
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
                       host: String? = nil,
                       explanation: ApprovalDecisionCore.Explanation? = nil,
                       actionPlanHash: String? = nil) {
        let entry = ApprovalHistoryEntry(
            id: UUID(), toolName: toolName,
            host: ApprovalPolicy.normalizeHost(host), decision: decision,
            source: source, createdAt: Date(), explanation: explanation,
            actionPlanHash: actionPlanHash)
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
        policyRevision &+= 1
    }

    // MARK: - 站点策略迁移（v0.9.30 ②-1）

    /// 现有工具目录 + 隐藏关键工具：导入文件中的未知工具不能创建虚假能力。
    private var knownTransferTools: Set<String> {
        Set(BrowserToolProvider.toolDefs.map { $0.function.name }
            + MCPStore.shared.toolDefs.map { $0.function.name })
            .union(ToolGateCore.criticalTools)
    }

    private var policyBackupURL: URL {
        let dir = StorageRoot.directory.appendingPathComponent("ApprovalPolicy", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent("last-transfer-backup.json")
    }

    private func writePolicyBackup(_ record: ApprovalPolicyTransferCore.BackupRecord) -> Bool {
        guard let data = try? JSONEncoder().encode(record) else { return false }
        let url = policyBackupURL
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                  ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    private func readPolicyBackup() -> ApprovalPolicyTransferCore.BackupRecord? {
        guard let data = try? Data(contentsOf: policyBackupURL),
              let record = try? JSONDecoder().decode(
                ApprovalPolicyTransferCore.BackupRecord.self, from: data),
              record.schemaVersion == ApprovalPolicyTransferCore.schemaVersion else {
            return nil
        }
        return record
    }

    private func prunePolicyPlans(now: Date = Date()) {
        let expired = policyPlans.compactMap { id, stored -> String? in
            stored.preview.expiresAt < now ? id : nil
        }
        for id in expired { policyPlans.removeValue(forKey: id) }
        if policyPlans.count > 24 {
            let ordered = policyPlans.sorted { $0.value.preview.createdAt < $1.value.preview.createdAt }
            for item in ordered.prefix(policyPlans.count - 24) {
                policyPlans.removeValue(forKey: item.key)
            }
        }
    }

    /// 导出 current host rules（无 id/时间/suspendedDecision/全局规则）。
    func exportPolicyManifest() -> ApprovalPolicyTransferCore.Manifest {
        ApprovalPolicyTransferCore.exportManifest(from: rules)
    }

    /// 预览导入站点规则文件：不落盘、不改规则。未知工具或坏 host 只阻止
    /// 该条，不自动创建规则；计划绑定 baseRevision 与内容摘要。
    func previewPolicyTransfer(data: Data)
        -> Result<ApprovalPolicyTransferCore.Preview, ApprovalPolicyTransferCore.Failure> {
        prunePolicyPlans()
        switch ApprovalPolicyTransferCore.parse(data) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let manifest):
            let plan = ApprovalPolicyTransferCore.transferPlan(
                manifest: manifest, existing: rules, knownTools: knownTransferTools)
            let now = Date()
            let planID = "policy-" + UUID().uuidString
                .replacingOccurrences(of: "-", with: "").lowercased()
            let preview = ApprovalPolicyTransferCore.Preview(
                planID: planID, digest: plan.digest, baseRevision: policyRevision,
                createdAt: now,
                expiresAt: now.addingTimeInterval(ApprovalPolicyTransferCore.planLifetime),
                kind: .transfer, entries: plan.entries)
            policyPlans[planID] = StoredPolicyPlan(
                kind: .transfer, manifest: manifest, before: [], after: [], preview: preview)
            prunePolicyPlans(now: now)
            return .success(preview)
        }
    }

    /// 预览恢复最近一次迁移备份：之后新建且不在备份/迁移结果中的规则不会
    /// 出现在计划里，也不会被删除。
    func previewPolicyRestore()
        -> Result<ApprovalPolicyTransferCore.Preview, ApprovalPolicyTransferCore.Failure> {
        prunePolicyPlans()
        guard let record = readPolicyBackup() else {
            return .failure(.backupUnavailable)
        }
        let plan = ApprovalPolicyTransferCore.restorePlan(
            before: record.before, after: record.after, current: rules,
            knownTools: knownTransferTools)
        let now = Date()
        let planID = "policy-" + UUID().uuidString
            .replacingOccurrences(of: "-", with: "").lowercased()
        let preview = ApprovalPolicyTransferCore.Preview(
            planID: planID, digest: plan.digest, baseRevision: policyRevision,
            createdAt: now,
            expiresAt: now.addingTimeInterval(ApprovalPolicyTransferCore.planLifetime),
            kind: .restore, entries: plan.entries)
        policyPlans[planID] = StoredPolicyPlan(
            kind: .restore, manifest: nil, before: record.before, after: record.after,
            preview: preview)
        prunePolicyPlans(now: now)
        return .success(preview)
    }

    /// 应用已预览的迁移/恢复计划：按当前规则重算，只接受到原计划中的可应用
    /// 选择；allow 必须同时出现在 selectedAllowEntryIDs；迁移先写本机受限备份
    /// （失败不应用），恢复成功后删除备份（删除失败回滚并报错）。
    func applyPolicyTransfer(planID: String, digest: String?,
                             selectedEntryIDs: [String],
                             selectedAllowEntryIDs: [String]) async
        -> ApprovalPolicyTransferCore.ApplyOutcome {
        prunePolicyPlans()
        if policyAppliedPlans.contains(planID) {
            return .failure(code: "plan-already-applied", error: "plan already applied")
        }
        guard let stored = policyPlans[planID] else {
            return .failure(code: "stale-plan", error: "plan not found or expired")
        }
        if let digest, digest != stored.preview.digest {
            return .failure(code: "stale-plan", error: "rules digest changed")
        }
        guard stored.preview.baseRevision == policyRevision else {
            policyPlans.removeValue(forKey: planID)
            return .failure(code: "stale-plan", error: "policy changed since preview")
        }
        let plan: ApprovalPolicyTransferCore.OffsetPlan
        switch stored.kind {
        case .transfer:
            guard let manifest = stored.manifest else {
                return .failure(code: "stale-plan", error: "plan content missing")
            }
            plan = ApprovalPolicyTransferCore.transferPlan(
                manifest: manifest, existing: rules, knownTools: knownTransferTools)
        case .restore:
            plan = ApprovalPolicyTransferCore.restorePlan(
                before: stored.before, after: stored.after, current: rules,
                knownTools: knownTransferTools)
        }
        let changes: [ApprovalPolicyTransferCore.PlanEntry]
        switch ApprovalPolicyTransferCore.selectedChanges(
            plan: plan, selectedEntryIDs: selectedEntryIDs,
            selectedAllowEntryIDs: selectedAllowEntryIDs) {
        case .failure(let failure):
            return .failure(code: failure.code, error: failure.message)
        case .success(let selected):
            changes = selected
        }
        let newRules = ApprovalPolicyTransferCore.applying(changes: changes, to: rules)
        if stored.kind == .transfer {
            let record = ApprovalPolicyTransferCore.BackupRecord(
                createdAt: Date(),
                before: ApprovalPolicyTransferCore.siteRules(from: rules),
                after: ApprovalPolicyTransferCore.siteRules(from: newRules))
            guard writePolicyBackup(record) else {
                return .failure(code: "backup-write-failed",
                                error: "could not write local backup; rules were not changed")
            }
            rules = newRules
            saveRules()
        } else {
            let previousRules = rules
            rules = newRules
            saveRules()
            do {
                try FileManager.default.removeItem(at: policyBackupURL)
            } catch {
                rules = previousRules
                saveRules()
                return .failure(code: "backup-delete-failed",
                                error: "could not delete backup file; restore was reverted")
            }
        }
        policyPlans.removeValue(forKey: planID)
        policyAppliedPlans.append(planID)
        if policyAppliedPlans.count > 20 {
            policyAppliedPlans.removeFirst(policyAppliedPlans.count - 20)
        }
        let applied = changes.map {
            ApprovalPolicyTransferCore.AppliedChange(toolName: $0.toolName,
                                                     host: $0.host,
                                                     resultDecision: $0.resultDecision)
        }
        return .success(changes: applied)
    }

}
