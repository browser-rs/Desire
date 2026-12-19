import Foundation

extension AutomationServer {
    private static func taskConfigHistoryInvalidInput() -> [String: Any] {
        TaskConfigHistoryService.failure("invalid-input")
    }

    private static func taskConfigHistoryUUID(_ raw: Any?) -> UUID? {
        guard let text = (raw as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return UUID(uuidString: text)
    }

    private static func taskConfigHistoryInt(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? NSNumber { return value.intValue }
        if let text = raw as? String {
            return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func taskConfigHistoryTaskID(_ dict: [String: Any]) -> UUID? {
        if let raw = dict["id"], !(raw is NSNull) {
            return taskConfigHistoryUUID(raw)
        }
        return taskConfigHistoryUUID(dict["taskID"])
    }

    private static func taskConfigHistoryEntryID(_ dict: [String: Any]) -> UUID? {
        if let raw = dict["entryID"], !(raw is NSNull) {
            return taskConfigHistoryUUID(raw)
        }
        return taskConfigHistoryUUID(dict["revisionID"])
    }

    static func taskConfigHistoryList(_ query: [String: Any]) -> [String: Any] {
        guard let taskID = taskConfigHistoryTaskID(query) else {
            return taskConfigHistoryInvalidInput()
        }
        var limit = TaskConfigHistoryCore.maxPerTask
        if let raw = query["limit"], !(raw is NSNull) {
            guard let value = taskConfigHistoryInt(raw), value > 0 else {
                return taskConfigHistoryInvalidInput()
            }
            limit = value
        }
        return TaskConfigHistoryService.list(taskID: taskID, limit: limit)
    }

    static func taskConfigHistoryDetail(_ query: [String: Any]) -> [String: Any] {
        guard let taskID = taskConfigHistoryTaskID(query),
              let entryID = taskConfigHistoryEntryID(query) else {
            return taskConfigHistoryInvalidInput()
        }
        return TaskConfigHistoryService.detail(taskID: taskID, entryID: entryID)
    }

    static func taskConfigHistoryRestore(_ body: [String: Any]) -> [String: Any] {
        guard let taskID = taskConfigHistoryTaskID(body),
              let entryID = taskConfigHistoryEntryID(body) else {
            return taskConfigHistoryInvalidInput()
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return TaskConfigHistoryService.restore(
            taskID: taskID, entryID: entryID, confirm: confirm)
    }

    static func taskConfigHistoryClear(_ body: [String: Any]) -> [String: Any] {
        guard let taskID = taskConfigHistoryTaskID(body) else {
            return taskConfigHistoryInvalidInput()
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return TaskConfigHistoryService.clear(taskID: taskID, confirm: confirm)
    }
}
