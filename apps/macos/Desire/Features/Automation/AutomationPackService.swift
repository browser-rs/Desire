import Foundation

/// 任务/工作流配置迁移包服务（v0.9.47 W-19）：导出、只读预览、确认导入。
@MainActor
enum AutomationPackService {
    static func readPackData(at path: String) -> Result<Data, AutomationPackCore.Failure> {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue else { return .failure(.invalidInput) }
        guard let data = try? Data(contentsOf: url) else { return .failure(.invalidInput) }
        guard data.count <= AutomationPackCore.maxFileBytes else { return .failure(.packTooLarge) }
        return .success(data)
    }

    static func exportPack(path rawPath: String, includeTasks: Bool, includeWorkflows: Bool) -> [String: Any] {
        let path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, includeTasks || includeWorkflows else { return failure(.invalidInput) }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard !FileManager.default.fileExists(atPath: url.path) else { return failure(.outputExists) }
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let result = AutomationPackCore.exportPack(
            tasks: AgentScheduler.shared.tasks,
            workflows: WorkflowStore.shared.workflows,
            includeTasks: includeTasks, includeWorkflows: includeWorkflows,
            appVersion: appVersion)
        switch result {
        case .failure(let error):
            return failure(error)
        case .success(let pack):
            guard let data = AutomationPackCore.encode(pack),
                  case .success = AutomationPackCore.decodeAndVerify(data) else {
                return failure(.writeFailed)
            }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                let readBack = try Data(contentsOf: url)
                guard case .success(let verified) = AutomationPackCore.decodeAndVerify(readBack) else {
                    try? FileManager.default.removeItem(at: url)
                    return failure(.writeFailed)
                }
                return ["ok": true, "path": url.path, "tasks": verified.tasks.count,
                        "workflows": verified.workflows.count, "bytes": data.count,
                        "sha256": AutomationPackCore.contentHash(verified) == pack.contentHash
                            ? MonthlyUsageReportCore.sha256Hex(data) : "",
                        "packHash": pack.contentHash]
            } catch {
                try? FileManager.default.removeItem(at: url)
                return failure(.writeFailed)
            }
        }
    }

    static func preview(path rawPath: String, policy rawPolicy: String?) -> [String: Any] {
        let policy = AutomationPackCore.Policy(rawValue: rawPolicy ?? "skip") ?? .skip
        switch readPackData(at: rawPath) {
        case .failure(let error): return failure(error)
        case .success(let data):
            switch AutomationPackCore.decodeAndVerify(data) {
            case .failure(let error): return failure(error)
            case .success(let pack):
                let plan = AutomationPackCore.makePlan(
                    pack: pack, policy: policy,
                    existingTasks: AgentScheduler.shared.tasks.map(\.name),
                    existingWorkflows: WorkflowStore.shared.workflows.map(\.name))
                var out = AutomationPackCore.bridgePlan(plan)
                out["valid"] = true
                return out
            }
        }
    }

    static func apply(path rawPath: String, policy rawPolicy: String?,
                      expectedPackHash: String?, confirm: Bool) -> [String: Any] {
        guard confirm else { return failure(.confirmRequired) }
        let policy = AutomationPackCore.Policy(rawValue: rawPolicy ?? "skip") ?? .skip
        switch readPackData(at: rawPath) {
        case .failure(let error): return failure(error)
        case .success(let data):
            switch AutomationPackCore.decodeAndVerify(data) {
            case .failure(let error): return failure(error)
            case .success(let pack):
                if let expectedPackHash, !expectedPackHash.isEmpty,
                   expectedPackHash != pack.contentHash {
                    return failure(.packChanged)
                }
                let plan = AutomationPackCore.makePlan(
                    pack: pack, policy: policy,
                    existingTasks: AgentScheduler.shared.tasks.map(\.name),
                    existingWorkflows: WorkflowStore.shared.workflows.map(\.name))
                let now = Date()
                let taskMap = Dictionary(plan.tasks.map { ($0.originalName.lowercased(), $0) },
                                         uniquingKeysWith: { first, _ in first })
                var createdTasks: [AgentScheduler.ScheduledTask] = []
                var createdTaskNames: [String] = []
                for entry in pack.tasks {
                    guard let item = taskMap[entry.name.lowercased()], item.action != "skip" else { continue }
                    func rewrite(_ ref: String) -> String {
                        if let target = taskMap[ref.lowercased()], target.action != "skip" {
                            return target.finalName
                        }
                        return ref
                    }
                    let chain = entry.chainTo.map(rewrite)
                    let deps = entry.dependsOn?.map(rewrite)
                    // v0.9.53 W-25：恢复 deeplink 触发（W-19 导出保留但 apply 曾丢弃）。
                    var trigger: AgentScheduler.ScheduledTask.TaskTrigger? = nil
                    if let raw = entry.trigger, raw.kind == "deeplink",
                       !raw.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        trigger = AgentScheduler.ScheduledTask.TaskTrigger(
                            kind: .deeplink, value: raw.value,
                            debounceSeconds: raw.debounceSeconds,
                            minIntervalSeconds: raw.minIntervalSeconds,
                            keywords: raw.keywords, keywordMode: raw.keywordMode,
                            requireTimestamp: raw.requireTimestamp,
                            excludeKeywords: raw.excludeKeywords)
                    }
                    let task = AgentScheduler.ScheduledTask(
                        id: UUID(), name: item.finalName, prompt: entry.prompt,
                        builtin: entry.builtin, recurrence: entry.recurrence,
                        isEnabled: false, createdAt: now,
                        chainTo: chain, deferInQuietHours: entry.deferInQuietHours,
                        jobTemplate: entry.jobTemplate, retryLimit: entry.retryLimit,
                        dailyTokenBudget: entry.dailyTokenBudget,
                        trigger: trigger,
                        timeZone: entry.timeZone, dependsOn: deps)
                    createdTasks.append(task)
                    createdTaskNames.append(item.finalName)
                }
                let oldTasks = AgentScheduler.shared.tasks
                if !createdTasks.isEmpty {
                    AgentScheduler.shared.restoreTasks(oldTasks + createdTasks)
                    if createdTasks.contains(where: { $0.trigger != nil }) {
                        TaskTriggerCenter.shared.reload()
                    }
                }
                let workflowMap = Dictionary(plan.workflows.map { ($0.originalName.lowercased(), $0) },
                                             uniquingKeysWith: { first, _ in first })
                var createdWorkflows: [Workflow] = []
                var createdWorkflowNames: [String] = []
                for entry in pack.workflows {
                    guard let item = workflowMap[entry.name.lowercased()], item.action != "skip" else { continue }
                    let steps: [Workflow.Step] = entry.steps.map { raw in
                        var step = raw
                        step.id = UUID()
                        if step.sensitive { step.value = nil }
                        return step
                    }
                    let inputs: [Workflow.Input]? = entry.inputs?.map { raw in
                        var input = raw
                        if input.sensitive { input.defaultValue = nil }
                        return input
                    }
                    let workflow = Workflow(
                        id: UUID(), name: item.finalName, host: entry.host,
                        startURL: entry.startURL, createdAt: now, updatedAt: now,
                        steps: steps, offerOnVisit: false, profileID: nil,
                        containerID: nil, inputs: inputs, webhook: nil)
                    createdWorkflows.append(workflow)
                    createdWorkflowNames.append(item.finalName)
                }
                if !createdWorkflows.isEmpty {
                    WorkflowStore.shared.importPackWorkflows(createdWorkflows)
                }
                let skippedTasks = plan.tasks.filter { $0.action == "skip" }.map(\.originalName)
                let skippedWorkflows = plan.workflows.filter { $0.action == "skip" }.map(\.originalName)
                return ["ok": true, "policy": policy.rawValue, "packHash": pack.contentHash,
                        "tasks": createdTaskNames, "workflows": createdWorkflowNames,
                        "skippedTasks": skippedTasks, "skippedWorkflows": skippedWorkflows,
                        "warnings": plan.warnings]
            }
        }
    }

    static func failure(_ failure: AutomationPackCore.Failure) -> [String: Any] {
        let code = failure.rawValue
        return ["ok": false, "code": code, "error": "Error: \(code)"]
    }
}
