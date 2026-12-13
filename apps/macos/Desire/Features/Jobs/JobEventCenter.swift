import Foundation
import os

/// 后台任务终态的唯一交付口（v0.8.39）。
///
/// 规则：
/// - 被 watcher 覆盖的任务**不**单独发备注/通知，等组 watcher 汇总一次；
/// - 未被覆盖的命令任务，完成时给发起会话写备注 + 系统通知；
/// - 组 watcher 全部终态后写一条汇总备注 + 一次通知；`resume` 模式在会话
///   空闲时再起一轮“汇报结果”的短回合（每组一次）。
/// - 所有路径都只处理终态；重复调用由 runner 的完成闸与 watcher deliveredAt 挡住。
@MainActor
final class JobEventCenter {
    static let shared = JobEventCenter()

    private init() {}

    /// 任务刚进入终态时调用（JobStore 已写好 state/exitCode/artifact）。
    func recordTerminal(jobID: UUID) {
        guard let job = JobStore.shared.job(id: jobID), job.isTerminal else { return }
        // 作业链推进（v0.8.57 批 2）：先于通知交付——链的下一步要立刻起。
        JobChainRunner.shared.jobDidFinish(jobID: jobID)
        // 排队命令的依赖可能正是任意 kind 的作业（office/video/research）：
        // 终态一到就重新看队列（v0.9.2 件 7）。此前只有命令自己的 finish
        // 会 drain，跨类型依赖会一直等到某个无关命令结束。
        BackgroundCommandStore.shared.drainQueue()
        let watched = JobWatchStore.shared.active.contains {
            $0.jobIDs.contains(jobID.uuidString)
        }
        if !watched {
            deliverIndividual(job)
        }
        let deliveries = JobWatchStore.shared.evaluate(jobs: JobStore.shared.allJobs)
        for delivery in deliveries {
            deliverGroup(delivery)
        }
    }

    /// 启动/重启时补交付已终态但 watcher 还挂着的任务（例如 app 重启后
    /// 命令被标 interrupted）。也清理已删会话的 watcher。
    func reconcileAtLaunch() {
        // 作业链（v0.9.21 ④-1）：落盘时还在跑的链对账——此时步骤作业的中断标记已写好。
        JobChainRunner.shared.reconcileAtLaunch()
        // 重启前排队的命令：依赖可能已在盘上满足，补一次 drain（v0.9.2 件 7）。
        BackgroundCommandStore.shared.drainQueue()
        for watch in JobWatchStore.shared.watches where !watch.isDone {
            if let conversationID = watch.conversationID,
               !conversationExists(conversationID) {
                JobWatchStore.shared.remove(watch.id)
            }
        }
        let deliveries = JobWatchStore.shared.evaluate(jobs: JobStore.shared.allJobs)
        for delivery in deliveries {
            deliverGroup(delivery)
        }
    }

    // MARK: - 作业链（v0.9.21 ④-1）

    /// 链停住：往发起会话写一条备注——停在哪、为什么、怎么续。失败步骤自己的作业
    /// 摘要另有备注与通知（`deliverIndividual`），这里只补链这一层。
    func recordChainStopped(_ run: JobChainRun, stepIndex: Int) {
        guard let conversationID = run.conversationID else { return }
        appendNote(String(localized: "Chain “\(run.name)” stopped at step \(stepIndex + 1): \(run.stopReason ?? ""). Fix the cause, then continue from that step with resumeJobChain (chainID \(run.id.uuidString)) — finished steps are not re-run."),
                   to: conversationID)
    }

    // MARK: - 单任务

    private func deliverIndividual(_ job: JobRecord) {
        let summary = JobSummaryCore.summary(for: [job])
        if let conversationID = job.conversationID {
            appendNote(summary, to: conversationID)
        }
        let failed = job.state == .failed
        ProactiveNotificationStore.shared.deliverJob(
            title: failed
                ? String(localized: "Background task failed: \(job.title)")
                : String(localized: "Background task finished: \(job.title)"),
            body: String(summary.prefix(240)),
            tier: failed ? .urgent : .routine,
            jobID: job.id,
            artifact: job.artifactURL)
        AppState.live?.remoteControlStore.notifyBackgroundJob(
            id: job.id,
            title: failed ? String(localized: "Background task failed: \(job.title)")
                : String(localized: "Background task finished: \(job.title)"),
            body: summary,
            failed: failed,
            artifact: job.artifactURL)
    }

    // MARK: - 组任务

    private func deliverGroup(_ delivery: JobWatchStore.Delivery) {
        deliver(delivery)
    }

