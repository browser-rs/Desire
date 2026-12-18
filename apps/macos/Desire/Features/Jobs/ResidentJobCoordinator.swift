import Combine
import Foundation

/// 常驻作业协调器（v0.9.13 ②-1/④-1）。
///
/// 只负责“启动时接管、退出时交接、隐藏实例里按序续跑”；
/// 真正执行仍在 `BackgroundAgentRunner`，状态真相在 `ResidentJobStore`。
@MainActor
final class ResidentJobCoordinator: ObservableObject {
    static let shared = ResidentJobCoordinator()

    @Published private(set) var lastResumeError: String?
    @Published private(set) var lastResumeAt: Date?
    private var resuming = false

    var isWorking: Bool { resuming }

    private init() {}

    /// 启动后调用：清理租约/检查点，自动续可续作业；需要用户点的发通知。
    func applicationDidLaunch() {
        let candidates = ResidentJobStore.shared.reconcileAtLaunch()
        for spec in candidates {
            guard let checkpoint = ResidentJobStore.shared.checkpoint(for: spec.id) else { continue }
            switch ResidentJobCore.resumeDecision(spec: spec, checkpoint: checkpoint) {
            case .autoResume:
                continue
            case .needsUserResume:
                ProactiveNotificationStore.shared.deliverJob(
                    title: "Desire has work to resume",
                    body: "\\(spec.title) was interrupted and needs your approval to continue.",
                    tier: .urgent, jobID: spec.id, artifact: nil)
            case .doNotResume:
                continue
            }
        }
        Task { await resumePending() }
    }

    /// 队列暂停状态变化（v0.9.38 W-10）：恢复时唤醒等待者并触发接管；
    /// 暂停时不启动新条目，已在运行的不受影响。
    func queuePauseChanged() {
        guard !ResidentQueueStore.shared.isPaused else { return }
        BackgroundAgentRunner.shared.wakeQueueWaiters()
        if !resuming {
            Task { await resumePending() }
        }
    }

    /// 隐藏唤醒实例：按序接管可自动续的作业（一次一个）。
    func resumePending() async {
        guard !resuming else { return }
        resuming = true
        defer { resuming = false }

        await adoptPersistedQueue()
        await drainEvents()

        let specs = ResidentJobStore.shared.specs
        let autoSpecs = specs.filter { spec in
            guard let checkpoint = ResidentJobStore.shared.checkpoint(for: spec.id) else {
                return false
            }
            if case .autoResume = ResidentJobCore.resumeDecision(
                spec: spec, checkpoint: checkpoint) {
                return true
            }
            return false
        }
        let limit = BackgroundAgentRunner.shared.maxConcurrent
        await withTaskGroup(of: Void.self) { group in
            for spec in autoSpecs.prefix(limit) {
                group.addTask { @MainActor [weak self] in
                    self?.lastResumeAt = Date()
                    let outcome = await BackgroundAgentRunner.shared.resume(spec)
                    if !outcome.ok {
                        self?.lastResumeError = outcome.error
                    }
                }
            }
            await group.waitForAll()
        }
    }

    /// 接管上次退出时还在排队的回合（v0.9.17 ④-1；v0.9.36 W-04 条目级 claim）：
    /// 先 claim（O_EXCL）再运行；只有 runner 已持久化 job spec（jobID 非 nil）才从
    /// 队列移除并完成 claim，否则释放 claim 保留 queued；运行中的作业由既有
    /// checkpoint/ledger 恢复，绝不因重启重复执行。
    private func adoptPersistedQueue() async {
        guard BackgroundAgentRunner.shared.isEnabled,
              !ResidentQueueStore.shared.isPaused else { return }
        let entries = ResidentQueueStore.shared.ordered()
        guard !entries.isEmpty else { return }
        let ownerPID = ResidentJobStore.shared.ownerPID
        let bootID = ResidentJobStore.shared.bootID
        var claimed: [(ResidentQueueStore.Entry, ResidentQueueTakeoverCore.Claim)] = []
        for entry in entries {
            if let claim = ResidentQueueStore.shared.claimEntry(
                entry.id, ownerPID: ownerPID, bootID: bootID) {
                _ = ResidentQueueStore.shared.markRunning(
                    entry.id, ownerPID: ownerPID, bootID: bootID)
                claimed.append((entry, claim))
            }
        }
        guard !claimed.isEmpty else { return }
        let store = ResidentQueueStore.shared
        await withTaskGroup(of: Void.self) { group in
            for (entry, _) in claimed {
                group.addTask { @MainActor [weak self] in
                    let origin = ResidentJobSpec.Origin(rawValue: entry.originRaw) ?? .background
                    let outcome = await BackgroundAgentRunner.shared.run(
                        prompt: entry.prompt, taskName: entry.taskName,
                        origin: origin, priority: entry.priority,
                        enqueuedAt: entry.enqueuedAt)
                    if outcome.jobID != nil {
                        _ = store.complete(entry.id, ownerPID: ownerPID, bootID: bootID)
                    } else {
                        store.releaseClaim(entry.id, ownerPID: ownerPID, bootID: bootID)
                    }
                    self?.lastResumeAt = Date()
                }
            }
            await group.waitForAll()
        }
    }

