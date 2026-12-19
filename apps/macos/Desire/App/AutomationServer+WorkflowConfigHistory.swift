import Foundation

/// 工作流配置版本历史桥（v0.9.44 W-16）：
///   GET  /workflows/config-history?id=<uuid>&limit?
///   GET  /workflows/config-history/detail?id=<uuid>&entryID=<uuid>
///   POST /workflows/config-history/restore {id, entryID, confirm:true}
///   POST /workflows/config-history/clear   {id, confirm:true}
///
/// 只返回摘要/差异字段，不返回 webhook token/secretRef、步骤值或敏感值。
extension AutomationServer {
    private static func workflowConfigHistoryInvalidInput() -> [String: Any] {
        WorkflowConfigHistoryService.failure("invalid-input")
    }

    private static func workflowConfigHistoryUUID(_ raw: Any?) -> UUID? {
        guard let text = (raw as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return UUID(uuidString: text)
    }

    private static func workflowConfigHistoryInt(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? NSNumber { return value.intValue }
        if let text = raw as? String {
            return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func workflowConfigHistoryWorkflowID(_ dict: [String: Any]) -> UUID? {
        if let raw = dict["id"], !(raw is NSNull) {
            return workflowConfigHistoryUUID(raw)
        }
        if let raw = dict["workflowID"], !(raw is NSNull) {
            return workflowConfigHistoryUUID(raw)
        }
        return nil
    }

    private static func workflowConfigHistoryEntryID(_ dict: [String: Any]) -> UUID? {
        if let raw = dict["entryID"], !(raw is NSNull) {
            return workflowConfigHistoryUUID(raw)
        }
        if let raw = dict["entryId"], !(raw is NSNull) {
            return workflowConfigHistoryUUID(raw)
        }
        return nil
    }

    static func workflowConfigHistoryList(_ query: [String: Any]) -> [String: Any] {
        guard let workflowID = workflowConfigHistoryWorkflowID(query) else {
            return workflowConfigHistoryInvalidInput()
        }
        var limit = WorkflowConfigHistoryCore.maxPerWorkflow
        if let raw = query["limit"], !(raw is NSNull) {
            guard let value = workflowConfigHistoryInt(raw), value > 0 else {
                return workflowConfigHistoryInvalidInput()
            }
            limit = value
        }
        return WorkflowConfigHistoryService.list(workflowID: workflowID, limit: limit)
    }

    static func workflowConfigHistoryDetail(_ query: [String: Any]) -> [String: Any] {
        guard let workflowID = workflowConfigHistoryWorkflowID(query),
              let entryID = workflowConfigHistoryEntryID(query) else {
            return workflowConfigHistoryInvalidInput()
        }
        return WorkflowConfigHistoryService.detail(workflowID: workflowID, entryID: entryID)
    }

    static func workflowConfigHistoryRestore(_ body: [String: Any]) -> [String: Any] {
        guard let workflowID = workflowConfigHistoryWorkflowID(body),
              let entryID = workflowConfigHistoryEntryID(body) else {
            return workflowConfigHistoryInvalidInput()
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return WorkflowConfigHistoryService.restore(
            workflowID: workflowID, entryID: entryID, confirm: confirm)
    }

    static func workflowConfigHistoryClear(_ body: [String: Any]) -> [String: Any] {
        guard let workflowID = workflowConfigHistoryWorkflowID(body) else {
            return workflowConfigHistoryInvalidInput()
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return WorkflowConfigHistoryService.clear(
            workflowID: workflowID, confirm: confirm)
    }
}
