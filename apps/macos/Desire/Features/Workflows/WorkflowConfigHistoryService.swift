import Foundation

/// 工作流配置版本历史服务（v0.9.44 W-16）。
///
/// 读 Store/WorkflowStore；恢复前做快照/配置校验（名称冲突、步骤/输入、
/// webhook 开关）并通过 `WorkflowStore.restoreConfigFromHistory` 先存
/// before-restore、保留当前 webhook 密钥/运行记录后原子写盘。桥响应只含摘要、
/// 计数与差异字段名，绝不返回 token/secretRef/步骤值或敏感值。
@MainActor
enum WorkflowConfigHistoryService {
    nonisolated static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input":
            return String(localized: "The workflow configuration history request is invalid.")
        case "workflow-not-found":
            return String(localized: "The workflow no longer exists.")
        case "snapshot-not-found":
            return String(localized: "That configuration version is no longer in history.")
        case "invalid-snapshot":
            return String(localized: "That configuration version is damaged or does not match this workflow.")
        case "confirm-required":
            return String(localized: "Confirmation is required to change the workflow configuration.")
        case "name-conflict":
            return String(localized: "Another workflow already uses that name.")
        case "invalid-steps":
            return String(localized: "Restoring this version has invalid steps.")
        case "invalid-inputs":
            return String(localized: "Restoring this version has invalid inputs.")
        case "invalid-webhook":
            return String(localized: "Restoring this version has invalid webhook settings.")
        case "snapshot-too-large":
            return String(localized: "The configuration snapshot is too large to keep in history.")
        case "history-write-failed":
            return String(localized: "Could not write workflow configuration history.")
        case "restore-failed":
            return String(localized: "Could not restore the workflow configuration.")
        case "history-empty":
            return String(localized: "No configuration versions recorded for this workflow yet.")
        default:
            return code
        }
    }

    static func warningText(_ code: String) -> String {
        switch code {
        case "webhook-secret-missing":
            return String(localized: "No current webhook secret was available; configure signing again if needed.")
        case "webhook-preflight-failed":
            return String(localized: "The webhook will be disabled because this version cannot run unattended.")
        default:
            return code
        }
    }

    // MARK: - Read

    static func list(workflowID: UUID,
                     limit: Int = WorkflowConfigHistoryCore.maxPerWorkflow)
        -> [String: Any] {
        guard let workflow = WorkflowStore.shared.workflows.first(where: {
            $0.id == workflowID
        }) else {
            return failure(WorkflowConfigHistoryCore.Failure.workflowNotFound.rawValue)
        }
        let bounded = max(1, min(limit, WorkflowConfigHistoryCore.maxPerWorkflow))
        let history = WorkflowConfigHistoryStore.shared
        let currentConfig = WorkflowConfigHistoryCore.config(from: workflow)
        let currentHash = WorkflowConfigHistoryCore.contentHash(currentConfig)
        let rows: [[String: Any]] = history.entries(for: workflowID, limit: bounded).map { entry in
            [
                "id": entry.id.uuidString,
                "capturedAt": entry.capturedAt.timeIntervalSince1970,
                "capturedAtISO": iso(entry.capturedAt),
                "reason": entry.reason.rawValue,
                "name": entry.config.name,
                "host": entry.config.host,
                "stepCount": entry.stepCount,
                "summary": summaryText(for: entry.config),
                "configHash": entry.configHash,
                "current": entry.configHash == currentHash,
            ]
        }
        var out: [String: Any] = [
            "ok": true,
            "workflowID": workflowID.uuidString,
            "workflowName": workflow.name,
            "entries": rows,
            "count": rows.count,
            "current": summaryJSON(currentConfig),
            "currentConfigHash": currentHash,
        ]
        if let warning = history.loadWarning {
            out["loadWarning"] = warning
            out["warning"] = warning
        }
        return out
    }

    static func detail(workflowID: UUID, entryID: UUID) -> [String: Any] {
        guard let workflow = WorkflowStore.shared.workflows.first(where: {
            $0.id == workflowID
        }) else {
            return failure(WorkflowConfigHistoryCore.Failure.workflowNotFound.rawValue)
        }
        let history = WorkflowConfigHistoryStore.shared
        guard let snapshot = history.entry(id: entryID) else {
            return failure(WorkflowConfigHistoryCore.Failure.snapshotNotFound.rawValue)
        }
        if snapshot.workflowID != workflowID {
            return failure(WorkflowConfigHistoryCore.Failure.invalidSnapshot.rawValue)
        }
        if let validation = WorkflowConfigHistoryCore.validateSnapshot(
            snapshot, workflowID: workflowID) {
            return failure(validation.rawValue)
        }
        let currentConfig = WorkflowConfigHistoryCore.config(from: workflow)
        let currentHash = WorkflowConfigHistoryCore.contentHash(currentConfig)
        let diff = WorkflowConfigHistoryCore.diff(
            current: currentConfig, snapshot: snapshot.config)
        let preview = WorkflowConfigHistoryCore.applyOutcome(
            config: snapshot.config, to: workflow, now: Date())
        let restoreAllowed = snapshot.configHash != currentHash
        var payload: [String: Any] = [
            "ok": true,
            "workflowID": workflowID.uuidString,
            "entryID": entryID.uuidString,
            "capturedAt": snapshot.capturedAt.timeIntervalSince1970,
            "capturedAtISO": iso(snapshot.capturedAt),
            "reason": snapshot.reason.rawValue,
            "name": snapshot.config.name,
            "host": snapshot.config.host,
            "stepCount": snapshot.stepCount,
            "summary": summaryText(for: snapshot.config),
            "config": summaryJSON(snapshot.config),
            "configSummary": summaryJSON(snapshot.config),
            "currentConfig": summaryJSON(currentConfig),
            "configHash": snapshot.configHash,
            "currentConfigHash": currentHash,
            "current": !restoreAllowed,
            "restoreAllowed": restoreAllowed,
            "diff": diffJSON(diff),
            "warnings": preview.warnings,
            "webhookSecretPreserved": preview.webhookSecretPreserved,
            "webhookDisabled": preview.webhookDisabled,
        ]
        if let warning = history.loadWarning {
            payload["loadWarning"] = warning
            payload["warning"] = warning
        }
        return payload
    }

    // MARK: - Restore / clear

    static func restore(workflowID: UUID, entryID: UUID, confirm: Bool,
                        now: Date = Date()) -> [String: Any] {
        guard confirm else {
            return failure(WorkflowConfigHistoryCore.Failure.confirmRequired.rawValue)
        }
        let store = WorkflowStore.shared
        guard let workflow = store.workflows.first(where: { $0.id == workflowID }) else {
            return failure(WorkflowConfigHistoryCore.Failure.workflowNotFound.rawValue)
        }
        let history = WorkflowConfigHistoryStore.shared
        guard let snapshot = history.entry(id: entryID) else {
            return failure(WorkflowConfigHistoryCore.Failure.snapshotNotFound.rawValue)
        }
        if snapshot.workflowID != workflowID {
            return failure(WorkflowConfigHistoryCore.Failure.invalidSnapshot.rawValue)
        }
        if let validation = WorkflowConfigHistoryCore.validateSnapshot(
            snapshot, workflowID: workflowID) {
            return failure(validation.rawValue)
        }
        let otherNames = store.workflows
            .filter { $0.id != workflowID }
            .map(\.name)
        if let validation = WorkflowConfigHistoryCore.validate(
            config: snapshot.config, workflowID: workflowID,
            existingNames: otherNames, existingWorkflowID: workflowID) {
            return failure(validation.rawValue)
        }
        let beforeConfig = WorkflowConfigHistoryCore.config(from: workflow)
        let fields = WorkflowConfigHistoryCore.diff(
            current: beforeConfig, snapshot: snapshot.config).changedFields
        switch store.restoreConfigFromHistory(
            workflowID: workflowID, config: snapshot.config, now: now) {
        case .failure(let failure):
            return self.failure(failure.rawValue)
        case .success(let receipt):
            var payload: [String: Any] = [
                "ok": true,
                "workflowID": workflowID.uuidString,
                "workflowName": receipt.workflow.name,
                "entryID": entryID.uuidString,
                "restoredAt": now.timeIntervalSince1970,
                "restoredAtISO": iso(now),
                "webhookSecretPreserved": receipt.webhookSecretPreserved,
                "webhookDisabled": receipt.webhookDisabled,
                "warnings": receipt.warnings,
                "fields": fields,
                "restoredConfigHash": snapshot.configHash,
                "currentConfigHash": WorkflowConfigHistoryCore.contentHash(
                    WorkflowConfigHistoryCore.config(from: receipt.workflow)),
            ]
            if let before = receipt.beforeRestoreEntryID {
                payload["beforeRestoreEntryID"] = before.uuidString
            }
            if let restoreID = receipt.restoreEntryID {
                payload["restoreEntryID"] = restoreID.uuidString
            }
            return payload
        }
    }

    static func clear(workflowID: UUID, confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure(WorkflowConfigHistoryCore.Failure.confirmRequired.rawValue)
        }
        guard WorkflowStore.shared.workflows.contains(where: { $0.id == workflowID }) else {
            return failure(WorkflowConfigHistoryCore.Failure.workflowNotFound.rawValue)
        }
        let history = WorkflowConfigHistoryStore.shared
        let expected = history.entries(for: workflowID).count
        let removed = history.clear(for: workflowID)
        if expected > 0, removed == 0 {
            return failure(WorkflowConfigHistoryCore.Failure.historyWriteFailed.rawValue)
        }
        return ["ok": true, "workflowID": workflowID.uuidString, "removed": removed]
    }

    // MARK: - Formatting helpers

    static func summaryText(for config: WorkflowConfigHistoryCore.Config) -> String {
        let steps = String(format: String(localized: "%lld step(s)"),
                           Int64(config.steps.count))
        var parts = [config.name, config.host, steps]
        if config.webhookEnabled {
            parts.append(String(localized: "Webhook on"))
        }
        return parts.joined(separator: " · ")
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    /// 只含白名单摘要：无步骤值、无输入默认值、无 webhook token/secretRef。
    private static func summaryJSON(_ config: WorkflowConfigHistoryCore.Config)
        -> [String: Any] {
        var out: [String: Any] = [
            "name": config.name,
            "host": config.host,
            "startURL": config.startURL,
            "stepCount": config.steps.count,
            "webhookEnabled": config.webhookEnabled,
        ]
        if let offer = config.offerOnVisit { out["offerOnVisit"] = offer }
        if let profile = config.profileID { out["profileID"] = profile.uuidString }
        if let container = config.containerID { out["containerID"] = container.uuidString }
        if let inputs = config.inputs {
            out["inputs"] = inputs.map { input -> [String: Any] in
                [
                    "name": input.name,
                    "required": input.required,
                    "sensitive": input.sensitive,
                    "type": WorkflowInputsCore.effectiveType(of: input),
                ]
            }
        }
        var webhook: [String: Any] = ["enabled": config.webhookEnabled]
        if let signing = config.signingEnabled { webhook["signingEnabled"] = signing }
        if let timestamp = config.requireTimestamp {
            webhook["requireTimestamp"] = timestamp
        }
        out["webhook"] = webhook
        return out
    }

    private static func diffJSON(_ diff: WorkflowConfigHistoryCore.Diff) -> [String: Any] {
        [
            "changedFields": diff.changedFields,
            "stepCountBefore": diff.stepCountBefore,
            "stepCountAfter": diff.stepCountAfter,
            "changedStepCount": diff.changedStepCount,
            "changedStepIndices": diff.changedStepIndices,
            "changedSteps": diff.firstChangedSteps.map { change -> [String: Any] in
                var row: [String: Any] = ["index": change.index]
                if let before = change.beforeKind { row["beforeKind"] = before }
                if let after = change.afterKind { row["afterKind"] = after }
                return row
            },
            "inputsAdded": diff.inputsAdded,
            "inputsRemoved": diff.inputsRemoved,
            "inputsEdited": diff.inputsEdited,
            "webhookChanged": diff.webhookChanged,
            "webhookFlagChanges": diff.webhookFlagChanges.map { change -> [String: Any] in
                var row: [String: Any] = ["field": change.field]
                if let before = change.before { row["before"] = before }
                if let after = change.after { row["after"] = after }
                return row
            },
        ]
    }
}
