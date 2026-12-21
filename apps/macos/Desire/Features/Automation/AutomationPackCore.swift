import CryptoKit
import Foundation

/// 定时任务/工作流独立配置迁移包（v0.9.47 W-19，Foundation-only 进 harness）。
/// 显式字段白名单；不导出 secrets、本机路径/私有 URL、机器绑定 UUID、运行态。
nonisolated enum AutomationPackCore {
    static let schema = "desire-automation-pack/1"
    static let maxFileBytes = 1_000_000
    static let maxTasks = 200
    static let maxWorkflows = 200
    static let maxPromptBytes = 64 * 1024
    static let maxSteps = 200
    static let maxNameChars = 120
    static let allowedBuiltins: Set<String> = [
        "weeklyReport", "dailyBrief", "promotionMentionScan", "operationsLoop", "bookmarkLinkCheck",
    ]

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPack = "invalid-pack"
        case unsupportedSchema = "unsupported-schema"
        case packTooLarge = "pack-too-large"
        case tooManyItems = "too-many-items"
        case invalidItem = "invalid-item"
        case duplicateName = "duplicate-name"
        case packChanged = "pack-changed"
        case confirmRequired = "confirm-required"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case applyFailed = "apply-failed"
    }

    enum Policy: String, Codable, CaseIterable, Sendable {
        case skip, rename
    }

    struct TriggerEntry: Codable, Equatable, Sendable {
        var kind: String
        var value: String
        var debounceSeconds: Int? = nil
        var minIntervalSeconds: Int? = nil
        var keywords: [String]? = nil
        var keywordMode: String? = nil
        var excludeKeywords: [String]? = nil
        var requireTimestamp: Bool? = nil
    }

    struct TaskEntry: Codable, Equatable, Sendable {
        var name: String
        var prompt: String
        var builtin: String? = nil
        var recurrence: AgentScheduler.ScheduledTask.Recurrence
        var chainTo: String? = nil
        var deferInQuietHours: Bool? = nil
        var jobTemplate: String? = nil
        var retryLimit: Int? = nil
        var dailyTokenBudget: Int? = nil
        var timeZone: String? = nil
        var dependsOn: [String]? = nil
        var trigger: TriggerEntry? = nil
        var redacted: [String] = []
    }

    struct WebhookFlags: Codable, Equatable, Sendable {
        var wasEnabled: Bool = false
        var signingEnabled: Bool? = nil
        var requireTimestamp: Bool? = nil
    }

    struct WorkflowEntry: Codable, Equatable, Sendable {
        var name: String
        var host: String
        var startURL: String
        var steps: [Workflow.Step] = []
        var inputs: [Workflow.Input]? = nil
        var webhook: WebhookFlags? = nil
        var redacted: [String] = []
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String = AutomationPackCore.schema
        var exportedAt: Date
        var appVersion: String?
        var tasks: [TaskEntry]
        var workflows: [WorkflowEntry]
        var contentHash: String = ""
    }

    struct PlanItem: Equatable, Sendable {
        var originalName: String
        var finalName: String
        var action: String
        var redacted: [String]
    }

    struct Plan: Equatable, Sendable {
        var packHash: String
        var policy: Policy
        var tasks: [PlanItem]
        var workflows: [PlanItem]
        var warnings: [String]
    }

    // MARK: - Export sanitization

    static func sanitize(task: AgentScheduler.ScheduledTask) -> Result<TaskEntry, Failure> {
        let name = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maxNameChars,
              task.prompt.utf8.count <= maxPromptBytes else { return .failure(.invalidItem) }
        if let builtin = task.builtin, !allowedBuiltins.contains(builtin) {
            return .failure(.invalidItem)
        }
        var redacted: [String] = []
        if task.profileID != nil { redacted.append("profileID") }
        if task.containerID != nil { redacted.append("containerID") }
        if task.contextPackIDs?.isEmpty == false { redacted.append("contextPackIDs") }
        var trigger: TriggerEntry?
        if let raw = task.trigger {
            switch raw.kind {
            case .deeplink:
                trigger = TriggerEntry(kind: "deeplink", value: raw.value,
                                       debounceSeconds: raw.debounceSeconds,
                                       minIntervalSeconds: raw.minIntervalSeconds,
                                       keywords: raw.keywords, keywordMode: raw.keywordMode,
                                       excludeKeywords: raw.excludeKeywords,
                                       requireTimestamp: raw.requireTimestamp)
            case .folder:
                redacted.append("trigger.folder")
            case .feed:
                redacted.append("trigger.feed")
            case .webhook:
                redacted.append("trigger.webhook")
            }
        }
        let entry = TaskEntry(
            name: name, prompt: task.prompt, builtin: task.builtin,
            recurrence: task.recurrence, chainTo: task.chainTo,
            deferInQuietHours: task.deferInQuietHours, jobTemplate: task.jobTemplate,
            retryLimit: task.retryLimit, dailyTokenBudget: task.dailyTokenBudget,
            timeZone: task.timeZone, dependsOn: task.dependsOn,
            trigger: trigger, redacted: redacted)
        return .success(entry)
    }

    static func sanitize(workflow: Workflow) -> Result<WorkflowEntry, Failure> {
        let name = workflow.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maxNameChars,
              !workflow.host.isEmpty, !workflow.startURL.isEmpty,
              workflow.steps.count <= maxSteps else { return .failure(.invalidItem) }
        var redacted: [String] = []
        if workflow.profileID != nil { redacted.append("profileID") }
        if workflow.containerID != nil { redacted.append("containerID") }
        var sensitiveDefaults = false
        let inputs: [Workflow.Input]? = workflow.inputs?.map { input in
            var copy = input
            if copy.sensitive, copy.defaultValue != nil {
                copy.defaultValue = nil
                sensitiveDefaults = true
            }
            return copy
        }
        if sensitiveDefaults { redacted.append("sensitiveDefaults") }
        var strippedSensitiveSteps = false
        let steps: [Workflow.Step] = workflow.steps.map { step in
            var copy = step
            if copy.sensitive, copy.value != nil {
                copy.value = nil
                strippedSensitiveSteps = true
            }
            return copy
        }
        if strippedSensitiveSteps { redacted.append("sensitiveStepValues") }
        var flags: WebhookFlags?
        if let webhook = workflow.webhook {
            flags = WebhookFlags(wasEnabled: webhook.enabled,
                                 signingEnabled: webhook.signingEnabled,
                                 requireTimestamp: webhook.requireTimestamp)
            redacted.append("webhookSecrets")
        }
        let entry = WorkflowEntry(name: name, host: workflow.host,
                                  startURL: workflow.startURL, steps: steps,
                                  inputs: inputs, webhook: flags, redacted: redacted)
        return .success(entry)
    }

    static func canonicalEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(MonthlyUsageReportCore.iso(date))
        }
        return encoder
    }

    static func contentHash(_ pack: Pack) -> String {
        var copy = pack
        copy.contentHash = ""
        guard let data = try? canonicalEncoder().encode(copy) else { return "" }
        return MonthlyUsageReportCore.sha256Hex(data)
    }

    private static func validatePayload(_ pack: Pack) -> Failure? {
        guard pack.schema == schema else { return .unsupportedSchema }
        guard !pack.tasks.isEmpty || !pack.workflows.isEmpty else { return .invalidPack }
        guard pack.tasks.count <= maxTasks, pack.workflows.count <= maxWorkflows else { return .tooManyItems }
        var names: Set<String> = []
        for task in pack.tasks {
            let name = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= maxNameChars,
                  task.prompt.utf8.count <= maxPromptBytes else { return .invalidItem }
            guard names.insert("t:" + name.lowercased()).inserted else { return .duplicateName }
            if let builtin = task.builtin, !allowedBuiltins.contains(builtin) { return .invalidItem }
        }
        for workflow in pack.workflows {
            let name = workflow.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= maxNameChars,
                  !workflow.host.isEmpty, !workflow.startURL.isEmpty,
                  workflow.steps.count <= maxSteps else { return .invalidItem }
            guard names.insert("w:" + name.lowercased()).inserted else { return .duplicateName }
        }
        return nil
    }

    private static func validate(_ pack: Pack) -> Failure? {
        if let error = validatePayload(pack) { return error }
        guard !pack.contentHash.isEmpty, contentHash(pack) == pack.contentHash else { return .packChanged }
        return nil
    }

    static func exportPack(tasks: [AgentScheduler.ScheduledTask], workflows: [Workflow],
                           includeTasks: Bool, includeWorkflows: Bool,
                           appVersion: String?, now: Date = Date()) -> Result<Pack, Failure> {
        guard includeTasks || includeWorkflows else { return .failure(.invalidInput) }
        var taskEntries: [TaskEntry] = []
        var workflowEntries: [WorkflowEntry] = []
        if includeTasks {
            for task in tasks {
                switch sanitize(task: task) {
                case .failure(let failure): return .failure(failure)
                case .success(let entry): taskEntries.append(entry)
                }
            }
        }
        if includeWorkflows {
            for workflow in workflows {
                switch sanitize(workflow: workflow) {
                case .failure(let failure): return .failure(failure)
                case .success(let entry): workflowEntries.append(entry)
                }
            }
        }
        var pack = Pack(exportedAt: now, appVersion: appVersion,
                        tasks: taskEntries, workflows: workflowEntries)
        if let error = validateWithHash(&pack) { return .failure(error) }
        return .success(pack)
    }

    private static func validateWithHash(_ pack: inout Pack) -> Failure? {
        pack.contentHash = ""
        if let error = validatePayload(pack) { return error }
        pack.contentHash = contentHash(pack)
        return nil
    }

    static func encode(_ pack: Pack) -> Data? {
        try? canonicalEncoder().encode(pack)
    }

    static func decodeAndVerify(_ data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxFileBytes else { return .failure(.packTooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = MonthlyUsageReportCore.parseISO(raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Invalid ISO8601 date")
            }
            return date
        }
        guard let pack = try? decoder.decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        if let error = validate(pack) { return .failure(error) }
        return .success(pack)
    }

    // MARK: - Plan

    static func makePlan(pack: Pack, policy: Policy,
                         existingTasks: [String], existingWorkflows: [String]) -> Plan {
        var taskTaken = Set(existingTasks.map { $0.lowercased() })
        let workflowTakenInitial = Set(existingWorkflows.map { $0.lowercased() })
        var workflowTaken = workflowTakenInitial
        var warnings: [String] = []
        var taskItems: [PlanItem] = []
        var taskMap: [String: String] = [:]
        for task in pack.tasks {
            let name = task.name
            let lower = name.lowercased()
            if taskTaken.contains(lower) {
                if policy == .skip {
                    taskItems.append(PlanItem(originalName: name, finalName: name,
                                              action: "skip", redacted: task.redacted))
                    warnings.append("task-skipped:\(name)")
                    continue
                }
                let final = uniqueName(name, taken: taskTaken)
                taskTaken.insert(final.lowercased())
                taskItems.append(PlanItem(originalName: name, finalName: final,
                                          action: "rename", redacted: task.redacted))
                taskMap[name.lowercased()] = final
            } else {
                taskTaken.insert(lower)
                taskItems.append(PlanItem(originalName: name, finalName: name,
                                          action: "new", redacted: task.redacted))
                taskMap[lower] = name
            }
        }
        var workflowItems: [PlanItem] = []
        for workflow in pack.workflows {
            let name = workflow.name
            let lower = name.lowercased()
            if workflowTaken.contains(lower) {
                if policy == .skip {
                    workflowItems.append(PlanItem(originalName: name, finalName: name,
                                                  action: "skip", redacted: workflow.redacted))
                    warnings.append("workflow-skipped:\(name)")
                    continue
                }
                let final = uniqueName(name, taken: workflowTaken)
                workflowTaken.insert(final.lowercased())
                workflowItems.append(PlanItem(originalName: name, finalName: final,
                                              action: "rename", redacted: workflow.redacted))
            } else {
                workflowTaken.insert(lower)
                workflowItems.append(PlanItem(originalName: name, finalName: name,
                                              action: "new", redacted: workflow.redacted))
            }
        }
        // unresolved references from chainTo/dependsOn
        for task in pack.tasks {
            let finalSelf = taskMap[task.name.lowercased()]
            guard taskItems.contains(where: { $0.originalName == task.name && $0.action != "skip" }) else { continue }
            _ = finalSelf
            for dep in ([task.chainTo].compactMap { $0 } + (task.dependsOn ?? [])) {
                if taskMap[dep.lowercased()] == nil {
                    warnings.append("unresolved-reference:\(task.name):\(dep)")
                }
            }
        }
        return Plan(packHash: pack.contentHash, policy: policy, tasks: taskItems,
                    workflows: workflowItems, warnings: warnings.sorted())
    }

    private static func uniqueName(_ base: String, taken: Set<String>) -> String {
        var suffix = 2
        while true {
            let candidate = "\(base) (\(suffix))"
            if !taken.contains(candidate.lowercased()) { return candidate }
            suffix += 1
        }
    }

    static func bridgePlan(_ plan: Plan) -> [String: Any] {
        let tasks = plan.tasks.map { item -> [String: Any] in
            ["name": item.originalName, "finalName": item.finalName,
             "action": item.action, "redacted": item.redacted, "enabledOnImport": false]
        }
        let workflows = plan.workflows.map { item -> [String: Any] in
            ["name": item.originalName, "finalName": item.finalName,
             "action": item.action, "redacted": item.redacted,
             "webhookDisabled": true, "offerOnVisit": false]
        }
        return ["ok": true, "packHash": plan.packHash, "policy": plan.policy.rawValue,
                "tasks": tasks, "workflows": workflows, "warnings": plan.warnings,
                "counts": ["tasks": tasks.count, "workflows": workflows.count]]
    }
}
