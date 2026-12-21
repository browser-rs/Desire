import Combine
import Foundation

/// 工作流录制会话与本地库（v0.7.29）。录制发生在页面里（`workflow-recorder.js`），
/// 宿主只做策略：站点过滤、**敏感字段清空值**、步骤上限与落盘。
@MainActor
final class WorkflowStore: ObservableObject {
    static let shared = WorkflowStore()

    @Published private(set) var workflows: [Workflow] = []
    @Published private(set) var isRecording = false
    @Published private(set) var pendingSteps: [Workflow.Step] = []
    @Published private(set) var recordingHost: String?
    @Published private(set) var recordingStartURL: String?
    /// 最近运行记录（v0.9.25 ③-1）：旧的在前、新的在后，最多 200 条；每工作流面板只取最近 20。
    @Published private(set) var runs: [WorkflowRunRecord] = []

    private static let key = "desire.workflows"
    private static let runsKey = "desire.workflowRuns"
    private static let pendingSecretCleanupKey = "desire.workflowWebhookPendingSecretCleanup"
    private static let maxSteps = 200
    /// v0.9.30 ④-1：vault 中已删除/替换但尚未清掉的密钥引用（只存不透明 ref，
    /// 不含密钥明文；启动/下次签名操作时重试，绝不影响监听恢复）。
    private var pendingSecretCleanupRefs: Set<String> = []

    private init() {
        load()
        loadRuns()
        pendingSecretCleanupRefs = Set(
            AppPrefs.defaults.stringArray(forKey: Self.pendingSecretCleanupKey) ?? [])
        if !pendingSecretCleanupRefs.isEmpty {
            Task { @MainActor [weak self] in
                _ = await AppSecretsVault.shared.ensureLoadedForUse()
                self?.retryPendingSecretCleanup()
            }
        }
    }

    // MARK: - 配置历史接线（v0.9.44 W-16）

    private var configHistory: WorkflowConfigHistoryStore { .shared }

    /// 变更前捕获当前配置；历史失败只记录/跳过，绝不阻塞工作流保存。
    private func captureConfigBeforeChange(_ workflowID: UUID, now: Date = Date()) {
        guard let workflow = workflows.first(where: { $0.id == workflowID }) else { return }
        _ = configHistory.capture(workflow, reason: .change, now: now)
    }

    private func captureConfigBeforeChange(from original: Workflow, to next: Workflow,
                                           now: Date = Date()) {
        guard WorkflowConfigHistoryCore.config(from: original)
            != WorkflowConfigHistoryCore.config(from: next) else { return }
        _ = configHistory.capture(original, reason: .change, now: now)
    }

    private func captureConfigCreation(_ workflow: Workflow, now: Date) {
        _ = configHistory.capture(workflow, reason: .create, now: now)
    }

    // MARK: - 录制

    func startRecording(url: String) {
        guard let host = WorkflowLogic.host(of: url) else { return }
        isRecording = true
        recordingHost = host
        recordingStartURL = url
        pendingSteps = []
    }

