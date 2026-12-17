import Combine
import Foundation
import os

/// 每日运营循环确定性编排层（v0.9.35 W-08）：按 dayKey 生成只读采集步骤
/// （提及扫描/竞品检查/归因摘要/待办汇总），逐步执行并原子落盘；同一天
/// 已完成步骤默认跳过，force 可重跑但下游幂等去重；不调用模型、不发布/不回复。
@MainActor
final class OperationsLoop: ObservableObject {
    static let shared = OperationsLoop()

    static let taskName = String(localized: "Operations daily loop")
    private static let lastRunKey = "operations.loop.lastRunAt"
    private static let stateRelativePath = "operations/loop-state.json"

    @Published private(set) var lastReport: OperationsLoopPlan.Report?
    @Published private(set) var lastRun: OperationsRunCore.RunRecord?
    @Published private(set) var isRunning = false
    private var lastState: OperationsRunCore.LastState?

    private init() {
        lastState = Self.loadStateFromDisk()
        lastRun = lastState?.lastRun
    }

    var lastRunAt: Date? {
        AppPrefs.defaults.object(forKey: Self.lastRunKey) as? Date
    }

    private static var stateURL: URL {
        StorageRoot.directory
            .appendingPathComponent("operations", isDirectory: true)
            .appendingPathComponent("loop-state.json")
    }

