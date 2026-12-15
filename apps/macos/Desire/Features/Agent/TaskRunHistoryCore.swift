import Foundation

/// 任务运行历史 2.0 的纯逻辑（v0.9.25 ④-1，Foundation-only，进 harness）：
/// 失败分类/重放计划/冷却判断；投递与持久化在 AgentScheduler。
nonisolated enum TaskRunHistoryCore {
    static let replayCooldownSeconds: TimeInterval = 60
    static let promptPreviewLimit = 2_000

    struct ReplayPlan: Equatable, Sendable {
        let prompt: String
        let context: String?
        let usedFallback: Bool
    }

    enum ReplayError: String, Error, Equatable {
        case taskMissing = "task no longer exists"
        case taskRunning = "task is currently running"
        case noPrompt = "this run has no saved prompt and the task has no prompt"
        case cooledDown = "replay is cooling down — wait a moment"
    }

    static func isFailed(status: String, success: Bool?, error: String?) -> Bool {
        if success == false { return true }
        if ["failed", "missed"].contains(status) { return true }
        if let error, !error.isEmpty, success != true { return true }
        return false
    }

    /// 失败记录的分类（沿用 TaskFailureClassify；成功/无错误返回 nil）。
    static func category(status: String, success: Bool?, error: String?) -> TaskFailureClassify.Category? {
        guard isFailed(status: status, success: success, error: error) else { return nil }
        return TaskFailureClassify.classify(error)
    }

    /// 能否重放：有 prompt（记录内或任务当前 prompt），且任务不在运行中/不在冷却。
    static func canReplay(recordPrompt: String?, taskPrompt: String?) -> Bool {
        replayPlan(recordPrompt: recordPrompt, taskPrompt: taskPrompt, context: nil) != nil
    }

    static func replayPlan(recordPrompt: String?, taskPrompt: String?,
                           context: String?) -> ReplayPlan? {
        let record = recordPrompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !record.isEmpty {
            return ReplayPlan(prompt: recordPrompt ?? record,
                              context: context, usedFallback: false)
        }
        let fallback = taskPrompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !fallback.isEmpty else { return nil }
        return ReplayPlan(prompt: taskPrompt ?? fallback,
                          context: context, usedFallback: true)
    }

    /// 冷却：距上次重放不到 60 秒拒绝。
    static func canReplayNow(lastReplayAt: Date?, now: Date = Date()) -> Bool {
        guard let lastReplayAt else { return true }
        return now.timeIntervalSince(lastReplayAt) >= replayCooldownSeconds
    }

    static func preview(_ prompt: String, limit: Int = promptPreviewLimit) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > limit ? String(trimmed.prefix(limit)) + "…" : trimmed
    }
}
