import CryptoKit
import Foundation

extension Workflow.Step: @unchecked Sendable {}
extension Workflow.Step.Kind: @unchecked Sendable {}

/// 工作流配置版本历史纯逻辑（v0.9.44 W-16，Foundation-only 进 harness）。
///
/// 只保存可编辑配置白名单：name/host/startURL/steps/offerOnVisit/profileID/
/// containerID/inputs/webhook{enabled,signingEnabled,requireTimestamp}。webhook
/// 的 token/secretRef/previousSecretExpiresAt、运行记录、录制态与敏感步骤值
/// 既不进入 `Config`，也不会被哈希、落盘或桥返回。
nonisolated enum WorkflowConfigHistoryCore {
    static let schema = "workflow-config-history/1"
    static let historyVersion = 1
    static let maxPerWorkflow = 5
    static let maxTotal = 200
    static let maxSnapshotBytes = 256 * 1024
    static let maxSteps = WorkflowEditCore.maxSteps
    static let maxChangedStepIndices = 20
    static let changedFieldOrder = [
        "name", "host", "startURL", "steps", "inputs",
        "offerOnVisit", "profileID", "containerID", "webhook",
    ]

    enum Reason: String, Codable, Equatable, Sendable {
        case create
        case change
        case beforeRestore = "before-restore"
        case restore
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case workflowNotFound = "workflow-not-found"
        case snapshotNotFound = "snapshot-not-found"
        case invalidSnapshot = "invalid-snapshot"
        case confirmRequired = "confirm-required"
        case nameConflict = "name-conflict"
        case invalidSteps = "invalid-steps"
        case invalidInputs = "invalid-inputs"
        case invalidWebhook = "invalid-webhook"
        case webhookSecretMissing = "webhook-secret-missing"
        case webhookPreflightFailed = "webhook-preflight-failed"
        case snapshotTooLarge = "snapshot-too-large"
        case historyWriteFailed = "history-write-failed"
        case restoreFailed = "restore-failed"
        case historyEmpty = "history-empty"
    }

    struct Config: Codable, Equatable, Sendable {
        var name: String
        var host: String
        var startURL: String
        var steps: [Workflow.Step]
        var offerOnVisit: Bool?
        var profileID: UUID?
        var containerID: UUID?
        var inputs: [Workflow.Input]?
        var webhookEnabled: Bool
        var signingEnabled: Bool?
        var requireTimestamp: Bool?

        init(name: String = "", host: String = "", startURL: String = "",
             steps: [Workflow.Step] = [], offerOnVisit: Bool? = nil,
             profileID: UUID? = nil, containerID: UUID? = nil,
             inputs: [Workflow.Input]? = nil, webhookEnabled: Bool = false,
             signingEnabled: Bool? = nil, requireTimestamp: Bool? = nil) {
            self.name = name
            self.host = host
            self.startURL = startURL
            self.steps = steps
            self.offerOnVisit = offerOnVisit
            self.profileID = profileID
            self.containerID = containerID
            self.inputs = inputs
            self.webhookEnabled = webhookEnabled
            self.signingEnabled = signingEnabled
            self.requireTimestamp = requireTimestamp
        }

        private enum CodingKeys: String, CodingKey {
            case name, host, startURL, steps, offerOnVisit, profileID, containerID, inputs
            case webhookEnabled, signingEnabled, requireTimestamp
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
            startURL = try c.decodeIfPresent(String.self, forKey: .startURL) ?? ""
            steps = try c.decodeIfPresent([Workflow.Step].self, forKey: .steps) ?? []
            offerOnVisit = try c.decodeIfPresent(Bool.self, forKey: .offerOnVisit)
            profileID = try c.decodeIfPresent(UUID.self, forKey: .profileID)
            containerID = try c.decodeIfPresent(UUID.self, forKey: .containerID)
            inputs = try c.decodeIfPresent([Workflow.Input].self, forKey: .inputs)
            webhookEnabled = try c.decodeIfPresent(Bool.self, forKey: .webhookEnabled) ?? false
            signingEnabled = try c.decodeIfPresent(Bool.self, forKey: .signingEnabled)
            requireTimestamp = try c.decodeIfPresent(Bool.self, forKey: .requireTimestamp)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(host, forKey: .host)
            try c.encode(startURL, forKey: .startURL)
            try c.encode(steps, forKey: .steps)
            try c.encodeIfPresent(offerOnVisit, forKey: .offerOnVisit)
            try c.encodeIfPresent(profileID, forKey: .profileID)
            try c.encodeIfPresent(containerID, forKey: .containerID)
            try c.encodeIfPresent(inputs, forKey: .inputs)
            try c.encode(webhookEnabled, forKey: .webhookEnabled)
            try c.encodeIfPresent(signingEnabled, forKey: .signingEnabled)
            try c.encodeIfPresent(requireTimestamp, forKey: .requireTimestamp)
        }

        static func from(_ workflow: Workflow) -> Config {
            WorkflowConfigHistoryCore.config(from: workflow)
        }

        static func from(workflow: Workflow) -> Config {
            WorkflowConfigHistoryCore.config(from: workflow)
        }

        func contentHash() -> String {
            WorkflowConfigHistoryCore.contentHash(self)
        }
    }

    struct Summary: Codable, Equatable, Sendable {
        var name: String
        var host: String
        var stepCount: Int

        init(name: String, host: String, stepCount: Int) {
            self.name = name
            self.host = host
            self.stepCount = stepCount
        }

        private enum CodingKeys: String, CodingKey { case name, host, stepCount }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
            stepCount = try c.decodeIfPresent(Int.self, forKey: .stepCount) ?? 0
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(host, forKey: .host)
            try c.encode(stepCount, forKey: .stepCount)
        }
    }

    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var workflowID: UUID
        var capturedAt: Date
        var reason: Reason
        var config: Config
        var configHash: String
        var stepCount: Int
        var summary: Summary

        init(id: UUID = UUID(), workflowID: UUID, capturedAt: Date, reason: Reason,
             config: Config, configHash: String? = nil, stepCount: Int? = nil,
             summary: Summary? = nil) {
            self.id = id
            self.workflowID = workflowID
            self.capturedAt = capturedAt
            self.reason = reason
            self.config = config
            self.configHash = configHash ?? WorkflowConfigHistoryCore.contentHash(config)
            self.stepCount = stepCount ?? config.steps.count
            self.summary = summary ?? Summary(name: config.name, host: config.host,
                                              stepCount: self.stepCount)
        }

        private enum CodingKeys: String, CodingKey {
            case id, workflowID, capturedAt, reason, config, configHash, stepCount, summary
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            workflowID = try c.decode(UUID.self, forKey: .workflowID)
            capturedAt = try c.decode(Date.self, forKey: .capturedAt)
            reason = try c.decode(Reason.self, forKey: .reason)
            config = try c.decode(Config.self, forKey: .config)
            configHash = try c.decodeIfPresent(String.self, forKey: .configHash) ?? ""
            stepCount = try c.decodeIfPresent(Int.self, forKey: .stepCount)
                ?? config.steps.count
            summary = try c.decodeIfPresent(Summary.self, forKey: .summary)
                ?? Summary(name: config.name, host: config.host, stepCount: stepCount)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(workflowID, forKey: .workflowID)
            try c.encode(capturedAt, forKey: .capturedAt)
            try c.encode(reason, forKey: .reason)
            try c.encode(config, forKey: .config)
            try c.encode(configHash, forKey: .configHash)
            try c.encode(stepCount, forKey: .stepCount)
            try c.encode(summary, forKey: .summary)
        }
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Snapshot]

        init(version: Int = WorkflowConfigHistoryCore.historyVersion,
             entries: [Snapshot] = []) {
            self.version = version
            self.entries = entries
        }

        private enum CodingKeys: String, CodingKey { case version, entries }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
            entries = try c.decodeIfPresent([Snapshot].self, forKey: .entries) ?? []
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(version, forKey: .version)
            try c.encode(entries, forKey: .entries)
        }
    }

    struct StepChange: Equatable, Sendable {
        var index: Int
        var beforeKind: String?
        var afterKind: String?
    }

    struct WebhookFlagChange: Equatable, Sendable {
        var field: String
        var before: Bool?
        var after: Bool?
    }

    struct Diff: Equatable, Sendable {
        var changedFields: [String]
        var stepCountBefore: Int
        var stepCountAfter: Int
        var changedStepCount: Int
        var changedStepIndices: [Int]
        var firstChangedSteps: [StepChange]
        var inputsAdded: [String]
        var inputsRemoved: [String]
        var inputsEdited: [String]
        var webhookChanged: Bool
        var webhookFlagChanges: [WebhookFlagChange]
    }

    struct ApplyOutcome: Equatable {
        var workflow: Workflow
        var warnings: [String]
        var webhookSecretPreserved: Bool
        var webhookDisabled: Bool
    }

    // MARK: - Capture

    /// 白名单配置构造：敏感步骤值与敏感输入默认值一律清空；webhook 只取
    /// 三个非密钥开关，token/secretRef/previousSecretExpiresAt 绝不进入 Config。
    static func config(from workflow: Workflow) -> Config {
        let webhook = workflow.webhook
        return Config(
            name: workflow.name,
            host: workflow.host,
            startURL: workflow.startURL,
            steps: sanitizedSteps(workflow.steps),
            offerOnVisit: workflow.offerOnVisit,
            profileID: workflow.profileID,
            containerID: workflow.containerID,
            inputs: sanitizedInputs(workflow.inputs),
            webhookEnabled: webhook?.enabled ?? false,
            signingEnabled: webhook?.signingEnabled,
            requireTimestamp: webhook?.requireTimestamp)
    }

    static func from(workflow: Workflow) -> Config {
        config(from: workflow)
    }

    static func sanitizedSteps(_ steps: [Workflow.Step]) -> [Workflow.Step] {
        steps.map { step in
            guard step.sensitive else { return step }
            var copy = step
            copy.value = nil
            return copy
        }
    }

    static func sanitizedInputs(_ inputs: [Workflow.Input]?) -> [Workflow.Input]? {
        guard let inputs else { return nil }
        return inputs.map { input in
            guard input.sensitive else { return input }
            var copy = input
            copy.defaultValue = nil
            return copy
        }
    }

    /// 规范化 JSON（sortedKeys/withoutEscapingSlashes）的 SHA-256。
    static func contentHash(_ config: Config) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(config) else { return "" }
        return sha256Hex(data)
    }

    static func snapshot(of workflow: Workflow, reason: Reason,
                         now: Date = Date()) -> Result<Snapshot, Failure> {
        let config = config(from: workflow)
        if let failure = validate(config: config, workflowID: workflow.id,
                                  existingNames: [], existingWorkflowID: workflow.id) {
            return .failure(failure)
        }
        let snapshot = Snapshot(workflowID: workflow.id, capturedAt: now,
                                reason: reason, config: config)
        guard let data = try? JSONEncoder().encode(snapshot),
              data.count <= maxSnapshotBytes else {
            return .failure(.snapshotTooLarge)
        }
        return .success(snapshot)
    }

    /// 同工作流最新版本 hash 相同跳过；`before-restore` 与 `restore` 始终保留。
    static func record(_ snapshot: Snapshot, into entries: [Snapshot]) -> [Snapshot] {
        if snapshot.reason != .beforeRestore, snapshot.reason != .restore,
           let latest = latestEntry(for: snapshot.workflowID, in: entries),
           latest.configHash == snapshot.configHash {
            return entries
        }
        var next = entries
        next.insert(snapshot, at: 0)
        return sortedNewestFirst(next)
    }

    /// 每工作流最新 5 条 + 全局最新 200 条；同时间按 ID 稳定排序。
    static func prune(_ entries: [Snapshot],
                      perWorkflow: Int = maxPerWorkflow,
                      total: Int = maxTotal) -> [Snapshot] {
        guard perWorkflow > 0, total > 0 else { return [] }
        let sorted = sortedNewestFirst(entries)
        var counts: [UUID: Int] = [:]
        var kept: [Snapshot] = []
        for entry in sorted {
            guard kept.count < total else { break }
            let count = counts[entry.workflowID, default: 0]
            guard count < perWorkflow else { continue }
            counts[entry.workflowID] = count + 1
            kept.append(entry)
        }
        return kept
    }

    static func entries(for workflowID: UUID, in entries: [Snapshot],
                        limit: Int = maxPerWorkflow) -> [Snapshot] {
        guard limit > 0 else { return [] }
        let bounded = min(limit, maxPerWorkflow)
        let matching = sortedNewestFirst(entries.filter { $0.workflowID == workflowID })
        return Array(matching.prefix(bounded))
    }

    // MARK: - Diff

    static func diff(current: Config, snapshot: Config) -> Diff {
        var changed: [String] = []
        if current.name != snapshot.name { changed.append("name") }
        if current.host != snapshot.host { changed.append("host") }
        if current.startURL != snapshot.startURL { changed.append("startURL") }
        if current.steps != snapshot.steps { changed.append("steps") }
        if current.inputs != snapshot.inputs { changed.append("inputs") }
        if current.offerOnVisit != snapshot.offerOnVisit { changed.append("offerOnVisit") }
        if current.profileID != snapshot.profileID { changed.append("profileID") }
        if current.containerID != snapshot.containerID { changed.append("containerID") }
        let webhookChanged = current.webhookEnabled != snapshot.webhookEnabled
            || current.signingEnabled != snapshot.signingEnabled
            || current.requireTimestamp != snapshot.requireTimestamp
        if webhookChanged { changed.append("webhook") }

        let beforeSteps = snapshot.steps
        let afterSteps = current.steps
        let maxCount = max(beforeSteps.count, afterSteps.count)
        var indices: [Int] = []
        var firstSteps: [StepChange] = []
        var changedStepCount = 0
        if maxCount > 0 {
            for index in 0..<maxCount {
                let before = index < beforeSteps.count ? beforeSteps[index] : nil
                let after = index < afterSteps.count ? afterSteps[index] : nil
                if let before, let after, before == after { continue }
                changedStepCount += 1
                if indices.count < maxChangedStepIndices {
                    indices.append(index)
                    firstSteps.append(StepChange(
                        index: index,
                        beforeKind: before?.kind.rawValue,
                        afterKind: after?.kind.rawValue))
                }
            }
        }

        let inputDiff = inputChanges(current: current.inputs, snapshot: snapshot.inputs)
        var flagChanges: [WebhookFlagChange] = []
        if current.webhookEnabled != snapshot.webhookEnabled {
            flagChanges.append(WebhookFlagChange(
                field: "enabled", before: snapshot.webhookEnabled,
                after: current.webhookEnabled))
        }
        if current.signingEnabled != snapshot.signingEnabled {
            flagChanges.append(WebhookFlagChange(
                field: "signingEnabled", before: snapshot.signingEnabled,
                after: current.signingEnabled))
        }
        if current.requireTimestamp != snapshot.requireTimestamp {
            flagChanges.append(WebhookFlagChange(
                field: "requireTimestamp", before: snapshot.requireTimestamp,
                after: current.requireTimestamp))
        }

        return Diff(
            changedFields: changed,
            stepCountBefore: beforeSteps.count,
            stepCountAfter: afterSteps.count,
            changedStepCount: changedStepCount,
            changedStepIndices: indices,
            firstChangedSteps: firstSteps,
            inputsAdded: inputDiff.added,
            inputsRemoved: inputDiff.removed,
            inputsEdited: inputDiff.edited,
            webhookChanged: webhookChanged,
            webhookFlagChanges: flagChanges)
    }

    static func diff(current workflow: Workflow, snapshot: Snapshot) -> Diff {
        diff(current: config(from: workflow), snapshot: snapshot.config)
    }

    private static func inputChanges(current: [Workflow.Input]?,
                                     snapshot: [Workflow.Input]?)
        -> (added: [String], removed: [String], edited: [String]) {
        let currentInputs = current ?? []
        let snapshotInputs = snapshot ?? []
        var snapshotMap: [String: Workflow.Input] = [:]
        for input in snapshotInputs where snapshotMap[input.name] == nil {
            snapshotMap[input.name] = input
        }
        var currentMap: [String: Workflow.Input] = [:]
        for input in currentInputs where currentMap[input.name] == nil {
            currentMap[input.name] = input
        }
        var added: [String] = []
        var seen = Set<String>()
        for input in currentInputs where seen.insert(input.name).inserted {
            if snapshotMap[input.name] == nil { added.append(input.name) }
        }
        var removed: [String] = []
        var seenRemoved = Set<String>()
        for input in snapshotInputs where seenRemoved.insert(input.name).inserted {
            if currentMap[input.name] == nil { removed.append(input.name) }
        }
        var edited: [String] = []
        var seenEdited = Set<String>()
        for input in currentInputs where seenEdited.insert(input.name).inserted {
            guard let before = snapshotMap[input.name] else { continue }
            if before != input { edited.append(input.name) }
        }
        return (added, removed, edited)
    }

    // MARK: - Validation / restore

    /// 恢复前配置校验：名称/站点非空、名称冲突、步骤 1...200 + 逐条/控制流/
    /// 时序校验、输入声明校验（全部复用 `WorkflowEditCore`）、webhook 结构校验。
    /// webhook 预检失败/缺密钥按默认策略在恢复时禁用并给 warning（见 applyOutcome）。
    static func validate(config: Config, workflowID: UUID,
                         existingNames: [String],
                         existingWorkflowID: UUID?) -> Failure? {
        let name = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        let startURL = config.startURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !host.isEmpty, !startURL.isEmpty else {
            return .invalidInput
        }
        let lowered = name.lowercased()
        if existingNames.contains(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lowered
        }) {
            return .nameConflict
        }
        let steps = config.steps
        guard !steps.isEmpty, steps.count <= maxSteps else { return .invalidSteps }
        for step in steps {
            if step.sensitive && step.value != nil { return .invalidSteps }
            guard WorkflowLogic.isValid(step) else { return .invalidSteps }
        }
        if WorkflowEditCore.flowValidation(steps) != nil { return .invalidSteps }
        if WorkflowEditCore.timingValidation(steps) != nil { return .invalidSteps }
        if WorkflowEditCore.inputsValidation(config.inputs, steps: steps) != nil {
            return .invalidInputs
        }
        if config.requireTimestamp == true && config.signingEnabled != true {
            return .invalidWebhook
        }
        return nil
    }

    /// 快照结构完整性：所属工作流、步数/summary、hash、大小、敏感值残留。
    static func validate(_ snapshot: Snapshot, workflowID: UUID? = nil) -> Failure? {
        validateSnapshot(snapshot, workflowID: workflowID)
    }

    static func validateSnapshot(_ snapshot: Snapshot,
                                 workflowID: UUID? = nil) -> Failure? {
        if let workflowID, snapshot.workflowID != workflowID {
            return .invalidSnapshot
        }
        if snapshot.config.steps.isEmpty || snapshot.config.steps.count > maxSteps {
            return .invalidSnapshot
        }
        if snapshot.stepCount != snapshot.config.steps.count { return .invalidSnapshot }
        if snapshot.summary.stepCount != snapshot.config.steps.count { return .invalidSnapshot }
        if snapshot.summary.name != snapshot.config.name
            || snapshot.summary.host != snapshot.config.host {
            return .invalidSnapshot
        }
        if snapshot.configHash != contentHash(snapshot.config) { return .invalidSnapshot }
        if snapshot.config.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || snapshot.config.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || snapshot.config.startURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .invalidSnapshot
        }
        if snapshot.config.steps.contains(where: { $0.sensitive && $0.value != nil }) {
            return .invalidSnapshot
        }
        if let data = try? JSONEncoder().encode(snapshot), data.count > maxSnapshotBytes {
            return .snapshotTooLarge
        }
        return nil
    }

    /// 恢复应用：配置字段来自快照，保留 id/createdAt 与当前 webhook 非配置密钥
    /// （token/secretRef/previousSecretExpiresAt），updatedAt 设为 now；webhook
    /// 预检失败或缺当前密钥时禁用并返回 warning，不改运行记录/录制态。
    static func applyOutcome(config: Config, to current: Workflow,
                             now: Date = Date()) -> ApplyOutcome {
        var updated = current
        updated.name = config.name
        updated.host = config.host
        updated.startURL = config.startURL
        updated.steps = sanitizedSteps(config.steps)
        updated.offerOnVisit = config.offerOnVisit
        updated.profileID = config.profileID
        updated.containerID = config.containerID
        updated.inputs = sanitizedInputs(config.inputs)
        updated.updatedAt = now

        let wantsWebhook = config.webhookEnabled
            || config.signingEnabled != nil
            || config.requireTimestamp != nil
        let currentWebhook = current.webhook
        let currentTokenAvailable = !((currentWebhook?.token ?? "").isEmpty)
        let currentSecretAvailable = !((currentWebhook?.secretRef ?? "").isEmpty)
        let credentialAvailable = config.signingEnabled == true
            ? currentSecretAvailable : currentTokenAvailable
        let secretPreserved = wantsWebhook && credentialAvailable

        if wantsWebhook {
            if let currentWebhook {
                var webhook = currentWebhook
                webhook.enabled = config.webhookEnabled
                webhook.signingEnabled = config.signingEnabled
                webhook.requireTimestamp = config.requireTimestamp
                updated.webhook = webhook
            } else {
                updated.webhook = Workflow.Webhook(
                    token: WorkflowWebhookCore.newToken(),
                    enabled: false,
                    signingEnabled: config.signingEnabled,
                    requireTimestamp: config.requireTimestamp)
            }
        } else {
            // 恢复后的配置不再需要 webhook：连带移除 webhook 承载（凭据不再保留）。
            updated.webhook = nil
        }

        var warnings: [String] = []
        var webhookDisabled = false
        if config.webhookEnabled {
            if WorkflowWebhookCore.preflightFailure(for: updated) != nil {
                warnings.append(Failure.webhookPreflightFailed.rawValue)
                updated.webhook?.enabled = false
                webhookDisabled = true
            }
            if !credentialAvailable {
                warnings.append(Failure.webhookSecretMissing.rawValue)
                updated.webhook?.enabled = false
                webhookDisabled = true
            }
            if updated.webhook?.enabled == true,
               config.signingEnabled != true,
               (updated.webhook?.token.isEmpty ?? true) {
                warnings.append(Failure.webhookSecretMissing.rawValue)
                updated.webhook?.enabled = false
                webhookDisabled = true
            }
        }
        var uniqueWarnings: [String] = []
        for warning in warnings where !uniqueWarnings.contains(warning) {
            uniqueWarnings.append(warning)
        }

        return ApplyOutcome(workflow: updated, warnings: uniqueWarnings,
                            webhookSecretPreserved: secretPreserved,
                            webhookDisabled: webhookDisabled)
    }

    static func applyOutcome(snapshot: Snapshot, to current: Workflow,
                             now: Date = Date()) -> ApplyOutcome {
        applyOutcome(config: snapshot.config, to: current, now: now)
    }

    static func apply(_ snapshot: Snapshot, to current: Workflow,
                      now: Date = Date()) -> Workflow {
        applyOutcome(snapshot: snapshot, to: current, now: now).workflow
    }

    static func apply(snapshot: Snapshot, to current: Workflow,
                      now: Date = Date()) -> Workflow {
        apply(snapshot, to: current, now: now)
    }

    static func apply(_ config: Config, to current: Workflow,
                      now: Date = Date()) -> Workflow {
        applyOutcome(config: config, to: current, now: now).workflow
    }

    // MARK: - Helpers

    private static func latestEntry(for workflowID: UUID,
                                    in entries: [Snapshot]) -> Snapshot? {
        var latest: Snapshot?
        for entry in entries where entry.workflowID == workflowID {
            if let current = latest {
                if entry.capturedAt > current.capturedAt
                    || (entry.capturedAt == current.capturedAt
                        && entry.id.uuidString < current.id.uuidString) {
                    latest = entry
                }
            } else {
                latest = entry
            }
        }
        return latest
    }

    private static func sortedNewestFirst(_ entries: [Snapshot]) -> [Snapshot] {
        entries.sorted { a, b in
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
