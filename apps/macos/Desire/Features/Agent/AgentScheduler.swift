import Combine
import Foundation
import os

/// Scheduled agent prompts (定时任务). A task re-sends a stored prompt to
/// the agent on a recurrence ("every N minutes" or "daily at HH:MM") while
/// the app is running. Overdue tasks fire once on launch — catch-up, not a
/// stack of missed runs.
///
/// Delivery goes through `AgentSessionStore.deliverScheduled` on the most
/// recently registered session (`deliveryTarget`); if no session is alive
/// the firing is recorded as missed on the task and surfaced in Settings.
/// Created and managed by the agent itself via the scheduleTask tools, and
/// user-editable in Settings → Agent → Scheduled Tasks.
nonisolated struct ScheduleTimeZoneUpdate: Equatable, Sendable {
    var set: Bool
    var value: String?
}

@MainActor
final class AgentScheduler: ObservableObject {
    static let shared = AgentScheduler()

    struct ScheduledTask: Identifiable, Codable {
        nonisolated enum Recurrence: Codable, Equatable {
            case everyMinutes(Int)
            case daily(hour: Int, minute: Int)
            /// 每周（0.7.15 运营复盘）：weekday 用 Calendar 口径 1=周日…7=周六。
            case weekly(weekday: Int, hour: Int, minute: Int)
            /// 每月（v0.9.23 ④-1）：day 1–28（避开月末歧义），按任务时区。
            case monthly(day: Int, hour: Int, minute: Int)
            /// 一次性（v0.9.23 ④-1）：到点后自动禁用；错过不补。
            case once(at: Date)
        }

        let id: UUID
        var name: String
        var prompt: String
        /// 内置流水线（v0.7.24）：非 nil 时到点**不投递 prompt**，改跑确定性
        /// 流水线（当前唯一值 "weeklyReport"）。旧文件缺键 → nil（可选解码）。
        var builtin: String?
        var recurrence: Recurrence
        var isEnabled: Bool
        var createdAt: Date
        /// Seed with `createdAt` so intervals count from creation and a
        /// daily task never fires before its first scheduled time.
        var lastFiredAt: Date?
        /// 完成后触发链（v0.8.17 替人干活）：本任务**成功**结束时自动投递
        /// 指定名称的任务（一次性链；防环在 setChain 校验）。旧文件缺键 → nil。
        var chainTo: String?
        /// 夜间窗口（v0.8.19 替人干活 20）：到点落在免打扰时段时顺延到
        /// 窗口结束集中跑（开 = true；关 = 照常夜间执行，通知走既有分级）。
        var deferInQuietHours: Bool?
        /// Human-readable outcome of the most recent firing.
        var lastResult: String?
        /// 目标窗口（调度器注册 id，多窗口联动 v1）：nil = 跟随"最新注册的活
        /// 会话"（历史行为）。目标窗口关闭后回落最新会话。
        var targetSessionID: UUID?
        /// 命令模板（v0.8.40）：非 nil 时到点跑后台命令模板而不是投 prompt。
        var jobTemplate: String? = nil
        /// 本任务失败重试次数覆盖（v0.8.81 批 6）：nil = 跟随全局设置；
        /// 0 = 不重试。Optional：旧任务文件没有这个键。
        var retryLimit: Int? = nil
        /// 每日 token 预算（v0.9.1 件 2）：nil/0 = 不限；到量后当天不再投递
        /// （step 边界不硬停，只保证跨运行累计有上限）。
        var dailyTokenBudget: Int? = nil
        /// 预算提示的去重键（yyyy-MM-dd）：同一任务每天只提醒一次。
        var lastBudgetNoticeDay: String? = nil
        /// 创建时所在档案/容器（v0.9.3 件 3-1）：任务详情/桥可显示，供同窗口
        /// 工作追溯登录态。nil = Default（旧文件缺键）。
        var profileID: UUID? = nil
        var containerID: UUID? = nil
        /// 运行前附着的 Context Pack（v0.9.8 件 ③-1）；nil = 无。旧文件缺键安全。
        var contextPackIDs: [UUID]? = nil
        /// 事件触发（v0.9.19 ④-1）：nil = 只有时间表。旧文件缺键 = nil。
        var trigger: TaskTrigger? = nil
        /// 最近一次事件触发时间（节流依据；与调度用的 lastFiredAt 分开）。
        var lastTriggeredAt: Date? = nil
        /// 任务时区（v0.9.21 ④-2）：IANA 标识（如 Asia/Shanghai）；nil = 本机。
        /// 非法标识回退本机。旧文件缺键 = nil。
        var timeZone: String? = nil
        /// 多前驱依赖（v0.9.23 ④-2）：本次周期内这些任务全部成功才投递；
        /// nil/空 = 老路径（按时间或 chainTo）。旧文件缺键 = nil。
        var dependsOn: [String]? = nil
        /// 等待依赖的起始时刻（非 nil = 等待中；随任务落盘，重启后仍等待）。
        var pendingSince: Date? = nil
        /// 定时工作流非敏感输入覆盖（v0.9.48 W-20；Optional，旧文件缺键 = 使用默认值）。
        var workflowInputs: [String: String]? = nil
        /// 保存调度时的 workflow 输入声明签名（变化 → needs-review 阻断）。
        var workflowInputSignature: String? = nil

        /// 事件触发配置：文件夹监控或 `desire://task/<name>` 深链。
        struct TaskTrigger: Codable, Equatable {
            enum Kind: String, Codable {
                case folder
                case deeplink
                /// 订阅源有新文章（v0.9.20 ④-1）：value = 订阅的 feed URL。
                case feed
                /// 本机 webhook（v0.9.24 ④-1）：token 在 WebhookTriggerServer 的 /hook/<token>。
                case webhook
            }
            var kind: Kind
            /// folder = 目录绝对路径；deeplink = 触发名。
            var value: String
            /// 去抖秒数（folder 用；默认 5，钳 0–60）。
            var debounceSeconds: Int? = nil
            /// 最小触发间隔（秒；默认 60，钳 0–86400）。
            var minIntervalSeconds: Int? = nil
            /// 订阅关键词（v0.9.21 ④-2）：feed 触发时先按标题 / 摘要过滤，空 = 不过滤。
            /// 旧文件缺键 = nil（synthicized Optional 解码）。
            var keywords: [String]? = nil
            /// 关键词模式：any（默认）/ all。
            var keywordMode: String? = nil
            /// webhook 任务的本机 token（32 hex；旧任务缺键 = nil）。
            var token: String? = nil
            /// webhook HMAC 签名密钥（v0.9.27 ④-1）：32...128 hex；nil/空 = 不验签。
            /// 旧任务缺键安全（Optional 解码）。
            var signingSecret: String? = nil
            /// v0.9.28 ④-1：要求时间戳防重放（X-Desire-Timestamp + 签名含 ts；默认关兼容旧任务）。
            var requireTimestamp: Bool? = nil
            /// v0.9.28 ④-1：轮换宽限期内的旧密钥与到期时刻（仅未过期时接受）。
            var previousSigningSecret: String? = nil
            var previousSecretExpiresAt: Date? = nil
            /// 订阅排除词（v0.9.26 ④-1）：任一命中标题/摘要即丢弃；旧任务缺键 = nil。
            var excludeKeywords: [String]? = nil
            /// 触发条件（v0.9.26 ④-1）：feed/webhook 的 AND 条件列表；旧任务缺键 = nil。
            var conditions: [TaskTriggerCondition]? = nil
            /// 最近一次跳过原因（不触发时记录，桥可见；成功触发后清空）。
            var lastSkipReason: String? = nil
        }

        var recurrenceText: String {
            switch recurrence {
            case .everyMinutes(let minutes):
                return String(localized: "every \(minutes) min")
            case .daily(let hour, let minute):
                return String(format: String(localized: "daily at %02d:%02d"), hour, minute)
            case .weekly(let weekday, let hour, let minute):
                let symbols = Calendar.current.weekdaySymbols
                let day = symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "\(weekday)"
                return String(format: String(localized: "weekly on %@ at %02d:%02d"), day, hour, minute)
            case .monthly(let day, let hour, let minute):
                return String(format: String(localized: "monthly on day %02d at %02d:%02d"),
                              min(28, max(1, day)), hour, minute)
            case .once(let at):
                return String(format: String(localized: "once at %@"),
                              DateFormatter.localizedString(from: at, dateStyle: .medium,
                                                            timeStyle: .short))
            }
        }
    }

    @Published private(set) var tasks: [ScheduledTask] = []

    /// Set by `AgentSessionStore.init` — the newest live session receives
    /// firing prompts (a second window takes over delivery naturally).
    weak var deliveryTarget: AgentSessionStore?

    // MARK: - Multi-window session registry

    /// Every live agent session (one per main window), addressable by id so
    /// external drivers can route prompts to a SPECIFIC window instead of
    /// the newest one. Weak — entries prune themselves when windows close.
    struct RegisteredSession: Identifiable {
        let id: UUID
        weak var store: AgentSessionStore?
        let registeredAt: Date
        let index: Int
        /// 所属 NSWindow 的 title（注册时快照；仅展示用）。
        var windowTitle: String?

        var displayLabel: String {
            if let windowTitle, !windowTitle.isEmpty { return windowTitle }
            return "Window \(index + 1)"
        }
    }

    private final class WeakBox {
        weak var store: AgentSessionStore?
        init(_ store: AgentSessionStore) { self.store = store }
    }

    private var registered: [(id: UUID, box: WeakBox, at: Date, title: String?)] = []
    private var tabLeases: [UUID: Int] = [:]

    func acquireTabLease(_ tabID: UUID) {
        tabLeases[tabID, default: 0] += 1
    }

    func releaseTabLease(_ tabID: UUID) {
        guard let count = tabLeases[tabID] else { return }
        if count <= 1 { tabLeases.removeValue(forKey: tabID) }
        else { tabLeases[tabID] = count - 1 }
    }

    func isTabLeased(_ tabID: UUID) -> Bool {
        (tabLeases[tabID] ?? 0) > 0
    }

    @discardableResult
    func registerSession(_ store: AgentSessionStore, windowTitle: String? = nil) -> UUID {
        let id = UUID()
        registered.append((id, WeakBox(store), Date(), windowTitle))
        return id
    }

    /// 刷新某会话的窗口标题（窗口标题随活动标签变化——onAppear/换窗时刷）。
    func updateWindowTitle(_ store: AgentSessionStore, title: String?) {
        guard let idx = registered.firstIndex(where: { $0.box.store === store }) else { return }
        registered[idx] = (registered[idx].id, registered[idx].box, registered[idx].at, title)
    }

    /// 打断的**跨面板兜底**：每个窗口/浮窗各持一个会话 store（多 store 结构），
    /// 可见面板的打断只 cancel 自己——若流跑在另一个 store 上（比如另一个
    /// 窗口正在输出的回合），那个按钮就是空操作（用户实测"开关窗口后打断
    /// 无效、只能强退"）。此方法停掉除指定外的所有还在跑的会话。
    func cancelStreamingSessions(except keep: AgentSessionStore?) {
        for entry in liveSessions() {
            guard let store = entry.store, store !== keep, store.isProcessing else { continue }
            store.cancel()
        }
    }

    /// 窗口关闭：若它正是投递目标，**转交**给仍在世的最近注册会话；一个都
    /// 没有就清空（桥/工具据此报"无活会话"，而不是继续打到死窗口上——
    /// 实测：关掉窗口后 deliveryTarget 仍指向它，后续回合的工具全跑在
    /// 一个不可见的死窗口上，点击/导航全部静默失效）。
    func sessionDidClose(_ store: AgentSessionStore) {
        guard deliveryTarget === store else { return }
        let others = liveSessions().compactMap(\.store).filter { $0 !== store }
        deliveryTarget = others.last
        Log.agent.info("delivery target reassigned after window close: \(self.deliveryTarget == nil ? "none" : "next live", privacy: .public)")
    }

    func session(withID id: UUID) -> AgentSessionStore? {
        liveSessions().first(where: { $0.id == id })?.store
    }

    func liveSessions() -> [RegisteredSession] {
        registered.removeAll { $0.box.store == nil }
        return registered.enumerated().map { index, entry in
            RegisteredSession(id: entry.id, store: entry.box.store,
                              registeredAt: entry.at, index: index,
                              windowTitle: entry.title)
        }
    }

    /// 某会话所属 TabManager 的快照（跨窗工具的目标解析用）。
    func tabManager(for sessionID: UUID) -> TabManager? {
        session(withID: sessionID)?.boundTabManager
    }

    private static let storageKey = "agent-scheduled-tasks"
    private static let log = Log.agent
    private var clock: Timer?
    private var configCaptureSuppressed = false

    private init() {
        tasks = DiskStore.load([ScheduledTask].self, key: Self.storageKey) ?? []
        loadRuns()
        startClock()
    }

    // MARK: - 事件触发（v0.9.19 ④-1）

    /// 事件触发投递：与定时任务同一条 deliver 链，提示词前注明来源；
    /// context（v0.9.20 ④-1，订阅源新文章）作为**不可信上下文**附在来源行后，
    /// 并在投递目标会话登记污点（后续敏感动作会带来源确认）。
    @discardableResult
    func triggerEvent(taskID: UUID, reason: String, context: String? = nil) -> UUID? {
        guard let task = tasks.first(where: { $0.id == taskID }), task.isEnabled else { return nil }
        let runID = UUID()
        var note = String(localized: "Event trigger: \(reason)")
        if let context, !context.isEmpty {
            note += "\n\n" + context
            deliveryTarget?.registerTriggerTaint(tool: reason)
        }
        note += "\n\n"
        deliver(task: task, runID: runID, promptOverride: note + task.prompt,
                catchUp: false, scheduledFor: Date())
        return runID
    }

