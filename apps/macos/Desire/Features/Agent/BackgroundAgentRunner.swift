import Combine
import os
import Foundation

/// 后台 Agent Runner（v0.8.2）：没有活窗口时，定时/Playbook 等 Agent 任务
/// 不再直接记 "missed"，而是在一个**隐藏的无头标签**里跑完整工具循环。
///
/// 边界（刻意收窄）：
/// - 同一时刻只跑一个后台作业（避免多个 headless webview 抢资源）；
/// - 强制 `.confirmChanges` 访问等级，后台不允许静默 fullAccess；
/// - 需要审批时作业停在 `needsApproval`（Jobs 面板可批准/拒绝），
///   超过 `agent.background.approvalSeconds`（默认 120s）自动拒绝；
/// - 整个作业有 wall-clock 上限（`agent.background.timeoutSeconds`，默认 600s）；
/// - 无头 TabManager 不注册、不落盘、不参与窗口会话。
@MainActor
final class BackgroundAgentRunner: ObservableObject {
    static let shared = BackgroundAgentRunner()

    struct Outcome {
        let ok: Bool
        let error: String?
        let jobID: UUID?
        var promptTokens: Int = 0
        var completionTokens: Int = 0
    }

    private final class Run {
        let jobID: UUID
        let spec: ResidentJobSpec
        let session: AgentSessionStore
        let manager: TabManager
        var checkpoint: JobCheckpoint
        var approvalWatch: AnyCancellable?
        var activityWatch: AnyCancellable?
        var approvalTimeoutTask: Task<Void, Never>?
        var timeoutTask: Task<Void, Never>?
        var leaseTask: Task<Void, Never>?
        var continuation: CheckedContinuation<AgentSessionStore.TurnOutcome, Never>?
        var lastActivityAt = Date()
        var startedAt = Date()
        var needsApproval = false
        private var settled = false

        init(jobID: UUID, spec: ResidentJobSpec, checkpoint: JobCheckpoint,
             session: AgentSessionStore, manager: TabManager) {
            self.jobID = jobID
            self.spec = spec
            self.checkpoint = checkpoint
            self.session = session
            self.manager = manager
        }

        func settle(_ outcome: AgentSessionStore.TurnOutcome) {
            guard !settled else { return }
            settled = true
            continuation?.resume(returning: outcome)
            continuation = nil
        }
    }

    @Published private(set) var isBusy = false
    private var runs: [UUID: Run] = [:]

    /// 常驻并发上限（v0.9.16 ④-1）：默认 2，范围 1–3。
    var maxConcurrent: Int {
        ResidentQueueCore.clampConcurrency(
            AppPrefs.defaults.object(forKey: "agent.background.maxConcurrent") as? Int)
    }

    private func refreshBusy() { isBusy = !runs.isEmpty }

    /// 当前在跑作业数（v0.9.17 ④-1 桥/状态用）。
    var runningCount: Int { runs.count }

    private struct QueueWaiter {
        let id: UUID
        let queueID: UUID?
        let continuation: CheckedContinuation<Bool, Never>
    }

    private var waiters: [QueueWaiter] = []

