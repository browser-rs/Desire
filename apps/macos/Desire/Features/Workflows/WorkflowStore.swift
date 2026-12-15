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
    private static let maxSteps = 200

    private init() {
        load()
        loadRuns()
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
        workflows[index].name = trimmed
        workflows[index].updatedAt = Date()
        save()
    }

    /// 站点访问提示开关（v0.8.0）。
    func setOfferOnVisit(_ id: UUID, _ offer: Bool) {
        guard let index = workflows.firstIndex(where: { $0.id == id }) else { return }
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
        workflows[index].inputs = normalized
        touch(index)
        return nil
    }

    // MARK: - Webhook 触发（v0.9.29 ③-1）

    @discardableResult
    func setWebhook(workflowID: UUID, enabled: Bool) -> (ok: Bool, reason: String?) {
        guard let index = workflows.firstIndex(where: { $0.id == workflowID }) else {
            return (false, "workflow not found")
        }
        if enabled, let reason = WorkflowWebhookCore.preflightFailure(for: workflows[index]) {
            return (false, reason)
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
        workflows.removeAll { $0.id == id }
        // 删除工作流时一并清掉它的定时计划（否则会留下每次都失败的孤儿任务）与运行留痕。
        AgentScheduler.shared.removeWorkflowSchedule(id)
        clearRuns(for: id)
        save()
    }

    // MARK: - 备份

    func replaceAll(_ items: [Workflow]) {
        workflows = items
        save()
    }

    @discardableResult
    func merge(_ items: [Workflow]) -> Int {
        var ids = Set(workflows.map(\.id))
        var added = 0
        for workflow in items where !ids.contains(workflow.id) {
            workflows.append(workflow)
            ids.insert(workflow.id)
            added += 1
        }
        if added > 0 { save() }
        return added
    }

    // MARK: - 运行记录（v0.9.25 ③-1）

    /// 记录一次运行；同时清理过期的失败截图（每工作流保留最近 10 张）。
    func recordRun(_ run: WorkflowRunRecord) {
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
        // 编辑后不再满足无人值守预检（敏感步骤/敏感输入/跨标签）的已启用
        // webhook 自动降级关闭（保留 token，便于改回后重新启用）。
        for index in workflows.indices where workflows[index].webhook?.enabled == true {
            if WorkflowWebhookCore.preflightFailure(for: workflows[index]) != nil {
                workflows[index].webhook?.enabled = false
            }
        }
        guard let data = try? JSONEncoder().encode(workflows) else { return }
        AppPrefs.defaults.set(data, forKey: Self.key)
        WebhookTriggerServer.shared.reload()
    }
}
