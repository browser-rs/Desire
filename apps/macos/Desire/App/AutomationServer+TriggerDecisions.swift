import Foundation

/// 触发决策日志桥（v0.9.46 W-18）：只读脱敏条目 + 显式 confirm 清理。
/// 不返回请求体/签名/token/条件值；不修改任务、工作流或运行历史。
extension AutomationServer {
    private static func triggerDecisionFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func triggerDecisionUUID(_ raw: String?) -> UUID? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    private static func triggerDecisionJSON(_ entry: TriggerDecisionLogCore.Entry) -> [String: Any] {
        var out: [String: Any] = [
            "id": entry.id.uuidString,
            "at": ISO.string(from: entry.at),
            "surface": entry.surface,
            "targetID": entry.targetID.uuidString,
            "targetName": entry.targetName,
            "source": entry.source,
            "outcome": entry.outcome,
        ]
        if let reasonCode = entry.reasonCode { out["reasonCode"] = reasonCode }
        if let detail = entry.detail { out["detail"] = detail }
        if let runID = entry.runID { out["runID"] = runID.uuidString }
        return out
    }

    static func triggerDecisionsList(_ query: [String: String]) -> [String: Any] {
        let store = TriggerDecisionLogStore.shared
        let surface = query["surface"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let taskIDRaw = query["taskID"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let workflowIDRaw = query["workflowID"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        var taskID: UUID?
        if let taskIDRaw, !taskIDRaw.isEmpty {
            guard let parsed = UUID(uuidString: taskIDRaw) else {
                return triggerDecisionFailure("invalid-input")
            }
            taskID = parsed
        }
        var workflowID: UUID?
        if let workflowIDRaw, !workflowIDRaw.isEmpty {
            guard let parsed = UUID(uuidString: workflowIDRaw) else {
                return triggerDecisionFailure("invalid-input")
            }
            workflowID = parsed
        }
        var limit = 50
        if let raw = query["limit"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            guard let parsed = Int(raw), parsed > 0 else {
                return triggerDecisionFailure("invalid-input")
            }
            limit = min(TriggerDecisionLogCore.maxEntries, parsed)
        }
        var entries = store.entries
        if let surface, !surface.isEmpty {
            guard surface == TriggerDecisionLogCore.Surface.task
                || surface == TriggerDecisionLogCore.Surface.workflow else {
                return triggerDecisionFailure("invalid-input")
            }
            entries = entries.filter { $0.surface == surface }
        }
        if let taskID {
            entries = entries.filter {
                $0.surface == TriggerDecisionLogCore.Surface.task && $0.targetID == taskID
            }
        }
        if let workflowID {
            entries = entries.filter {
                $0.surface == TriggerDecisionLogCore.Surface.workflow && $0.targetID == workflowID
            }
        }
        let rows = entries.prefix(limit).map(triggerDecisionJSON)
        var out: [String: Any] = [
            "ok": true,
            "entries": rows,
            "count": rows.count,
            "total": store.entries.count,
        ]
        if let warning = store.loadWarning {
            out["loadWarning"] = warning
        }
        return out
    }

    static func triggerDecisionsClear(_ body: [String: Any]) -> [String: Any] {
        guard (body["confirm"] as? Bool) == true else {
            return triggerDecisionFailure("confirm-required")
        }
        var taskID: UUID?
        var workflowID: UUID?
        if let raw = body["taskID"], !(raw is NSNull) {
            guard let text = raw as? String, let parsed = UUID(uuidString: text) else {
                return triggerDecisionFailure("invalid-input")
            }
            taskID = parsed
        }
        if let raw = body["workflowID"], !(raw is NSNull) {
            guard let text = raw as? String, let parsed = UUID(uuidString: text) else {
                return triggerDecisionFailure("invalid-input")
            }
            workflowID = parsed
        }
        let result = TriggerDecisionLogStore.shared.clear(
            taskID: taskID, workflowID: workflowID)
        return ["ok": true, "removed": result.removed, "remaining": result.remaining]
    }
}
