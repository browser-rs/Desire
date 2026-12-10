import Combine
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
    }

    private final class Run {
        let jobID: UUID
        let spec: ResidentJobSpec
        let session: AgentSessionStore
        let manager: TabManager
        var checkpoint: JobCheckpoint
        var approvalWatch: AnyCancellable?
        var approvalTimeoutTask: Task<Void, Never>?
        var timeoutTask: Task<Void, Never>?
        var continuation: CheckedContinuation<AgentSessionStore.TurnOutcome, Never>?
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
    private var currentJobID: UUID?

    private init() {}

    // MARK: - 配置

    var isEnabled: Bool {
        AppPrefs.defaults.object(forKey: "agent.background.enabled") as? Bool ?? true
    }

    var wallClockTimeout: TimeInterval {
        let raw = AppPrefs.defaults.double(forKey: "agent.background.timeoutSeconds")
        return raw > 0 ? raw : 600
    }

    var approvalTimeout: TimeInterval {
        let raw = AppPrefs.defaults.double(forKey: "agent.background.approvalSeconds")
        return raw > 0 ? raw : 120
    }

    // MARK: - 运行

    func run(prompt: String, taskName: String,
             origin: ResidentJobSpec.Origin = .scheduled) async -> Outcome {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Outcome(ok: false, error: "empty prompt", jobID: nil)
        }
        guard isEnabled else {
            return Outcome(ok: false, error: "background runner disabled", jobID: nil)
        }
        guard currentJobID == nil else {
            return Outcome(ok: false, error: "another background job is running", jobID: nil)
        }
        guard let app = AppState.live else {
            return Outcome(ok: false, error: "app state not ready", jobID: nil)
        }

        let jobID = JobStore.shared.start(
            title: "Background: \(taskName)",
            kind: .scheduled,
            detail: String(trimmed.prefix(140)),
            source: "background")
        currentJobID = jobID
        isBusy = true

        let spec = ResidentJobSpec(id: jobID, kind: .agent, origin: origin,
                                   title: "Background: \(taskName)",
                                   prompt: trimmed)
        let checkpoint = JobCheckpoint(jobID: jobID, kind: .agent,
                                       phase: .running, updatedAt: Date())
        ResidentJobStore.shared.upsert(spec)
        ResidentJobStore.shared.updateCheckpoint(checkpoint)
        _ = ResidentJobStore.shared.claimLease(for: jobID)

        let manager = TabManager(headless: true)
        manager.addTab(url: "about:blank")
        let surface = WindowToolSurface(app: app, tabManager: manager)
        let session = AgentSessionStore(preference: app.aiPreference,
                                        conversationStore: app.conversationStore,
                                        registerAsWindow: false)
        session.configure(with: surface)
        // 后台永远从"变更前确认"开始；用户的全权档不适用于无人值守。
        session.accessLevel = .confirmChanges

        let run = Run(jobID: jobID, spec: spec, checkpoint: checkpoint,
                      session: session, manager: manager)
        runs[jobID] = run

        run.approvalWatch = session.$pendingApproval.sink { [weak self] pending in
            Task { @MainActor [weak self] in
                self?.handleApprovalChange(jobID: jobID, pending: pending)
            }
        }
        run.timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.wallClockTimeout ?? 600))
            guard !Task.isCancelled, let self, let run = self.runs[jobID] else { return }
            run.session.cancel()
            run.settle(AgentSessionStore.TurnOutcome(success: false,
                                   error: "background run timed out"))
        }

        let outcome: AgentSessionStore.TurnOutcome = await withCheckedContinuation { continuation in
            run.continuation = continuation
            session.deliverScheduled(trimmed, from: taskName) { [weak run] turnOutcome in
                run?.settle(turnOutcome)
            }
            var updated = spec
            updated.conversationID = session.conversationId
            _ = ResidentJobStore.shared.upsert(updated)
        }
        cleanup(jobID, outcome: outcome)
        return Outcome(ok: outcome.success, error: outcome.error, jobID: jobID)
    }

    /// 从持久化 spec/检查点续跑（v0.9.13 ②-1）：加载隐藏会话，
    /// 只从最后一个完成的工具边界继续；需要审批时停在 needsApproval。
    func resume(_ spec: ResidentJobSpec) async -> Outcome {
        guard isEnabled else {
            return Outcome(ok: false, error: "background runner disabled", jobID: spec.id)
        }
        guard currentJobID == nil else {
            return Outcome(ok: false, error: "another background job is running", jobID: spec.id)
        }
        guard let app = AppState.live else {
            return Outcome(ok: false, error: "app state not ready", jobID: spec.id)
        }
        guard let conversationID = spec.conversationID else {
            return Outcome(ok: false, error: "no persisted conversation", jobID: spec.id)
        }
        guard let stored = ResidentJobStore.shared.checkpoint(for: spec.id) else {
            return Outcome(ok: false, error: "no checkpoint", jobID: spec.id)
        }
        let jobID = spec.id
        currentJobID = jobID
        isBusy = true
        JobStore.shared.update(jobID, state: .running,
                               detail: "resuming after interruption")
        _ = ResidentJobStore.shared.claimLease(for: jobID)

        let manager = TabManager(headless: true)
        manager.addTab(url: "about:blank")
        let surface = WindowToolSurface(app: app, tabManager: manager)
        let session = AgentSessionStore(preference: app.aiPreference,
                                        conversationStore: app.conversationStore,
                                        registerAsWindow: false)
        session.configure(with: surface)
        session.accessLevel = .confirmChanges
        session.loadConversation(conversationID)

        let run = Run(jobID: jobID, spec: spec, checkpoint: stored,
                      session: session, manager: manager)
        runs[jobID] = run
        run.approvalWatch = session.$pendingApproval.sink { [weak self] pending in
            Task { @MainActor [weak self] in
                self?.handleApprovalChange(jobID: jobID, pending: pending)
            }
        }
        run.timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.wallClockTimeout ?? 600))
            guard !Task.isCancelled, let self, let run = self.runs[jobID] else { return }
            run.session.cancel()
            run.settle(AgentSessionStore.TurnOutcome(success: false,
                                   error: "background resume timed out"))
        }

        let outcome: AgentSessionStore.TurnOutcome = await withCheckedContinuation { continuation in
            run.continuation = continuation
            session.addTurnFinishHandler { [weak run] turnOutcome in
                run?.settle(turnOutcome)
            }
            let started = session.hasInterruptedTurn
                ? session.resumeInterruptedTurn()
                : session.resumeLastPrompt()
            guard started else {
                run.settle(AgentSessionStore.TurnOutcome(
                    success: false, error: "nothing to resume in the hidden conversation"))
                return
            }
        }
        cleanup(jobID, outcome: outcome)
        return Outcome(ok: outcome.success, error: outcome.error, jobID: jobID)
    }

    /// Jobs 面板/桥批准或拒绝后台作业的审批。
    @discardableResult
    func resolveApproval(jobID: UUID, decision: ApprovalDecision) -> Bool {
        guard let run = runs[jobID], run.session.pendingApproval != nil else { return false }
        run.approvalTimeoutTask?.cancel()
        run.approvalTimeoutTask = nil
        run.session.resolveApproval(decision)
        JobStore.shared.update(jobID, state: .running,
                               detail: "approval \(decision == .deny ? "denied" : "granted") — continuing")
        return true
    }

    var pendingApprovalJobIDs: [UUID] {
        runs.compactMap { $0.value.session.pendingApproval != nil ? $0.key : nil }
    }

    // MARK: - 内部

    private func handleApprovalChange(jobID: UUID, pending: PendingToolApproval?) {
        guard let run = runs[jobID] else { return }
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
        if currentJobID == jobID {
            currentJobID = nil
            isBusy = false
        }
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