    /// 隐藏实例 drain DPP 事件：off/draft 只记录/通知，auto 才跑无人值守回合；
    /// 出站/购买由 runner 的 `.system` 来源直接拒绝。
    private func drainEvents() async {
        let pending = Array(DPPEventJournalStore.shared.pending().prefix(DPPEventResidentCore.maxBatch))
        guard !pending.isEmpty else { return }
        let now = Date()
        var autoRuns = 0
        for record in pending {
            let mode = PageEventHub.shared.mode(for: record.host)
            let decision = DPPEventResidentCore.decide(
                mode: mode, eventAge: now.timeIntervalSince(record.observedAt))
            switch decision {
            case .runUnattended:
                // N7：单次唤醒最多 2 个自动回合；同一 host 每天最多 5 个；
                // token 预算按 host 持久化。
                guard autoRuns < 2, autoEventCountToday(host: record.host, now: now) < 5 else {
                    continue
                }
                guard CostBudgetMonitor.gate() == nil,
                      case .allow = DPPEventBudgetStore.shared.decision(host: record.host) else {
                    continue
                }
                autoRuns += 1
                let detail = Dictionary(uniqueKeysWithValues: record.detail
                    .split(separator: "&").compactMap { pair -> (String, String)? in
                        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                        guard parts.count == 2 else { return nil }
                        return (parts[0], parts[1])
                    })
                let fence = EventFenceCore.fence(host: record.host,
                                                event: record.event, detail: detail)
                let effectiveMode = fence.shouldDraft
                    ? PageEventPolicy.modeDraft : mode
                let prompt = PageEventPolicy.eventPrompt(
                    host: record.host, eventName: record.event, detail: detail,
                    timestamp: record.observedAt, mode: effectiveMode,
                    warning: fence.warning)
                let outcome = await BackgroundAgentRunner.shared.run(
                    prompt: prompt, taskName: "DPP event \(record.event)",
                    origin: .event)
                DPPEventBudgetStore.shared.record(
                    host: record.host,
                    prompt: outcome.promptTokens,
                    completion: outcome.completionTokens,
                    now: now)
                // 失败不标 delivered：attempts 记录后下次唤醒可重试，超过上限进死信。
                let checkpoint = outcome.jobID.flatMap {
                    ResidentJobStore.shared.checkpoint(for: $0)
                }
                if outcome.ok || checkpoint?.phase == .needsApproval {
                    DPPEventJournalStore.shared.markDelivered([record.id])
                } else {
                    DPPEventJournalStore.shared.markAttempt([record.id])
                    if DPPEventJournalStore.shared.deadLetters().contains(where: { $0.id == record.id }) {
                        ProactiveNotificationStore.shared.deliverJob(
                            title: "DPP event delivery failed",
                            body: "\(record.event) on \(record.host) failed 3 times; open the event journal to retry.",
                            tier: .urgent, jobID: record.id, artifact: nil)
                    }
                }
            case .queueDraft:
                ProactiveNotificationStore.shared.deliverJob(
                    title: "DPP event ready",
                    body: "\(record.event) on \(record.host) — open Desire to review.",
                    tier: .routine, jobID: record.id, artifact: nil)
                DPPEventJournalStore.shared.markDelivered([record.id])
            case .recordOnly, .drop:
                DPPEventJournalStore.shared.markDelivered([record.id])
            }
        }
    }