    /// 记录触发时间（节流用；不影响定时补跑的 lastFiredAt）。
    func noteTriggered(taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].lastTriggeredAt = Date()
        tasks[index].trigger?.lastSkipReason = nil
        save()
    }

    /// 触发条件/过滤未命中时记下原因（桥可见，不写日志正文）。
    func noteSkipReason(taskID: UUID, reason: String) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let clean = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard tasks[index].trigger?.lastSkipReason != clean else { return }
        tasks[index].trigger?.lastSkipReason = clean.isEmpty ? nil : clean
        save()
    }

    func setTrigger(_ trigger: ScheduledTask.TaskTrigger?, for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].trigger = trigger
        save()
        TaskTriggerCenter.shared.reload()
    }

    /// 备份用（v0.8.96 件 6）：整表替换（运行记录不动）。
    /// v0.9.43 W-15：批处理期间抑制逐条配置捕获，只捕获最终态一次。
    func restoreTasks(_ new: [ScheduledTask]) {
        tasks = new
        let outer = configCaptureSuppressed
        configCaptureSuppressed = true
        save()
        configCaptureSuppressed = outer
        if !outer { TaskConfigHistoryStore.shared.capture(tasks: tasks) }
    }

    /// v0.9.43 W-15：恢复单任务配置（保留 id/createdAt/运行态与当前 webhook 密钥），
    /// 写盘但不重复自动捕获（由 Service 记录 before-restore / restore 版本）。
    @discardableResult
    func applyConfigSnapshot(_ snapshot: TaskConfigHistoryCore.Snapshot,
                             now: Date = Date()) -> Bool {
        guard let index = tasks.firstIndex(where: { $0.id == snapshot.taskID }) else {
            return false
        }
        let before = tasks
        tasks[index] = TaskConfigHistoryCore.apply(snapshot, to: tasks[index], now: now)
        guard (try? JSONEncoder().encode(tasks)) != nil else {
            tasks = before
            return false
        }
        let outer = configCaptureSuppressed
        configCaptureSuppressed = true
        save()
        configCaptureSuppressed = outer
        return true
    }

    /// v0.9.43 W-15：恢复失败回滚任务数组（内存 + 写盘，不捕获历史）。
    func restoreTasksForConfigHistoryRollback(_ previous: [ScheduledTask]) {
        tasks = previous
        let outer = configCaptureSuppressed
        configCaptureSuppressed = true
        save()
        configCaptureSuppressed = outer
    }

    private func save() {
        DiskStore.save(tasks, key: Self.storageKey)
        guard !configCaptureSuppressed else { return }
        TaskConfigHistoryStore.shared.capture(tasks: tasks)
    }

    private func startClock() {
        clock?.invalidate()
        clock = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.evaluate() }
        }
    }

    // MARK: - Management

    @discardableResult
    func add(name: String, prompt: String, recurrence: ScheduledTask.Recurrence,
             targetSessionID: UUID? = nil,
             lastFiredAt: Date? = nil,
             retryLimit: Int? = nil,
             trigger: ScheduledTask.TaskTrigger? = nil) -> ScheduledTask? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedPrompt.isEmpty else { return nil }
        let context = OffscreenProfileContext.current()
        let task = ScheduledTask(
            id: UUID(),
            name: trimmedName,
            prompt: trimmedPrompt,
            recurrence: recurrence,
            isEnabled: true,
            createdAt: Date(),
            lastFiredAt: lastFiredAt ?? Date(),
            lastResult: nil,
            targetSessionID: targetSessionID,
            retryLimit: retryLimit.map { TaskRetryPolicy.resolvedLimit(taskValue: $0, global: 0) },
            profileID: context.profileID,
            containerID: context.containerID
        )
        tasks.append(task)
        save()
        if let trigger { setTrigger(trigger, for: task.id) }
        return task
    }

    // MARK: - In-place task editing (v0.9.52 W-24)

    enum UpdateFailure: Error, Equatable, Sendable {
        case taskNotFound
        case builtinReadOnly
        case invalidName
        case invalidPrompt
        case invalidRecurrence
        case nameConflict
        case graphInvalid(String)
        case invalidInput

        var code: String {
            switch self {
            case .taskNotFound: return "task-not-found"
            case .builtinReadOnly: return "builtin-read-only"
            case .invalidName: return "invalid-name"
            case .invalidPrompt: return "invalid-prompt"
            case .invalidRecurrence: return "invalid-recurrence"
            case .nameConflict: return "name-conflict"
            case .graphInvalid: return "graph-invalid"
            case .invalidInput: return "invalid-input"
            }
        }

        var message: String {
            switch self {
            case .taskNotFound: return String(localized: "That task no longer exists.")
            case .builtinReadOnly: return String(localized: "Built-in tasks can't be edited here.")
            case .invalidName: return String(localized: "Enter a task name.")
            case .invalidPrompt: return String(localized: "Enter a prompt.")
            case .invalidRecurrence: return String(localized: "The schedule is invalid.")
            case .nameConflict: return String(localized: "Another task already uses that name.")
            case .graphInvalid(let detail): return detail
            case .invalidInput: return String(localized: "The task input is invalid.")
            }
        }
    }

    /// 可编辑字段（nil = 不修改；双可选用于「清空」）。
    struct TaskEdit {
        var name: String? = nil
        var prompt: String? = nil
        var recurrence: ScheduledTask.Recurrence? = nil
        var isEnabled: Bool? = nil
        var timeZone: String?? = nil
        var chainTo: String?? = nil
        var dependsOn: [String]?? = nil
        var trigger: ScheduledTask.TaskTrigger?? = nil
        var contextPackIDs: [UUID]?? = nil
        var deferInQuietHours: Bool?? = nil
        var retryLimit: Int?? = nil
        var dailyTokenBudget: Int?? = nil

        init() {}
    }

    /// 原地更新任务（v0.9.52 W-24）：白名单写可编辑字段；保留 id/createdAt/运行态/
    /// profileID/containerID/builtin/jobTemplate/webhook 密钥（同 kind 时）；改名同步
    /// 重写其它任务的 chainTo/dependsOn 引用并用 `TaskDAGCore` 校验；一次 save()
    /// （自动配置历史记录一次 change）。失败零写。
    @discardableResult
    func update(id: UUID, edit: TaskEdit, now: Date = Date()) -> Result<ScheduledTask, UpdateFailure> {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else {
            return .failure(.taskNotFound)
        }
        var candidate = tasks[idx]
        if candidate.builtin != nil { return .failure(.builtinReadOnly) }
        let oldName = candidate.name

        // 1) Name / prompt
        var newName = oldName
        if let rawName = edit.name {
            guard let clean = TaskEditCore.validName(rawName) else { return .failure(.invalidName) }
            newName = clean
        }
        if let rawPrompt = edit.prompt {
            let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .failure(.invalidPrompt) }
            candidate.prompt = trimmed
        }
        // 2) Recurrence
        if let recurrence = edit.recurrence {
            guard Self.validateRecurrence(recurrence, now: now) == nil else {
                return .failure(.invalidRecurrence)
            }
            candidate.recurrence = recurrence
        }
        // 3) Enabled / quiet / budget / retry / packs
        if let enabled = edit.isEnabled { candidate.isEnabled = enabled }
        if let quiet = edit.deferInQuietHours { candidate.deferInQuietHours = quiet }
        if let budget = edit.dailyTokenBudget {
            let normalized = (budget ?? nil).map { max(0, $0) }
            candidate.dailyTokenBudget = (normalized == 0) ? nil : normalized
            candidate.lastBudgetNoticeDay = nil
        }
        if let limit = edit.retryLimit {
            candidate.retryLimit = (limit ?? nil).map {
                TaskRetryPolicy.resolvedLimit(taskValue: $0, global: 0)
            }
        }
        if let packs = edit.contextPackIDs {
            let value = packs ?? nil
            candidate.contextPackIDs = (value?.isEmpty ?? true) ? nil : value
        }
        // 4) Time zone（空 = 本机 nil）
        if let tz = edit.timeZone {
            let raw = (tz ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            candidate.timeZone = raw.isEmpty ? nil : raw
        }
        candidate.name = newName

        // 5) Build mutable task array: rewrite references on rename first.
        var updatedTasks = tasks
        if newName != oldName {
            let nodes = tasks.map { task in
                TaskEditCore.Node(id: task.id, name: task.name,
                                  dependsOn: task.dependsOn ?? [],
                                  chainTo: task.chainTo,
                                  builtin: task.builtin,
                                  isWebhook: task.trigger?.kind == .webhook)
            }
            switch TaskEditCore.rewriteReferencesForRename(
                taskID: id, oldName: oldName, newName: newName, nodes: nodes) {
            case .success(let rewrite):
                for other in updatedTasks.indices where updatedTasks[other].id != id {
                    if let rewrittenChain = rewrite.chainToByID[updatedTasks[other].id] ?? nil {
                        updatedTasks[other].chainTo = rewrittenChain
                    }
                    if let rewrittenDeps = rewrite.dependsOnByID[updatedTasks[other].id] ?? nil {
                        updatedTasks[other].dependsOn = rewrittenDeps.isEmpty ? nil : rewrittenDeps
                        updatedTasks[other].pendingSince = nil
                    }
                }
                if let selfChain = candidate.chainTo, selfChain == oldName {
                    candidate.chainTo = newName
                }
                if let selfDeps = candidate.dependsOn {
                    candidate.dependsOn = selfDeps.map { $0 == oldName ? newName : $0 }
                }
            case .failure(let failure):
                switch failure {
                case .invalidName: return .failure(.invalidName)
                case .nameConflict: return .failure(.nameConflict)
                case .graphInvalid(let detail): return .failure(.graphInvalid(detail))
                default: return .failure(.invalidInput)
                }
            }
        }
        // Explicit chain / dependency edits (validated against the post-rename graph).
        if let chain = edit.chainTo {
            let trimmed = (chain ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmed, !trimmed.isEmpty {
                if trimmed == newName { return .failure(.graphInvalid("a task cannot chain to itself")) }
                guard updatedTasks.contains(where: { $0.id != id && $0.name == trimmed }) else {
                    return .failure(.graphInvalid("no task named \(trimmed)"))
                }
                candidate.chainTo = trimmed
            } else {
                candidate.chainTo = nil
            }
        }
        if let deps = edit.dependsOn {
            let trimmed = (deps ?? nil ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            candidate.dependsOn = trimmed.isEmpty ? nil : trimmed
            candidate.pendingSince = nil
        }
        // Validate the final graph (self candidate plugged into updatedTasks copy).
        if edit.chainTo != nil || edit.dependsOn != nil || newName != oldName {
            let selfIndex = updatedTasks.firstIndex(where: { $0.id == id }) ?? 0
            updatedTasks[selfIndex] = candidate
            let dagNodes = updatedTasks.map { task in
                TaskDAGCore.Node(name: task.name, dependsOn: task.dependsOn ?? [], chainTo: task.chainTo)
            }
            if let deps = candidate.dependsOn, !deps.isEmpty,
               let error = TaskDAGCore.validationError(task: newName, dependencies: deps, nodes: dagNodes) {
                return .failure(.graphInvalid(error))
            }
            if let chain = candidate.chainTo, !chain.isEmpty {
                if chain == newName { return .failure(.graphInvalid("a task cannot chain to itself")) }
                guard updatedTasks.contains(where: { $0.id != id && $0.name == chain }) else {
                    return .failure(.graphInvalid("no task named \(chain)"))
                }
            }
            if TaskDAGCore.hasCycle(nodes: dagNodes) {
                return .failure(.graphInvalid("dependencies would form a loop"))
            }
        }
        // 6) Trigger: same-kind webhook keeps token/signing secret/timestamp/rotation grace;
        // kind switch clears old signing material and generates a token when needed.
        var triggerChanged = false
        if let incoming = edit.trigger {
            triggerChanged = true
            let newTrigger = incoming ?? nil
            let existingKind = candidate.trigger?.kind.rawValue
            if let newTrigger {
                var merged = newTrigger
                if merged.kind == .webhook {
                    if existingKind == "webhook" {
                        if let token = candidate.trigger?.token, !token.isEmpty { merged.token = token }
                        if let secret = candidate.trigger?.signingSecret, !secret.isEmpty {
                            merged.signingSecret = secret
                            if merged.requireTimestamp == nil {
                                merged.requireTimestamp = candidate.trigger?.requireTimestamp
                            }
                            merged.previousSigningSecret = candidate.trigger?.previousSigningSecret
                            merged.previousSecretExpiresAt = candidate.trigger?.previousSecretExpiresAt
                        }
                    } else {
                        merged.previousSigningSecret = nil
                        merged.previousSecretExpiresAt = nil
                    }
                    if merged.token == nil || merged.token?.isEmpty == true {
                        merged.token = WebhookTriggerCore.newToken()
                    }
                }
                candidate.trigger = merged
            } else {
                candidate.trigger = nil
            }
        }
        // 7) Commit atomically.
        updatedTasks[idx] = candidate
        let before = tasks
        tasks = updatedTasks
        guard (try? JSONEncoder().encode(tasks)) != nil else {
            tasks = before
            return .failure(.invalidInput)
        }
        save()
        if triggerChanged { TaskTriggerCenter.shared.reload() }
        return .success(candidate)
    }

    private static func validateRecurrence(_ recurrence: ScheduledTask.Recurrence,
                                           now: Date) -> String? {
        switch recurrence {
        case .everyMinutes(let m):
            return m >= 1 ? nil : "everyMinutes >= 1"
        case .daily(let h, let m):
            return (0...23).contains(h) && (0...59).contains(m) ? nil : "daily invalid"
        case .weekly(let w, let h, let m):
            return (1...7).contains(w) && (0...23).contains(h) && (0...59).contains(m) ? nil : "weekly invalid"
        case .monthly(let d, let h, let m):
            return (1...28).contains(d) && (0...23).contains(h) && (0...59).contains(m) ? nil : "monthly invalid"
        case .once(let at):
            return at.timeIntervalSince(now) > -60 ? nil : "once in the past"
        }
    }

    /// 定时命令模板（v0.8.40）：到点启动模板对应的后台命令，结果进 Job 账本。
    func addTemplate(name: String, templateName: String,
                     recurrence: ScheduledTask.Recurrence) -> ScheduledTask? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              JobTemplateStore.shared.template(named: templateName) != nil else {
            return nil
        }
        let task = ScheduledTask(
            id: UUID(), name: trimmed, prompt: "Run template: \(templateName)",
            recurrence: recurrence, isEnabled: true, createdAt: Date(),
            lastFiredAt: Date(), lastResult: nil,
            targetSessionID: nil, jobTemplate: templateName,
            profileID: OffscreenProfileContext.current().profileID,
            containerID: OffscreenProfileContext.current().containerID)
        tasks.append(task)
        save()
        return task
    }

    /// 任务配置 JSON 导出/导入（v0.8.20 替人干活 18；v0.9.53 W-25 补全为
    /// `desire-tasks/2`：含 timeZone/trigger(deeplink)/contextPacks/retryLimit/builtin/
    /// jobTemplate/isEnabled；秘密与路径型触发只标 redacted；兼容旧 v1）。
    func exportJSON() -> String {
        let contextPacks = ContextPackStore.shared.packs
        let rows: [TaskPortableCore.TaskRow] = tasks.map { task in
            let recurrence = Self.portableRecurrence(task.recurrence)
            var redacted: [String] = []
            var trigger: TaskPortableCore.TriggerRow? = nil
            if let raw = task.trigger {
                let sanitized = TaskPortableCore.sanitizeTrigger(
                    kind: raw.kind.rawValue, value: raw.value,
                    debounceSeconds: raw.debounceSeconds,
                    minIntervalSeconds: raw.minIntervalSeconds,
                    keywords: raw.keywords, keywordMode: raw.keywordMode,
                    excludeKeywords: raw.excludeKeywords,
                    requireTimestamp: raw.requireTimestamp)
                trigger = sanitized.trigger
                if let label = sanitized.redacted { redacted.append(label) }
            }
            var packNames: [String]? = nil
            if let ids = task.contextPackIDs, !ids.isEmpty {
                var names: [String] = []
                for id in ids {
                    if let pack = contextPacks.first(where: { $0.id == id }) {
                        names.append(pack.name)
                    } else {
                        redacted.append("contextPack:\(id.uuidString.prefix(8))")
                    }
                }
                packNames = TaskPortableCore.normalizeContextPacks(names)
                if packNames?.isEmpty == true { packNames = nil }
            }
            return TaskPortableCore.TaskRow(
                name: task.name, prompt: task.prompt, isEnabled: task.isEnabled,
                builtin: task.builtin, jobTemplate: task.jobTemplate,
                retryLimit: task.retryLimit, dailyTokenBudget: task.dailyTokenBudget,
                timeZone: task.timeZone, deferInQuietHours: task.deferInQuietHours,
                chainTo: task.chainTo, dependsOn: task.dependsOn,
                contextPacks: packNames, trigger: trigger,
                recurrence: recurrence, redacted: redacted)
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.9.53"
        let pack = TaskPortableCore.Pack(exportedAt: Date(), appVersion: version, tasks: rows)
        guard let data = TaskPortableCore.encode(pack) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func portableRecurrence(_ recurrence: ScheduledTask.Recurrence) -> TaskPortableCore.RecurrenceRow {
        switch recurrence {
        case .everyMinutes(let m):
            return .init(kind: "everyMinutes", minutes: m)
        case .daily(let h, let m):
            return .init(kind: "daily", hour: h, minute: m)
        case .weekly(let wd, let h, let m):
            return .init(kind: "weekly", hour: h, minute: m, weekday: wd)
        case .monthly(let d, let h, let m):
            return .init(kind: "monthly", hour: h, minute: m, day: d)
        case .once(let at):
            return .init(kind: "once", at: TaskPortableCore.isoString(at))
        }
    }

    private static func schedulerRecurrence(_ row: TaskPortableCore.RecurrenceRow) -> ScheduledTask.Recurrence? {
        switch row.kind {
        case "everyMinutes":
            guard let m = row.minutes, m >= 1, m <= 10_080 else { return nil }
            return .everyMinutes(m)
        case "daily":
            guard let h = row.hour, let m = row.minute, (0...23).contains(h), (0...59).contains(m) else { return nil }
            return .daily(hour: h, minute: m)
        case "weekly":
            guard let wd = row.weekday, let h = row.hour, let m = row.minute,
                  (1...7).contains(wd), (0...23).contains(h), (0...59).contains(m) else { return nil }
            return .weekly(weekday: wd, hour: h, minute: m)
        case "monthly":
            guard let d = row.day, let h = row.hour, let m = row.minute,
                  (1...28).contains(d), (0...23).contains(h), (0...59).contains(m) else { return nil }
            return .monthly(day: d, hour: h, minute: m)
        case "once":
            guard let raw = row.at, let date = TaskPortableCore.parseISO(raw) else { return nil }
            return .once(at: date)
        default:
            return nil
        }
    }

    struct PortableImportReceipt: Equatable, Sendable {
        struct SkippedRow: Equatable, Sendable {
            var name: String
            var reason: String
        }
        var added: Int
        var skipped: [SkippedRow]
        var warnings: [String]
    }

    /// 导入 v0.9.53 W-25：`desire-tasks/2` 或 legacy v1；按名冲突/非法行跳过；
    /// 批量构造后一次 `restoreTasks`（一次配置历史捕获），有 deeplink 触发则 reload。
    func importPortable(_ text: String) -> Result<PortableImportReceipt, TaskPortableCore.Failure> {
        guard let data = text.data(using: .utf8) else { return .failure(.invalidInput) }
        let decoded: TaskPortableCore.Decoded
        switch TaskPortableCore.decode(data) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): decoded = value
        }
        let now = Date()
        var warnings: [String] = decoded.warnings
        var skipped: [PortableImportReceipt.SkippedRow] = []
        var drafts: [ScheduledTask] = []
        var batchNames = Set(tasks.map { $0.name.lowercased() })
        var hasTrigger = false
        let packs = ContextPackStore.shared.packs
        for row in decoded.rows {
            let trimmedName = row.row.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let reason = TaskPortableCore.rowSkipReason(row.row, now: now) {
                skipped.append(.init(name: trimmedName.isEmpty ? "(unnamed)" : trimmedName, reason: reason))
                continue
            }
            let key = trimmedName.lowercased()
            if batchNames.contains(key) {
                skipped.append(.init(name: trimmedName, reason: "name-conflict"))
                continue
            }
            guard let rec = Self.schedulerRecurrence(row.row.recurrence) else {
                skipped.append(.init(name: trimmedName, reason: "invalid-recurrence"))
                continue
            }
            var timeZone: String? = nil
            if let raw = row.row.timeZone?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                if TimeZone(identifier: raw) != nil {
                    timeZone = raw
                } else {
                    warnings.append("invalid-timezone:\(trimmedName)")
                }
            }
            var packsIDs: [UUID]? = nil
            if let names = row.row.contextPacks, !names.isEmpty {
                var ids: [UUID] = []
                for name in names {
                    if let hit = packs.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                        ids.append(hit.id)
                    } else {
                        warnings.append("dropped-context-pack:\(name)")
                    }
                }
                packsIDs = ids.isEmpty ? nil : ids
            }
            if let template = row.row.jobTemplate, !template.isEmpty,
               JobTemplateStore.shared.template(named: template) == nil {
                warnings.append("unknown-job-template:\(trimmedName)")
            }
            var trigger: ScheduledTask.TaskTrigger? = nil
            if let t = row.row.trigger, t.kind == "deeplink", !t.value.isEmpty {
                trigger = ScheduledTask.TaskTrigger(
                    kind: .deeplink, value: t.value,
                    debounceSeconds: t.debounceSeconds,
                    minIntervalSeconds: t.minIntervalSeconds,
                    keywords: t.keywords, keywordMode: t.keywordMode,
                    requireTimestamp: t.requireTimestamp,
                    excludeKeywords: t.excludeKeywords)
                hasTrigger = true
            }
            var budget = row.row.dailyTokenBudget
            if let b = budget, b <= 0 { budget = nil }
            var retries = row.row.retryLimit
            if let r = retries, r < 0 { retries = nil }
            let task = ScheduledTask(
                id: UUID(), name: trimmedName, prompt: row.row.prompt,
                builtin: row.row.builtin, recurrence: rec,
                isEnabled: row.row.isEnabled, createdAt: now,
                lastFiredAt: now, chainTo: nil,
                deferInQuietHours: row.row.deferInQuietHours, lastResult: nil,
                jobTemplate: row.row.jobTemplate, retryLimit: retries,
                dailyTokenBudget: budget,
                contextPackIDs: packsIDs, trigger: trigger,
                timeZone: timeZone, dependsOn: nil)
            drafts.append(task)
            batchNames.insert(key)
        }
        if drafts.isEmpty {
            return .success(PortableImportReceipt(added: 0, skipped: skipped, warnings: warnings))
        }
        // Resolve references against final set (existing + drafts); drop dangling with warnings.
        let existingNames = Set(tasks.map(\.name))
        let draftNames = Set(drafts.map(\.name))
        let allNames = existingNames.union(draftNames)
        let rowByName = Dictionary(decoded.rows.map { ($0.row.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), $0.row) },
                                   uniquingKeysWith: { first, _ in first })
        for idx in drafts.indices {
            let name = drafts[idx].name
            guard let row = rowByName[name.lowercased()] else { continue }
            if let chain = row.chainTo?.trimmingCharacters(in: .whitespacesAndNewlines), !chain.isEmpty {
                if allNames.contains(chain), chain != name {
                    drafts[idx].chainTo = chain
                } else {
                    warnings.append("dropped-reference:\(name)→\(chain)")
                }
            }
            if let deps = row.dependsOn {
                var kept: [String] = []
                for dep in deps {
                    let trimmed = dep.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    if allNames.contains(trimmed), trimmed != name {
                        kept.append(trimmed)
                    } else {
                        warnings.append("dropped-reference:\(name)→\(trimmed)")
                    }
                }
                drafts[idx].dependsOn = kept.isEmpty ? nil : kept
            }
        }
        // DAG validation over the final graph (chainTo + dependsOn edges).
        var finalTasks = tasks
        finalTasks.append(contentsOf: drafts)
        let nodes = finalTasks.map { task in
            TaskDAGCore.Node(name: task.name, dependsOn: task.dependsOn ?? [], chainTo: task.chainTo)
        }
        if TaskDAGCore.hasCycle(nodes: nodes) {
            return .failure(.dagInvalid)
        }
        for draft in drafts {
            if let deps = draft.dependsOn, !deps.isEmpty,
               let error = TaskDAGCore.validationError(task: draft.name, dependencies: deps, nodes: nodes) {
                _ = error
                return .failure(.dagInvalid)
            }
        }
        let old = tasks
        restoreTasks(old + drafts)
        if hasTrigger { TaskTriggerCenter.shared.reload() }
        return .success(PortableImportReceipt(added: drafts.count, skipped: skipped, warnings: warnings))
    }

    /// 兼容旧签名（v0.9.53 内部走 `importPortable`）。
    func importJSON(_ text: String) -> (added: Int, skipped: [String]) {
        switch importPortable(text) {
        case .failure:
            return (0, [])
        case .success(let receipt):
            return (receipt.added, receipt.skipped.map(\.name))
        }
    }

    /// 夜间窗口开关（v0.8.19 替人干活 20）。
    func setQuietDeferral(named name: String, _ enabled: Bool) {
        guard let idx = tasks.firstIndex(where: { $0.name == name }) else { return }
        tasks[idx].deferInQuietHours = enabled
        save()
    }

    /// Remote 任务编辑（v0.8.19）：prompt / 节奏可改（builtin 拒改——
    /// 内置流水线的 prompt 只是展示，改了也不生效，拒掉防误解）。
    @discardableResult
    func updateFromRemote(name: String, prompt: String?,
                          minutes: Int?, hour: Int?, minute: Int?) -> String? {
        guard let idx = tasks.firstIndex(where: { $0.name == name }) else { return nil }
        guard tasks[idx].builtin == nil else { return "builtin" }
        if let prompt, !prompt.isEmpty { tasks[idx].prompt = prompt }
        if let minutes, minutes >= 5 {
            tasks[idx].recurrence = .everyMinutes(minutes)
        } else if let hour, let minute {
            tasks[idx].recurrence = .daily(hour: hour, minute: minute)
        }
        save()
        return tasks[idx].id.uuidString
    }

    func remove(_ id: UUID) {
        tasks.removeAll { $0.id == id }
        save()
    }

    /// 内置流水线任务（v0.7.24 起；v0.7.25 泛化 kind）：prompt 仅作展示，
    /// 到点走 `deliverBuiltin`。kind ∈ weeklyReport | dailyBrief | workflow:<uuid>。
    @discardableResult
    func addBuiltin(name: String, recurrence: ScheduledTask.Recurrence,
                    kind: String = "weeklyReport",
                    targetSessionID: UUID? = nil,
                    trigger: ScheduledTask.TaskTrigger? = nil) -> ScheduledTask? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              ["weeklyReport", "dailyBrief", "promotionMentionScan", "operationsLoop", "bookmarkLinkCheck"].contains(kind)
                || Self.workflowID(in: kind) != nil
                || Self.datasetID(in: kind) != nil
        else { return nil }
        let displayPrompt: String
        if kind == "dailyBrief" {
            displayPrompt = "（内置）每日简报：今日会话/用量/收件箱 → 备注 + 通知"
        } else if kind == "promotionMentionScan" {
            displayPrompt = "（内置）提及雷达：离屏扫描已配置来源，新提及进互动台账"
        } else if kind == "operationsLoop" {
            displayPrompt = "（内置）每日运营循环：确定性只读采集（提及/竞品/归因/待办），不调用模型"
        } else if let wid = Self.workflowID(in: kind) {
            let workflowName = WorkflowStore.shared.workflows
                .first(where: { $0.id == wid })?.name ?? wid.uuidString
            displayPrompt = "（内置）定时工作流：\(workflowName)"
        } else if kind == "bookmarkLinkCheck" {
            displayPrompt = "（内置）书签死链检查：全量检查 → 报告 → 异常才通知"
        } else {
            displayPrompt = "（内置）周报流水线：汇总 → 上板 → 可选备忘录"
        }
        var task = ScheduledTask(
            id: UUID(),
            name: trimmedName,
            prompt: displayPrompt,
            builtin: kind,
            recurrence: recurrence,
            isEnabled: true,
            createdAt: Date(),
            lastFiredAt: Date(),
            lastResult: nil,
            targetSessionID: targetSessionID,
            profileID: OffscreenProfileContext.current().profileID,
            containerID: OffscreenProfileContext.current().containerID
        )
        // 事件触发（v0.9.22 ③-2）：工作流也能被文件夹/订阅/深链拉起来。
        task.trigger = trigger
        tasks.append(task)
        save()
        return task
    }

    /// 工作流定时（v0.8.1）：同一条工作流只保留一个计划（再次排程 = 更新）。
    @discardableResult
    func scheduleWorkflow(_ workflow: Workflow,
                          recurrence: ScheduledTask.Recurrence,
                          trigger: ScheduledTask.TaskTrigger? = nil,
                          inputs: [String: String]? = nil,
                          timeZoneUpdate: ScheduleTimeZoneUpdate? = nil) -> ScheduledTask? {
        let normalized: [String: String]
        switch WorkflowScheduleInputCore.normalizedOverrides(workflow, overrides: inputs) {
        case .failure: return nil
        case .success(let values):
            // 仅持久化显式传入的非敏感覆盖；默认值不复制进任务文件。
            normalized = values.filter { key, _ in (inputs?[key] ?? "").isEmpty == false }
        }
        var normalizedZone: String? = nil
        if let timeZoneUpdate, timeZoneUpdate.set {
            switch ScheduleTimeZoneCore.validatedTimeZone(timeZoneUpdate.value) {
            case .failure: return nil
            case .success(let zone): normalizedZone = zone
            }
        }
        // v0.9.49 W-21 / v0.9.50 W-22：已有计划原地更新，保 task id/trigger/上次结果/依赖；
        // 未传 trigger 不覆盖；未传 timeZoneUpdate 保留原时区。
        if let idx = tasks.firstIndex(where: { $0.builtin == "workflow:\(workflow.id.uuidString)" }) {
            tasks[idx].name = workflow.name
            tasks[idx].recurrence = recurrence
            if let trigger { tasks[idx].trigger = trigger }
            if let timeZoneUpdate, timeZoneUpdate.set { tasks[idx].timeZone = normalizedZone }
            tasks[idx].workflowInputs = normalized.isEmpty ? nil : normalized
            tasks[idx].workflowInputSignature = WorkflowScheduleInputCore.signature(for: workflow)
            save()
            return tasks[idx]
        }
        guard let task = addBuiltin(name: workflow.name, recurrence: recurrence,
                                    kind: "workflow:\(workflow.id.uuidString)",
                                    trigger: trigger) else { return nil }
        if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
            if let timeZoneUpdate, timeZoneUpdate.set { tasks[idx].timeZone = normalizedZone }
            tasks[idx].workflowInputs = normalized.isEmpty ? nil : normalized
            tasks[idx].workflowInputSignature = WorkflowScheduleInputCore.signature(for: workflow)
            save()
            return tasks[idx]
        }
        return task
    }

    func workflowSchedule(for workflowID: UUID) -> ScheduledTask? {
        tasks.first { $0.builtin == "workflow:\(workflowID.uuidString)" }
    }

    func removeWorkflowSchedule(_ workflowID: UUID) {
        let before = tasks.count
        tasks.removeAll { $0.builtin == "workflow:\(workflowID.uuidString)" }
        if tasks.count != before { save() }
    }

    /// 解析 `workflow:<uuid>` 的 id；其他 kind 返回 nil。
    static func workflowID(in kind: String) -> UUID? {
        guard kind.hasPrefix("workflow:") else { return nil }
        return UUID(uuidString: String(kind.dropFirst("workflow:".count)))
    }

    /// Removes by (case-insensitive) name — the cancelScheduledTask tool path.
    @discardableResult
    func remove(named name: String) -> Bool {
        let lowered = name.trimmingCharacters(in: .whitespaces).lowercased()
        let before = tasks.count
        tasks.removeAll { $0.name.lowercased() == lowered }
        let removed = tasks.count < before
        if removed { save() }
        return removed
    }

    func setEnabled(_ enabled: Bool, for id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].isEnabled = enabled
        // Re-arming restarts the interval from now.
        tasks[idx].lastFiredAt = Date()
        save()
    }

    /// 设置任务的投递目标窗口（多窗口联动 v1 的设置页入口）。nil = 跟随最新。
    func setTarget(_ sessionID: UUID?, for id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].targetSessionID = sessionID
        save()
    }

    /// 任务行的目标窗口显示名（设置页）。
    func targetLabel(for taskID: UUID) -> String? {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return nil }
        guard let targetID = task.targetSessionID else { return nil }
        return liveSessions().first(where: { $0.id == targetID })?.displayLabel
    }

    var activeCount: Int { tasks.filter(\.isEnabled).count }

    /// Delivers a task's prompt immediately, ignoring the recurrence clock.
    /// The automation bridge's fire endpoint — deterministic E2E for the
    /// scheduled-task pipeline without waiting out an interval.
    /// 每条任务各自的重放冷却时间（同一任务 60s 内不重复重放；不同任务互不影响）。
    private var lastReplayAt: [String: Date] = [:]

    /// 重放一条历史运行（v0.9.25 ④-1）：用该记录的 prompt/context 重新投递，
    /// 生成新 RunRecord（origin=rerun），原记录不改；任务被删/运行中/冷却中拒绝。
    func rerun(recordID: UUID) -> Result<UUID, TaskRunHistoryCore.ReplayError> {
        guard let record = runs.first(where: { $0.id == recordID }) else {
            return .failure(.taskMissing)
        }
        guard let idx = tasks.firstIndex(where: { $0.name == record.taskName }) else {
            return .failure(.taskMissing)
        }
        let task = tasks[idx]
        guard TaskRunHistoryCore.canReplayNow(lastReplayAt: lastReplayAt[task.name]) else {
            return .failure(.cooledDown)
        }
        if lockDeferredTasks[task.name] != nil || runs.contains(where: {
            $0.taskName == task.name && ($0.status == "delivered" || $0.status == "delivered (background)"
                || $0.status == "queued") && $0.finishedAt == nil
        }) {
            return .failure(.taskRunning)
        }
        guard let plan = TaskRunHistoryCore.replayPlan(
            recordPrompt: record.prompt, taskPrompt: task.prompt, context: record.context) else {
            return .failure(.noPrompt)
        }
        lastReplayAt[task.name] = Date()
        let newID = UUID()
        // 先落一条 queued 记录：锁屏/免打扰顺延时 deliver 不会立刻建记录，但重放入口
        // 已返回 runId，历史里必须马上能查到（origin/prompt/context 就位）。
        recordRun(RunRecord(
            id: newID, taskName: task.name, firedAt: Date(), finishedAt: nil,
            status: "queued", success: nil, error: nil, attempts: 1,
            prompt: plan.prompt, context: plan.context, origin: "rerun"))
        deliver(task: task, runID: newID, promptOverride: plan.prompt)
        updateRun(id: newID) {
            $0.origin = "rerun"
            $0.context = plan.context
            if $0.prompt == nil { $0.prompt = plan.prompt }
        }
        if tasks.indices.contains(idx) {
            tasks[idx].lastFiredAt = Date()
            save()
        }
        return .success(newID)
    }

    @discardableResult
    func fireNow(named name: String) -> Bool {
        guard let idx = tasks.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) else {
            return false
        }
        let task = tasks[idx]
        tasks[idx].lastFiredAt = Date()
        deliver(task: task)
        save()
        return true
    }

    // MARK: - Chain inspection / continue (v0.8.81 批 6)

    /// 从某任务往后的完整链（含自身），用于面板全链预览与桥。
    func chainPath(startingAt name: String) -> [String] {
        TaskChainGraph.path(startingAt: name, nodes: chainNodes)
    }

    func chainPredecessor(of name: String) -> String? {
        TaskChainGraph.predecessor(of: name, nodes: chainNodes)
    }

    struct ChainRunStatus {
        let path: [String]
        let failedStep: String?
        let latestAt: Date?
    }

    /// 链级状态（v0.8.82 批 2）：沿完整路径找最近一次失败/错过的步骤。
    func chainStatus(startingAt name: String) -> ChainRunStatus {
        let path = chainPath(startingAt: name)
        var failed: String?
        var latest: Date?
        for step in path {
            guard let run = runs.first(where: { $0.taskName == step }) else { continue }
            if latest == nil || run.firedAt > (latest ?? .distantPast) { latest = run.firedAt }
            if failed == nil,
               run.success == false || run.status == "failed" || run.status == "missed" {
                failed = step
            }
        }
        return ChainRunStatus(path: path, failedStep: failed, latestAt: latest)
    }

    /// 上游任务最近一次**成功**运行的最终回答；没有就 nil。
    func latestSuccessfulOutput(for taskName: String) -> String? {
        runs.first(where: {
            $0.taskName == taskName && $0.status == "success" && !($0.output ?? "").isEmpty
        })?.output
    }

    /// "从这一步继续"：用上游最近一次成功输出渲染本步提示词/模板参数后立即投递。
    /// 不自动重放后续链——继续是显式操作，后续步骤仍按各自的成功回调推进。
    @discardableResult
    func continueChain(from name: String) -> Bool {
        guard let idx = tasks.firstIndex(where: { $0.name == name }),
              let upstream = chainPredecessor(of: name),
              let output = latestSuccessfulOutput(for: upstream) else { return false }
        let task = tasks[idx]
        let rendered = TaskChainTemplate.render(prompt: task.prompt,
                                                previousTask: upstream,
                                                previousOutput: output)
        tasks[idx].lastFiredAt = Date()
        deliver(task: task, promptOverride: rendered,
                chainPreviousTask: upstream, chainPreviousOutput: output)
        save()
        return true
    }

    /// 任务级重试覆盖；传 nil = 跟随全局。
    func setRetryLimit(_ limit: Int?, for id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].retryLimit = limit.map { TaskRetryPolicy.resolvedLimit(taskValue: $0, global: 0) }
        save()
    }

    /// 每日 token 预算（v0.9.1 件 2）：nil/0 = 不限；设置即清零当天的提示去重键。
    func setDailyTokenBudget(_ budget: Int?, for id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        let normalized = budget.map { max(0, $0) }
        tasks[idx].dailyTokenBudget = (normalized == 0) ? nil : normalized
        tasks[idx].lastBudgetNoticeDay = nil
        save()
    }

    private var chainNodes: [TaskChainGraph.Node] {
        tasks.map { .init(name: $0.name, chainTo: $0.chainTo) }
    }

    // MARK: - Run history (无人值守作业)

    /// One firing of a task: delivery outcome, turn result, retries.
    /// Persisted (newest 100) — the unattended-jobs audit trail.
    struct RunRecord: Codable, Identifiable {
        let id: UUID
        var taskName: String
        var firedAt: Date
        var finishedAt: Date?
        var status: String // delivered | queued | missed | success | failed
        var success: Bool?
        var error: String?
        var attempts: Int = 1
        /// 实际投递用的提示词（链渲染后；重试沿用它，不会退回未渲染占位符）。
        var prompt: String? = nil
        /// 本回合最终回答（链交接与任务卡回看；v0.8.80 批 5）。
        var output: String? = nil
        /// 这次触发是对已错过应跑时刻的补偿（v0.8.81 批 3；面板/轨迹可辨）。
        /// **Optional**：旧 run 文件没有这个键，非可选 Bool 会让整份历史解码失败。
        var catchUp: Bool? = nil
        /// 触发对应的应跑时刻（补跑时与 firedAt 会差一段）。
        var scheduledFor: Date? = nil
        /// 本次运行实际消耗（v0.9.1 件 2）：Optional = 旧 run 文件解码安全。
        /// 定时任务的用量账本/日预算与任务卡展示都读这三个字段。
        var promptTokens: Int? = nil
        var completionTokens: Int? = nil
        var model: String? = nil
        /// 触发上下文（v0.9.25 ④-1）：事件/webhook/外部上下文快照，重放时原样带上。
        var context: String? = nil
        /// 来源标记（v0.9.25 ④-1）：schedule | event | rerun | manual ...；旧记录缺键为 nil。
        var origin: String? = nil
        /// 运行 Trace 关联（v0.9.33 W-03）：同一次触发共享；旧记录缺键 nil。
        var traceID: UUID? = nil
    }

    @Published private(set) var runs: [RunRecord] = []

    /// 审计聚合（v0.8.10）：折成轻量行进 TaskRunAudit 纯核。
    func audit(days: Int = 30) -> [TaskRunAudit.Audit] {
        TaskRunAudit.derive(rows: runs.map {
            .init(taskName: $0.taskName, firedAt: $0.firedAt, finishedAt: $0.finishedAt,
                  failed: $0.success == false || $0.status == "failed" || $0.status == "missed",
                  error: $0.error)
        }, days: days)
    }

    /// 用量账本的轻量输入（v0.9.1 件 2）：面板/桥/预算共用同一折算。
    var spendRows: [TaskSpend.Row] {
        runs.map {
            TaskSpend.Row(taskName: $0.taskName, firedAt: $0.firedAt,
                          promptTokens: $0.promptTokens ?? 0,
                          completionTokens: $0.completionTokens ?? 0,
                          model: $0.model)
        }
    }

    func spend(for taskName: String, days: Int = 30, now: Date = Date()) -> TaskSpend.Totals {
        TaskSpend.totals(rows: spendRows, taskName: taskName,
                         since: now.addingTimeInterval(-Double(days) * 86_400))
    }

    func spendToday(for taskName: String, now: Date = Date()) -> TaskSpend.Totals {
        TaskSpend.totals(rows: spendRows, taskName: taskName,
                         since: Calendar.current.startOfDay(for: now))
    }

    /// 下一次运行的 token/美元预报（v0.9.10 ④-1）：最近成功/交付运行的中位数。
    func forecast(for taskName: String, prices: [String: ModelPrice],
                  budget: Int?, now: Date = Date()) -> TaskCostForecastCore.Forecast? {
        let samples = runs.compactMap { run -> TaskCostForecastCore.Sample? in
            guard run.taskName == taskName,
                  run.success == true || run.status == "delivered" || run.status == "success",
                  let prompt = run.promptTokens,
                  let completion = run.completionTokens,
                  prompt + completion > 0 else { return nil }
            return TaskCostForecastCore.Sample(
                promptTokens: prompt, completionTokens: completion,
                model: run.model, firedAt: run.firedAt)
        }
        return TaskCostForecastCore.forecast(
            samples: samples,
            todayTokens: spendToday(for: taskName, now: now).totalTokens,
            budget: budget, prices: prices)
    }

    private static let runsKey = "agent-task-runs"
    private static let maxRuns = 100

    private func recordRun(_ record: RunRecord) {
        var record = record
        if record.traceID == nil { record.traceID = record.id }
        runs.insert(record, at: 0)
        if runs.count > Self.maxRuns {
            runs = Array(runs.prefix(Self.maxRuns))
        }
        saveRuns()
    }

    private func saveRuns() {
        DiskStore.save(runs, key: Self.runsKey)
    }

    /// 清理指定的运行历史记录（v0.9.40 W-12）：只移除 runs 并落盘一次，
    /// 不触碰任务定义/调度/预算/链配置；调用方须先完成策略校验与确认。
    @discardableResult
    func removeRunRecords(ids: Set<UUID>) -> Int {
        guard !ids.isEmpty else { return 0 }
        let before = runs.count
        runs.removeAll { ids.contains($0.id) }
        let removed = before - runs.count
        if removed > 0 { saveRuns() }
        return removed
    }

    /// 日预算跳过（v0.9.1 件 2）：记一条 skipped run、更新任务行，并在当天
    /// 第一次跳过时发一条 routine 通知（次日自然恢复；不重试）。
    private func skipForDailyBudget(task: ScheduledTask, runID: UUID, attempts: Int,
                                    catchUp: Bool, scheduledFor: Date?) {
        let now = Date()
        let reason = "daily token budget reached"
        if runs.contains(where: { $0.id == runID }) {
            updateRun(id: runID) {
                $0.finishedAt = now
                $0.status = "skipped"
                $0.success = nil
                $0.error = reason
            }
        } else {
            recordRun(RunRecord(
                id: runID, taskName: task.name, firedAt: now, finishedAt: now,
                status: "skipped", success: nil, error: reason,
                attempts: attempts, catchUp: catchUp, scheduledFor: scheduledFor))
        }
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].lastResult = "skipped (daily budget)"
        let day = TaskSpend.dayKey(now)
        if tasks[index].lastBudgetNoticeDay != day {
            tasks[index].lastBudgetNoticeDay = day
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Scheduled task paused"),
                body: "\(task.name): \(String(localized: "daily token budget reached — resumes tomorrow"))",
                tier: .routine)
            BridgeEventBus.shared.publish("scheduledTaskSkipped", [
                "task": task.name, "reason": reason,
            ])
        }
        save()
        Self.log.info("task '\(task.name, privacy: .public)' skipped: daily budget")
    }

    /// System notification on failed unattended runs (the user isn't
    /// watching; the failure must surface). urgent 档：免打扰时段也直推。
    private func notifyRunFailure(_ record: RunRecord) {
        // 诊断卡（v0.8.19 替人干活 11）：错误分类 + 指引一行进通知。
        let diagnosis = TaskFailureClassify.diagnosisLine(record.error)
        ProactiveNotificationStore.shared.deliverTaskFailure(
            title: String(localized: "Scheduled task failed"),
            body: "\(record.taskName): \(record.error ?? "unknown error")\n\(diagnosis)",
            taskName: record.taskName)
        BridgeEventBus.shared.publish("scheduledTaskFailed", [
            "task": record.taskName,
            "error": record.error ?? "",
            "attempts": record.attempts,
        ])
    }

    /// 完成链（v0.8.17 替人干活 14；v0.8.80 批 5 输出交接）：任务成功后投递
    /// chainTo 指向的任务（存在且启用；目标正忙/不存在则静默跳过——链是便利
    /// 语义不是契约）。链上提示词可用 `{{prev.*}}` 引用上一轮输出/产物。
    private func deliverChainedTask(after name: String, output: String) {
        guard let task = tasks.first(where: { $0.name == name }),
              let chainedName = task.chainTo,
              let chained = tasks.first(where: { $0.name == chainedName }),
              chained.isEnabled else { return }
        let rendered = TaskChainTemplate.render(prompt: chained.prompt,
                                                previousTask: name,
                                                previousOutput: output)
        Log.agent.info("task chain: '\(name, privacy: .public)' → '\(chainedName, privacy: .public)' (output \(output.count, privacy: .public) chars)")
        // 命令模板任务没有 prompt 可渲染：把链上下文交给 deliver，让模板参数
        // 也走同一套占位符（v0.8.81 批 5）。
        deliver(task: chained, promptOverride: rendered,
                chainPreviousTask: name, chainPreviousOutput: output)
    }

    /// 设置完成链（工具/桥入口；A→B 直链，深度链由 B→C 续）。
    @discardableResult
    func setChain(from name: String, to chainedName: String?) -> String {
        guard chainedName != name else { return "Error: a task cannot chain to itself" }
        guard tasks.contains(where: { $0.name == name }) else { return "Error: no task named \(name)" }
        if let chainedName {
            guard tasks.contains(where: { $0.name == chainedName }) else {
                return "Error: no task named \(chainedName)"
            }
            // 防环：沿既有链走一遍，走回自己就拒（A→B→A 会无限自动投递）。
            var visited = Set<String>()
            var cursor: String? = chainedName
            while let current = cursor, !visited.contains(current) {
                visited.insert(current)
                if current == name { return "Error: chain would form a loop through \(name)" }
                cursor = tasks.first(where: { $0.name == current })?.chainTo
            }
            // 与 dependsOn 混用时也防环（v0.9.23 ④-2）：把两套边合起来看。
            let nodes = chainNodes.map { node -> TaskDAGCore.Node in
                let deps = tasks.first(where: { $0.name == node.name })?.dependsOn ?? []
                return TaskDAGCore.Node(name: node.name, dependsOn: deps,
                                        chainTo: node.name == name ? chainedName : node.chainTo)
            }
            if TaskDAGCore.hasCycle(nodes: nodes) {
                return "Error: chain would form a loop through \(name)"
            }
        }
        guard let idx = tasks.firstIndex(where: { $0.name == name }) else { return "Error: gone" }
        tasks[idx].chainTo = chainedName
        save()
        return chainedName.map { "Chained: \(name) → \($0) (fires after a successful run)" }
            ?? "Chain removed from \(name)"
    }

    /// 设置多前驱依赖（v0.9.23 ④-2）：nil/空 = 清空回老路径。
    @discardableResult
    func setDependencies(from name: String, to dependencies: [String]?) -> String {
        guard tasks.contains(where: { $0.name == name }) else {
            return "Error: no task named \(name)"
        }
        let trimmed = (dependencies ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let idx = tasks.firstIndex(where: { $0.name == name }) else {
            return "Error: gone"
        }
        if trimmed.isEmpty {
            tasks[idx].dependsOn = nil
            tasks[idx].pendingSince = nil
            save()
            return "Dependencies cleared for \(name)"
        }
        let nodes = chainNodes.map { node -> TaskDAGCore.Node in
            let deps = tasks.first(where: { $0.name == node.name })?.dependsOn ?? []
            return TaskDAGCore.Node(name: node.name, dependsOn: deps, chainTo: node.chainTo)
        }
        if let error = TaskDAGCore.validationError(task: name, dependencies: trimmed,
                                                   nodes: nodes) {
            return "Error: \(error)"
        }
        tasks[idx].dependsOn = trimmed
        tasks[idx].pendingSince = nil
        save()
        return "Dependencies set for \(name): \(trimmed.joined(separator: ", "))"
    }

    /// E2E/调试（v0.9.23 ④-2）：追加一条运行记录（驱动 DAG 判定；不投递）。
    @discardableResult
    func seedRun(taskName: String, success: Bool?, status: String, output: String?,
                 at: Date = Date(), error: String? = nil, prompt: String? = nil,
                 context: String? = nil, origin: String? = nil) -> UUID {
        let record = RunRecord(id: UUID(), taskName: taskName, firedAt: at, finishedAt: at,
                               status: status, success: success, error: error, attempts: 1,
                               prompt: prompt, output: output, catchUp: nil, scheduledFor: nil,
                               context: context, origin: origin)
        recordRun(record)
        return record.id
    }

    /// 依赖任务名（面板/桥共用的当前视图）。
    func dependencies(of name: String) -> [String] {
        tasks.first(where: { $0.name == name })?.dependsOn ?? []
    }

    /// 锁屏期间挂起，解锁后（15s 内）重投；任务被删/禁用就放弃。
    private func deferForScreenLock(task: ScheduledTask, runID: UUID, attempts: Int,
                                    promptOverride: String?,
                                    chainPreviousTask: String? = nil,
                                    chainPreviousOutput: String? = nil,
                                    catchUp: Bool = false, scheduledFor: Date? = nil) {
        lockDeferredTasks[task.name]?.cancel()
        lockDeferredTasks[task.name] = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { return }
                guard !SessionGuard.isScreenLocked() else { continue }
                guard self.tasks.contains(where: { $0.id == task.id && $0.isEnabled }) else { return }
                self.lockDeferredTasks[task.name] = nil
                self.deliver(task: task, runID: runID, attempts: attempts,
                             promptOverride: promptOverride,
                             chainPreviousTask: chainPreviousTask,
                             chainPreviousOutput: chainPreviousOutput,
                             catchUp: catchUp, scheduledFor: scheduledFor)
                return
            }
        }
    }

    /// 当前是否在免打扰时段（读 ProactiveNotificationStore 的策略）。
    private func inQuietHours() -> Bool {
        ProactiveNotificationStore.shared.policy.isQuietTime(minutesSinceMidnight: { let c = Calendar.current.dateComponents([.hour, .minute], from: Date()); return (c.hour ?? 0) * 60 + (c.minute ?? 0) }())
    }

    /// Retry policy: N retries (user-configurable, default 1) with
    /// exponential backoff (30s, 60s, 120s). The task may be removed/disabled
    /// while waiting — then the failure stands.
    private func scheduleRetry(_ record: RunRecord) {
        let taskName = record.taskName
        let runID = record.id
        let global = {
            let raw = AppPrefs.defaults.integer(forKey: "scheduledTaskRetries")
            return (0...TaskRetryPolicy.maxRetries).contains(raw) ? raw : TaskRetryPolicy.defaultRetries
        }()
        let taskValue = tasks.first(where: { $0.name == taskName })?.retryLimit
        let limit = TaskRetryPolicy.resolvedLimit(taskValue: taskValue, global: global)
        guard record.attempts < 1 + limit else { return }
        let delay = TaskRetryPolicy.delaySeconds(afterAttempt: record.attempts)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard let self, !Task.isCancelled else { return }
            guard let task = self.tasks.first(where: { $0.name == taskName }),
                  task.isEnabled else { return }
            Log.agent.info("retrying scheduled task '\(taskName, privacy: .public)' (attempt \(record.attempts + 1)/\(1 + limit))")
            self.deliver(task: task, runID: runID, attempts: record.attempts + 1,
                         promptOverride: record.prompt)
        }
    }

    /// 设置任务附着的 Context Pack（v0.9.8 件 ③-1）。
    func setContextPacks(_ ids: [UUID], for id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].contextPackIDs = ids.isEmpty ? nil : ids
        save()
    }

    private func updateRun(id: UUID, mutate: (inout RunRecord) -> Void) {
        guard let idx = runs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&runs[idx])
        saveRuns()
    }

    private func finishRun(id: UUID, outcome: AgentSessionStore.TurnOutcome,
                           scheduleRetryOnFailure: Bool = true,
                           notifyOnFailure: Bool = true) {
        updateRun(id: id) {
            $0.finishedAt = Date()
            $0.success = outcome.success
            $0.status = outcome.success ? "success" : "failed"
            $0.error = outcome.error
            $0.output = outcome.answer
            // 重试沿用同一 runID：用量要累加（第一次尝试也花了 token），
            // 模型取最后一次实际运行的。
            $0.promptTokens = ($0.promptTokens ?? 0) + (outcome.promptTokens ?? 0)
            $0.completionTokens = ($0.completionTokens ?? 0) + (outcome.completionTokens ?? 0)
            $0.model = outcome.model ?? $0.model
        }
        guard let record = runs.first(where: { $0.id == id }) else { return }
        if outcome.success {
            BridgeEventBus.shared.publish("scheduledTaskSucceeded", ["task": record.taskName])
            deliverChainedTask(after: record.taskName, output: outcome.answer ?? "")
        } else {
            if notifyOnFailure { notifyRunFailure(record) }
            if scheduleRetryOnFailure { scheduleRetry(record) }
        }
    }

    /// 命令模板作业终态 → 任务 run 收尾（v0.8.81 批 7）：把日志尾部当"输出"，
    /// 成功时走 `finishRun` 的链交接（模板 → 报告任务）。重试由
    /// `BackgroundCommandStore` 的 maxAttempts 负责，这里不再触发任务级重试；
    /// 失败通知也由 JobWatch 负责，避免双通知。
    private func finishTemplateRun(runID: UUID, task: ScheduledTask,
                                   jobID: UUID, state: JobRecord.State) {
        let job = JobStore.shared.job(id: jobID)
        let output = jobOutput(jobID: jobID, artifactURL: job?.artifactURL)
        let success = state == .done
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index].lastResult = success
                ? "template finished"
                : (job?.error ?? "template \(state.rawValue)")
            save()
        }
        finishRun(id: runID,
                  outcome: AgentSessionStore.TurnOutcome(
                    success: success,
                    error: success ? nil : (job?.error ?? "job \(state.rawValue)"),
                    answer: output),
                  scheduleRetryOnFailure: false,
                  notifyOnFailure: false)
    }

    /// 作业输出 = 日志尾部（最多 12k 字符）+ 账本里的 artifactURL。
    private func jobOutput(jobID: UUID, artifactURL: String?) -> String {
        var text = ""
        if let path = JobStore.shared.job(id: jobID)?.logFile {
            let url = URL(fileURLWithPath: path)
            if let handle = try? FileHandle(forReadingFrom: url) {
                defer { try? handle.close() }
                let size = (try? handle.seekToEnd()) ?? 0
                let start = size > 12_000 ? size - 12_000 : 0
                try? handle.seek(toOffset: start)
                if let data = try? handle.readToEnd() {
                    text = String(decoding: data, as: UTF8.self)
                }
            }
        }
        if let artifactURL, !artifactURL.isEmpty, !text.contains(artifactURL) {
            text += "\nArtifact: \(artifactURL)"
        }
        return text
    }

    private func loadRuns() {
        runs = DiskStore.load([RunRecord].self, key: Self.runsKey) ?? []
    }

    // MARK: - Firing

    /// Delivers a task's prompt and records the run. The turn-finish handler
    /// attached BEFORE delivery updates the record when the agent turn ends
    /// (success, or failure with error → notification + one retry). A retry
    /// passes the SAME runID so the record accumulates attempts.
    private var lockDeferredTasks: [String: Task<Void, Never>] = [:]

    private func deliver(task: ScheduledTask, runID: UUID = UUID(), attempts: Int = 1,
                         promptOverride: String? = nil,
                         chainPreviousTask: String? = nil,
                         chainPreviousOutput: String? = nil,
                         catchUp: Bool = false, scheduledFor: Date? = nil,
                         dagOutputs: [(task: String, output: String)]? = nil) {
        let taskIndex = tasks.firstIndex(where: { $0.id == task.id })
        let basePrompt = promptOverride ?? task.prompt
        let packsBlock = ContextPackStore.shared.promptBlock(
            ids: task.contextPackIDs ?? [], profileID: task.profileID)
        let effectivePrompt = [packsBlock, basePrompt]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        // 每日 token 预算（v0.9.1 件 2）：只约束真正花模型 token 的 prompt
        // 投递；内置流水线/命令模板不适用。到量跳过并只提示一次。
        if task.builtin == nil, task.jobTemplate == nil,
           let budget = task.dailyTokenBudget, budget > 0,
           TaskSpend.overBudget(rows: spendRows, taskName: task.name, budget: budget) {
            skipForDailyBudget(task: task, runID: runID, attempts: attempts,
                               catchUp: catchUp, scheduledFor: scheduledFor)
            return
        }
        // 锁屏守卫（v0.8.80 批 6）：锁屏期间不启动任何定时任务（浏览器类动作
        // 在锁屏下静默失效、也避免半夜弹窗），解锁后重放。
        if SessionGuard.isScreenLocked() {
            deferForScreenLock(task: task, runID: runID, attempts: attempts,
                               promptOverride: effectivePrompt,
                               chainPreviousTask: chainPreviousTask,
                               chainPreviousOutput: chainPreviousOutput,
                               catchUp: catchUp, scheduledFor: scheduledFor)
            if let i = taskIndex { tasks[i].lastResult = String(localized: "deferred (screen locked)") }
            Self.log.info("task '\(task.name, privacy: .public)' deferred: screen locked")
            return
        }

        // 夜间窗口（v0.8.19 替人干活 20）：任务开了"免打扰顺延"且当前在
        // quiet hours → 延到窗口结束再投（一次性 Timer，不占启动路径）。
        if task.deferInQuietHours == true, inQuietHours() {
            let end = ProactiveNotificationStore.shared.policy.quietEndMinute
            let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let nowMin = (now.hour ?? 0) * 60 + (now.minute ?? 0)
            var wait = end - nowMin
            if wait <= 0 { wait += 24 * 60 }
            let taskName = task.name
            Log.agent.info("task '\(taskName, privacy: .public)' deferred to quiet-hours end (\(wait)s)")
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                guard self.tasks.contains(where: { $0.id == task.id && $0.isEnabled }) else { return }
                self.deliver(task: task, runID: runID, attempts: attempts,
                             chainPreviousTask: chainPreviousTask, chainPreviousOutput: chainPreviousOutput,
                             catchUp: catchUp, scheduledFor: scheduledFor)
            }
            if let i = taskIndex { tasks[i].lastResult = String(localized: "deferred to quiet-hours end") }
            return
        }

        // 定时命令模板（v0.8.40）：到点启动后台命令，不投 prompt。
        if let templateName = task.jobTemplate {
            guard let template = JobTemplateStore.shared.template(named: templateName) else {
                let message = "Template \(templateName) not found"
                recordRun(RunRecord(
                    id: runID, taskName: task.name, firedAt: Date(),
                    finishedAt: Date(), status: "failed", success: false,
                    error: message, attempts: attempts,
                    catchUp: catchUp, scheduledFor: scheduledFor))
                if let i = taskIndex { tasks[i].lastResult = message }
                return
            }
            // 链模板（v0.9.22 ④-1）：steps 非空时走 JobChainRunner——此前这里只跑
            // 第一步的命令，多步链被静默吞掉。单命令模板保持原路径。
            if let steps = template.steps, !steps.isEmpty {
                let title = "chain: \(template.name) (\(steps.count) steps)"
                recordRun(RunRecord(
                    id: runID, taskName: task.name, firedAt: Date(),
                    finishedAt: nil, status: "delivered", success: nil,
                    error: nil, attempts: attempts, prompt: title,
                    catchUp: catchUp, scheduledFor: scheduledFor))
                if let i = taskIndex { tasks[i].lastResult = title }
                Task { @MainActor in
                    let result = await JobChainRunner.shared.start(
                        template: template, conversationID: nil, traceID: runID)
                    if case .failure(let error) = result {
                        let failed = RunRecord(
                            id: UUID(), taskName: task.name, firedAt: Date(),
                            finishedAt: Date(), status: "failed", success: false,
                            error: error.message, attempts: attempts, prompt: title)
                        self.recordRun(failed)
                        self.notifyRunFailure(failed)
                        if let i = self.tasks.firstIndex(where: { $0.id == task.id }) {
                            self.tasks[i].lastResult = error.message
                        }
                        self.save()
                    }
                }
                return
            }
            // 链上下文（v0.8.81 批 5）：命令模板的参数也支持 {{prev.*}}；
            // 没有链上下文时逐字节保持原参数。
            let renderedArgs = template.args.map { arg in
                // DAG 输出合并（v0.9.23 ④-2）：按 dependsOn 顺序各自的输出。
                if let dagOutputs {
                    return TaskDAGCore.render(prompt: arg, outputs: dagOutputs)
                }
                guard let chainPreviousTask, let chainPreviousOutput else { return arg }
                return TaskChainTemplate.render(prompt: arg,
                                                previousTask: chainPreviousTask,
                                                previousOutput: chainPreviousOutput)
            }
            let renderedCommand = ([template.tool] + renderedArgs)
                .joined(separator: " ")
            recordRun(RunRecord(
                id: runID, taskName: task.name, firedAt: Date(),
                finishedAt: Date(), status: "delivered", success: nil,
                error: nil, attempts: attempts,
                prompt: SecretRedactor.redact(renderedCommand,
                                              knownKeys: AppState.live?.aiPreference
                                                .secretsForRedaction() ?? []),
                catchUp: catchUp, scheduledFor: scheduledFor))
            if let i = taskIndex {
                tasks[i].lastResult = "delivered (template: \(templateName))"
            }
            Task { @MainActor in
                let result = await BackgroundCommandStore.shared.start(
                    tool: template.tool, args: renderedArgs,
                    title: template.name, cwd: template.cwd,
                    timeoutMinutes: template.timeoutMinutes,
                    conversationID: nil, report: .notify,
                    maxAttempts: template.maxAttempts,
                    retryOn: template.retryOn, priority: template.priority,
                    traceID: runID,
                    completion: { jobID, state in
                        Task { @MainActor in
                            self.finishTemplateRun(runID: runID, task: task,
                                                   jobID: jobID, state: state)
                        }
                    })
                if case .failure(let error) = result,
                   let index = self.tasks.firstIndex(where: { $0.id == task.id }) {
                    self.tasks[index].lastResult = error.message
                    self.save()
                }
            }
            return
        }

        // 定时工作流（v0.8.1）：离屏回放，不需要活 Agent 会话，也不切换
        // 用户标签页——与 prompt/builtin 两条路径分开。
        if let builtin = task.builtin, Self.workflowID(in: builtin) != nil {
            recordRun(RunRecord(
                id: runID, taskName: task.name, firedAt: Date(),
                finishedAt: nil, status: "delivered", success: nil,
                error: nil, attempts: attempts,
                catchUp: catchUp, scheduledFor: scheduledFor))
            if let i = taskIndex { tasks[i].lastResult = "delivered (workflow)" }
            deliverBuiltin(builtin, task: task, runID: runID)
            return
        }

        // 投递路由（多窗口联动 v1）：任务可点名目标窗口（调度器注册 id）；
        // 目标已关或未点名 → 回落"最新注册的活会话"（与历史行为一致）。
        // `agent.background.force`（自动化/自检用）：即使有活窗口也走后台
        // Runner——用于在不动用户标签页的前提下验证无头执行链路。
        if AppPrefs.defaults.bool(forKey: "agent.background.force") {
            startBackground(task: task, runID: runID, attempts: attempts,
                            taskIndex: taskIndex, prompt: effectivePrompt,
                            catchUp: catchUp, scheduledFor: scheduledFor)
            return
        }
        let resolvedTarget = task.targetSessionID.flatMap { session(withID: $0) }
        if task.targetSessionID != nil, resolvedTarget == nil {
            Self.log.info("Scheduled task '\(task.name, privacy: .public)' target window is gone — falling back to the newest session")
        }
        guard let target = resolvedTarget ?? deliveryTarget else {
            // 后台 Agent Runner（v0.8.2）：没有活窗口时在无头标签里跑完整
            // 工具循环，不再直接记 missed（关闭开关后回到旧行为）。
            if BackgroundAgentRunner.shared.isEnabled {
                startBackground(task: task, runID: runID, attempts: attempts,
                                taskIndex: taskIndex, prompt: effectivePrompt,
                                catchUp: catchUp, scheduledFor: scheduledFor)
                return
            }
            if let i = taskIndex { tasks[i].lastResult = String(localized: "missed — no agent session was open") }
            if runs.firstIndex(where: { $0.id == runID }) != nil {
                updateRun(id: runID) {
                    $0.status = "missed"
                    $0.finishedAt = Date()
                    $0.error = "no agent session was open"
                }
            } else {
                recordRun(RunRecord(
                    id: runID, taskName: task.name, firedAt: Date(), finishedAt: Date(),
                    status: "missed", success: nil, error: "no agent session was open",
                    attempts: attempts, catchUp: catchUp, scheduledFor: scheduledFor
                ))
            }
            Self.log.info("Scheduled task '\(task.name, privacy: .public)' had no delivery target")
            return
        }
        if runs.firstIndex(where: { $0.id == runID }) != nil {
            updateRun(id: runID) {
                $0.attempts = attempts
                $0.status = "delivered (retry)"
                $0.finishedAt = nil
            }
        } else {
            recordRun(RunRecord(
                id: runID, taskName: task.name, firedAt: Date(),
                finishedAt: nil, status: "delivered", success: nil, error: nil, attempts: attempts,
                catchUp: catchUp, scheduledFor: scheduledFor
            ))
        }
        // 内置流水线（v0.7.24）：不投递 prompt，跑确定性管线并按结果收尾 run。
        if let builtin = task.builtin {
            deliverBuiltin(builtin, task: task, runID: runID)
            if let i = taskIndex { tasks[i].lastResult = "delivered (builtin)" }
            Self.log.info("Scheduled builtin '\(builtin, privacy: .public)' fired via task '\(task.name, privacy: .public)'")
            return
        }
        // The turn-finish hook is passed THROUGH deliverScheduled: when the
        // prompt gets queued behind a running turn, the hook rides with the
        // queue entry and binds to its own turn — never to whichever turn
        // ends first.
        updateRun(id: runID) { $0.prompt = effectivePrompt }
        target.deliverScheduled(effectivePrompt, from: task.name) { [weak self] outcome in
            self?.finishRun(id: runID, outcome: outcome)
        }
        if let i = taskIndex { tasks[i].lastResult = "delivered" }
        Self.log.info("Scheduled task '\(task.name, privacy: .public)' delivered")
    }

    /// 无活窗口时的后台投递：无头标签 + 隐藏会话；结果回写 run 记录。
    private func startBackground(task: ScheduledTask, runID: UUID, attempts: Int,
                                 taskIndex: Int?, prompt: String? = nil,
                                 catchUp: Bool = false, scheduledFor: Date? = nil) {
        let effectivePrompt = prompt ?? task.prompt
        if runs.firstIndex(where: { $0.id == runID }) != nil {
            updateRun(id: runID) {
                $0.attempts = attempts
                $0.status = "delivered (background)"
                $0.finishedAt = nil
            }
        } else {
            recordRun(RunRecord(
                id: runID, taskName: task.name, firedAt: Date(),
                finishedAt: nil, status: "delivered (background)",
                success: nil, error: nil, attempts: attempts,
                catchUp: catchUp, scheduledFor: scheduledFor))
        }
        if let i = taskIndex { tasks[i].lastResult = "delivered (background)" }
        Self.log.info("Scheduled task '\(task.name, privacy: .public)' running in the background runner")
        updateRun(id: runID) { $0.prompt = effectivePrompt }
        Task { @MainActor [weak self] in
            let outcome = await BackgroundAgentRunner.shared.run(
                prompt: effectivePrompt, taskName: task.name, traceID: runID)
            self?.finishRun(id: runID, outcome: AgentSessionStore.TurnOutcome(
                success: outcome.ok, error: outcome.error))
        }
    }

    /// 内置流水线执行 + run 收尾（失败非致命，记录在 run 上）。
    /// dataset builtin 的 id 提取（`dataset:<uuid>`）。
    nonisolated static func datasetID(in kind: String) -> UUID? {
        guard kind.hasPrefix("dataset:") else { return nil }
        return UUID(uuidString: String(kind.dropFirst("dataset:".count)))
    }

    private func deliverBuiltin(_ builtin: String, task: ScheduledTask, runID: UUID) {
        switch builtin {
        case "weeklyReport":
            Task { @MainActor [weak self] in
                let writeToNotes = AppPrefs.defaults.bool(forKey: "agent.weeklyReport.writeToNotes")
                let outcome = await WeeklyReportPipeline.run(days: 7, writeToNotes: writeToNotes)
                self?.updateRun(id: runID) {
                    $0.status = "success"
                    $0.finishedAt = Date()
                    $0.error = nil
                }
                Self.log.info("Weekly report pipeline done: digest=\(outcome.digestChars) chars, board=\(outcome.boardBlocks) blocks, notes=\(outcome.notes, privacy: .public)")
            }
        case "dailyBrief":
            Task { @MainActor [weak self] in
                let text = DailyBriefService.runNow()
                self?.updateRun(id: runID) {
                    $0.status = "success"
                    $0.finishedAt = Date()
                    $0.error = nil
                }
                Self.log.info("Daily brief done: \(text.count) chars")
            }
        case "bookmarkLinkCheck":
            // 死链值守（v0.8.53 批 4）：全量检查书签 → 报告进 lastResult；
            // 有死链才发 routine 通知（异常才开口，复用通知分级）。
            Task { @MainActor [weak self] in
                let checker = BookmarkLinkChecker.shared
                guard let store = AppState.live?.bookmarkStore else {
                    self?.updateRun(id: runID) {
                        $0.status = "failed"
                        $0.finishedAt = Date()
                        $0.error = "bookmark store unavailable"
                    }
                    return
                }
                let queued = checker.start(store: store, limit: 300, session: nil)
                guard queued > 0 else {
                    self?.updateRun(id: runID) {
                        $0.status = "success"
                        $0.finishedAt = Date()
                        $0.error = nil
                    }
                    return
                }
                let deadline = Date().addingTimeInterval(600)
                while checker.isRunning, Date() < deadline {
                    try? await Task.sleep(for: .seconds(1))
                }
                let checked = checker.checked
                let dead = checker.dead
                let redirected = checker.redirected.count
                self?.updateRun(id: runID) {
                    $0.status = "success"
                    $0.finishedAt = Date()
                    $0.error = nil
                }
                if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                    self?.tasks[i].lastResult = String(
                        localized: "link check: \(checked) checked · \(dead.count) dead · \(redirected) redirect(s)")
                }
                if !dead.isEmpty {
                    let names = dead.prefix(3).map { "\($0.title)（\($0.reason))" }
                        .joined(separator: "、")
                    ProactiveNotificationStore.shared.deliver(
                        title: String(localized: "Dead bookmarks found: \(dead.count)"),
                        body: String(localized: "\(names) — open the bookmark health sheet for the full list."),
                        tier: .routine)
                }
                Self.log.info("bookmark link check done: checked=\(checked, privacy: .public) dead=\(dead.count, privacy: .public)")
            }
        case let kind where Self.datasetID(in: kind) != nil:
            // 数据集定时采集（v0.8.20 融合 12）：跑命名规格 → 快照落盘
            // （Collector 自带 Job/文件），回执进 lastResult + routine 通知。
            Task { @MainActor [weak self] in
                guard let named = DatasetSpecStore.shared.spec(id: Self.datasetID(in: kind)!) else {
                    self?.updateRun(id: runID) {
                        $0.status = "failed"
                        $0.finishedAt = Date()
                        $0.error = "dataset spec deleted"
                    }
                    return
                }
                let result = await DatasetCollector.collect(named.spec,
                                                            fileName: "\(named.name)-snapshot")
                self?.updateRun(id: runID) {
                    $0.status = result.ok ? "success" : "failed"
                    $0.finishedAt = Date()
                    $0.error = result.ok ? nil : result.errors.first
                }
                var diffText = "dataset: failed"
                if result.ok {
                    let previous = DatasetSpecStore.shared.snapshot(for: named.id)
                    var snapshot = DatasetDiffCore.Snapshot(
                        path: result.path ?? "", rowCount: result.rowCount, at: Date(),
                        keys: result.identities, truncated: result.identitiesTruncated,
                        added: nil, removed: nil)
                    if let previous, !previous.truncated, !result.identitiesTruncated {
                        let diff = DatasetDiffCore.diff(previous: previous.keys,
                                                        current: result.identities)
                        snapshot.added = diff.added
                        snapshot.removed = diff.removed
                        diffText = "+\(diff.added)/-\(diff.removed)"
                    } else if previous == nil {
                        diffText = "baseline saved"
                    } else {
                        diffText = "diff unavailable (too large)"
                    }
                    DatasetSpecStore.shared.record(snapshot, for: named.id)
                }
                if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                    self?.tasks[i].lastResult = result.ok
                        ? "dataset: \(result.rowCount) row(s) · \(result.pageCount) page(s) · \(diffText)"
                        : "dataset: failed"
                }
                if result.ok {
                    ProactiveNotificationStore.shared.deliver(
                        title: String(localized: "Dataset collected: \(named.name)"),
                        body: "\(result.rowCount) row(s) · \(result.pageCount) page(s) · \(diffText) — snapshot in your files",
                        tier: .routine)
                }
            }
        case "operationsLoop":
            Task { @MainActor [weak self] in
                let record = await OperationsLoop.shared.runNow(trigger: "scheduled")
                let ok = record != nil && record?.status != .failed && record?.status != .cancelled
                self?.updateRun(id: runID) {
                    $0.status = ok ? "success" : "failed"
                    $0.finishedAt = Date()
                    $0.error = ok ? nil : (record?.steps.first { $0.status == .failed || $0.status == .blocked }?.code
                                            ?? "operations-loop-failed")
                }
                if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                    self?.tasks[i].lastResult = record.map { OperationsRunCore.summaryLine($0) }
                        ?? "operations loop busy"
                }
                Self.log.info("Operations loop builtin done: \(record.map { OperationsRunCore.summaryLine($0) } ?? "busy", privacy: .public)")
            }
        case "promotionMentionScan":
            Task { @MainActor [weak self] in
                let store = PromotionStore.shared
                guard !store.enabledMentionSources.isEmpty else {
                    self?.updateRun(id: runID) {
                        $0.status = "success"
                        $0.finishedAt = Date()
                        $0.error = nil
                    }
                    if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                        self?.tasks[i].lastResult = "mention radar: no enabled sources"
                    }
                    return
                }
                let result = await MentionRadarScanner.scan(
                    query: store.mentionQuery, sources: store.mentionSources)
                self?.updateRun(id: runID) {
                    $0.status = "success"
                    $0.finishedAt = Date()
                    $0.error = nil
                }
                if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                    self?.tasks[i].lastResult = "mention radar: +\(result.added) new"
                }
                if result.added > 0 {
                    ProactiveNotificationStore.shared.deliver(
                        title: String(localized: "Mention radar"),
                        body: "\(result.added) new mention(s) for “\(store.mentionQuery)” — review them in Operations.",
                        tier: .routine)
                }
                Self.log.info("Mention radar done: scanned=\(result.scannedSources) added=\(result.added)")
            }
        default:
            if let workflowID = Self.workflowID(in: builtin) {
                Task { @MainActor [weak self] in
                    guard let workflow = WorkflowStore.shared.workflows
                        .first(where: { $0.id == workflowID }) else {
                        self?.updateRun(id: runID) {
                            $0.status = "failed"
                            $0.finishedAt = Date()
                            $0.error = "workflow not found (deleted?)"
                        }
                        if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                            self?.tasks[i].lastResult = "failed — workflow not found"
                        }
                        return
                    }
                    let scheduleTask = self?.tasks.first(where: { $0.id == task.id })
                    let preflight = WorkflowScheduleInputCore.preflight(
                        workflow: workflow,
                        savedSignature: scheduleTask?.workflowInputSignature,
                        savedInputs: scheduleTask?.workflowInputs)
                    guard preflight.ready else {
                        let code = preflight.failure?.code ?? "needs-review"
                        let message = preflight.failure?.message ?? "workflow preflight failed"
                        self?.updateRun(id: runID) {
                            $0.status = "failed"
                            $0.finishedAt = Date()
                            $0.error = "\(code): \(message)"
                        }
                        if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                            self?.tasks[i].lastResult = "failed — \(code): \(message)"
                        }
                        Self.log.info("Scheduled workflow '\(workflow.name, privacy: .public)' blocked: \(code, privacy: .public)")
                        return
                    }
                    let result = await WorkflowScheduledRunner.run(workflow, inputs: preflight.inputs,
                                                                   traceID: runID)
                    let failed = result.results.first(where: { !$0.ok })
                    self?.updateRun(id: runID) {
                        $0.status = result.ok ? "success" : "failed"
                        $0.finishedAt = Date()
                        $0.error = result.ok ? nil : failed?.message
                    }
                    if let i = self?.tasks.firstIndex(where: { $0.id == task.id }) {
                        self?.tasks[i].lastResult = result.ok
                            ? "workflow ok (\(result.results.count) steps)"
                            : "workflow failed: \(failed?.message ?? "unknown")"
                    }
                    ProactiveNotificationStore.shared.deliver(
                        title: result.ok
                            ? String(localized: "Workflow “\(workflow.name)” finished")
                            : String(localized: "Workflow “\(workflow.name)” failed"),
                        body: result.ok
                            ? "\(result.results.count) step(s) completed"
                            : (failed?.message ?? "unknown error"),
                        tier: .routine)
                    Self.log.info("Scheduled workflow '\(workflow.name, privacy: .public)' \(result.ok ? "ok" : "failed", privacy: .public)")
                }
                return
            }
            updateRun(id: runID) {
                $0.status = "failed"
                $0.finishedAt = Date()
                $0.error = "unknown builtin: \(builtin)"
            }
        }
    }

    /// Fires every due, enabled task. Runs on a 20s wall clock. Persisting
    /// happens only when something actually fired — an idle tick must not
    /// rewrite the task file every 20 seconds.
    ///
    /// 补跑（v0.8.81 批 3）：判定在 `ScheduleDue`（Foundation-only，可单测）。
    /// 每周任务整周关机后下次启动仍会补跑一次；每日/每周超过宽限的触发在
    /// `RunRecord.catchUp` 上标注，任务行显示"补跑"。
    @discardableResult
    func evaluate(now: Date = Date()) -> [String] {
        var firedAny = false
        var firedNames: [String] = []
        let catchUpEnabled = AppPrefs.defaults.object(forKey: "agent.catchUpMissedRuns") as? Bool ?? true
        for idx in tasks.indices where tasks[idx].isEnabled {
            let task = tasks[idx]
            // DAG 任务（v0.9.23 ④-2）：到点只标记等待，由协调器按前驱结果投递。
            if let deps = task.dependsOn, !deps.isEmpty {
                if evaluateDAGTask(index: idx, now: now) { firedAny = true }
                continue
            }
            let decision = ScheduleDue.evaluate(
                rule: Self.scheduleRule(for: task.recurrence),
                createdAt: task.createdAt,
                lastFiredAt: task.lastFiredAt,
                now: now,
                calendar: Self.calendar(forTimeZone: task.timeZone),
                catchUpEnabled: catchUpEnabled)
            guard decision.isDue else { continue }
            tasks[idx].lastFiredAt = now
            firedNames.append(task.name)
            deliver(task: task, catchUp: decision.isCatchUp,
                    scheduledFor: decision.scheduledAt)
            // 一次性任务（v0.9.23 ④-1）：触发即禁用（留在列表可回看结果）。
            if case .once = task.recurrence {
                tasks[idx].isEnabled = false
            }
            if decision.isCatchUp {
                let at = decision.scheduledAt.map {
                    DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short)
                }
                var prefix = String(localized: "caught up — missed schedule")
                if let at { prefix += " (\(at))" }
                let outcome = tasks[idx].lastResult
                tasks[idx].lastResult = outcome.map { "\(prefix) · \($0)" } ?? prefix
            }
            firedAny = true
        }
        if firedAny { save() }
        return firedNames
    }

    /// DAG 协调器（v0.9.23 ④-2）：返回是否有状态变化（需要 save）。
    /// 到点 → `pendingSince` 标记等待；每次判定都看前驱在**本周期**（边界 =
    /// `lastFiredAt ?? createdAt`）里的最新运行：
    /// - 全部成功 → 按 dependsOn 顺序渲染 `{{prev.<task>.output}}` 后投递；
    /// - 任一失败 → 记一条 skipped run（`skipped (dependency failed (<task>))`）；
    /// - 等到本任务的下一应跑时刻还没齐 → 超时跳过（`skipped (dependency timed out)`）。
    private func evaluateDAGTask(index idx: Int, now: Date) -> Bool {
        let task = tasks[idx]
        guard let deps = task.dependsOn, !deps.isEmpty else { return false }
        let calendar = Self.calendar(forTimeZone: task.timeZone)
        let rule = Self.scheduleRule(for: task.recurrence)
        var pending = task.pendingSince
        if pending == nil {
            let catchUpEnabled = AppPrefs.defaults.object(forKey: "agent.catchUpMissedRuns") as? Bool ?? true
            let decision = ScheduleDue.evaluate(
                rule: rule, createdAt: task.createdAt, lastFiredAt: task.lastFiredAt,
                now: now, calendar: calendar, catchUpEnabled: catchUpEnabled)
            guard decision.isDue else { return false }
            // 等待窗口从"发现到点"这一刻起算（补跑迟到数小时也不会一上来就超时）。
            pending = now
            tasks[idx].pendingSince = pending
            tasks[idx].lastResult = "waiting for dependencies"
        }
        guard let cycleStart = pending else { return false }
        let boundary = task.lastFiredAt ?? task.createdAt
        let summaries = runs.map {
            TaskDAGCore.RunSummary(task: $0.taskName, at: $0.firedAt, success: $0.success)
        }
        let deadline = TaskDAGCore.deadline(rule: rule, pendingSince: cycleStart,
                                            calendar: calendar)
        switch TaskDAGCore.verdict(dependencies: deps, runs: summaries, since: boundary,
                                   now: now, deadline: deadline) {
        case .waiting:
            if tasks[idx].lastResult != "waiting for dependencies" {
                tasks[idx].lastResult = "waiting for dependencies"
            }
            return true
        case .failed(let dep):
            finishDAGSkipped(index: idx, reason: "dependency failed (\(dep))", now: now)
            return true
        case .timedOut:
            finishDAGSkipped(index: idx, reason: "dependency timed out", now: now)
            return true
        case .satisfied:
            var outputs: [(task: String, output: String)] = []
            for dep in deps {
                let latest = runs
                    .filter { $0.taskName == dep && $0.firedAt >= boundary && $0.success == true }
                    .max { $0.firedAt < $1.firedAt }
                outputs.append((dep, latest?.output ?? ""))
            }
            let rendered = TaskDAGCore.render(prompt: task.prompt, outputs: outputs)
            tasks[idx].pendingSince = nil
            tasks[idx].lastFiredAt = now
            Self.log.info("task DAG: '\(task.name, privacy: .public)' deps satisfied → deliver")
            deliver(task: tasks[idx], promptOverride: rendered, catchUp: false,
                    scheduledFor: cycleStart, dagOutputs: outputs)
            return true
        }
    }

    private func finishDAGSkipped(index idx: Int, reason: String, now: Date) {
        let task = tasks[idx]
        tasks[idx].pendingSince = nil
        tasks[idx].lastFiredAt = now
        tasks[idx].lastResult = "skipped (\(reason))"
        recordRun(RunRecord(id: UUID(), taskName: task.name, firedAt: now, finishedAt: now,
                            status: "skipped", success: nil, error: reason, attempts: 1,
                            prompt: nil, catchUp: false, scheduledFor: nil))
        Self.log.info("task '\(task.name, privacy: .public)' skipped: \(reason, privacy: .public)")
    }

    /// 面板日历/桥用：从 `after` 起该任务的下一次运行（不含补跑语义）。
    func upcomingRuns(for task: ScheduledTask, after: Date = Date(),
                      count: Int = 5) -> [Date] {
        TaskCalendar.upcoming(rule: Self.scheduleRule(for: task.recurrence),
                              after: after, count: count,
                              calendar: Self.calendar(forTimeZone: task.timeZone))
    }

    /// 按任务时区取日历（解析在 `TaskCalendar.resolvedTimeZone`，纯逻辑里可单测）。
    nonisolated static func calendar(forTimeZone raw: String?) -> Calendar {
        TaskCalendar.calendar(forTimeZone: raw)
    }

    /// 订阅关键词过滤后剩下的篇数之外，被滤掉的篇数（任务卡显示）。
    @Published var feedDropCounts: [UUID: Int] = [:]

    func noteFeedDrops(taskID: UUID, count: Int) {
        if count > 0 {
            feedDropCounts[taskID] = count
        } else {
            feedDropCounts.removeValue(forKey: taskID)
        }
    }

    /// 任务时区（桥 / 任务卡共用；nil = 本机）。
    func setTimeZone(_ raw: String?, for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        tasks[index].timeZone = trimmed.isEmpty ? nil : trimmed
        save()
    }

    // MARK: - W-22 schedule time zone / batch offset

    private struct StoredScheduleBatchPlan {
        var plan: ScheduleTimeZoneCore.Plan
        var storedAt: Date
    }
    private struct ScheduleBatchUndoState {
        struct Entry {
            var taskID: UUID
            var oldRecurrence: ScheduledTask.Recurrence
            var oldTimeZone: String?
            var newRecurrence: ScheduledTask.Recurrence
            var newTimeZone: String?
        }
        var token: UUID
        var entries: [Entry]
        var createdAt: Date
    }
    private var scheduleBatchPlans: [UUID: StoredScheduleBatchPlan] = [:]
    private var scheduleBatchUndo: ScheduleBatchUndoState?
    var lastScheduleBatchUndoToken: UUID? { scheduleBatchUndo?.token }

    private static func coreRecurrence(_ recurrence: ScheduledTask.Recurrence) -> ScheduleTimeZoneCore.Recurrence {
        switch recurrence {
        case .everyMinutes(let m): return .init(kind: .everyMinutes, minutes: m)
        case .daily(let h, let m): return .init(kind: .daily, hour: h, minute: m)
        case .weekly(let w, let h, let m): return .init(kind: .weekly, weekday: w, hour: h, minute: m)
        case .monthly(let d, let h, let m): return .init(kind: .monthly, day: d, hour: h, minute: m)
        case .once(let at): return .init(kind: .once, at: at)
        }
    }

    private static func schedulerRecurrence(_ recurrence: ScheduleTimeZoneCore.Recurrence) -> ScheduledTask.Recurrence? {
        switch recurrence.kind {
        case .everyMinutes:
            guard let m = recurrence.minutes else { return nil }
            return .everyMinutes(m)
        case .daily:
            guard let h = recurrence.hour, let m = recurrence.minute else { return nil }
            return .daily(hour: h, minute: m)
        case .weekly:
            guard let w = recurrence.weekday, let h = recurrence.hour, let m = recurrence.minute else { return nil }
            return .weekly(weekday: w, hour: h, minute: m)
        case .monthly:
            guard let d = recurrence.day, let h = recurrence.hour, let m = recurrence.minute else { return nil }
            return .monthly(day: d, hour: h, minute: m)
        case .once:
            guard let at = recurrence.at else { return nil }
            return .once(at: at)
        }
    }

    private func scheduleTaskInputs() -> [ScheduleTimeZoneCore.TaskInput] {
        tasks.map {
            ScheduleTimeZoneCore.TaskInput(id: $0.id, name: $0.name,
                                           recurrence: Self.coreRecurrence($0.recurrence),
                                           timeZone: $0.timeZone, isEnabled: $0.isEnabled)
        }
    }

    @discardableResult
    func buildScheduleBatchPlan(request: ScheduleTimeZoneCore.Request,
                                now: Date = Date()) -> Result<ScheduleTimeZoneCore.Plan, ScheduleTimeZoneCore.Failure> {
        let cutoff = now.addingTimeInterval(-1200)
        scheduleBatchPlans = scheduleBatchPlans.filter { $0.value.storedAt > cutoff }
        switch ScheduleTimeZoneCore.buildPlan(tasks: scheduleTaskInputs(), request: request, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let plan):
            scheduleBatchPlans[plan.planID] = StoredScheduleBatchPlan(plan: plan, storedAt: now)
            return .success(plan)
        }
    }

    @discardableResult
    func applyScheduleBatchPlan(planID: UUID, planHash: String,
                                selectedTaskIDs: [UUID]? = nil,
                                now: Date = Date()) -> Result<(updated: Int, skipped: Int), ScheduleTimeZoneCore.Failure> {
        guard let stored = scheduleBatchPlans[planID] else { return .failure(.planNotFound) }
        guard stored.plan.planHash == planHash else { return .failure(.planStale) }
        switch ScheduleTimeZoneCore.apply(plan: stored.plan, tasks: scheduleTaskInputs(),
                                          selectedTaskIDs: selectedTaskIDs, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let edits):
            var entries: [ScheduleBatchUndoState.Entry] = []
            for edit in edits {
                guard let idx = tasks.firstIndex(where: { $0.id == edit.taskID }),
                      let item = stored.plan.items.first(where: { $0.taskID == edit.taskID }),
                      let newRec = Self.schedulerRecurrence(edit.recurrence) else {
                    return .failure(.invalidSelection)
                }
                entries.append(.init(taskID: edit.taskID,
                                     oldRecurrence: tasks[idx].recurrence,
                                     oldTimeZone: tasks[idx].timeZone,
                                     newRecurrence: newRec,
                                     newTimeZone: edit.setTimeZone ? edit.timeZone : tasks[idx].timeZone))
                var snapshot = tasks[idx]
                snapshot.recurrence = newRec
                if edit.setTimeZone { snapshot.timeZone = edit.timeZone }
                _ = item
                tasks[idx] = snapshot
            }
            guard !entries.isEmpty else { return .failure(.noChanges) }
            save()
            scheduleBatchUndo = ScheduleBatchUndoState(token: UUID(), entries: entries, createdAt: now)
            scheduleBatchPlans.removeValue(forKey: planID)
            return .success((updated: entries.count,
                             skipped: stored.plan.items.filter { $0.action == "skip" }.count))
        }
    }

    @discardableResult
    func undoLastScheduleBatch(token: UUID,
                               now: Date = Date()) -> Result<Int, ScheduleTimeZoneCore.Failure> {
        guard let undo = scheduleBatchUndo, undo.token == token else { return .failure(.undoMissing) }
        for entry in undo.entries {
            guard let idx = tasks.firstIndex(where: { $0.id == entry.taskID }) else {
                return .failure(.undoStale)
            }
            guard tasks[idx].recurrence == entry.newRecurrence,
                  tasks[idx].timeZone == entry.newTimeZone else {
                return .failure(.undoStale)
            }
        }
        for entry in undo.entries {
            guard let idx = tasks.firstIndex(where: { $0.id == entry.taskID }) else { continue }
            tasks[idx].recurrence = entry.oldRecurrence
            tasks[idx].timeZone = entry.oldTimeZone
        }
        scheduleBatchUndo = nil
        save()
        _ = now
        return .success(undo.entries.count)
    }

    nonisolated private static func scheduleRule(for recurrence: ScheduledTask.Recurrence) -> ScheduleDue.Rule {
        switch recurrence {
        case .everyMinutes(let minutes): .everyMinutes(minutes)
        case .daily(let hour, let minute): .daily(hour: hour, minute: minute)
        case .weekly(let weekday, let hour, let minute):
            .weekly(weekday: weekday, hour: hour, minute: minute)
        case .monthly(let day, let hour, let minute):
            .monthly(day: day, hour: hour, minute: minute)
        case .once(let at):
            .once(at: at)
        }
    }
}
