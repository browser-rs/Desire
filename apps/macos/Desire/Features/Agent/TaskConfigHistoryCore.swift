import CryptoKit
import Foundation

/// 定时任务配置版本历史纯逻辑（v0.9.43 W-15，Foundation-only 进 harness）。
///
/// 只保存可编辑/调度配置的白名单快照：运行态字段（lastFiredAt/lastTriggeredAt/
/// lastResult/lastBudgetNoticeDay/pendingSince/trigger.lastSkipReason）与 webhook
/// 密钥（token/signingSecret/previousSigningSecret/previousSecretExpiresAt）既不
/// 在 Config / TriggerConfig 的结构里，也不会被哈希、落盘或桥返回。
nonisolated enum TaskConfigHistoryCore {
    static let schema = "task-config-history/1"
    static let historyVersion = 1
    static let maxPerTask = 5
    static let maxTotal = 200
    static let maxPromptBytes = 64 * 1024
    static let maxSnapshotBytes = 256 * 1024
    static let maxPreviewChars = 160
    static let allowedTriggerKinds: Set<String> = ["folder", "deeplink", "feed", "webhook"]

    enum Reason: String, Codable, Equatable, Sendable {
        case create
        case change
        case beforeRestore = "before-restore"
        case restore
    }

    struct TriggerConfig: Codable, Equatable, Sendable {
        var kind: String
        var value: String
        var debounceSeconds: Int?
        var minIntervalSeconds: Int?
        var keywords: [String]?
        var keywordMode: String?
        var excludeKeywords: [String]?
        var requireTimestamp: Bool?
        var conditions: [TaskTriggerCondition]?
    }

    struct Config: Codable, Equatable, Sendable {
        var name: String
        var prompt: String
        var builtin: String?
        var recurrence: AgentScheduler.ScheduledTask.Recurrence
        var isEnabled: Bool
        var chainTo: String?
        var deferInQuietHours: Bool?
        var targetSessionID: UUID?
        var jobTemplate: String?
        var retryLimit: Int?
        var dailyTokenBudget: Int?
        var profileID: UUID?
        var containerID: UUID?
        var contextPackIDs: [UUID]?
        var timeZone: String?
        var dependsOn: [String]?
        var trigger: TriggerConfig?
    }

    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var taskID: UUID
        var capturedAt: Date
        var reason: Reason
        var config: Config
        var configHash: String
        var promptBytes: Int

        init(id: UUID = UUID(), taskID: UUID, capturedAt: Date, reason: Reason,
             config: Config, configHash: String, promptBytes: Int) {
            self.id = id
            self.taskID = taskID
            self.capturedAt = capturedAt
            self.reason = reason
            self.config = config
            self.configHash = configHash
            self.promptBytes = promptBytes
        }

        private enum CodingKeys: String, CodingKey {
            case id, taskID, capturedAt, reason, config, configHash, promptBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            taskID = try c.decode(UUID.self, forKey: .taskID)
            capturedAt = try c.decode(Date.self, forKey: .capturedAt)
            reason = try c.decode(Reason.self, forKey: .reason)
            config = try c.decode(Config.self, forKey: .config)
            configHash = try c.decode(String.self, forKey: .configHash)
            promptBytes = try c.decode(Int.self, forKey: .promptBytes)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(taskID, forKey: .taskID)
            try c.encode(capturedAt, forKey: .capturedAt)
            try c.encode(reason, forKey: .reason)
            try c.encode(config, forKey: .config)
            try c.encode(configHash, forKey: .configHash)
            try c.encode(promptBytes, forKey: .promptBytes)
        }
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Snapshot]

        init(version: Int = TaskConfigHistoryCore.historyVersion,
             entries: [Snapshot] = []) {
            self.version = version
            self.entries = entries
        }

        private enum CodingKeys: String, CodingKey { case version, entries }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
            entries = try c.decode([Snapshot].self, forKey: .entries)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(version, forKey: .version)
            try c.encode(entries, forKey: .entries)
        }
    }

    struct Diff: Equatable, Sendable {
        var changedFields: [String]
        var promptCharDelta: Int
        var promptPreviewBefore: String?
        var promptPreviewAfter: String?
        var recurrenceChanged: Bool
        var triggerChanged: Bool
        var chainChanged: Bool
        var dependenciesChanged: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case taskNotFound = "task-not-found"
        case revisionNotFound = "revision-not-found"
        case invalidRevision = "invalid-revision"
        case confirmRequired = "confirm-required"
        case nameConflict = "name-conflict"
        case invalidGraph = "invalid-graph"
        case promptTooLarge = "prompt-too-large"
        case historyWriteFailed = "history-write-failed"
        case restoreFailed = "restore-failed"
    }

    // MARK: - Capture

    static func config(from task: AgentScheduler.ScheduledTask) -> Config {
        Config(
            name: task.name,
            prompt: task.prompt,
            builtin: task.builtin,
            recurrence: task.recurrence,
            isEnabled: task.isEnabled,
            chainTo: task.chainTo,
            deferInQuietHours: task.deferInQuietHours,
            targetSessionID: task.targetSessionID,
            jobTemplate: task.jobTemplate,
            retryLimit: task.retryLimit,
            dailyTokenBudget: task.dailyTokenBudget,
            profileID: task.profileID,
            containerID: task.containerID,
            contextPackIDs: task.contextPackIDs,
            timeZone: task.timeZone,
            dependsOn: task.dependsOn,
            trigger: task.trigger.map { triggerConfig(from: $0) })
    }

    static func triggerConfig(from trigger: AgentScheduler.ScheduledTask.TaskTrigger)
        -> TriggerConfig {
        TriggerConfig(
            kind: trigger.kind.rawValue,
            value: trigger.value,
            debounceSeconds: trigger.debounceSeconds,
            minIntervalSeconds: trigger.minIntervalSeconds,
            keywords: trigger.keywords,
            keywordMode: trigger.keywordMode,
            excludeKeywords: trigger.excludeKeywords,
            requireTimestamp: trigger.requireTimestamp,
            conditions: trigger.conditions)
    }

    static func contentHash(_ config: Config) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(config) else { return "" }
        return sha256Hex(data)
    }

    static func snapshot(of task: AgentScheduler.ScheduledTask, reason: Reason,
                         now: Date = Date()) -> Result<Snapshot, Failure> {
        let promptBytes = task.prompt.utf8.count
        guard promptBytes <= maxPromptBytes else { return .failure(.promptTooLarge) }
        let config = config(from: task)
        let snapshot = Snapshot(
            taskID: task.id, capturedAt: now, reason: reason,
            config: config, configHash: contentHash(config), promptBytes: promptBytes)
        guard let data = try? JSONEncoder().encode(snapshot) else {
            return .failure(.invalidInput)
        }
        guard data.count <= maxSnapshotBytes else { return .failure(.promptTooLarge) }
        return .success(snapshot)
    }

    /// 同任务最新版本 configHash 相同跳过（before-restore 始终保留以作审计）；
    /// 新条目前插并按 capturedAt 倒序稳定排列。
    static func record(_ snapshot: Snapshot, into entries: [Snapshot]) -> [Snapshot] {
        if snapshot.reason != .beforeRestore,
           let latest = latestEntry(for: snapshot.taskID, in: entries),
           latest.configHash == snapshot.configHash {
            return entries
        }
        var next = entries
        next.insert(snapshot, at: 0)
        return sortedNewestFirst(next)
    }

    /// 每任务最新 5 条 + 全局最新 200 条；同时间按 ID 稳定排序。
    static func prune(_ entries: [Snapshot]) -> [Snapshot] {
        let sorted = sortedNewestFirst(entries)
        var perTask: [UUID: Int] = [:]
        var kept: [Snapshot] = []
        for entry in sorted {
            guard kept.count < maxTotal else { break }
            let count = perTask[entry.taskID, default: 0]
            guard count < maxPerTask else { continue }
            perTask[entry.taskID] = count + 1
            kept.append(entry)
        }
        return kept
    }

    static func entries(for taskID: UUID, in entries: [Snapshot],
                        limit: Int = maxPerTask) -> [Snapshot] {
        guard limit > 0 else { return [] }
        let bounded = min(limit, maxPerTask)
        let matching = sortedNewestFirst(entries.filter { $0.taskID == taskID })
        return Array(matching.prefix(bounded))
    }

    // MARK: - Diff / restore

    static func diff(current: Config, snapshot: Config) -> Diff {
        let recurrenceChanged = !sameRecurrence(current.recurrence, snapshot.recurrence)
        var changed: [String] = []
        if current.name != snapshot.name { changed.append("name") }
        if current.prompt != snapshot.prompt { changed.append("prompt") }
        if current.builtin != snapshot.builtin { changed.append("builtin") }
        if recurrenceChanged { changed.append("recurrence") }
        if current.isEnabled != snapshot.isEnabled { changed.append("isEnabled") }
        if current.chainTo != snapshot.chainTo { changed.append("chainTo") }
        if current.deferInQuietHours != snapshot.deferInQuietHours {
            changed.append("deferInQuietHours")
        }
        if current.targetSessionID != snapshot.targetSessionID {
            changed.append("targetSessionID")
        }
        if current.jobTemplate != snapshot.jobTemplate { changed.append("jobTemplate") }
        if current.retryLimit != snapshot.retryLimit { changed.append("retryLimit") }
        if current.dailyTokenBudget != snapshot.dailyTokenBudget {
            changed.append("dailyTokenBudget")
        }
        if current.profileID != snapshot.profileID { changed.append("profileID") }
        if current.containerID != snapshot.containerID { changed.append("containerID") }
        if current.contextPackIDs != snapshot.contextPackIDs {
            changed.append("contextPackIDs")
        }
        if current.timeZone != snapshot.timeZone { changed.append("timeZone") }
        if current.dependsOn != snapshot.dependsOn { changed.append("dependsOn") }
        if current.trigger != snapshot.trigger { changed.append("trigger") }
        let promptChanged = current.prompt != snapshot.prompt
        return Diff(
            changedFields: changed,
            promptCharDelta: current.prompt.count - snapshot.prompt.count,
            promptPreviewBefore: promptChanged ? preview(snapshot.prompt) : nil,
            promptPreviewAfter: promptChanged ? preview(current.prompt) : nil,
            recurrenceChanged: recurrenceChanged,
            triggerChanged: current.trigger != snapshot.trigger,
            chainChanged: current.chainTo != snapshot.chainTo,
            dependenciesChanged: current.dependsOn != snapshot.dependsOn)
    }

    /// 恢复时合并密钥：仅当快照触发仍是 webhook 时，把当前任务的 token /
    /// signingSecret / previousSigningSecret / previousSecretExpiresAt 带过去；
    /// 返回的 secretPreserved 表示当前任务存在任一非空密钥。运行态
    /// trigger.lastSkipReason 保持当前值。
    static func mergedSecretState(current: AgentScheduler.ScheduledTask, snapshot: Config)
        -> (trigger: AgentScheduler.ScheduledTask.TaskTrigger?, secretPreserved: Bool) {
        guard let config = snapshot.trigger,
              let kind = AgentScheduler.ScheduledTask.TaskTrigger.Kind(rawValue: config.kind) else {
            return (nil, false)
        }
        var trigger = AgentScheduler.ScheduledTask.TaskTrigger(kind: kind, value: config.value)
        trigger.debounceSeconds = config.debounceSeconds
        trigger.minIntervalSeconds = config.minIntervalSeconds
        trigger.keywords = config.keywords
        trigger.keywordMode = config.keywordMode
        trigger.requireTimestamp = config.requireTimestamp
        trigger.excludeKeywords = config.excludeKeywords
        trigger.conditions = config.conditions
        trigger.lastSkipReason = current.trigger?.lastSkipReason
        guard kind == .webhook else { return (trigger, false) }
        let currentTrigger = current.trigger
        trigger.token = currentTrigger?.token
        trigger.signingSecret = currentTrigger?.signingSecret
        trigger.previousSigningSecret = currentTrigger?.previousSigningSecret
        trigger.previousSecretExpiresAt = currentTrigger?.previousSecretExpiresAt
        let preserved = [currentTrigger?.token,
                         currentTrigger?.signingSecret,
                         currentTrigger?.previousSigningSecret].contains { value in
            guard let value else { return false }
            return !value.isEmpty
        }
        return (trigger, preserved)
    }

    static func apply(_ snapshot: Snapshot, to current: AgentScheduler.ScheduledTask,
                      now: Date = Date()) -> AgentScheduler.ScheduledTask {
        let config = snapshot.config
        var updated = current
        updated.name = config.name
        updated.prompt = config.prompt
        updated.builtin = config.builtin
        updated.recurrence = config.recurrence
        updated.isEnabled = config.isEnabled
        updated.chainTo = config.chainTo
        updated.deferInQuietHours = config.deferInQuietHours
        updated.targetSessionID = config.targetSessionID
        updated.jobTemplate = config.jobTemplate
        updated.retryLimit = config.retryLimit
        updated.dailyTokenBudget = config.dailyTokenBudget
        updated.profileID = config.profileID
        updated.containerID = config.containerID
        updated.contextPackIDs = config.contextPackIDs
        updated.timeZone = config.timeZone
        updated.dependsOn = config.dependsOn
        updated.trigger = mergedSecretState(current: current, snapshot: config).trigger
        return updated
    }

    /// 恢复/读取前的快照完整性校验：任务匹配、prompt/大小、hash、字段与触发条件。
    static func validate(_ snapshot: Snapshot, taskID: UUID? = nil) -> Failure? {
        if let taskID, snapshot.taskID != taskID { return .invalidRevision }
        let config = snapshot.config
        if snapshot.promptBytes != config.prompt.utf8.count { return .invalidRevision }
        if snapshot.promptBytes > maxPromptBytes { return .promptTooLarge }
        if config.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .invalidRevision
        }
        if config.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .invalidRevision
        }
        if snapshot.configHash != contentHash(config) { return .invalidRevision }
        if let data = try? JSONEncoder().encode(snapshot), data.count > maxSnapshotBytes {
            return .promptTooLarge
        }
        if let trigger = config.trigger {
            guard allowedTriggerKinds.contains(trigger.kind) else { return .invalidRevision }
            if trigger.kind != "webhook",
               trigger.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .invalidRevision
            }
            if TaskConditionCore.validate(conditions: trigger.conditions,
                                         exclude: trigger.excludeKeywords) != nil {
                return .invalidRevision
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func sameRecurrence(
        _ lhs: AgentScheduler.ScheduledTask.Recurrence,
        _ rhs: AgentScheduler.ScheduledTask.Recurrence) -> Bool {
        switch (lhs, rhs) {
        case (.everyMinutes(let a), .everyMinutes(let b)):
            return a == b
        case (.daily(let ah, let am), .daily(let bh, let bm)):
            return ah == bh && am == bm
        case (.weekly(let aw, let ah, let am), .weekly(let bw, let bh, let bm)):
            return aw == bw && ah == bh && am == bm
        case (.monthly(let ad, let ah, let am), .monthly(let bd, let bh, let bm)):
            return ad == bd && ah == bh && am == bm
        case (.once(let a), .once(let b)):
            return a == b
        default:
            return false
        }
    }

    private static func latestEntry(for taskID: UUID, in entries: [Snapshot]) -> Snapshot? {
        var latest: Snapshot?
        for entry in entries where entry.taskID == taskID {
            if let current = latest {
                if entry.capturedAt > current.capturedAt
                    || (entry.capturedAt == current.capturedAt
                        && entry.id.uuidString < current.id.uuidString) {
                    latest = entry
                }
            } else {
                latest = entry
            }
        }
        return latest
    }

    private static func sortedNewestFirst(_ entries: [Snapshot]) -> [Snapshot] {
        entries.sorted { a, b in
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    private static func preview(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxPreviewChars else { return trimmed }
        return String(trimmed.prefix(maxPreviewChars - 1)) + "…"
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