    private static func loadStateFromDisk() -> OperationsRunCore.LastState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(OperationsRunCore.LastState.self, from: data)
    }

    private func saveState(_ state: OperationsRunCore.LastState) -> Bool {
        let fm = FileManager.default
        let url = Self.stateURL
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            if fm.fileExists(atPath: url.path) {
                let backup = url.appendingPathExtension("bak")
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: url, to: backup)
            }
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            Log.agent.error("operations loop state persist failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 手动触发或定时到点（确定性、无模型）。`force` 只影响是否跳过当天已完成步骤。
    @discardableResult
    func runNow(trigger: String = "manual", force: Bool = false) async -> OperationsRunCore.RunRecord? {
        guard !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }

        let promo = PromotionStore.shared
        let now = Date()
        let dayKey = OperationsRunCore.dayKey(for: now)
        if lastState == nil { lastState = Self.loadStateFromDisk() }
        let previousState = lastState
        let due = OperationsRunCore.dueSteps(
            sources: promo.mentionSources, competitors: promo.competitorSources,
            lastState: previousState, dayKey: dayKey, force: force)
        let runID = UUID()
        let jobID = JobStore.shared.start(
            title: String(localized: "Operations daily loop"),
            kind: .other,
            detail: "\(due.count) step(s)",
            source: "operations-loop")

        var steps: [OperationsRunCore.StepOutcome] = []
        var attributionDelta: String?
        var warnings: [String] = []
        var interrupted = false
        var statePersistWarned = false

        func partialRecord(status: OperationsRunCore.RunStatus, finished: Date? = nil) -> OperationsRunCore.RunRecord {
            OperationsRunCore.RunRecord(
                id: runID, dayKey: dayKey, trigger: trigger, startedAt: now,
                finishedAt: finished, status: status, steps: steps,
                warnings: warnings, notificationDelivered: false, interrupted: interrupted)
        }

        for dueStep in due {
            if Task.isCancelled {
                interrupted = true
                break
            }
            let plan = dueStep.plan
            if let skip = dueStep.skipCode {
                steps.append(OperationsRunCore.StepOutcome(
                    id: plan.id, kind: plan.kind, targetName: plan.targetName,
                    status: .skipped, code: skip,
                    summary: skip == "already-completed-today"
                        ? String(localized: "Already completed today")
                        : (skip == "query-missing"
                            ? String(localized: "No query configured")
                            : String(localized: "Skipped: \(skip)"))))
                if let state = lastState {
                    let partial = partialRecord(status: .running)
                    var updated = state
                    updated.lastRun = partial
                    if saveState(updated) { lastState = updated }
                }
                continue
            }
            let outcome: OperationsRunCore.StepOutcome
            switch plan.kind {
            case .mentionScan:
                outcome = await runMentionStep(plan)
            case .competitorCheck:
                outcome = await runCompetitorStep(plan)
            case .attributionDelta:
                let result = await runAttributionStep(plan)
                outcome = result.outcome
                attributionDelta = result.delta
            case .todoCollect:
                outcome = runTodoStep(plan, attributionDelta: attributionDelta, now: now)
            }
            steps.append(outcome)
            let partial = partialRecord(status: .running)
            var updated = previousState ?? OperationsRunCore.LastState(dayKey: dayKey)
            updated.lastRun = partial
            if !saveState(updated), !statePersistWarned {
                statePersistWarned = true
                warnings.append("state-persist-failed")
            } else if !statePersistWarned {
                lastState = updated
            }
        }

        let finalStatus = OperationsRunCore.status(for: steps, interrupted: interrupted)
        var record = partialRecord(status: finalStatus, finished: Date())
        record.interrupted = interrupted
        var notify = OperationsRunCore.shouldNotify(record)
        if notify, let previousRun = previousState?.lastRun, previousRun.dayKey == dayKey,
           previousRun.notificationDelivered {
            let freshSignal = steps.contains {
                $0.status == .changed || $0.status == .failed || $0.status == .blocked
            }
            let previousTodo = previousRun.steps.first { $0.kind == .todoCollect }?.counts["todo"] ?? 0
            let currentTodo = steps.first { $0.kind == .todoCollect }?.counts["todo"] ?? 0
            if !freshSignal && currentTodo <= previousTodo { notify = false }
        }
        if notify {
            let failedNames = steps.filter { $0.status == .failed || $0.status == .blocked }
                .map { $0.targetName }
            var body = OperationsRunCore.summaryLine(record)
            if !failedNames.isEmpty {
                body += " · " + failedNames.prefix(3).joined(separator: ", ")
            }
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Operations daily loop"),
                body: body,
                tier: .routine)
            record.notificationDelivered = true
        }
        let updatedState = OperationsRunCore.updatedLastState(previous: previousState, record: record)
        if !saveState(updatedState), !statePersistWarned {
            record.warnings.append("state-persist-failed")
            if !saveState(updatedState) {
                Log.agent.error("operations loop final state persist failed")
            }
        }
        lastState = updatedState
        lastRun = record
        AppPrefs.defaults.set(Date().timeIntervalSince1970, forKey: Self.lastRunKey)

        let failed = steps.contains { $0.status == .failed || $0.status == .blocked }
        JobStore.shared.finish(jobID, state: failed ? .failed : .done,
                               receipt: steps.map { step in
                                   "\(step.status.rawValue) [\(step.kind.rawValue)] \(step.targetName): \(step.summary)"
                               }.joined(separator: "\n"))
        Log.agent.info("operations loop: \(OperationsRunCore.summaryLine(record), privacy: .public)")
        return record
    }

    private func runMentionStep(_ plan: OperationsRunCore.StepPlan) async -> OperationsRunCore.StepOutcome {
        guard let source = PromotionStore.shared.mentionSources.first(where: { $0.id == plan.sourceID }) else {
            return .init(id: plan.id, kind: .mentionScan, targetName: plan.targetName,
                         status: .failed, code: "step-failed",
                         summary: String(localized: "Mention source not found"))
        }
        let result = await MentionRadarScanner.scan(
            query: plan.query ?? "", sources: [source], recordJob: false)
        if result.scannedSources == 0, !result.errors.isEmpty {
            let code = parseErrorCode(result.errors.first)
            let blocked = code.hasPrefix("account-")
            return .init(id: plan.id, kind: .mentionScan, targetName: plan.targetName,
                         status: blocked ? .blocked : .failed, code: code,
                         summary: blocked ? String(localized: "Account context blocked")
                                          : String(localized: "Mention scan failed"),
                         counts: ["added": result.added])
        }
        let status: OperationsRunCore.StepStatus = result.added > 0 ? .changed : .done
        return .init(id: plan.id, kind: .mentionScan, targetName: plan.targetName,
                     status: status, summary: String(localized: "Scanned \(result.scannedSources) source(s), +\(result.added)"),
                     counts: ["scanned": result.scannedSources, "added": result.added])
    }

    private func runCompetitorStep(_ plan: OperationsRunCore.StepPlan) async -> OperationsRunCore.StepOutcome {
        guard let source = PromotionStore.shared.competitorSources.first(where: { $0.id == plan.sourceID }) else {
            return .init(id: plan.id, kind: .competitorCheck, targetName: plan.targetName,
                         status: .failed, code: "step-failed",
                         summary: String(localized: "Competitor source not found"))
        }
        guard let result = await PromotionCompetitorChecker.check(source: source) else {
            return .init(id: plan.id, kind: .competitorCheck, targetName: plan.targetName,
                         status: .failed, code: "step-failed",
                         summary: String(localized: "Competitor check failed"))
        }
        if let code = result.code {
            return .init(id: plan.id, kind: .competitorCheck, targetName: plan.targetName,
                         status: .blocked, code: code, summary: result.summary)
        }
        return .init(id: plan.id, kind: .competitorCheck, targetName: plan.targetName,
                     status: result.changed ? .changed : .noChange,
                     summary: result.changed ? String(localized: "Competitor page changed")
                                             : String(localized: "No competitor change"),
                     counts: ["lines": result.lines])
    }

    private func runAttributionStep(_ plan: OperationsRunCore.StepPlan) async -> (outcome: OperationsRunCore.StepOutcome, delta: String?) {
        guard let sync = syncStore, case .signedIn = sync.authState else {
            return (.init(id: plan.id, kind: .attributionDelta, targetName: plan.targetName,
                          status: .skipped, code: "not-signed-in",
                          summary: String(localized: "Not signed in")), nil)
        }
        guard let delta = await fetchAttributionDelta() else {
            return (.init(id: plan.id, kind: .attributionDelta, targetName: plan.targetName,
                          status: .noChange, summary: String(localized: "No attribution change")), nil)
        }
        return (.init(id: plan.id, kind: .attributionDelta, targetName: plan.targetName,
                      status: .changed, summary: String(localized: "Attribution changed"),
                      detail: String(delta.prefix(120))), delta)
    }

    private func runTodoStep(_ plan: OperationsRunCore.StepPlan, attributionDelta: String?,
                             now: Date) -> OperationsRunCore.StepOutcome {
        let promo = PromotionStore.shared
        let lastRunAt = lastRun?.finishedAt ?? lastState?.lastRun?.finishedAt
        let report = OperationsLoopPlan.collect(
            posts: promo.posts, campaigns: promo.campaigns,
            interactions: promo.interactions,
            competitorSources: promo.competitorSources,
            attributionDelta: attributionDelta, now: now, lastRunAt: lastRunAt)
        lastReport = report
        return .init(id: plan.id, kind: .todoCollect, targetName: plan.targetName,
                     status: .done, summary: report.headline,
                     counts: ["todo": report.actionCount, "overdue": report.overdueCount])
    }

    private func parseErrorCode(_ raw: String?) -> String {
        guard let raw else { return "step-failed" }
        let parts = raw.split(separator: ":", omittingEmptySubsequences: true)
        return parts.last.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? raw
    }

    /// 定时任务接线（AgentScheduler builtin，确定性无模型）。
    @discardableResult
    func schedule(hour: Int = 9, minute: Int = 0) -> Bool {
        let scheduler = AgentScheduler.shared
        _ = scheduler.remove(named: Self.taskName)
        return scheduler.addBuiltin(
            name: Self.taskName,
            recurrence: .daily(hour: hour, minute: minute),
            kind: "operationsLoop") != nil
    }

    func unschedule() {
        _ = AgentScheduler.shared.remove(named: Self.taskName)
    }

    func bridgeState() -> [String: Any] {
        var out: [String: Any] = [
            "scheduled": isScheduled,
            "isRunning": isRunning,
            "dayKey": lastState?.dayKey ?? "",
            "lastRun": lastRun?.bridgeJSON as Any? ?? NSNull(),
        ]
        if let lastReport { out["lastHeadline"] = lastReport.headline }
        return out
    }

    var isScheduled: Bool {
        AgentScheduler.shared.tasks.contains { $0.name == Self.taskName }
    }

    // MARK: - Private

    private var syncStore: SyncStore? { AppState.live?.syncStore }

    /// 归因摘要 delta：拉最新 summary 与上次存的比；无变化/未部署返回 nil。
    private func fetchAttributionDelta() async -> String? {
        guard let sync = syncStore, case .signedIn = sync.authState else { return nil }
        do {
            let summary = try await sync.fetchGrowthSummary(days: 7)
            let encoded = try JSONEncoder().encode(summary.totals)
            let key = "operations.loop.lastAttribution"
            let previous = AppPrefs.defaults.data(forKey: key)
            AppPrefs.defaults.set(encoded, forKey: key)
            guard let previous,
                  let oldTotals = try? JSONDecoder().decode(GrowthSummary.Totals.self, from: previous) else {
                return nil
            }
            let dv = summary.totals.pageView - oldTotals.pageView
            let dc = summary.totals.downloadClick - oldTotals.downloadClick
            let dl = summary.totals.firstLaunch - oldTotals.firstLaunch
            guard dv != 0 || dc != 0 || dl != 0 else { return nil }
            var parts: [String] = []
            if dv != 0 { parts.append(String(format: String(localized: "+%lld views"), dv)) }
            if dc != 0 { parts.append(String(format: String(localized: "+%lld clicks"), dc)) }
            if dl != 0 { parts.append(String(format: String(localized: "+%lld installs"), dl)) }
            return parts.joined(separator: " · ")
        } catch {
            return nil
        }
    }
}
