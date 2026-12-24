import Foundation

/// 定时任务原地编辑的纯校验逻辑（v0.9.52 W-24，Foundation-only 进 harness）。
///
/// 只做字段校验、改名引用重写与 DAG 图校验、trigger 合并规则；
/// 真正写任务数组在 `AgentScheduler.update`（白名单原地写、保留运行态/密钥）。
nonisolated enum TaskEditCore {
    static let maxNameChars = 120

    enum Failure: Error, Equatable, Sendable {
        case taskNotFound
        case builtinReadOnly
        case invalidName
        case invalidPrompt
        case nameConflict
        case graphInvalid(String)
        case invalidRecurrence
        case invalidInput

        var code: String {
            switch self {
            case .taskNotFound: return "task-not-found"
            case .builtinReadOnly: return "builtin-read-only"
            case .invalidName: return "invalid-name"
            case .invalidPrompt: return "invalid-prompt"
            case .nameConflict: return "name-conflict"
            case .graphInvalid: return "graph-invalid"
            case .invalidRecurrence: return "invalid-recurrence"
            case .invalidInput: return "invalid-input"
            }
        }

        var message: String {
            switch self {
            case .taskNotFound: return String(localized: "That task no longer exists.")
            case .builtinReadOnly: return String(localized: "Built-in tasks can't be edited here.")
            case .invalidName: return String(localized: "Enter a task name.")
            case .invalidPrompt: return String(localized: "Enter a prompt.")
            case .nameConflict: return String(localized: "Another task already uses that name.")
            case .graphInvalid(let detail): return detail
            case .invalidRecurrence: return String(localized: "The schedule is invalid.")
            case .invalidInput: return String(localized: "The task input is invalid.")
            }
        }
    }

    /// 任务图节点（脱敏自 `AgentScheduler.ScheduledTask`）。
    struct Node: Equatable, Sendable {
        var id: UUID
        var name: String
        var dependsOn: [String]
        var chainTo: String?
        var builtin: String?
        var isWebhook: Bool

        init(id: UUID, name: String, dependsOn: [String] = [], chainTo: String? = nil,
             builtin: String? = nil, isWebhook: Bool = false) {
            self.id = id
            self.name = name
            self.dependsOn = dependsOn
            self.chainTo = chainTo
            self.builtin = builtin
            self.isWebhook = isWebhook
        }
    }

    struct RecurrenceInput: Equatable, Sendable {
        enum Kind: String, Equatable, Sendable {
            case everyMinutes, daily, weekly, monthly, once
        }
        var kind: Kind
        var minutes: Int?
        var hour: Int?
        var minute: Int?
        var weekday: Int?
        var day: Int?
        var onceAt: Date?

        init(kind: Kind, minutes: Int? = nil, hour: Int? = nil, minute: Int? = nil,
             weekday: Int? = nil, day: Int? = nil, onceAt: Date? = nil) {
            self.kind = kind
            self.minutes = minutes
            self.hour = hour
            self.minute = minute
            self.weekday = weekday
            self.day = day
            self.onceAt = onceAt
        }
    }

    // MARK: - Field validation

    static func validRecurrence(_ raw: RecurrenceInput, now: Date = Date()) -> String? {
        switch raw.kind {
        case .everyMinutes:
            guard let m = raw.minutes, m >= 1, m <= 60 * 24 * 30 else { return "everyMinutes must be 1…43200" }
        case .daily:
            guard let h = raw.hour, (0...23).contains(h),
                  let m = raw.minute, (0...59).contains(m) else { return "hour 0–23 / minute 0–59" }
        case .weekly:
            guard let w = raw.weekday, (1...7).contains(w),
                  let h = raw.hour, (0...23).contains(h),
                  let m = raw.minute, (0...59).contains(m) else { return "weekday 1–7 / hour 0–23 / minute 0–59" }
        case .monthly:
            guard let d = raw.day, (1...28).contains(d),
                  let h = raw.hour, (0...23).contains(h),
                  let m = raw.minute, (0...59).contains(m) else { return "day 1–28 / hour 0–23 / minute 0–59" }
        case .once:
            guard let at = raw.onceAt, at.timeIntervalSince(now) > -60 else {
                return "Pick a time in the future."
            }
        }
        return nil
    }

    static func validName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxNameChars else { return nil }
        return trimmed
    }

    /// 校验改名：新名非空、不与其它任务重名、不同自指。
    static func validateRename(taskID: UUID, oldName: String, newName: String,
                               nodes: [Node]) -> Failure? {
        guard let clean = validName(newName) else { return .invalidName }
        guard clean != oldName else { return nil }
        guard !nodes.contains(where: { $0.id != taskID && $0.name == clean }) else {
            return .nameConflict
        }
        return nil
    }

    // MARK: - Graph rewrite

    struct RewriteResult: Equatable, Sendable {
        /// 每个节点更新后的 chainTo/dependsOn（按节点 id）。
        var chainToByID: [UUID: String?]
        var dependsOnByID: [UUID: [String]?]
        var changedCount: Int
    }

    /// 改名时把其它任务对旧名的引用同步改成新名；用 `TaskDAGCore` 校验包装后图无环/无未知/无自指。
    static func rewriteReferencesForRename(taskID: UUID, oldName: String, newName: String,
                                           nodes: [Node]) -> Result<RewriteResult, Failure> {
        if let failure = validateRename(taskID: taskID, oldName: oldName, newName: newName, nodes: nodes) {
            return .failure(failure)
        }
        guard newName != oldName else {
            return .success(RewriteResult(chainToByID: [:], dependsOnByID: [:], changedCount: 0))
        }
        var chain: [UUID: String?] = [:]
        var deps: [UUID: [String]?] = [:]
        var changed = 0
        for node in nodes {
            if node.id == taskID { continue }
            if node.chainTo == oldName {
                chain[node.id] = .some(newName)
                changed += 1
            }
            if let list = node.dependsOn as [String]?, list.contains(oldName) {
                let rewritten = list.map { $0 == oldName ? newName : $0 }
                deps[node.id] = .some(rewritten)
                changed += 1
            }
        }
        // 构造改名后的图并交给 TaskDAGCore 校验。
        var dagNodes: [TaskDAGCore.Node] = []
        for node in nodes {
            let finalName = node.id == taskID ? newName : node.name
            let finalChain: String? = {
                if node.id == taskID {
                    if let v = chain[node.id] { return v }
                    if node.chainTo == oldName { return newName }
                    return node.chainTo
                }
                if let v = chain[node.id] { return v }
                return node.chainTo
            }()
            let finalDeps: [String] = {
                if node.id == taskID {
                    return (node.dependsOn).map { $0 == oldName ? newName : $0 }
                }
                if let v = deps[node.id] ?? nil { return v }
                return node.dependsOn
            }()
            dagNodes.append(TaskDAGCore.Node(name: finalName, dependsOn: finalDeps, chainTo: finalChain))
        }
        // 每个节点单独校验依赖（含重名/未知/环/上限）。
        for dag in dagNodes {
            if let error = TaskDAGCore.validationError(task: dag.name, dependencies: dag.dependsOn,
                                                        nodes: dagNodes) {
                return .failure(.graphInvalid(error))
            }
            if let next = dag.chainTo, !next.isEmpty {
                guard dagNodes.contains(where: { $0.name == next }) else {
                    return .failure(.graphInvalid("no task named \(next)"))
                }
            }
        }
        if TaskDAGCore.hasCycle(nodes: dagNodes) {
            return .failure(.graphInvalid("dependencies would form a loop"))
        }
        return .success(RewriteResult(chainToByID: chain, dependsOnByID: deps, changedCount: changed))
    }

    // MARK: - Trigger merging

    /// 编辑触发器的合并结果（由 `AgentScheduler.update` 应用到 `ScheduledTask.TaskTrigger`）。
    struct TriggerMergePlan: Equatable, Sendable {
        /// nil = 清空 trigger。
        var trigger: TriggerPlan?
        /// true 表示需要生成新 webhook token（换到 webhook 且没有可用旧 token）。
        var needsNewToken: Bool
        /// true 表示需要新生成/保留签名密钥之外的重置：换 kind 时清旧密钥。
        var clearSigning: Bool
    }

    struct TriggerPlan: Equatable, Sendable {
        var kind: String // folder / deeplink / feed / webhook
        var value: String
        var debounceSeconds: Int?
        var minIntervalSeconds: Int?
        var keywords: [String]?
        var keywordMode: String?
        var excludeKeywords: [String]?
        var conditions: [TaskTriggerCondition]?
        var requireTimestamp: Bool?
        /// nil = 保留既有（同 kind webhook 时）。
        var signingSecret: String?
    }

    /// 合并规则：
    /// - 清空（nil）→ 无 trigger；
    /// - 同 kind=webhook 且新输入未指定签名密钥/时间戳 → 保留现有 token/secret/时间戳/轮换宽限；
    /// - 换 kind → 旧 webhook 密钥丢弃（目标为 webhook 时需新 token）。
    static func mergeTrigger(existing: (kind: String, token: String?, signingSecret: String?)?,
                             incomingKind: String?, incomingValue: String,
                             requireSignature: Bool, signingSecretInput: String?,
                             requireTimestamp: Bool?) -> TriggerMergePlan {
        guard let kind = incomingKind, !kind.isEmpty else {
            return TriggerMergePlan(trigger: nil, needsNewToken: false, clearSigning: true)
        }
        let sameKind = existing?.kind == kind
        if kind == "webhook" {
            let keepsSecret = sameKind && (signingSecretInput ?? "").isEmpty
            return TriggerMergePlan(
                trigger: TriggerPlan(kind: kind, value: incomingValue,
                                     requireTimestamp: requireTimestamp ?? (sameKind ? nil : false),
                                     signingSecret: keepsSecret ? nil
                                        : (signingSecretInput?.isEmpty == false ? signingSecretInput : nil)),
                needsNewToken: !(sameKind && existing?.token?.isEmpty == false),
                clearSigning: !sameKind)
        }
        return TriggerMergePlan(
            trigger: TriggerPlan(kind: kind, value: incomingValue,
                                 requireTimestamp: nil, signingSecret: nil),
            needsNewToken: false,
            clearSigning: !sameKind && existing?.signingSecret != nil)
    }
}
