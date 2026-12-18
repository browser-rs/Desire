import Foundation

/// 定时任务运行历史导出/清理纯逻辑（v0.9.40 W-12，Foundation-only 进 harness）。
///
/// 导出默认仅元数据；内容可选经脱敏+截断。清理只针对终态且已结束的记录，
/// 每任务保留最新 N 条候选；不修改任务定义/调度/预算。
nonisolated enum TaskRunArchiveCore {
    static let schemaName = "desire-task-runs/1"
    static let maxErrorChars = 500
    static let maxContentChars = 4000
    static let maxRunsPerExport = 100
    static let terminalStatuses: Set<String> = ["delivered", "success", "failed", "missed"]

    struct RunSnapshot: Codable, Equatable, Sendable {
        var id: String
        var taskName: String
        var firedAt: Date
        var finishedAt: Date?
        var status: String
        var success: Bool?
        var error: String?
        var attempts: Int
        var prompt: String?
        var output: String?
        var catchUp: Bool?
        var scheduledFor: Date?
        var promptTokens: Int?
        var completionTokens: Int?
        var model: String?
        var context: String?
        var origin: String?
        var traceID: String?

        init(id: String, taskName: String, firedAt: Date, finishedAt: Date? = nil,
             status: String, success: Bool? = nil, error: String? = nil,
             attempts: Int = 1, prompt: String? = nil, output: String? = nil,
             catchUp: Bool? = nil, scheduledFor: Date? = nil,
             promptTokens: Int? = nil, completionTokens: Int? = nil,
             model: String? = nil, context: String? = nil, origin: String? = nil,
             traceID: String? = nil) {
            self.id = id
            self.taskName = taskName
            self.firedAt = firedAt
            self.finishedAt = finishedAt
            self.status = status
            self.success = success
            self.error = error
            self.attempts = attempts
            self.prompt = prompt
            self.output = output
            self.catchUp = catchUp
            self.scheduledFor = scheduledFor
            self.promptTokens = promptTokens
            self.completionTokens = completionTokens
            self.model = model
            self.context = context
            self.origin = origin
            self.traceID = traceID
        }
    }

    struct ExportFilter: Equatable, Sendable {
        var taskName: String?
        var status: String?
        var from: Date?
        var to: Date?
        var includeContent: Bool = false
        var limit: Int?

        init(taskName: String? = nil, status: String? = nil, from: Date? = nil,
             to: Date? = nil, includeContent: Bool = false, limit: Int? = nil) {
            self.taskName = taskName
            self.status = status
            self.from = from
            self.to = to
            self.includeContent = includeContent
            self.limit = limit
        }
    }

    struct ExportFilters: Codable, Equatable, Sendable {
        var name: String?
        var status: String?
        var from: String?
        var to: String?
    }

    struct ExportedRun: Codable, Equatable, Sendable {
        var id: String
        var taskName: String
        var firedAt: Date
        var finishedAt: Date?
        var status: String
        var success: Bool?
        var error: String?
        var attempts: Int
        var catchUp: Bool?
        var scheduledFor: Date?
        var promptTokens: Int?
        var completionTokens: Int?
        var model: String?
        var origin: String?
        var traceID: String?
        var prompt: String?
        var context: String?
        var output: String?
        var contentTruncated: Bool?
    }

    struct ExportFile: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var appVersion: String?
        var includeContent: Bool
        var filters: ExportFilters
        var count: Int
        var runs: [ExportedRun]
    }

    enum CleanupError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case emptyPolicy = "empty-policy"
    }

    struct CleanupPolicy: Equatable, Sendable {
        var taskName: String?
        var olderThanDays: Int?
        var status: String?
        var keepLatestPerTask: Int

        init(taskName: String? = nil, olderThanDays: Int? = nil,
             status: String? = nil, keepLatestPerTask: Int = 1) {
            self.taskName = taskName
            self.olderThanDays = olderThanDays
            self.status = status
            self.keepLatestPerTask = keepLatestPerTask
        }
    }

    struct CleanupCandidate: Codable, Equatable, Sendable {
        var id: String
        var taskName: String
        var status: String
        var firedAt: Date
    }

    struct CleanupPlan: Equatable, Sendable {
        var removed: [CleanupCandidate]
        var remainingCount: Int
        var protectedCount: Int
        var keptLatestCount: Int
        var removedCount: Int { removed.count }
    }

    static func redactText(_ raw: String) -> String {
        JobLogRedactor.redact(raw)
    }

    private static func cleanText(_ raw: String?, limit: Int) -> (String?, Bool) {
        guard let raw, !raw.isEmpty else { return (nil, false) }
        let redacted = redactText(raw)
        if redacted.count > limit {
            return (String(redacted.prefix(limit)) + "…", true)
        }
        return (redacted, false)
    }

    static func filterRuns(_ runs: [RunSnapshot], filter: ExportFilter) -> [RunSnapshot] {
        let wantedName = filter.taskName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let wantedStatus = filter.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = runs.filter { run in
            if let wantedName, !wantedName.isEmpty {
                guard run.taskName.caseInsensitiveCompare(wantedName) == .orderedSame else {
                    return false
                }
            }
            if let wantedStatus, !wantedStatus.isEmpty {
                guard run.status.lowercased() == wantedStatus else { return false }
            }
            if let from = filter.from, run.firedAt < from { return false }
            if let to = filter.to, run.firedAt > to { return false }
            return true
        }
        if let limit = filter.limit, limit > 0 {
            return Array(filtered.prefix(min(limit, maxRunsPerExport)))
        }
        return Array(filtered.prefix(maxRunsPerExport))
    }

    static func makeExportFile(runs: [RunSnapshot], filter: ExportFilter,
                               now: Date = Date(), appVersion: String? = nil) -> ExportFile? {
        let selected = filterRuns(runs, filter: filter)
        guard !selected.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        let trimmedName = filter.taskName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedStatus = filter.status?.trimmingCharacters(in: .whitespacesAndNewlines)
        let filters = ExportFilters(
            name: (trimmedName?.isEmpty ?? true) ? nil : trimmedName,
            status: (trimmedStatus?.isEmpty ?? true) ? nil : trimmedStatus,
            from: filter.from.map { iso.string(from: $0) },
            to: filter.to.map { iso.string(from: $0) })
        var exported: [ExportedRun] = []
        for run in selected {
            let errorText = cleanText(run.error, limit: maxErrorChars).0
            var exportedPrompt: String?
            var exportedContext: String?
            var exportedOutput: String?
            var contentTruncated: Bool?
            if filter.includeContent {
                let prompt = cleanText(run.prompt, limit: maxContentChars)
                let context = cleanText(run.context, limit: maxContentChars)
                let output = cleanText(run.output, limit: maxContentChars)
                exportedPrompt = prompt.0
                exportedContext = context.0
                exportedOutput = output.0
                if prompt.1 || context.1 || output.1 { contentTruncated = true }
            }
            exported.append(ExportedRun(
                id: run.id, taskName: run.taskName, firedAt: run.firedAt,
                finishedAt: run.finishedAt, status: run.status, success: run.success,
                error: errorText, attempts: run.attempts, catchUp: run.catchUp,
                scheduledFor: run.scheduledFor, promptTokens: run.promptTokens,
                completionTokens: run.completionTokens, model: run.model,
                origin: run.origin, traceID: run.traceID,
                prompt: exportedPrompt, context: exportedContext, output: exportedOutput,
                contentTruncated: contentTruncated))
        }
        return ExportFile(
            schema: schemaName, exportedAt: now, appVersion: appVersion,
            includeContent: filter.includeContent, filters: filters,
            count: exported.count, runs: exported)
    }

    static func encodeExportFile(_ file: ExportFile) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(file)
    }

    static func validatePolicy(_ policy: CleanupPolicy) -> CleanupError? {
        let name = policy.taskName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = policy.status?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, name.isEmpty { return .invalidInput }
        if let status, status.isEmpty { return .invalidInput }
        if let days = policy.olderThanDays, !(1...3650).contains(days) {
            return .invalidInput
        }
        guard (1...10).contains(policy.keepLatestPerTask) else { return .invalidInput }
        let hasName = !(name ?? "").isEmpty
        let hasStatus = !(status ?? "").isEmpty
        if !hasName && !hasStatus && policy.olderThanDays == nil {
            return .emptyPolicy
        }
        return nil
    }

    static func cleanupPlan(_ runs: [RunSnapshot], policy: CleanupPolicy,
                            now: Date = Date()) -> Result<CleanupPlan, CleanupError> {
        if let error = validatePolicy(policy) { return .failure(error) }
        let name = policy.taskName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = policy.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cutoff = policy.olderThanDays.map {
            now.addingTimeInterval(-Double($0) * 86_400)
        }
        var baseCandidates: [RunSnapshot] = []
        for run in runs {
            guard run.finishedAt != nil,
                  terminalStatuses.contains(run.status.lowercased()) else { continue }
            if let name, !name.isEmpty,
               run.taskName.caseInsensitiveCompare(name) != .orderedSame { continue }
            if let status, !status.isEmpty,
               run.status.lowercased() != status { continue }
            if let cutoff, !(run.firedAt < cutoff) { continue }
            baseCandidates.append(run)
        }
        var byTask: [String: [RunSnapshot]] = [:]
        for run in baseCandidates {
            byTask[run.taskName, default: []].append(run)
        }
        var protectedIDs = Set<String>()
        for (_, group) in byTask {
            let sorted = group.sorted { lhs, rhs in
                if lhs.firedAt != rhs.firedAt { return lhs.firedAt > rhs.firedAt }
                return lhs.id < rhs.id
            }
            for run in sorted.prefix(policy.keepLatestPerTask) {
                protectedIDs.insert(run.id)
            }
        }
        let removed = baseCandidates
            .filter { !protectedIDs.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.firedAt != rhs.firedAt { return lhs.firedAt > rhs.firedAt }
                if lhs.taskName != rhs.taskName { return lhs.taskName < rhs.taskName }
                return lhs.id < rhs.id
            }
            .map { CleanupCandidate(id: $0.id, taskName: $0.taskName,
                                    status: $0.status, firedAt: $0.firedAt) }
        return .success(CleanupPlan(
            removed: removed,
            remainingCount: runs.count - removed.count,
            protectedCount: runs.count - baseCandidates.count,
            keptLatestCount: protectedIDs.count))
    }

    static func remainingRuns(_ runs: [RunSnapshot], removing ids: Set<String>) -> [RunSnapshot] {
        runs.filter { !ids.contains($0.id) }
    }
}
