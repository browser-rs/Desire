import Foundation

/// 定时任务运行历史导出/清理服务（v0.9.40 W-12）。
@MainActor
enum TaskRunArchiveService {
    struct ServiceError: Error, Equatable {
        var code: String
        var message: String
    }

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input": return String(localized: "The task run archive request is invalid.")
        case "confirm-required": return String(localized: "Confirmation is required to remove task run history.")
        case "output-exists": return String(localized: "The output file already exists. Enable overwrite to replace it.")
        case "write-failed": return String(localized: "Could not write the task run archive file.")
        case "no-runs": return String(localized: "No task runs match the selected filter.")
        case "empty-policy": return String(localized: "Choose a task, age, or status filter before cleaning up run history.")
        default: return code
        }
    }

    static func failurePayload(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)",
         "message": message(for: code)]
    }

    static func snapshots() -> [TaskRunArchiveCore.RunSnapshot] {
        AgentScheduler.shared.runs.map { run in
            TaskRunArchiveCore.RunSnapshot(
                id: run.id.uuidString, taskName: run.taskName,
                firedAt: run.firedAt, finishedAt: run.finishedAt,
                status: run.status, success: run.success, error: run.error,
                attempts: run.attempts, prompt: run.prompt, output: run.output,
                catchUp: run.catchUp, scheduledFor: run.scheduledFor,
                promptTokens: run.promptTokens, completionTokens: run.completionTokens,
                model: run.model, context: run.context, origin: run.origin,
                traceID: run.traceID?.uuidString)
        }
    }

    private static func normalizedOutputPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{0}") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    private static func isSymlink(_ path: String) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil {
            return true
        }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isSymbolicLinkKey]))?
            .isSymbolicLink == true
    }

    static func export(path raw: String, filter: TaskRunArchiveCore.ExportFilter,
                       overwrite: Bool) -> [String: Any] {
        guard let path = normalizedOutputPath(raw) else {
            return failurePayload("invalid-input")
        }
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue else {
            return failurePayload("invalid-input")
        }
        let exists = fm.fileExists(atPath: path, isDirectory: &isDir)
        if exists {
            if isDir.boolValue || isSymlink(path) {
                return failurePayload("invalid-input")
            }
            if !overwrite {
                return failurePayload("output-exists")
            }
        }
        guard let file = TaskRunArchiveCore.makeExportFile(
            runs: snapshots(), filter: filter, now: Date(), appVersion: nil),
              let data = TaskRunArchiveCore.encodeExportFile(file) else {
            return failurePayload("no-runs")
        }
        do {
            try data.write(to: url, options: .atomic)
            return [
                "ok": true,
                "path": path,
                "count": file.count,
                "bytes": data.count,
                "includeContent": file.includeContent,
                "exportedAt": file.exportedAt.timeIntervalSince1970,
            ]
        } catch {
            return failurePayload("write-failed")
        }
    }

    private static func policyJSON(_ policy: TaskRunArchiveCore.CleanupPolicy) -> [String: Any] {
        var out: [String: Any] = ["keepLatestPerTask": policy.keepLatestPerTask]
        if let name = policy.taskName { out["name"] = name }
        if let days = policy.olderThanDays { out["olderThanDays"] = days }
        if let status = policy.status { out["status"] = status }
        return out
    }

    private static func candidateJSON(_ candidate: TaskRunArchiveCore.CleanupCandidate) -> [String: Any] {
        [
            "id": candidate.id,
            "taskName": candidate.taskName,
            "status": candidate.status,
            "firedAt": candidate.firedAt.timeIntervalSince1970,
            "firedAtISO": ISO8601DateFormatter().string(from: candidate.firedAt),
        ]
    }

    static func cleanupPayload(policy: TaskRunArchiveCore.CleanupPolicy,
                               confirm: Bool) -> [String: Any] {
        if !confirm {
            return failurePayload("confirm-required")
        }
        switch TaskRunArchiveCore.cleanupPlan(snapshots(), policy: policy, now: Date()) {
        case .failure(let error):
            return failurePayload(error.rawValue)
        case .success(let plan):
            let uuidIDs = Set(plan.removed.compactMap { UUID(uuidString: $0.id) })
            let removedCount = AgentScheduler.shared.removeRunRecords(ids: uuidIDs)
            return [
                "ok": true,
                "removed": removedCount,
                "removedIDs": plan.removed.map(\.id),
                "remaining": AgentScheduler.shared.runs.count,
                "keptLatest": plan.keptLatestCount,
                "protectedCount": plan.protectedCount,
            ]
        }
    }

    static func previewPayload(policy: TaskRunArchiveCore.CleanupPolicy) -> [String: Any] {
        switch TaskRunArchiveCore.cleanupPlan(snapshots(), policy: policy, now: Date()) {
        case .failure(let error):
            return failurePayload(error.rawValue)
        case .success(let plan):
            return [
                "ok": true,
                "removedCount": plan.removedCount,
                "remainingCount": plan.remainingCount,
                "protectedCount": plan.protectedCount,
                "keptLatestCount": plan.keptLatestCount,
                "candidates": plan.removed.map(candidateJSON),
                "policy": policyJSON(policy),
            ]
        }
    }
}