    /// 适配器任务（批量下载/媒体导出）终态：外部系统已经生成好人类可读的
    /// 汇总（成功/失败/跳过），这里只负责“有没有 watcher”与去重后的交付。
    /// 没找到对应 JobRecord 时退回旧行为（当前会话备注 + 通知）。
    /// `notify`：需要带动作按钮的通知时由调用方给（如批量成片的"打开文件夹"），
    /// 替代默认的普通通知；备注与 watcher 汇总的路径不变。
    func recordExternalTerminal(externalID: String, title: String, body: String,
                                tier: NotificationTier,
                                artifact: String? = nil,
                                notify: ((String, String, NotificationTier) -> Void)? = nil) {
        func post() {
            if let notify {
                notify(title, body, tier)
            } else {
                ProactiveNotificationStore.shared.deliver(title: title, body: body, tier: tier)
            }
        }
        let jobs = JobStore.shared.allJobs
        guard let job = jobs.first(where: {
            $0.externalID == externalID || $0.id.uuidString == externalID
        }) else {
            AgentScheduler.shared.deliveryTarget?.appendExternalNote("\(title): \(body)")
            post()
            return
        }
        let watched = JobWatchStore.shared.active.contains {
            $0.jobIDs.contains(job.id.uuidString)
        }
        if watched {
            let deliveries = JobWatchStore.shared.evaluate(jobs: JobStore.shared.allJobs)
            for delivery in deliveries {
                deliver(delivery, summaryOverride: delivery.jobs.contains(where: {
                    $0.id == job.id
                }) ? body : nil)
            }
            return
        }
        if let conversationID = job.conversationID {
            appendNote("\(title): \(body)", to: conversationID)
        } else {
            AgentScheduler.shared.deliveryTarget?.appendExternalNote("\(title): \(body)")
        }
        post()
    }

    /// 非终态条件触发（失败/进度/日志/心跳）：发一次提醒，watcher 继续等终态。
    func deliver(_ trigger: JobWatchStore.Triggered) {
        let job = trigger.jobs.first
        let title: String
        switch trigger.kind {
        case .failed:
            title = String(localized: "Background task failed: \(job?.title ?? "Job")")
        case .progress:
            title = String(localized: "Background task progress: \(job?.title ?? "Job")")
        case .logMatch:
            title = String(localized: "Background log matched: \(job?.title ?? "Job")")
        case .heartbeat:
            title = String(localized: "Still running: \(job?.title ?? "Job")")
        case .failureRate:
            title = String(localized: "Background tasks failing: \(job?.title ?? "Job")")
        case .stalled:
            title = String(localized: "Background task stalled: \(job?.title ?? "Job")")
        case .terminal:
            return
        }
        var summary = JobSummaryCore.summary(for: trigger.jobs)
        summary += "\n" + String(localized: "Condition: \(JobWatchCore.conditionDescription(trigger.watch.effectiveCondition))")
        if let conversationID = trigger.watch.conversationID {
            appendNote(summary, to: conversationID)
        }
        let failed = trigger.kind == .failed
        ProactiveNotificationStore.shared.deliverJob(
            title: title, body: String(summary.prefix(240)),
            tier: failed ? .urgent : .routine,
            jobID: job?.id ?? UUID(), artifact: job?.artifactURL)
        if let first = job {
            AppState.live?.remoteControlStore.notifyBackgroundJob(
                id: first.id, title: title, body: summary,
                failed: failed, artifact: first.artifactURL)
        }
        // .resume：失败才起汇报回合；.handle：任意条件触发都起处置回合
        //（失败率/卡死/日志命中本身就是"需要处置"的信号）。
        let wantsResume = failed && trigger.watch.mode == .resume
        let wantsHandle = trigger.watch.mode == .handle
        if wantsResume || wantsHandle,
           trigger.watch.conversationID != nil {
            maybeResume(
                JobWatchStore.Delivery(watch: trigger.watch, jobs: trigger.jobs),
                summary: summary)
        }
    }

    /// 组 watcher 已判定完成 → 交付备注/通知（轮询与即时事件共用）。
    /// `summaryOverride` 用于批量/媒体已有的富文本汇总（成功/失败/跳过）。
    func deliver(_ delivery: JobWatchStore.Delivery, summaryOverride: String? = nil) {
        let summary = summaryOverride ?? JobSummaryCore.summary(for: delivery.jobs)
        let failed = delivery.jobs.contains { $0.state == .failed }
        let title = delivery.jobs.count == 1
            ? (delivery.jobs.first?.title ?? String(localized: "Background task"))
            : String(localized: "\(delivery.jobs.count) background tasks finished")
        if let conversationID = delivery.watch.conversationID {
            appendNote(summary, to: conversationID)
            maybeResume(delivery, summary: summary)
        }
        ProactiveNotificationStore.shared.deliverJob(
            title: failed
                ? String(localized: "Background tasks failed: \(title)")
                : String(localized: "Background tasks finished: \(title)"),
            body: String(summary.prefix(240)),
            tier: failed ? .urgent : .routine,
            jobID: delivery.jobs.first?.id ?? UUID(),
            artifact: delivery.jobs.compactMap(\.artifactURL).first)
        if let first = delivery.jobs.first {
            AppState.live?.remoteControlStore.notifyBackgroundJob(
                id: first.id, title: title, body: summary,
                failed: failed,
                artifact: delivery.jobs.compactMap(\.artifactURL).first)
        }
    }

    /// **等解锁队列**（v0.8.63 批 1）：处置回合发起时无前台应用（锁屏/会话
    /// 锁定）——浏览器类处置动作会静默失效，此时不消耗 resumeUsed、挂入
    /// 队列；解锁检测链（15s 周期）恢复后自动重发。
    private var pendingHandle: [(watchID: UUID, jobs: [JobRecord], summary: String)] = []
    private var unlockWatchArmed = false

