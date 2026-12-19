import Foundation

/// 定时任务配置版本历史服务（v0.9.43 W-15）。
///
/// 读 Store/AgentScheduler，恢复前校验名称冲突与 DAG/链环，捕获 before-restore，
/// 应用配置时保留 ID/createdAt/运行态与当前 webhook 密钥，随后 reload 触发器；
/// 失败回滚到调用前任务与历史状态。
@MainActor
enum TaskConfigHistoryService {
    nonisolated static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input":
            return String(localized: "The task configuration history request is invalid.")
        case "task-not-found":
            return String(localized: "The scheduled task no longer exists.")
        case "revision-not-found":
            return String(localized: "That configuration version is no longer in history.")
        case "invalid-revision":
            return String(localized: "That configuration version is damaged or does not match this task.")
        case "confirm-required":
            return String(localized: "Confirmation is required to change the task configuration.")
        case "name-conflict":
            return String(localized: "Another scheduled task already uses that name.")
        case "invalid-graph":
            return String(localized: "Restoring this version would create an invalid dependency or chain.")
        case "prompt-too-large":
            return String(localized: "The prompt is too large to keep in configuration history.")
        case "history-write-failed":
            return String(localized: "Could not write task configuration history.")
        case "restore-failed":
            return String(localized: "Could not restore the task configuration.")
        default:
            return code
        }
    }

    static func warningText(_ code: String) -> String {
        switch code {
        case "webhook-secret-missing":
            return String(localized: "No current webhook secret was available; configure signing again if needed.")
        default:
            return code
        }
    }

    // MARK: - Read

    static func list(taskID: UUID,
                     limit: Int = TaskConfigHistoryCore.maxPerTask) -> [String: Any] {
        guard let task = AgentScheduler.shared.tasks.first(where: { $0.id == taskID }) else {
            return failure(TaskConfigHistoryCore.Failure.taskNotFound.rawValue)
        }
        let bounded = max(1, min(limit, TaskConfigHistoryCore.maxPerTask))
        let store = TaskConfigHistoryStore.shared
        let currentConfig = TaskConfigHistoryCore.config(from: task)
        let currentHash = TaskConfigHistoryCore.contentHash(currentConfig)
        let rows: [[String: Any]] = store.entries(for: taskID, limit: bounded).map { entry in
            [
                "id": entry.id.uuidString,
                "capturedAt": entry.capturedAt.timeIntervalSince1970,
                "capturedAtISO": iso(entry.capturedAt),
                "reason": entry.reason.rawValue,
                "name": entry.config.name,
                "summary": summaryText(for: entry.config),
                "configHash": entry.configHash,
                "current": entry.configHash == currentHash,
                "promptBytes": entry.promptBytes,
            ]
        }
        var out: [String: Any] = [
            "ok": true,
            "taskID": taskID.uuidString,
            "taskName": task.name,
            "entries": rows,
            "count": rows.count,
            "current": summaryJSON(currentConfig, promptBytes: task.prompt.utf8.count),
        ]
        if let warning = store.loadWarning {
            out["loadWarning"] = warning
            out["warning"] = warning
        }
        return out
    }

    static func detail(taskID: UUID, entryID: UUID) -> [String: Any] {
        guard let task = AgentScheduler.shared.tasks.first(where: { $0.id == taskID }) else {
            return failure(TaskConfigHistoryCore.Failure.taskNotFound.rawValue)
        }
        let store = TaskConfigHistoryStore.shared
        guard let snapshot = store.entry(id: entryID) else {
            return failure(TaskConfigHistoryCore.Failure.revisionNotFound.rawValue)
        }
        guard snapshot.taskID == taskID,
              TaskConfigHistoryCore.validate(snapshot, taskID: taskID) == nil else {
            return failure(TaskConfigHistoryCore.Failure.invalidRevision.rawValue)
        }
        let currentConfig = TaskConfigHistoryCore.config(from: task)
        let currentHash = TaskConfigHistoryCore.contentHash(currentConfig)
        let diff = TaskConfigHistoryCore.diff(current: currentConfig, snapshot: snapshot.config)
        let merged = TaskConfigHistoryCore.mergedSecretState(
            current: task, snapshot: snapshot.config)
        let webhookMissing = snapshot.config.trigger?.kind
            == AgentScheduler.ScheduledTask.TaskTrigger.Kind.webhook.rawValue
            && !merged.secretPreserved
        let restoreAllowed = snapshot.configHash != currentHash
        var payload: [String: Any] = [
            "ok": true,
            "taskID": taskID.uuidString,
            "entryID": entryID.uuidString,
            "capturedAt": snapshot.capturedAt.timeIntervalSince1970,
            "capturedAtISO": iso(snapshot.capturedAt),
            "reason": snapshot.reason.rawValue,
            "name": snapshot.config.name,
            "summary": summaryText(for: snapshot.config),
            "config": summaryJSON(snapshot.config, promptBytes: snapshot.promptBytes),
            "configSummary": summaryJSON(snapshot.config, promptBytes: snapshot.promptBytes),
            "currentConfig": summaryJSON(currentConfig,
                                         promptBytes: task.prompt.utf8.count),
            "configHash": snapshot.configHash,
            "current": !restoreAllowed,
            "restoreAllowed": restoreAllowed,
            "diff": diffJSON(diff, current: currentConfig, snapshot: snapshot.config),
            "promptBytes": snapshot.promptBytes,
            "promptChars": snapshot.config.prompt.count,
            "currentPromptChars": currentConfig.prompt.count,
            "promptCharDelta": diff.promptCharDelta,
            "promptChanged": currentConfig.prompt != snapshot.config.prompt,
            "webhookSecretPreserved": merged.secretPreserved,
            "warnings": webhookMissing ? ["webhook-secret-missing"] : [],
        ]
        if let warning = store.loadWarning {
            payload["loadWarning"] = warning
            payload["warning"] = warning
        }
        return payload
    }

    static func diff(taskID: UUID, entryID: UUID) -> [String: Any] {
        let detailPayload = detail(taskID: taskID, entryID: entryID)
        guard (detailPayload["ok"] as? Bool) == true else { return detailPayload }
        return [
            "ok": true,
            "taskID": taskID.uuidString,
            "entryID": entryID.uuidString,
            "diff": detailPayload["diff"] ?? [String: Any](),
            "restoreAllowed": detailPayload["restoreAllowed"] ?? false,
        ]
    }

    // MARK: - Restore / clear

    static func restore(taskID: UUID, entryID: UUID, confirm: Bool,
                        now: Date = Date()) -> [String: Any] {
        guard confirm else {
            return failure(TaskConfigHistoryCore.Failure.confirmRequired.rawValue)
        }
        let scheduler = AgentScheduler.shared
        guard let current = scheduler.tasks.first(where: { $0.id == taskID }) else {
            return failure(TaskConfigHistoryCore.Failure.taskNotFound.rawValue)
        }
        let store = TaskConfigHistoryStore.shared
        guard let snapshot = store.entry(id: entryID) else {
            return failure(TaskConfigHistoryCore.Failure.revisionNotFound.rawValue)
        }
        guard snapshot.taskID == taskID else {
            return failure(TaskConfigHistoryCore.Failure.invalidRevision.rawValue)
        }
        if let validation = TaskConfigHistoryCore.validate(snapshot, taskID: taskID) {
            return failure(validation.rawValue)
        }
        if scheduler.tasks.contains(where: {
            $0.id != taskID
                && $0.name.caseInsensitiveCompare(snapshot.config.name) == .orderedSame
        }) {
            return failure(TaskConfigHistoryCore.Failure.nameConflict.rawValue)
        }
        let candidate = TaskConfigHistoryCore.apply(snapshot, to: current, now: now)
        var candidateTasks = scheduler.tasks
        guard let currentIndex = candidateTasks.firstIndex(where: { $0.id == taskID }) else {
            return failure(TaskConfigHistoryCore.Failure.taskNotFound.rawValue)
        }
        candidateTasks[currentIndex] = candidate
        guard graphIsValid(candidateTasks) else {
            return failure(TaskConfigHistoryCore.Failure.invalidGraph.rawValue)
        }
        let merged = TaskConfigHistoryCore.mergedSecretState(
            current: current, snapshot: snapshot.config)
        let isWebhook = snapshot.config.trigger?.kind
            == AgentScheduler.ScheduledTask.TaskTrigger.Kind.webhook.rawValue
        var warnings: [String] = []
        if isWebhook, !merged.secretPreserved {
            warnings.append("webhook-secret-missing")
        }
        let originalTasks = scheduler.tasks
        let originalEntries = store.entries
        switch store.captureOutcome(current, reason: .beforeRestore, now: now) {
        case .failed(let captureFailure):
            return Self.failure(captureFailure.rawValue)
        case .recorded, .skipped:
            break
        }
        guard scheduler.applyConfigSnapshot(snapshot, now: now) else {
            rollback(tasks: originalTasks, entries: originalEntries, store: store)
            return failure(TaskConfigHistoryCore.Failure.restoreFailed.rawValue)
        }
        guard let restoredTask = scheduler.tasks.first(where: { $0.id == taskID }) else {
            rollback(tasks: originalTasks, entries: originalEntries, store: store)
            return failure(TaskConfigHistoryCore.Failure.restoreFailed.rawValue)
        }
        let restoreAt = now.addingTimeInterval(0.001)
        var restoreEntryID: UUID?
        switch store.captureOutcome(restoredTask, reason: .restore, now: restoreAt) {
        case .failed(let captureFailure):
            rollback(tasks: originalTasks, entries: originalEntries, store: store)
            return Self.failure(captureFailure.rawValue)
        case .recorded(let recorded):
            restoreEntryID = recorded.id
        case .skipped:
            break
        }
        TaskTriggerCenter.shared.reload()
        let changedFields = TaskConfigHistoryCore.diff(
            current: TaskConfigHistoryCore.config(from: current),
            snapshot: snapshot.config).changedFields
        var payload: [String: Any] = [
            "ok": true,
            "taskID": taskID.uuidString,
            "taskName": restoredTask.name,
            "entryID": entryID.uuidString,
            "restoredAt": now.timeIntervalSince1970,
            "restoredAtISO": iso(now),
            "webhookSecretPreserved": merged.secretPreserved,
            "warnings": warnings,
            "fields": changedFields,
        ]
        if let restoreEntryID { payload["restoreEntryID"] = restoreEntryID.uuidString }
        return payload
    }

    static func clear(taskID: UUID, confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure(TaskConfigHistoryCore.Failure.confirmRequired.rawValue)
        }
        guard AgentScheduler.shared.tasks.contains(where: { $0.id == taskID }) else {
            return failure(TaskConfigHistoryCore.Failure.taskNotFound.rawValue)
        }
        let removed = TaskConfigHistoryStore.shared.removeAll(for: taskID)
        return ["ok": true, "taskID": taskID.uuidString, "removed": removed]
    }

    // MARK: - Validation / formatting helpers

    static func summaryText(for config: TaskConfigHistoryCore.Config) -> String {
        var parts = [recurrenceText(config.recurrence),
                     config.isEnabled ? String(localized: "Enabled")
                                      : String(localized: "Disabled")]
        if let chain = config.chainTo, !chain.isEmpty {
            parts.append("→ \(chain)")
        }
        if let deps = config.dependsOn, !deps.isEmpty {
            parts.append(String(localized: "depends on \(deps.joined(separator: ", "))"))
        }
        if let trigger = config.trigger, !trigger.kind.isEmpty {
            parts.append(trigger.kind)
        }
        return parts.joined(separator: " · ")
    }

    static func recurrenceText(
        _ recurrence: AgentScheduler.ScheduledTask.Recurrence) -> String {
        switch recurrence {
        case .everyMinutes(let minutes):
            return String(localized: "every \(minutes) min")
        case .daily(let hour, let minute):
            return String(format: String(localized: "daily at %02d:%02d"), hour, minute)
        case .weekly(let weekday, let hour, let minute):
            let symbols = Calendar.current.weekdaySymbols
            let day = symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "\(weekday)"
            return String(format: String(localized: "weekly on %@ at %02d:%02d"),
                          day, hour, minute)
        case .monthly(let day, let hour, let minute):
            return String(format: String(localized: "monthly on day %02d at %02d:%02d"),
                          min(28, max(1, day)), hour, minute)
        case .once(let at):
            return String(format: String(localized: "once at %@"),
                          DateFormatter.localizedString(from: at, dateStyle: .medium,
                                                        timeStyle: .short))
        }
    }

    private static func graphIsValid(_ tasks: [AgentScheduler.ScheduledTask]) -> Bool {
        let names = Set(tasks.map(\.name))
        for task in tasks {
            if let chain = task.chainTo, !chain.isEmpty {
                if chain == task.name || !names.contains(chain) { return false }
            }
        }
        let nodes = tasks.map { task in
            let chain = (task.chainTo?.isEmpty ?? true) ? nil : task.chainTo
            return TaskDAGCore.Node(name: task.name,
                                    dependsOn: task.dependsOn ?? [],
                                    chainTo: chain)
        }
        for task in tasks {
            let deps = task.dependsOn ?? []
            if !deps.isEmpty,
               TaskDAGCore.validationError(task: task.name, dependencies: deps,
                                           nodes: nodes) != nil {
                return false
            }
        }
        return !TaskDAGCore.hasCycle(nodes: nodes)
    }

    private static func rollback(tasks: [AgentScheduler.ScheduledTask],
                                 entries: [TaskConfigHistoryCore.Snapshot],
                                 store: TaskConfigHistoryStore) {
        AgentScheduler.shared.restoreTasksForConfigHistoryRollback(tasks)
        store.replaceEntriesForRollback(entries)
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func summaryJSON(_ config: TaskConfigHistoryCore.Config,
                                    promptBytes: Int) -> [String: Any] {
        var out: [String: Any] = [
            "name": config.name,
            "recurrence": recurrenceJSON(config.recurrence),
            "recurrenceText": recurrenceText(config.recurrence),
            "isEnabled": config.isEnabled,
            "promptBytes": promptBytes,
            "promptChars": config.prompt.count,
        ]
        if let builtin = config.builtin { out["builtin"] = builtin }
        if let chain = config.chainTo { out["chainTo"] = chain }
        if let deferQ = config.deferInQuietHours { out["deferInQuietHours"] = deferQ }
        if let target = config.targetSessionID { out["targetSessionID"] = target.uuidString }
        if let job = config.jobTemplate { out["jobTemplate"] = job }
        if let retry = config.retryLimit { out["retryLimit"] = retry }
        if let budget = config.dailyTokenBudget { out["dailyTokenBudget"] = budget }
        if let profile = config.profileID { out["profileID"] = profile.uuidString }
        if let container = config.containerID { out["containerID"] = container.uuidString }
        if let packs = config.contextPackIDs {
            out["contextPackIDs"] = packs.map(\.uuidString)
        }
        if let zone = config.timeZone { out["timeZone"] = zone }
        if let deps = config.dependsOn { out["dependsOn"] = deps }
        if let trigger = config.trigger { out["trigger"] = triggerJSON(trigger) }
        return out
    }

    private static func triggerJSON(_ trigger: TaskConfigHistoryCore.TriggerConfig)
        -> [String: Any] {
        var out: [String: Any] = ["kind": trigger.kind, "value": trigger.value]
        if let value = trigger.debounceSeconds { out["debounceSeconds"] = value }
        if let value = trigger.minIntervalSeconds { out["minIntervalSeconds"] = value }
        if let value = trigger.keywords { out["keywords"] = value }
        if let value = trigger.keywordMode { out["keywordMode"] = value }
        if let value = trigger.excludeKeywords { out["excludeKeywords"] = value }
        if let value = trigger.requireTimestamp { out["requireTimestamp"] = value }
        if let conditions = trigger.conditions {
            out["conditions"] = conditions.map { rule -> [String: Any] in
                var row: [String: Any] = ["path": rule.path, "op": rule.op]
                if let value = rule.value { row["value"] = value }
                if let cs = rule.caseSensitive { row["caseSensitive"] = cs }
                return row
            }
        }
        return out
    }

    private static func recurrenceJSON(
        _ recurrence: AgentScheduler.ScheduledTask.Recurrence) -> [String: Any] {
        switch recurrence {
        case .everyMinutes(let minutes):
            return ["kind": "everyMinutes", "minutes": minutes]
        case .daily(let hour, let minute):
            return ["kind": "daily", "hour": hour, "minute": minute]
        case .weekly(let weekday, let hour, let minute):
            return ["kind": "weekly", "weekday": weekday, "hour": hour, "minute": minute]
        case .monthly(let day, let hour, let minute):
            return ["kind": "monthly", "day": day, "hour": hour, "minute": minute]
        case .once(let at):
            return ["kind": "once", "at": at.timeIntervalSince1970]
        }
    }

    private static func diffJSON(_ diff: TaskConfigHistoryCore.Diff,
                                 current: TaskConfigHistoryCore.Config,
                                 snapshot: TaskConfigHistoryCore.Config) -> [String: Any] {
        [
            "changedFields": diff.changedFields,
            "promptCharDelta": diff.promptCharDelta,
            "promptChanged": current.prompt != snapshot.prompt,
            "promptCharsBefore": snapshot.prompt.count,
            "promptCharsAfter": current.prompt.count,
            "recurrenceChanged": diff.recurrenceChanged,
            "triggerChanged": diff.triggerChanged,
            "chainChanged": diff.chainChanged,
            "dependenciesChanged": diff.dependenciesChanged,
        ]
    }
}
