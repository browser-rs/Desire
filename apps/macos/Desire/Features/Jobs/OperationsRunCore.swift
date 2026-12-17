import Foundation

/// 每日运营循环确定性编排的纯逻辑（v0.9.35 W-08，Foundation-only 进 harness）。
/// 不调用模型；步骤仅包括只读提及扫描/竞品检查/归因摘要/待办汇总。同 dayKey
/// 已完成步骤默认跳过；force 只重跑但下游仍以既有去重保证幂等。
nonisolated enum OperationsRunCore {
    enum StepKind: String, Codable, CaseIterable {
        case mentionScan = "mentionScan"
        case competitorCheck = "competitorCheck"
        case attributionDelta = "attributionDelta"
        case todoCollect = "todoCollect"

        var order: Int {
            switch self {
            case .mentionScan: 0
            case .competitorCheck: 1
            case .attributionDelta: 2
            case .todoCollect: 3
            }
        }

        var label: String {
            switch self {
            case .mentionScan: String(localized: "Mention scan")
            case .competitorCheck: String(localized: "Competitor check")
            case .attributionDelta: String(localized: "Attribution delta")
            case .todoCollect: String(localized: "Todo collect")
            }
        }
    }

    enum StepStatus: String, Codable {
        case done
        case changed
        case noChange = "noChange"
        case skipped
        case failed
        case blocked
    }

    enum RunStatus: String, Codable {
        case running
        case completed
        case partial
        case failed
        case cancelled
        case noWork = "no-work"
    }

    struct StepPlan: Codable, Equatable {
        var id: String
        var kind: StepKind
        var targetName: String
        var sourceID: UUID?
        var query: String?
        var accountID: UUID?
        var idempotencyKey: String
    }

    struct StepOutcome: Codable, Equatable {
        var id: String
        var kind: StepKind
        var targetName: String
        var status: StepStatus
        var code: String?
        var summary: String
        var detail: String?
        var counts: [String: Int]

        init(id: String, kind: StepKind, targetName: String, status: StepStatus,
             code: String? = nil, summary: String, detail: String? = nil,
             counts: [String: Int] = [:]) {
            self.id = id
            self.kind = kind
            self.targetName = targetName
            self.status = status
            self.code = code
            self.summary = summary
            self.detail = detail
            self.counts = counts
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id,
                "kind": kind.rawValue,
                "targetName": targetName,
                "status": status.rawValue,
                "summary": summary,
                "counts": counts,
            ]
            if let code, !code.isEmpty { out["code"] = code }
            if let detail, !detail.isEmpty { out["detail"] = detail }
            return out
        }
    }

    struct RunRecord: Codable, Equatable, Identifiable {
        var id: UUID
        var dayKey: String
        var trigger: String
        var startedAt: Date
        var finishedAt: Date?
        var status: RunStatus
        var steps: [StepOutcome]
        var warnings: [String]
        var notificationDelivered: Bool
        var interrupted: Bool

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id.uuidString,
                "dayKey": dayKey,
                "trigger": trigger,
                "startedAt": startedAt.timeIntervalSince1970,
                "status": status.rawValue,
                "steps": steps.map { $0.bridgeJSON },
                "warnings": warnings,
                "notificationDelivered": notificationDelivered,
                "interrupted": interrupted,
            ]
            if let finishedAt { out["finishedAt"] = finishedAt.timeIntervalSince1970 }
            return out
        }
    }

    /// 同一天已完成步骤状态（key = StepPlan.id，value = StepStatus raw）。
    struct LastState: Codable, Equatable {
        var dayKey: String
        var completed: [String: String]
        var lastRun: RunRecord?

        init(dayKey: String = "", completed: [String: String] = [:], lastRun: RunRecord? = nil) {
            self.dayKey = dayKey
            self.completed = completed
            self.lastRun = lastRun
        }
    }

    struct DueStep: Equatable {
        var plan: StepPlan
        var skipCode: String?
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func dueSteps(sources: [MentionSource], competitors: [PromotionCompetitorSource],
                         lastState: LastState?, dayKey: String, force: Bool) -> [DueStep] {
        var out: [DueStep] = []
        let completed = (lastState?.dayKey == dayKey) ? (lastState?.completed ?? [:]) : [:]
        func skipFor(_ id: String) -> String? {
            guard !force, let raw = completed[id], let status = StepStatus(rawValue: raw) else { return nil }
            if [.done, .changed, .noChange].contains(status) { return "already-completed-today" }
            return nil
        }
        for source in sources where source.isEnabled {
            let query = source.query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let plan = StepPlan(id: "mention-\(source.id.uuidString)", kind: .mentionScan,
                                targetName: source.name, sourceID: source.id,
                                query: query.isEmpty ? nil : query,
                                accountID: source.accountID,
                                idempotencyKey: "mention:\(source.id.uuidString):\(dayKey)")
            var skip: String?
            if query.isEmpty { skip = "query-missing" }
            if let prior = skipFor(plan.id) { skip = prior }
            out.append(DueStep(plan: plan, skipCode: skip))
        }
        for competitor in competitors where competitor.isEnabled {
            let url = competitor.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let plan = StepPlan(id: "competitor-\(competitor.id.uuidString)", kind: .competitorCheck,
                                targetName: competitor.name, sourceID: competitor.id,
                                query: url.isEmpty ? nil : url, accountID: nil,
                                idempotencyKey: "competitor:\(competitor.id.uuidString):\(dayKey)")
            var skip: String?
            if url.isEmpty { skip = "missing-url" }
            if let prior = skipFor(plan.id) { skip = prior }
            out.append(DueStep(plan: plan, skipCode: skip))
        }
        let attributionPlan = StepPlan(
            id: "attribution", kind: .attributionDelta, targetName: String(localized: "Attribution"),
            sourceID: nil, query: nil, accountID: nil,
            idempotencyKey: "attribution:\(dayKey)")
        out.append(DueStep(plan: attributionPlan, skipCode: nil))
        let todoPlan = StepPlan(
            id: "todo", kind: .todoCollect, targetName: String(localized: "Inbox"),
            sourceID: nil, query: nil, accountID: nil,
            idempotencyKey: "todo:\(dayKey)")
        out.append(DueStep(plan: todoPlan, skipCode: nil))
        out.sort { lhs, rhs in
            if lhs.plan.kind.order != rhs.plan.kind.order { return lhs.plan.kind.order < rhs.plan.kind.order }
            if lhs.plan.targetName != rhs.plan.targetName { return lhs.plan.targetName < rhs.plan.targetName }
            return lhs.plan.id < rhs.plan.id
        }
        return out
    }

    static func status(for steps: [StepOutcome], interrupted: Bool = false) -> RunStatus {
        if interrupted { return .cancelled }
        guard !steps.isEmpty else { return .noWork }
        let failures = steps.filter { $0.status == .failed || $0.status == .blocked }.count
        let successes = steps.filter { $0.status == .done || $0.status == .changed || $0.status == .noChange }.count
        if failures == 0 { return .completed }
        if successes == 0 { return .failed }
        return .partial
    }

    static func shouldNotify(_ record: RunRecord) -> Bool {
        if record.status == .failed || record.status == .partial { return true }
        return record.steps.contains { step in
            if step.status == .changed || step.status == .failed || step.status == .blocked { return true }
            if (step.counts["added"] ?? 0) > 0 || (step.counts["todo"] ?? 0) > 0 { return true }
            return false
        }
    }

    static func updatedLastState(previous: LastState?, record: RunRecord) -> LastState {
        var completed: [String: String] = [:]
        if previous?.dayKey == record.dayKey { completed = previous?.completed ?? [:] }
        for step in record.steps {
            switch step.status {
            case .done, .changed, .noChange:
                if let planID = planID(kind: step.kind, stepID: step.id) {
                    completed[planID] = step.status.rawValue
                }
            default: break
            }
        }
        return LastState(dayKey: record.dayKey, completed: completed, lastRun: record)
    }

    private static func planID(kind: StepKind, stepID: String) -> String? {
        switch kind {
        case .mentionScan, .competitorCheck:
            return stepID
        case .attributionDelta, .todoCollect:
            return nil
        }
    }

    static func summaryLine(_ record: RunRecord) -> String {
        let done = record.steps.filter { $0.status == .done || $0.status == .changed || $0.status == .noChange }.count
        let failed = record.steps.filter { $0.status == .failed || $0.status == .blocked }.count
        let skipped = record.steps.filter { $0.status == .skipped }.count
        return String(format: "%@ · %lld done · %lld skipped · %lld failed",
                      record.status.rawValue, done, skipped, failed)
    }
}