    /// 等待启动许可（v0.9.38 W-10）：考虑槽位上限、暂停队列与禁用；
    /// 带 queueID 时若条目在等待期间被取消/移除则返回 false（不再启动）。
    private func waitForSlot(queueID: UUID? = nil) async -> Bool {
        while true {
            if let queueID,
               !ResidentQueueStore.shared.entries.contains(where: { $0.id == queueID }) {
                return false
            }
            let sourceKey = queueID.flatMap { id in
                ResidentQueueStore.shared.entries.first(where: { $0.id == id })?.sourceKey
            }
            let decision = ResidentQueueSourceControlCore.decision(.init(
                isPaused: ResidentQueueStore.shared.isPaused,
                isSourcePaused: ResidentQueueStore.shared.isSourcePaused(sourceKey),
                isEnabled: isEnabled,
                runningCount: runs.count,
                maxConcurrent: maxConcurrent))
            switch decision {
            case .start:
                return true
            case .disabled:
                return false
            case .waitPaused, .waitSourcePaused, .waitSlots:
                let allowed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    waiters.append(QueueWaiter(id: UUID(), queueID: queueID,
                                               continuation: continuation))
                }
                if !allowed { return false }
            }
        }
    }

    /// 恢复/取消/暂停状态变化时重新检查等待者；一次性唤醒满足条件者。
    func wakeQueueWaiters() {
        guard !waiters.isEmpty else { return }
        let paused = ResidentQueueStore.shared.isPaused
        let enabled = isEnabled
        let capacity = max(1, maxConcurrent)
        let snapshotEntries = ResidentQueueStore.shared.entries
        let entryByID = Dictionary(uniqueKeysWithValues: snapshotEntries.map { ($0.id, $0) })
        let queueEntries = snapshotEntries.map {
            ResidentQueueOrderCore.Item(id: $0.id, priority: $0.priority,
                                       enqueuedAt: $0.enqueuedAt)
        }
        let waiterByID = Dictionary(uniqueKeysWithValues: waiters.map { ($0.id, $0) })
        let sortedKeys = ResidentQueueOrderCore.wakeOrder(
            waiters.enumerated().map { index, waiter in
                ResidentQueueOrderCore.WaiterKey(id: waiter.id,
                                                queueID: waiter.queueID,
                                                seq: index)
            }, entries: queueEntries)
        var remaining: [QueueWaiter] = []
        var resume: [(CheckedContinuation<Bool, Never>, Bool)] = []
        var resumeStartCount = 0
        for key in sortedKeys {
            guard let waiter = waiterByID[key.id] else { continue }
            let sourceKey: String?
            if let queueID = waiter.queueID {
                guard let entry = entryByID[queueID] else {
                    resume.append((waiter.continuation, false))
                    continue
                }
                sourceKey = entry.sourceKey
            } else {
                sourceKey = nil
            }
            let decision = ResidentQueueSourceControlCore.decision(.init(
                isPaused: paused,
                isSourcePaused: ResidentQueueStore.shared.isSourcePaused(sourceKey),
                isEnabled: enabled,
                runningCount: runs.count + resumeStartCount,
                maxConcurrent: capacity))
            switch decision {
            case .start:
                resumeStartCount += 1
                resume.append((waiter.continuation, true))
            case .disabled:
                resume.append((waiter.continuation, false))
            case .waitPaused, .waitSourcePaused, .waitSlots:
                remaining.append(waiter)
            }
        }
        waiters = remaining
        for (continuation, allowed) in resume {
            continuation.resume(returning: allowed)
        }
    }

    private func releaseSlot() {
        wakeQueueWaiters()
    }

    private init() {}

    // MARK: - 配置

    var isEnabled: Bool {
        AppPrefs.defaults.object(forKey: "agent.background.enabled") as? Bool ?? true
    }

    /// 当前生效时限（旧偏好里超范围/缺失的值读取时钳制回落；v0.9.24 ④-2）。
    static var limits: BackgroundLimitsCore.Limits {
        let d = BackgroundLimitsCore.defaults
        let inactivity = (AppPrefs.defaults.object(forKey: "agent.background.timeoutSeconds") as? Int) ?? d.inactivitySeconds
        let hardMax = (AppPrefs.defaults.object(forKey: "agent.background.hardMaxSeconds") as? Int) ?? d.hardMaxSeconds
        let approval = (AppPrefs.defaults.object(forKey: "agent.background.approvalSeconds") as? Int) ?? d.approvalSeconds
        return BackgroundLimitsCore.clamped(.init(inactivitySeconds: inactivity,
                                                  hardMaxSeconds: hardMax,
                                                  approvalSeconds: approval))
    }

    static func writeLimits(_ limits: BackgroundLimitsCore.Limits) {
        AppPrefs.defaults.set(limits.inactivitySeconds, forKey: "agent.background.timeoutSeconds")
        AppPrefs.defaults.set(limits.hardMaxSeconds, forKey: "agent.background.hardMaxSeconds")
        AppPrefs.defaults.set(limits.approvalSeconds, forKey: "agent.background.approvalSeconds")
    }

    /// v0.9.15 ④-1：无进展超时（默认 300s），不是总墙钟。
    var inactivityTimeout: TimeInterval {
        TimeInterval(Self.limits.inactivitySeconds)
    }

    var hardMaxTimeout: TimeInterval {
        TimeInterval(Self.limits.hardMaxSeconds)
    }

    var watchdogConfig: ResidentRunWatchdogCore.Config {
        .init(inactivitySeconds: inactivityTimeout, hardMaxSeconds: hardMaxTimeout)
    }

    var approvalTimeout: TimeInterval {
        TimeInterval(Self.limits.approvalSeconds)
    }

    // MARK: - 运行

    func run(prompt: String, taskName: String,
             origin: ResidentJobSpec.Origin = .scheduled,
             priority: Int = 0, enqueuedAt: Date = Date(),
             traceID: UUID? = nil,
             sourceKey: String? = nil,
             dedupeKey: String? = nil) async -> Outcome {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Outcome(ok: false, error: "empty prompt", jobID: nil)
        }
        guard isEnabled else {
            return Outcome(ok: false, error: "background runner disabled", jobID: nil)
        }
        guard let app = AppState.live else {
            return Outcome(ok: false, error: "app state not ready", jobID: nil)
        }

        // 等待槽位的回合落盘（v0.9.17 ④-1）：拿到槽位即移除；运行中的作业由
        // specs/checkpoints/租约恢复，不能留在队列里。v0.9.41 W-13：非交互来源
        // 默认带来源键与请求去重键，pending 重复投递被拦。
        let automaticSource = origin == .interactive ? nil
            : ResidentQueueDedupeCore.sourceKey(taskName: taskName, origin: origin.rawValue)
        let automaticDedupe = origin == .interactive ? nil
            : ResidentQueueDedupeCore.requestKey(taskName: taskName, prompt: trimmed,
                                                 origin: origin.rawValue)
        let enqueueResult = ResidentQueueStore.shared.enqueue(
            title: "Background: \(taskName)", prompt: trimmed,
            taskName: taskName, origin: origin,
            priority: priority, enqueuedAt: enqueuedAt,
            sourceKey: sourceKey ?? automaticSource,
            dedupeKey: dedupeKey ?? automaticDedupe)
        guard case .success(let queueID) = enqueueResult else {
            if case .failure(let error) = enqueueResult {
                return Outcome(ok: false, error: error.rawValue, jobID: nil)
            }
            return Outcome(ok: false, error: "queue-full", jobID: nil)
        }
        defer { ResidentQueueStore.shared.remove(queueID) }
        guard await waitForSlot(queueID: queueID) else {
            return Outcome(ok: false, error: "queue-cancelled", jobID: nil)
        }
        ResidentQueueStore.shared.remove(queueID)
        guard isEnabled else {
            return Outcome(ok: false, error: "background runner disabled", jobID: nil)
        }
        let jobID = JobStore.shared.start(
            title: "Background: \(taskName)",
            kind: .scheduled,
            detail: String(trimmed.prefix(140)),
            source: "background",
            traceID: traceID)
        isBusy = true

        let spec = ResidentJobSpec(id: jobID, kind: .agent, origin: origin,
                                   title: "Background: \(taskName)",
                                   prompt: trimmed)
        let checkpoint = JobCheckpoint(jobID: jobID, kind: .agent,
                                       phase: .running, updatedAt: Date())
        ResidentJobStore.shared.upsert(spec)
        ResidentJobStore.shared.updateCheckpoint(checkpoint)
        guard ResidentJobStore.shared.claimLease(for: jobID) else {
            refreshBusy()
            return Outcome(ok: false, error: "another Desire instance owns this job", jobID: jobID)
        }

        let manager = makeHeadlessManager(for: spec)
        let surface = WindowToolSurface(app: app, tabManager: manager)
        let session = AgentSessionStore(preference: app.aiPreference,
                                        conversationStore: app.conversationStore,
                                        registerAsWindow: false)
        session.configure(with: surface)
        // 后台永远从"变更前确认"开始；用户的全权档不适用于无人值守。
        session.accessLevel = .confirmChanges
        let usageStartPrompt = session.usagePromptTokens
        let usageStartCompletion = session.usageCompletionTokens

        let run = Run(jobID: jobID, spec: spec, checkpoint: checkpoint,
                      session: session, manager: manager)
        runs[jobID] = run
        installToolObserver(on: session, run: run)
        startLeaseHeartbeat(run: run)

        run.approvalWatch = session.$pendingApproval.sink { [weak self] pending in
            Task { @MainActor [weak self] in
                self?.handleApprovalChange(jobID: jobID, pending: pending)
            }
        }
        startWatchdog(run: run, jobID: jobID, label: "background run")

        let outcome: AgentSessionStore.TurnOutcome = await withCheckedContinuation { continuation in
            run.continuation = continuation
            session.deliverScheduled(trimmed, from: taskName) { [weak run] turnOutcome in
                run?.settle(turnOutcome)
            }
            var updated = spec
            updated.conversationID = session.conversationId
            _ = ResidentJobStore.shared.upsert(updated)
        }
        let promptTokens = max(0, session.usagePromptTokens - usageStartPrompt)
        let completionTokens = max(0, session.usageCompletionTokens - usageStartCompletion)
        cleanup(jobID, outcome: outcome)
        return Outcome(ok: outcome.success, error: outcome.error, jobID: jobID,
                       promptTokens: promptTokens, completionTokens: completionTokens)
    }

    /// 从持久化 spec/检查点续跑（v0.9.13 ②-1）：加载隐藏会话，
    /// 只从最后一个完成的工具边界继续；需要审批时停在 needsApproval。
    func resume(_ spec: ResidentJobSpec) async -> Outcome {
        guard isEnabled else {
            return Outcome(ok: false, error: "background runner disabled", jobID: spec.id)
        }
        guard let app = AppState.live else {
            return Outcome(ok: false, error: "app state not ready", jobID: spec.id)
        }
        guard let conversationID = spec.conversationID else {
            return Outcome(ok: false, error: "no persisted conversation", jobID: spec.id)
        }
        guard await waitForSlot() else {
            return Outcome(ok: false, error: "background runner disabled", jobID: spec.id)
        }
        guard let stored = ResidentJobStore.shared.checkpoint(for: spec.id) else {
            return Outcome(ok: false, error: "no checkpoint", jobID: spec.id)
        }
        let jobID = spec.id
        isBusy = true
        JobStore.shared.update(jobID, state: .running,
                               detail: "resuming after interruption")
        guard ResidentJobStore.shared.claimLease(for: jobID) else {
            refreshBusy()
            return Outcome(ok: false, error: "another Desire instance owns this job", jobID: jobID)
        }

        let manager = makeHeadlessManager(for: spec)
        let surface = WindowToolSurface(app: app, tabManager: manager)
        let session = AgentSessionStore(preference: app.aiPreference,
                                        conversationStore: app.conversationStore,
                                        registerAsWindow: false)
        session.configure(with: surface)
        session.accessLevel = .confirmChanges
        session.loadConversation(conversationID)
        let usageStartPrompt = session.usagePromptTokens
        let usageStartCompletion = session.usageCompletionTokens

        let run = Run(jobID: jobID, spec: spec, checkpoint: stored,
                      session: session, manager: manager)
        runs[jobID] = run
        installToolObserver(on: session, run: run)
        startLeaseHeartbeat(run: run)
        run.approvalWatch = session.$pendingApproval.sink { [weak self] pending in
            Task { @MainActor [weak self] in
                self?.handleApprovalChange(jobID: jobID, pending: pending)
            }
        }
        startWatchdog(run: run, jobID: jobID, label: "background resume")

        let outcome: AgentSessionStore.TurnOutcome = await withCheckedContinuation { continuation in
            run.continuation = continuation
            session.addTurnFinishHandler { [weak run] turnOutcome in
                run?.settle(turnOutcome)
            }
            let started = session.hasInterruptedTurn
                ? session.resumeInterruptedTurn(origin: .system)
                : session.resumeLastPrompt(origin: .system)
            guard started else {
                run.settle(AgentSessionStore.TurnOutcome(
                    success: false, error: "nothing to resume in the hidden conversation"))
                return
            }
        }
        let promptTokens = max(0, session.usagePromptTokens - usageStartPrompt)
        let completionTokens = max(0, session.usageCompletionTokens - usageStartCompletion)
        cleanup(jobID, outcome: outcome)
        return Outcome(ok: outcome.success, error: outcome.error, jobID: jobID,
                       promptTokens: promptTokens, completionTokens: completionTokens)
    }

    /// 常驻 headless 管理器：沿用创建时捕获的档案/容器（G2）。
    private func makeHeadlessManager(for spec: ResidentJobSpec) -> TabManager {
        let knownProfiles = Set(ProfileStore.shared.profiles.map(\.id))
        let knownContainers = Set(ContainerStore.shared.containers.map(\.id))
        let resolution = ResidentProfileCore.resolve(
            profileID: spec.profileID, containerID: spec.containerID,
            knownProfiles: knownProfiles, knownContainers: knownContainers)
        let manager = TabManager(headless: true)
        manager.profileID = resolution.profileID
        if let profileID = resolution.profileID {
            manager.profileDataStore = ProfileStore.shared.dataStore(for: profileID)
        }
        manager.defaultContainerID = resolution.containerID
        manager.addTab(url: "about:blank")
        if resolution.isFallback {
            Log.agent.warning("resident profile fallback: \(resolution.reason ?? "", privacy: .public) job=\(spec.id.uuidString.prefix(8), privacy: .public)")
        }
        return manager
    }

    /// 逐工具检查点/副作用账本（N1）：只在常驻 runner 的会话上安装。
    /// v0.9.15 ④-1：无进展看门狗（不是总墙钟）。待批准时暂停，硬上限保底。
    private func startWatchdog(run: Run, jobID: UUID, label: String) {
        run.startedAt = Date()
        run.lastActivityAt = Date()
        run.timeoutTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self,
                      let current = self.runs[jobID], current === run else { return }
                let action = ResidentRunWatchdogCore.evaluate(
                    .init(startedAt: run.startedAt,
                          lastActivityAt: run.lastActivityAt,
                          now: Date(),
                          needsApproval: run.needsApproval),
                    config: self.watchdogConfig)
                if case .kill(let reason) = action {
                    run.session.cancel()
                    run.settle(AgentSessionStore.TurnOutcome(
                        success: false,
                        error: "\(label) stopped: \(reason)"))
                    return
                }
            }
        }
    }

    private func installToolObserver(on session: AgentSessionStore, run: Run) {
        session.toolExecutionObserver = { [weak run] event in
            guard let run else { return }
            run.lastActivityAt = Date()
            switch event {
            case .started(let call, let risk):
                let pending = JobCheckpoint.PendingCall(
                    id: call.id, name: call.function.name,
                    argsDigest: SideEffectLedgerCore.argsHash(
                        tool: call.function.name, args: call.function.arguments))
                let checkpoint = JobCheckpointCore.started(run.checkpoint, call: pending)
                run.checkpoint = checkpoint
                ResidentJobStore.shared.updateCheckpoint(checkpoint)
                let entry = SideEffectLedgerCore.started(
                    callID: call.id, tool: call.function.name,
                    args: call.function.arguments)
                ResidentJobStore.shared.appendLedger(entry)
                if risk != .readonly {
                    // 副作用工具的 started 必须在真正执行前落盘（updateCheckpoint 是
                    // 原子直写；见 ResidentJobStore）。
                    ResidentJobStore.shared.updateCheckpoint(checkpoint)
                }
            case .finished(let call, let result):
                let checkpoint = JobCheckpointCore.completed(
                    run.checkpoint, callID: call.id,
                    digest: String(OutboundCore.contentHash(
                        recipients: [], subject: nil, body: result,
                        actionName: call.function.name, host: nil).prefix(32)),
                    sideEffect: ToolRisk.classify(call.function.name) != .readonly)
                run.checkpoint = checkpoint
                ResidentJobStore.shared.updateCheckpoint(checkpoint)
                let entry = SideEffectLedgerEntry(
                    callID: call.id, tool: call.function.name,
                    argsHash: SideEffectLedgerCore.argsHash(
                        tool: call.function.name, args: call.function.arguments),
                    status: .completed)
                ResidentJobStore.shared.appendLedger(entry)
            }
        }
    }

    private func startLeaseHeartbeat(run: Run) {
        run.leaseTask = Task { @MainActor [weak self, weak run] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self, let run, self.runs[run.jobID] != nil else { return }
                ResidentJobStore.shared.heartbeatLease(for: run.jobID)
            }
        }
    }

    /// Jobs 面板/桥批准或拒绝后台作业的审批。
    @discardableResult
    func resolveApproval(jobID: UUID, decision: ApprovalDecision) -> Bool {
        if let run = runs[jobID], run.session.pendingApproval != nil {
            run.approvalTimeoutTask?.cancel()
            run.approvalTimeoutTask = nil
            run.session.resolveApproval(decision)
            JobStore.shared.update(jobID, state: .running,
                                   detail: "approval \(decision == .deny ? "denied" : "granted") — continuing")
            return true
        }
        // N2：进程重启后没有内存 Run，但检查点/会话还在——从恢复的待批快照继续。
        guard let spec = ResidentJobStore.shared.spec(for: jobID),
              let checkpoint = ResidentJobStore.shared.checkpoint(for: jobID),
              checkpoint.phase == .needsApproval,
              spec.conversationID != nil else { return false }
        Task { @MainActor [weak self] in
            await self?.resumeAfterApproval(spec: spec, allow: decision != .deny)
        }
        return true
    }

    /// 重启后继续一个 `.needsApproval` 作业：加载隐藏会话，应用恢复的审批快照，
    /// 再从断点续跑（N2）。
    private func resumeAfterApproval(spec: ResidentJobSpec, allow: Bool) async {
        guard let app = AppState.live,
              let conversationID = spec.conversationID else { return }
        guard await waitForSlot() else { return }
        let jobID = spec.id
        isBusy = true
        guard ResidentJobStore.shared.claimLease(for: jobID) else {
            refreshBusy()
            return
        }
        let manager = makeHeadlessManager(for: spec)
        let surface = WindowToolSurface(app: app, tabManager: manager)
        let session = AgentSessionStore(preference: app.aiPreference,
                                        conversationStore: app.conversationStore,
                                        registerAsWindow: false)
        session.configure(with: surface)
        session.accessLevel = .confirmChanges
        session.loadConversation(conversationID)
        var checkpoint = ResidentJobStore.shared.checkpoint(for: jobID)
            ?? JobCheckpoint(jobID: jobID, kind: .agent, phase: .running)
        checkpoint.phase = .running
        checkpoint.pendingCall = nil
        checkpoint.updatedAt = Date()
        ResidentJobStore.shared.updateCheckpoint(checkpoint)
        let run = Run(jobID: jobID, spec: spec, checkpoint: checkpoint,
                      session: session, manager: manager)
        runs[jobID] = run
        installToolObserver(on: session, run: run)
        startLeaseHeartbeat(run: run)
        let outcome: AgentSessionStore.TurnOutcome = await withCheckedContinuation { continuation in
            run.continuation = continuation
            session.addTurnFinishHandler { [weak run] turnOutcome in
                run?.settle(turnOutcome)
            }
            guard session.recoveredApproval != nil else {
                run.settle(AgentSessionStore.TurnOutcome(
                    success: false, error: "no recovered approval snapshot"))
                return
            }
            session.resolveRecoveredApproval(allow: allow, origin: .system)
        }
        cleanup(jobID, outcome: outcome)
    }

    var pendingApprovalJobIDs: [UUID] {
        runs.compactMap { $0.value.session.pendingApproval != nil ? $0.key : nil }
    }

    // MARK: - 内部

    private func handleApprovalChange(jobID: UUID, pending: PendingToolApproval?) {
        guard let run = runs[jobID] else { return }
        run.needsApproval = pending != nil
        run.lastActivityAt = Date()
        guard let pending else {
            run.approvalTimeoutTask?.cancel()
            run.approvalTimeoutTask = nil
            var checkpoint = run.checkpoint
            if checkpoint.phase == .needsApproval {
                checkpoint.phase = .running
                checkpoint.pendingCall = nil
                checkpoint.updatedAt = Date()
                run.checkpoint = checkpoint
                ResidentJobStore.shared.updateCheckpoint(checkpoint)
            }
            return
        }
        var checkpoint = run.checkpoint
        checkpoint.phase = .needsApproval
        checkpoint.pendingCall = JobCheckpoint.PendingCall(
            id: pending.toolCall.id,
            name: pending.toolCall.function.name,
            argsDigest: SideEffectLedgerCore.argsHash(
                tool: pending.toolCall.function.name,
                args: pending.toolCall.function.arguments))
        checkpoint.updatedAt = Date()
        run.checkpoint = checkpoint
        ResidentJobStore.shared.updateCheckpoint(checkpoint)
        if run.spec.origin.isUnattended {
            // 无人值守不自动拒绝：停在待批准，用户回到前台再处理。
            JobStore.shared.update(
                jobID, state: .needsApproval,
                detail: "waiting for your approval: \(pending.toolCall.function.name)")
            ProactiveNotificationStore.shared.deliverJob(
                title: "Desire needs approval",
                body: "\(run.spec.title) is waiting for your approval.",
                tier: .urgent, jobID: jobID, artifact: nil)
            return
        }
        JobStore.shared.update(
            jobID, state: .needsApproval,
            detail: "waiting for approval: \(pending.toolCall.function.name) — approve in Jobs or it is denied in \(Int(approvalTimeout))s")
        run.approvalTimeoutTask?.cancel()
        run.approvalTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.approvalTimeout ?? 120))
            guard !Task.isCancelled, let self, let run = self.runs[jobID],
                  run.session.pendingApproval != nil else { return }
            run.session.resolveApproval(.deny)
            JobStore.shared.update(jobID, state: .running,
                                   detail: "approval timed out — denied, continuing without it")
        }
    }

    private func cleanup(_ jobID: UUID, outcome: AgentSessionStore.TurnOutcome) {
        guard let run = runs.removeValue(forKey: jobID) else { return }
        run.approvalWatch?.cancel()
        run.approvalTimeoutTask?.cancel()
        run.timeoutTask?.cancel()
        run.leaseTask?.cancel()
        ResidentJobStore.shared.releaseLease(for: jobID)
        refreshBusy()
        releaseSlot()
        var checkpoint = run.checkpoint
        if outcome.success {
            checkpoint = JobCheckpointCore.completed(checkpoint)
            JobStore.shared.finish(jobID, state: .done,
                                   receipt: "Background run finished.")
        } else if checkpoint.phase == .needsApproval {
            // 保留检查点与会话，等用户批准后从同一会话恢复。
            JobStore.shared.update(jobID, state: .needsApproval,
                                   detail: "waiting for your approval")
        } else {
            checkpoint = JobCheckpointCore.failed(
                checkpoint, reason: outcome.error ?? "background run failed")
            JobStore.shared.finish(jobID, state: .failed,
                                   error: outcome.error ?? "background run failed")
        }
        ResidentJobStore.shared.updateCheckpoint(checkpoint)
        ResidentJobStore.shared.releaseLease(for: jobID)

        // 成功/明确失败：隐藏会话仍清掉，避免污染正常会话列表。
        // 待批准/中断：保留会话，检查点续跑需要它。
        let keepConversation = !outcome.success && checkpoint.phase == .needsApproval
        guard !keepConversation else { return }
        let hiddenConversationID = run.session.conversationId
        run.session.clear(summarizeMemory: false)
        if let hiddenConversationID, let app = AppState.live {
            app.conversationStore.delete(hiddenConversationID)
        }
    }
}
