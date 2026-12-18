import Foundation

extension AutomationServer {
    private static func parseISO8601(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        return ISO8601DateFormatter().date(from: text)
    }

    private static func parseTaskArchiveFilter(_ body: [String: Any])
        -> TaskRunArchiveCore.ExportFilter? {
        var taskName: String?
        if let raw = body["name"], !(raw is NSNull) {
            guard let text = raw as? String else { return nil }
            taskName = text
        }
        var status: String?
        if let raw = body["status"], !(raw is NSNull) {
            guard let text = raw as? String else { return nil }
            status = text
        }
        var from: Date?
        if let raw = body["from"], !(raw is NSNull) {
            guard let text = raw as? String, let date = parseISO8601(text) else { return nil }
            from = date
        }
        var to: Date?
        if let raw = body["to"], !(raw is NSNull) {
            guard let text = raw as? String, let date = parseISO8601(text) else { return nil }
            to = date
        }
        let includeContent = (body["includeContent"] as? Bool) ?? false
        return TaskRunArchiveCore.ExportFilter(
            taskName: taskName, status: status, from: from, to: to,
            includeContent: includeContent)
    }

    private static func parseTaskArchiveInt(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber { return number.intValue }
        if let text = raw as? String { return Int(text) }
        return nil
    }

    private static func parseTaskArchivePolicy(_ body: [String: Any])
        -> TaskRunArchiveCore.CleanupPolicy? {
        var taskName: String?
        if let raw = body["name"], !(raw is NSNull) {
            guard let text = raw as? String else { return nil }
            taskName = text
        }
        var status: String?
        if let raw = body["status"], !(raw is NSNull) {
            guard let text = raw as? String else { return nil }
            status = text
        }
        var olderThanDays: Int?
        if let raw = body["olderThanDays"], !(raw is NSNull) {
            guard let value = parseTaskArchiveInt(raw) else { return nil }
            olderThanDays = value
        }
        var keepLatest = 1
        if let raw = body["keepLatestPerTask"], !(raw is NSNull) {
            guard let value = parseTaskArchiveInt(raw) else { return nil }
            keepLatest = value
        }
        return TaskRunArchiveCore.CleanupPolicy(
            taskName: taskName, olderThanDays: olderThanDays,
            status: status, keepLatestPerTask: keepLatest)
    }

    static func taskRunExportPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let filter = parseTaskArchiveFilter(body) else {
            return TaskRunArchiveService.failurePayload("invalid-input")
        }
        let overwrite = (body["overwrite"] as? Bool) ?? false
        return TaskRunArchiveService.export(path: path, filter: filter, overwrite: overwrite)
    }

    static func taskRunCleanupPreviewPayload(_ body: [String: Any]) -> [String: Any] {
        guard let policy = parseTaskArchivePolicy(body) else {
            return TaskRunArchiveService.failurePayload("invalid-input")
        }
        return TaskRunArchiveService.previewPayload(policy: policy)
    }

    static func taskRunCleanupPayload(_ body: [String: Any]) -> [String: Any] {
        guard (body["confirm"] as? Bool) == true else {
            return TaskRunArchiveService.failurePayload("confirm-required")
        }
        guard let policy = parseTaskArchivePolicy(body) else {
            return TaskRunArchiveService.failurePayload("invalid-input")
        }
        return TaskRunArchiveService.cleanupPayload(policy: policy, confirm: true)
    }
}