    /// 等解锁中的订阅 id（JobsPanel 状态胶囊用；只读）。
    var pendingHandleWatchIDs: Set<UUID> {
        Set(pendingHandle.map(\.watchID))
    }

    private func maybeResume(_ delivery: JobWatchStore.Delivery, summary: String) {
        guard let conversationID = delivery.watch.conversationID,
              let session = liveSession(for: conversationID) else { return }
        // 只有"还没用过自动回合"的 resume/handle 订阅才有资格；先判断资格，
        // 再判断前台/忙碌——否则忙碌时会白白预占唯一一次机会（v0.9.2 件 7）。
        let eligible = (delivery.watch.mode == .resume || delivery.watch.mode == .handle)
            && !delivery.watch.resumeUsed
        guard eligible else { return }
        // **等解锁 / 等空闲**：锁屏时浏览器类动作会静默失效；会话正在跑回合
        // 时插入会排队甚至被吞。两种情况都挂入队列，绝不 markResumeUsed。
        guard SessionGuard.isFrontmostAvailable(), !session.isProcessing else {
            enqueuePendingResume(delivery, summary: summary,
                                 reason: session.isProcessing ? "session busy" : "screen locked")
            return
        }
        JobWatchStore.shared.markResumeUsed(delivery.watch.id)
        // 模式分语义：resume = 只汇报；handle = 自主处置并简报（动作照走
        // guard/审批/无人值守超时——处置不是绕过安全面的后门）。
        let prompt: String
        if delivery.watch.mode == .handle {
            prompt = String(localized: "A watched background task hit a problem — the completion note above has the details (states, failures, logs). Handle it autonomously: retry what is retryable with the right tools, adjust parameters if a plain retry looks futile, or skip/cancel what is unsalvageable. Then briefly report what you did and why. Do NOT start unrelated new work.")
        } else {
            prompt = String(localized: "Background tasks finished. Briefly report the outcome to me using the completion note above — include failures and output paths. Do not start new work unless I ask.")
        }
        // 系统发起（v0.8.76）：回报/处置回合里若再启动长任务，默认只通知。
        session.sendMessage(prompt, recordHistory: false, origin: .system)
    }

    private func enqueuePendingResume(_ delivery: JobWatchStore.Delivery,
                                      summary: String, reason: String) {
        if !pendingHandle.contains(where: { $0.watchID == delivery.watch.id }) {
            pendingHandle.append((delivery.watch.id, delivery.jobs, summary))
            armUnlockWatch()
            Log.app.info("watch handle: \(reason, privacy: .public) — queued (\(delivery.watch.id.uuidString.prefix(8), privacy: .public))")
        }
    }

    /// 解锁/空闲检测链：每 15s 查一次前台状态与会话忙碌；恢复可用后按序重发
    /// 挂起的汇报/处置回合（v0.9.2 件 7：忙碌不再预占 resumeUsed）。
    private func armUnlockWatch() {
        guard !unlockWatchArmed else { return }
        unlockWatchArmed = true
        pollUnlock()
    }

    private func pollUnlock() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 15) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard SessionGuard.isFrontmostAvailable() else {
                    self.pollUnlock()   // 仍锁定：继续等
                    return
                }
                let queued = self.pendingHandle
                self.pendingHandle.removeAll()
                for entry in queued {
                    guard let watch = JobWatchStore.shared.watches
                        .first(where: { $0.id == entry.watchID }) else { continue }
                    // 会话仍在跑回合：保留在队列里，下一拍再看。
                    if let conversationID = watch.conversationID,
                       let session = self.liveSession(for: conversationID),
                       session.isProcessing {
                        self.pendingHandle.append(entry)
                        continue
                    }
                    self.maybeResume(
                        JobWatchStore.Delivery(watch: watch, jobs: entry.jobs),
                        summary: entry.summary)
                }
                if self.pendingHandle.isEmpty {
                    self.unlockWatchArmed = false
                    Log.app.info("watch handle: queue drained")
                } else {
                    self.pollUnlock()
                }
            }
        }
    }

    // MARK: - 会话写入

    private func appendNote(_ text: String, to conversationID: UUID) {
        if let session = liveSession(for: conversationID) {
            session.appendExternalNote(text)
            return
        }
        // 会话没开（窗口关了/切走了）：直接写回盘上的会话，下次打开能看到。
        guard let app = AppState.live,
              var conversation = app.conversationStore.conversation(for: conversationID) else {
            return
        }
        conversation.messages.append(AgentMessage(role: .system, content: text))
        conversation.updatedAt = Date()
        app.conversationStore.save(conversation)
    }

    private func liveSession(for conversationID: UUID) -> AgentSessionStore? {
        AgentScheduler.shared.liveSessions()
            .compactMap(\.store)
            .first { $0.conversationId == conversationID }
    }

    private func conversationExists(_ id: UUID) -> Bool {
        guard let app = AppState.live else { return false }
        return app.conversationStore.conversation(for: id) != nil
    }
}