    /// 返回被接受的步骤（nil = 忽略：未录制/异站/非法/超上限）。
    @discardableResult
    func recordEvent(_ body: [String: Any], tabURL: String) -> Workflow.Step? {
        guard isRecording, let scope = recordingHost else { return nil }
        guard let host = WorkflowLogic.host(of: tabURL),
              host == scope || host.hasSuffix("." + scope) else { return nil }
        guard pendingSteps.count < Self.maxSteps else { return nil }
        guard let type = body["type"] as? String else { return nil }

        let step: Workflow.Step
        switch type {
        case "navigate":
            guard let url = body["url"] as? String, !url.isEmpty else { return nil }
            if pendingSteps.isEmpty, url == recordingStartURL { return nil }
            if let last = pendingSteps.last, last.kind == .navigate, last.url == url { return nil }
            step = Workflow.Step(kind: .navigate, url: url, note: String(url.prefix(120)))
        case "click":
            let selectors = (body["selectors"] as? [String]) ?? []
            guard selectors.contains(where: WorkflowLogic.isValidSelector) else { return nil }
            let note = (body["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            step = Workflow.Step(kind: .click, selectors: selectors,
                                 note: (note?.isEmpty ?? true) ? nil : String(note!.prefix(80)))
        case "input", "select":
            let selectors = (body["selectors"] as? [String]) ?? []
            guard selectors.contains(where: WorkflowLogic.isValidSelector) else { return nil }
            let field = (body["field"] as? [String: Any]) ?? [:]
            let sensitive = WorkflowLogic.isSensitiveField(
                type: field["type"] as? String,
                autocomplete: field["autocomplete"] as? String,
                name: field["name"] as? String,
                id: field["id"] as? String,
                placeholder: field["placeholder"] as? String)
            let rawValue = body["value"] as? String ?? ""
            let note = (body["note"] as? String).map { String($0.prefix(80)) }
            step = Workflow.Step(kind: type == "select" ? .select : .input,
                                 selectors: selectors,
                                 value: sensitive ? nil : String(rawValue.prefix(500)),
                                 sensitive: sensitive,
                                 note: note)
        default:
            return nil
        }
        pendingSteps.append(step)
        return step
    }

    /// 停止并保存；返回新工作流（无步骤/未录制 → nil）。
    @discardableResult
    func stopRecording(name: String, now: Date = Date()) -> Workflow? {
        defer {
            isRecording = false
            pendingSteps = []
            recordingHost = nil
            recordingStartURL = nil
        }
        guard isRecording, let host = recordingHost,
              let startURL = recordingStartURL, !pendingSteps.isEmpty else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = OffscreenProfileContext.current()
        let workflow = Workflow(name: trimmed.isEmpty ? "Workflow \(workflows.count + 1)" : trimmed,
                                host: host,
                                startURL: startURL,
                                createdAt: now,
                                updatedAt: now,
                                steps: pendingSteps,
                                profileID: context.profileID,
                                containerID: context.containerID)
        workflows.insert(workflow, at: 0)
        captureConfigCreation(workflow, now: now)
        save()
        return workflow
    }

    func cancelRecording() {
        isRecording = false
        pendingSteps = []
        recordingHost = nil
        recordingStartURL = nil
    }

    // MARK: - 库

    /// 模板库（v0.8.1）：为当前站点生成一条通用工作流。同名已存在时追加
    /// 序号，避免用户点两次得到两个看不出区别的条目。
    @discardableResult
    func addTemplate(_ template: WorkflowTemplates.Template, url: String,
                     now: Date = Date()) -> Workflow? {
        guard let host = WorkflowLogic.host(of: url) else { return nil }
        let context = OffscreenProfileContext.current()
        var workflow = WorkflowTemplates.make(template, host: host,
                                              startURL: url, now: now,
                                              profileID: context.profileID,
                                              containerID: context.containerID)
        let base = workflow.name
        var suffix = 2
        while workflows.contains(where: { $0.name == workflow.name }) {
            workflow.name = "\(base) \(suffix)"
            suffix += 1
        }
        workflows.insert(workflow, at: 0)
        captureConfigCreation(workflow, now: now)
        save()
        return workflow
    }

    /// 从点击账本草稿保存一条工作流（v0.9.24 ③-1）：同名追加序号。
    @discardableResult
    func addDraft(name: String, host: String, startURL: String,
                  steps: [Workflow.Step], now: Date = Date()) -> Workflow {
        var workflow = Workflow(name: name, host: host, startURL: startURL,
                                createdAt: now, updatedAt: now, steps: steps)
        let base = workflow.name
        var suffix = 2
        while workflows.contains(where: { $0.name == workflow.name }) {
            workflow.name = "\(base) \(suffix)"
            suffix += 1
        }
        workflows.insert(workflow, at: 0)
        captureConfigCreation(workflow, now: now)
        save()
        return workflow
    }

    func workflows(forURL url: String) -> [Workflow] {
        workflows.filter { WorkflowLogic.matchesSite($0, url: url) }
    }

    /// 页面加载后的站点触发建议：只挑"开启提示且没有敏感步骤"的工作流
    /// （敏感值必须由用户在运行前输入，不能自动弹回放）。
    func suggestion(for url: String) -> WorkflowSuggestion? {
        guard !isRecording else { return nil }
        guard let workflow = workflows(forURL: url).first(where: {
            ($0.offerOnVisit ?? false) && !$0.steps.contains(where: { $0.sensitive })
        }) else { return nil }
        return WorkflowSuggestion(workflowID: workflow.id,
                                  name: workflow.name,
                                  host: workflow.host)
    }

    func rename(_ id: UUID, to name: String) {
        guard let index = workflows.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if workflows[index].name != trimmed {
            captureConfigBeforeChange(id)
        }
        workflows[index].name = trimmed
        workflows[index].updatedAt = Date()
        save()
    }

    /// 站点访问提示开关（v0.8.0）。
    func setOfferOnVisit(_ id: UUID, _ offer: Bool) {
        guard let index = workflows.firstIndex(where: { $0.id == id }) else { return }
        if workflows[index].offerOnVisit != offer {
            captureConfigBeforeChange(id)
        }
        workflows[index].offerOnVisit = offer
        workflows[index].updatedAt = Date()
        save()
    }

    // MARK: - 步骤编辑（v0.9.21 ③-1）

    /// 改一步：校验走 `WorkflowEditCore.updated`；失败不动、原因交给调用方。
    @discardableResult
    func updateStep(_ workflowID: UUID, stepID: UUID,
                    selectors: [String]? = nil, value: String? = nil,
                    url: String? = nil, note: String? = nil,
                    sensitive: Bool? = nil,
                    assertion: Workflow.Assertion? = nil,
                    repeatCount: Int? = nil,
                    variableName: String? = nil,
                    extractMode: String? = nil,
                    extractAttribute: String? = nil,
                    retryCount: Int? = nil,
                    clearRetryCount: Bool = false,
                    timeoutSeconds: Int? = nil,
                    clearTimeoutSeconds: Bool = false) -> WorkflowEditCore.Failure? {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }),
              let stepIndex = workflows[index].steps.firstIndex(where: { $0.id == stepID }) else {
            return .indexOutOfRange
        }
        switch WorkflowEditCore.updated(workflows[index].steps[stepIndex],
                                        selectors: selectors, value: value, url: url,
                                        note: note, sensitive: sensitive,
                                        assertion: assertion, repeatCount: repeatCount,
                                        variableName: variableName,
                                        extractMode: extractMode,
                                        extractAttribute: extractAttribute,
                                        retryCount: retryCount,
                                        clearRetryCount: clearRetryCount,
                                        timeoutSeconds: timeoutSeconds,
                                        clearTimeoutSeconds: clearTimeoutSeconds) {
        case .failure(let failure):
            return failure
        case .success(let step):
            var nextSteps = workflows[index].steps
            nextSteps[stepIndex] = step
            if let failure = WorkflowEditCore.timingValidation(nextSteps) { return failure }
            if let failure = WorkflowEditCore.inputsValidation(workflows[index].inputs, steps: nextSteps) {
                return failure
            }
            if nextSteps != workflows[index].steps {
                captureConfigBeforeChange(workflowID)
            }
            workflows[index].steps = nextSteps
            touch(index)
            return nil
        }
    }

    @discardableResult
    func moveStep(_ workflowID: UUID, from: Int, to: Int) -> WorkflowEditCore.Failure? {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .indexOutOfRange
        }
        switch WorkflowEditCore.moved(workflows[index].steps, from: from, to: to) {
        case .failure(let failure):
            return failure
        case .success(let steps):
            if steps != workflows[index].steps {
                captureConfigBeforeChange(workflowID)
            }
            workflows[index].steps = steps
            touch(index)
            return nil
        }
    }

    @discardableResult
    func deleteStep(_ workflowID: UUID, stepID: UUID) -> WorkflowEditCore.Failure? {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }),
              let stepIndex = workflows[index].steps.firstIndex(where: { $0.id == stepID }) else {
            return .indexOutOfRange
        }
        switch WorkflowEditCore.deleted(workflows[index].steps, at: stepIndex) {
        case .failure(let failure):
            return failure
        case .success(let steps):
            if steps != workflows[index].steps {
                captureConfigBeforeChange(workflowID)
            }
            workflows[index].steps = steps
            touch(index)
            return nil
        }
    }

    @discardableResult
    func insertStep(_ workflowID: UUID, at index: Int,
                    step: Workflow.Step) -> WorkflowEditCore.Failure? {
        guard let workflowIndex = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .indexOutOfRange
        }
        switch WorkflowEditCore.inserted(workflows[workflowIndex].steps, at: index, step: step) {
        case .failure(let failure):
            return failure
        case .success(let steps):
            if let failure = WorkflowEditCore.timingValidation(steps) { return failure }
            if let failure = WorkflowEditCore.inputsValidation(workflows[workflowIndex].inputs,
                                                               steps: steps) {
                return failure
            }
            if steps != workflows[workflowIndex].steps {
                captureConfigBeforeChange(workflowID)
            }
            workflows[workflowIndex].steps = steps
            touch(workflowIndex)
            return nil
        }
    }

    /// 编辑器保存整份步骤表：逐条校验，任何一条不合法就整份不落。
    @discardableResult
    func replaceSteps(_ workflowID: UUID, steps: [Workflow.Step]) -> WorkflowEditCore.Failure? {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .indexOutOfRange
        }
        guard !steps.isEmpty else { return .lastStep }
        guard steps.count <= WorkflowEditCore.maxSteps else { return .tooManySteps }
        for step in steps where !WorkflowLogic.isValid(step) {
            switch step.kind {
            case .navigate:
                return step.url?.isEmpty == false ? .invalidURL : .missingURL
            case .openTab:
                return .invalidOpenURL
            case .switchTab:
                return .invalidTab
            case .extract:
                return .invalidExtract
            case .assert, .ifCondition:
                return .invalidAssertion
            case .repeatBlock:
                return .invalidRepeatCount
            default:
                return .invalidSelector
            }
        }
        if let failure = WorkflowEditCore.flowValidation(steps) {
            return failure
        }
        if let failure = WorkflowEditCore.timingValidation(steps) {
            return failure
        }
        if let failure = WorkflowEditCore.inputsValidation(workflows[index].inputs, steps: steps) {
            return failure
        }
        if steps != workflows[index].steps {
            captureConfigBeforeChange(workflowID)
        }
        workflows[index].steps = steps
        touch(index)
        return nil
    }

    /// 编辑器一次性保存步骤 + 输入声明（v0.9.28 ③-1）：两者互相约束（输入名不能与
    /// extract/openTab 变量冲突），所以同一次校验、同一次落盘。
    @discardableResult
    func replaceDraft(_ workflowID: UUID, steps: [Workflow.Step],
                      inputs: [Workflow.Input]) -> WorkflowEditCore.Failure? {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .indexOutOfRange
        }
        guard !steps.isEmpty else { return .lastStep }
        guard steps.count <= WorkflowEditCore.maxSteps else { return .tooManySteps }
        for step in steps where !WorkflowLogic.isValid(step) {
            switch step.kind {
            case .navigate:
                return step.url?.isEmpty == false ? .invalidURL : .missingURL
            case .openTab:
                return .invalidOpenURL
            case .switchTab:
                return .invalidTab
            case .extract:
                return .invalidExtract
            case .assert, .ifCondition:
                return .invalidAssertion
            case .repeatBlock:
                return .invalidRepeatCount
            default:
                return .invalidSelector
            }
        }
        if let failure = WorkflowEditCore.flowValidation(steps) { return failure }
        let normalized: [Workflow.Input]? = inputs.isEmpty ? nil : inputs
        if let failure = WorkflowEditCore.inputsValidation(normalized, steps: steps) {
            return failure
        }
        if steps != workflows[index].steps || normalized != workflows[index].inputs {
            captureConfigBeforeChange(workflowID)
        }
        workflows[index].steps = steps
        workflows[index].inputs = normalized
        touch(index)
        return nil
    }

    /// 编辑器保存输入参数声明（v0.9.28 ③-1）：空数组规范化成 nil；校验不过整份不落。
    @discardableResult
    func replaceInputs(_ workflowID: UUID,
                       inputs: [Workflow.Input]) -> WorkflowEditCore.Failure? {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .indexOutOfRange
        }
        let normalized: [Workflow.Input]? = inputs.isEmpty ? nil : inputs
        if let failure = WorkflowEditCore.inputsValidation(normalized,
                                                           steps: workflows[index].steps) {
            return failure
        }
        if normalized != workflows[index].inputs {
            captureConfigBeforeChange(workflowID)
        }
        workflows[index].inputs = normalized
        touch(index)
        return nil
    }

    // MARK: - Webhook 触发（v0.9.29 ③-1；v0.9.30 ④-1 签名/轮换）

    @discardableResult
    func setWebhook(workflowID: UUID, enabled: Bool) -> (ok: Bool, reason: String?) {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return (false, "workflow not found")
        }
        if enabled, let reason = WorkflowWebhookCore.preflightFailure(for: workflows[index]) {
            return (false, reason)
        }
        if enabled, workflows[index].webhook?.signingEnabled == true,
           workflows[index].webhook?.secretRef == nil {
            return (false, "configure a signing key before enabling this webhook")
        }
        let wasEnabled = workflows[index].webhook?.enabled ?? false
        if wasEnabled != enabled {
            captureConfigBeforeChange(workflowID)
        }
        var webhook = workflows[index].webhook
            ?? Workflow.Webhook(token: WorkflowWebhookCore.newToken(), enabled: false)
        if WorkflowWebhookCore.normalizedToken(webhook.token) == nil {
            webhook.token = WorkflowWebhookCore.newToken()
        }
        webhook.enabled = enabled
        workflows[index].webhook = webhook
        touch(index)
        return (true, nil)
    }

    /// 轮换 token：保留当前启用状态；旧 URL 立即失效。
    @discardableResult
    func rotateWebhookToken(workflowID: UUID) -> Bool {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else { return false }
        var webhook = workflows[index].webhook
            ?? Workflow.Webhook(token: WorkflowWebhookCore.newToken(), enabled: false)
        webhook.token = WorkflowWebhookCore.newToken()
        workflows[index].webhook = webhook
        touch(index)
        return true
    }

    private func touch(_ index: Int) {
        workflows[index].updatedAt = Date()
        save()
    }

    func delete(_ id: UUID) {
        let secretRef = workflows.first(where: { $0.id == id })?.webhook?.secretRef
        workflows.removeAll { $0.id == id }
        // 删除工作流时一并清掉它的配置版本历史（不复活已删工作流）。
        configHistory.clear(for: id)
        // 删除工作流时一并清掉它的定时计划（否则会留下每次都失败的孤儿任务）与运行留痕。
        AgentScheduler.shared.removeWorkflowSchedule(id)
        clearRuns(for: id)
        save()
        WebhookTriggerServer.shared.forgetWorkflow(id)
        if let secretRef { attemptWorkflowSecretCleanup(secretRef) }
    }

    /// 自动化配置包导入（v0.9.47 W-19）：只追加新工作流，保留既有条目/密钥/运行记录。
    func importPackWorkflows(_ items: [Workflow]) {
        guard !items.isEmpty else { return }
        workflows.append(contentsOf: items)
        for workflow in items { captureConfigCreation(workflow, now: workflow.createdAt) }
        save()
    }

    // MARK: - 备份

    /// 备份恢复/批量导入：一律关闭监听、重新生成本机 token，剥离 secretRef，
    /// 不让备份里的悬空引用或旧 token 直接变成可用入口（v0.9.30 ④-1）。
    func replaceAll(_ items: [Workflow]) {
        let oldRefs = workflows.compactMap { $0.webhook?.secretRef }
        let oldWorkflows = workflows
        let oldIDs = Set(oldWorkflows.map(\.id))
        let sanitized = items.map { WorkflowWebhookSigningCore.sanitizedForImport($0) }
        let newIDs = Set(sanitized.map(\.id))
        // 批量导入：先一次捕获仍存活工作流的当前配置，逐条 hash 去重；新增条目按 create 捕获；
        // 被替换掉的 workflowID 历史清理掉，避免复活已不存在的条目。
        configHistory.captureBeforeMutation(
            workflows: oldWorkflows.filter { newIDs.contains($0.id) })
        workflows = sanitized
        save()
        let created = sanitized.filter { !oldIDs.contains($0.id) }
        if !created.isEmpty {
            configHistory.captureCreation(workflows: created)
        }
        configHistory.pruneMissingWorkflowIDs(newIDs)
        let kept = Set(workflows.compactMap { $0.webhook?.secretRef })
        WebhookTriggerServer.shared.forgetAllWorkflows()
        for ref in oldRefs where !kept.contains(ref) { attemptWorkflowSecretCleanup(ref) }
    }

    @discardableResult
    func merge(_ items: [Workflow]) -> Int {
        var ids = Set(workflows.map(\.id))
        var addedWorkflows: [Workflow] = []
        for workflow in items.map({ WorkflowWebhookSigningCore.sanitizedForImport($0) })
        where !ids.contains(workflow.id) {
            workflows.append(workflow)
            ids.insert(workflow.id)
            addedWorkflows.append(workflow)
        }
        if !addedWorkflows.isEmpty {
            save()
            configHistory.captureCreation(workflows: addedWorkflows)
        }
        configHistory.pruneMissingWorkflowIDs(Set(workflows.map(\.id)))
        return addedWorkflows.count
    }

    // MARK: - 配置历史恢复（v0.9.44 W-16）

    struct ConfigHistoryRestoreReceipt: Equatable {
        var workflow: Workflow
        var warnings: [String]
        var webhookSecretPreserved: Bool
        var webhookDisabled: Bool
        var beforeRestoreEntryID: UUID?
        var restoreEntryID: UUID?
    }

    /// 中央恢复路径：先捕获 before-restore，再按配置白名单应用（保留 id/createdAt、
    /// 当前 webhook 密钥；不清 runs/录制态），原子写入并复用 `persistWorkflows` 的
    /// reload。持久化失败恢复内存与历史并返回 `restore-failed`。
    @discardableResult
    func restoreConfigFromHistory(
        workflowID: UUID,
        config: WorkflowConfigHistoryCore.Config,
        now: Date = Date()
    ) -> Result<ConfigHistoryRestoreReceipt, WorkflowConfigHistoryCore.Failure> {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .failure(.workflowNotFound)
        }
        let original = workflows[index]
        let originalSecretRef = original.webhook?.secretRef
        let originalEntries = configHistory.entries
        var beforeRestoreID: UUID?
        switch configHistory.captureOutcome(original, reason: .beforeRestore, now: now) {
        case .failed(let failure):
            return .failure(failure)
        case .recorded(let snapshot):
            beforeRestoreID = snapshot.id
        case .skipped:
            break
        }

        let applied = WorkflowConfigHistoryCore.applyOutcome(
            config: config, to: original, now: now)
        workflows[index] = applied.workflow
        guard persistWorkflows() else {
            workflows[index] = original
            configHistory.replaceEntriesForRollback(originalEntries)
            return .failure(.restoreFailed)
        }

        let restoreStamp = now.addingTimeInterval(0.001)
        switch configHistory.captureOutcome(applied.workflow, reason: .restore,
                                            now: restoreStamp) {
        case .failed:
            workflows[index] = original
            _ = persistWorkflows()
            configHistory.replaceEntriesForRollback(originalEntries)
            return .failure(.restoreFailed)
        case .recorded(let snapshot):
            if let originalSecretRef,
               applied.workflow.webhook?.secretRef != originalSecretRef {
                attemptWorkflowSecretCleanup(originalSecretRef)
            }
            return .success(ConfigHistoryRestoreReceipt(
                workflow: applied.workflow,
                warnings: applied.warnings,
                webhookSecretPreserved: applied.webhookSecretPreserved,
                webhookDisabled: applied.webhookDisabled,
                beforeRestoreEntryID: beforeRestoreID,
                restoreEntryID: snapshot.id))
        case .skipped:
            if let originalSecretRef,
               applied.workflow.webhook?.secretRef != originalSecretRef {
                attemptWorkflowSecretCleanup(originalSecretRef)
            }
            return .success(ConfigHistoryRestoreReceipt(
                workflow: applied.workflow,
                warnings: applied.warnings,
                webhookSecretPreserved: applied.webhookSecretPreserved,
                webhookDisabled: applied.webhookDisabled,
                beforeRestoreEntryID: beforeRestoreID,
                restoreEntryID: nil))
        }
    }

    // MARK: - Webhook 签名配置事务（v0.9.30 ④-1）

    /// 只在前台/桥主动管理动作里 await vault 预读；路由验签只读内存快照，
    /// 未加载/不可读一律 credentialsUnavailable（绝不阻塞主线程或降级 token-only）。
    func webhookSigningAction(workflowID: UUID, action rawAction: String,
                              secret rawSecret: String? = nil,
                              requireTimestamp: Bool? = nil,
                              graceHours: Int? = nil) async -> WorkflowWebhookSigningResult {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return .failure("workflow not found")
        }
        let action = rawAction.lowercased()
        switch action {
        case "disable":
            let original = workflows[index]
            var working = original
            guard var webhook = working.webhook else {
                return .success(generatedSecret: false, previousSecretCleared: false)
            }
            webhook.signingEnabled = false
            webhook.requireTimestamp = nil
            webhook.previousSecretExpiresAt = nil
            working.webhook = webhook
            working.updatedAt = Date()
            captureConfigBeforeChange(from: original, to: working)
            workflows[index] = working
            guard persistWorkflows() else {
                workflows[index] = original
                return .failure("could not update webhook")
            }
            return .success(generatedSecret: false, previousSecretCleared: false)

        case "retire":
            let original = workflows[index]
            var working = original
            guard var webhook = working.webhook else {
                return .success(generatedSecret: false, previousSecretCleared: true)
            }
            // 先清元数据到期：内存校验快照立即不再接受旧密钥，再清 vault previous。
            webhook.previousSecretExpiresAt = nil
            if working.webhook != webhook {
                working.webhook = webhook
                working.updatedAt = Date()
                captureConfigBeforeChange(from: original, to: working)
                workflows[index] = working
                guard persistWorkflows() else {
                    workflows[index] = original
                    return .failure("could not update webhook")
                }
            }
            if let ref = webhook.secretRef {
                _ = await AppSecretsVault.shared.ensureLoadedForUse()
                if AppSecretsVault.shared.workflowWebhookSecret(ref: ref) != nil,
                   !AppSecretsVault.shared.clearWorkflowWebhookPrevious(ref: ref) {
                    return .failure("credentials unavailable")
                }
            }
            return .success(generatedSecret: false, previousSecretCleared: true)

        case "enable", "rotate", "set":
            break
        default:
            return .failure("action must be enable|disable|rotate|retire|set")
        }

        _ = await AppSecretsVault.shared.ensureLoadedForUse()
        guard AppSecretsVault.shared.isLoaded, !AppSecretsVault.shared.isLoading,
              AppSecretsVault.shared.isWritable else {
            return .failure("credentials unavailable")
        }
        retryPendingSecretCleanup()
        let keys = AppSecretsVault.shared.workflowWebhookKeysSnapshot()
        let original = workflows[index]
        var working = original
        var webhook = working.webhook
            ?? Workflow.Webhook(token: WorkflowWebhookCore.newToken(), enabled: false)
        let oldRefRaw = webhook.secretRef
        let oldRef = oldRefRaw.flatMap { WorkflowWebhookSigningCore.normalizedSecretRef($0) }
        let oldRecord = oldRef.flatMap { AppSecretsVault.shared.workflowWebhookSecret(ref: $0) }
        let wasSigned = webhook.signingEnabled == true

        switch action {
        case "enable":
            if wasSigned {
                let snapshot = WorkflowWebhookSigningCore.status(for: webhook, keys: keys,
                                                                  now: Date())
                guard snapshot.secretState == "current" else {
                    return .failure("credentials unavailable")
                }
                webhook.requireTimestamp = requireTimestamp ?? (webhook.requireTimestamp ?? true)
                working.webhook = webhook
                working.updatedAt = Date()
                captureConfigBeforeChange(from: original, to: working)
                workflows[index] = working
                guard persistWorkflows() else {
                    workflows[index] = original
                    return .failure("could not update webhook")
                }
                return .success(generatedSecret: false, previousSecretCleared: false)
            }
            let existingCurrent = oldRef.flatMap { ref -> String? in
                guard let record = AppSecretsVault.shared.workflowWebhookSecret(ref: ref),
                      let normalized = WebhookSignatureCore.normalizedSecret(record.current) else {
                    return nil
                }
                return normalized
            }
            if existingCurrent != nil, let ref = oldRef {
                webhook.secretRef = ref
                webhook.signingEnabled = true
                webhook.requireTimestamp = requireTimestamp ?? true
                webhook.previousSecretExpiresAt = nil
                working.webhook = webhook
                working.updatedAt = Date()
                captureConfigBeforeChange(from: original, to: working)
                workflows[index] = working
                guard persistWorkflows() else {
                    workflows[index] = original
                    return .failure("could not update webhook")
                }
                return .success(generatedSecret: false, previousSecretCleared: false)
            }
            let ref = oldRef ?? WorkflowWebhookSigningCore.newSecretRef()
            let newSecret = WebhookSignatureCore.newSecret()
            let newRecord = WorkflowWebhookSecret(current: newSecret)
            guard AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: newRecord) else {
                return .failure("credentials unavailable")
            }
            webhook.secretRef = ref
            webhook.signingEnabled = true
            webhook.requireTimestamp = requireTimestamp ?? true
            webhook.previousSecretExpiresAt = nil
            working.webhook = webhook
            working.updatedAt = Date()
            captureConfigBeforeChange(from: original, to: working)
            workflows[index] = working
            guard persistWorkflows() else {
                workflows[index] = original
                restoreVaultRecord(ref: ref, oldRefRaw: oldRefRaw, oldRecord: oldRecord)
                return .failure("could not update webhook")
            }
            return .success(revealSecret: newSecret, generatedSecret: true,
                            previousSecretCleared: false)

        case "set":
            guard let rawSecret,
                  let normalized = WebhookSignatureCore.normalizedSecret(rawSecret) else {
                return .failure("invalid secret (32-128 hex chars)")
            }
            let ref = oldRef ?? WorkflowWebhookSigningCore.newSecretRef()
            let now = Date()
            let keepPrevious = oldRecord != nil && oldRef == ref
                && (webhook.previousSecretExpiresAt.map { $0 >= now } ?? false)
            let newRecord = WorkflowWebhookSecret(
                current: normalized,
                previous: keepPrevious ? oldRecord?.previous : nil,
                previousExpiresAt: keepPrevious ? oldRecord?.previousExpiresAt : nil)
            guard AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: newRecord) else {
                return .failure("credentials unavailable")
            }
            webhook.secretRef = ref
            webhook.signingEnabled = true
            webhook.requireTimestamp = requireTimestamp
                ?? (wasSigned ? (webhook.requireTimestamp ?? true) : true)
            webhook.previousSecretExpiresAt = keepPrevious
                ? webhook.previousSecretExpiresAt : nil
            working.webhook = webhook
            working.updatedAt = Date()
            captureConfigBeforeChange(from: original, to: working)
            workflows[index] = working
            guard persistWorkflows() else {
                workflows[index] = original
                restoreVaultRecord(ref: ref, oldRefRaw: oldRefRaw, oldRecord: oldRecord)
                return .failure("could not update webhook")
            }
            return .success(generatedSecret: false, previousSecretCleared: false)

        case "rotate":
            let grace = WorkflowWebhookSigningCore.clampedGraceHours(graceHours)
            let ref = oldRef ?? WorkflowWebhookSigningCore.newSecretRef()
            let now = Date()
            let oldCurrent = oldRecord.flatMap { WebhookSignatureCore.normalizedSecret($0.current) }
            let previousExpiry: Date? = grace > 0 && oldCurrent != nil
                ? now.addingTimeInterval(Double(grace) * 3600) : nil
            let newSecret = WebhookSignatureCore.newSecret()
            let newRecord = WorkflowWebhookSecret(
                current: newSecret,
                previous: previousExpiry == nil ? nil : oldCurrent,
                previousExpiresAt: previousExpiry)
            guard AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: newRecord) else {
                return .failure("credentials unavailable")
            }
            webhook.secretRef = ref
            if let requireTimestamp { webhook.requireTimestamp = requireTimestamp }
            webhook.previousSecretExpiresAt = previousExpiry
            working.webhook = webhook
            working.updatedAt = Date()
            captureConfigBeforeChange(from: original, to: working)
            workflows[index] = working
            guard persistWorkflows() else {
                workflows[index] = original
                restoreVaultRecord(ref: ref, oldRefRaw: oldRefRaw, oldRecord: oldRecord)
                return .failure("could not update webhook")
            }
            return .success(revealSecret: newSecret, graceHours: grace,
                            generatedSecret: true, previousSecretCleared: false)

        default:
            return .failure("action must be enable|disable|rotate|retire|set")
        }
    }

    private func restoreVaultRecord(ref: String, oldRefRaw: String?,
                                    oldRecord: WorkflowWebhookSecret?) {
        let oldNormalized = oldRefRaw.flatMap { WorkflowWebhookSigningCore.normalizedSecretRef($0) }
        if oldNormalized == ref {
            _ = AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: oldRecord)
        } else {
            _ = AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: nil)
        }
    }

    private func attemptWorkflowSecretCleanup(_ ref: String) {
        guard !ref.isEmpty else { return }
        if AppSecretsVault.shared.isLoaded, AppSecretsVault.shared.isWritable,
           AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: nil) {
            if pendingSecretCleanupRefs.remove(ref) != nil {
                AppPrefs.defaults.set(Array(pendingSecretCleanupRefs).sorted(),
                                      forKey: Self.pendingSecretCleanupKey)
            }
            return
        }
        pendingSecretCleanupRefs.insert(ref)
        AppPrefs.defaults.set(Array(pendingSecretCleanupRefs).sorted(),
                              forKey: Self.pendingSecretCleanupKey)
    }

    func retryPendingSecretCleanup() {
        guard !pendingSecretCleanupRefs.isEmpty,
              AppSecretsVault.shared.isLoaded, AppSecretsVault.shared.isWritable else { return }
        for ref in pendingSecretCleanupRefs {
            if AppSecretsVault.shared.saveWorkflowWebhookSecret(ref: ref, record: nil) {
                pendingSecretCleanupRefs.remove(ref)
            }
        }
        AppPrefs.defaults.set(Array(pendingSecretCleanupRefs).sorted(),
                              forKey: Self.pendingSecretCleanupKey)
    }

    // MARK: - 运行记录（v0.9.25 ③-1）

    /// 记录一次运行；同时清理过期的失败截图（每工作流保留最近 10 张）。
    func recordRun(_ run: WorkflowRunRecord) {
        var run = run
        if run.traceID == nil { run.traceID = run.id }
        runs.append(run)
        if runs.count > WorkflowAssertCore.globalHistoryCap {
            runs = WorkflowAssertCore.trimmedRuns(runs)
        }
        saveRuns()
        let scoped = runs.filter { $0.workflowID == run.workflowID }
        for stale in WorkflowAssertCore.staleScreenshots(in: scoped) {
            try? FileManager.default.removeItem(atPath: stale)
        }
    }

    /// 最近运行（新→旧，最多 20 条）；可按工作流过滤。
    func runs(for workflowID: UUID? = nil, limit: Int = WorkflowAssertCore.historyCap) -> [WorkflowRunRecord] {
        let filtered = workflowID.map { id in runs.filter { $0.workflowID == id } } ?? runs
        return Array(filtered.reversed().prefix(max(0, limit)))
    }

    func clearRuns(for workflowID: UUID? = nil) {
        if let workflowID {
            let removed = runs.filter { $0.workflowID == workflowID }
            for path in removed.compactMap(\.screenshotPath) {
                try? FileManager.default.removeItem(atPath: path)
            }
            runs.removeAll { $0.workflowID == workflowID }
        } else {
            runs.removeAll()
        }
        saveRuns()
    }

    /// 截图目录：StorageRoot/workflow-runs/<workflowID>/
    static func runScreenshotURL(workflowID: UUID, runID: UUID) -> URL {
        StorageRoot.directory
            .appendingPathComponent("workflow-runs", isDirectory: true)
            .appendingPathComponent(workflowID.uuidString, isDirectory: true)
            .appendingPathComponent("\(runID.uuidString).png")
    }

    private func loadRuns() {
        guard let data = AppPrefs.defaults.data(forKey: Self.runsKey),
              let decoded = try? JSONDecoder().decode([WorkflowRunRecord].self, from: data) else { return }
        runs = WorkflowAssertCore.trimmedRuns(decoded)
    }

    private func saveRuns() {
        guard let data = try? JSONEncoder().encode(runs) else { return }
        AppPrefs.defaults.set(data, forKey: Self.runsKey)
    }

    private func load() {
        guard let data = AppPrefs.defaults.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([Workflow].self, from: data) else { return }
        workflows = decoded
    }

    private func save() {
        _ = persistWorkflows()
    }

    @discardableResult
    private func persistWorkflows() -> Bool {
        // 编辑后不再满足无人值守预检（敏感步骤/敏感输入/跨标签）的已启用
        // webhook 自动降级关闭（保留 token，便于改回后重新启用）。
        for index in workflows.indices where workflows[index].webhook?.enabled == true {
            if WorkflowWebhookCore.preflightFailure(for: workflows[index]) != nil {
                workflows[index].webhook?.enabled = false
            }
        }
        guard let data = try? JSONEncoder().encode(workflows) else { return false }
        AppPrefs.defaults.set(data, forKey: Self.key)
        WebhookTriggerServer.shared.reload()
        return true
    }
}

/// v0.9.30 ④-1：工作流签名配置动作结果。明文只在首次生成/轮换时通过
/// `revealSecret` 返回一次给主动调用方展示；普通状态只给短指纹。
nonisolated struct WorkflowWebhookSigningResult: Equatable, Sendable {
    let ok: Bool
    let reason: String?
    let revealSecret: String?
    let graceHours: Int?
    let generatedSecret: Bool
    let previousSecretCleared: Bool

    static func success(revealSecret: String? = nil, graceHours: Int? = nil,
                        generatedSecret: Bool,
                        previousSecretCleared: Bool) -> WorkflowWebhookSigningResult {
        WorkflowWebhookSigningResult(ok: true, reason: nil, revealSecret: revealSecret,
                                     graceHours: graceHours,
                                     generatedSecret: generatedSecret,
                                     previousSecretCleared: previousSecretCleared)
    }

    static func failure(_ reason: String) -> WorkflowWebhookSigningResult {
        WorkflowWebhookSigningResult(ok: false, reason: reason, revealSecret: nil,
                                     graceHours: nil, generatedSecret: false,
                                     previousSecretCleared: false)
    }
}