    private func autoEventCountToday(host: String, now: Date) -> Int {
        let calendar = Calendar.current
        return DPPEventJournalStore.shared.records.filter {
            $0.host == host && $0.deliveredAt.map { calendar.isDate($0, inSameDayAs: now) } == true
        }.count
    }

    /// 退出前交接：把在跑检查点标 interrupted/unknown，并让 wake 重算。
    func handoffAtQuit() {
        ResidentJobStore.shared.handoffAtQuit()
        ScheduledWakeController.shared.refresh()
    }

    /// 离开期间汇总（v0.9.14 ④-1）：按检查点阶段分组，只给标题/工具摘要，
    /// 不给提示词或页面正文。
    func awaySummary() -> [String: Any] {
        let store = ResidentJobStore.shared
        var buckets: [String: Int] = [:]
        var rows: [[String: Any]] = []
        for spec in store.specs {
            let checkpoint = store.checkpoint(for: spec.id)
            let phase = checkpoint?.phase.rawValue ?? "none"
            buckets[phase, default: 0] += 1
            var row: [String: Any] = [
                "id": spec.id.uuidString,
                "title": spec.title,
                "origin": spec.origin.rawValue,
                "phase": phase,
                "updatedAt": (checkpoint?.updatedAt ?? spec.updatedAt).timeIntervalSince1970,
            ]
            if let pending = checkpoint?.pendingCall {
                row["pendingTool"] = pending.name
                row["pendingArgsDigest"] = pending.argsDigest
            }
            rows.append(row)
        }
        rows.sort { ($0["updatedAt"] as? Double ?? 0) > ($1["updatedAt"] as? Double ?? 0) }
        return [
            "running": buckets["running", default: 0],
            "needsApproval": buckets["needsApproval", default: 0],
            "interrupted": buckets["interrupted", default: 0]
                + buckets["unknown", default: 0],
            "completed": buckets["completed", default: 0],
            "failed": buckets["failed", default: 0],
            "deadLetters": DPPEventJournalStore.shared.deadLetters().count,
            "redacted": ProactiveNotificationStore.shared.policy.previewsRedacted,
            "jobs": rows,
            "unknownSideEffects": unknownSideEffectRows(),
        ]
    }

    private func unknownSideEffectRows() -> [[String: Any]] {
        ResidentJobStore.shared.unknownRecoveryItems.map { item in
            var row: [String: Any] = [
                "callID": item.callID,
                "tool": item.tool,
                "argsDigest": item.argsDigest,
                "status": item.status,
                "reason": item.reason.rawValue,
                "guidance": item.guidance,
                "updatedAt": item.updatedAt.timeIntervalSince1970,
            ]
            if let jobID = item.jobID { row["jobID"] = jobID }
            if let title = item.jobTitle { row["jobTitle"] = title }
            return row
        }
    }

    func bridgeState() -> [String: Any] {
        let store = ResidentJobStore.shared
        let specs = store.specs
        let needsApproval = specs.filter {
            store.checkpoint(for: $0.id)?.phase == .needsApproval
        }
        let interrupted = specs.filter {
            store.checkpoint(for: $0.id)?.phase == .interrupted
        }
        return [
            "specs": specs.count,
            "checkpoints": store.checkpoints.count,
            "leases": store.leases.count,
            "needsApproval": needsApproval.count,
            "interrupted": interrupted.count,
            "lastResumeAt": lastResumeAt?.timeIntervalSince1970 ?? NSNull(),
            "lastResumeError": lastResumeError ?? "",
            "nextResume": ResidentJobStore.shared.nextResumeFire()?.timeIntervalSince1970 ?? NSNull(),
            "pendingApprovalJobIDs": BackgroundAgentRunner.shared.pendingApprovalJobIDs.map(\.uuidString),
            "maxConcurrent": BackgroundAgentRunner.shared.maxConcurrent,
            "running": BackgroundAgentRunner.shared.runningCount,
            "queued": ResidentQueueStore.shared.entries.count,
            "queue": ResidentQueueStore.shared.statusRows(),
            "unknownSideEffects": unknownSideEffectRows(),
            "unknownSideEffectCount": ResidentJobStore.shared.unknownRecoveryItems.count,
        ]
    }
}
