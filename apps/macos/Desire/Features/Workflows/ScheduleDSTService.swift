import Foundation

/// DST 风险报告服务（v0.9.51 W-23）：只读调用 `ScheduleDSTCore`，不修改任务/历史。
@MainActor
enum ScheduleDSTService {
    struct TaskReport {
        var taskID: UUID
        var name: String
        var enabled: Bool
        var timeZone: String?
        var report: ScheduleDSTCore.Report
    }

    static func scheduleRule(_ recurrence: AgentScheduler.ScheduledTask.Recurrence) -> ScheduleDue.Rule {
        switch recurrence {
        case .everyMinutes(let minutes): return .everyMinutes(minutes)
        case .daily(let hour, let minute): return .daily(hour: hour, minute: minute)
        case .weekly(let weekday, let hour, let minute):
            return .weekly(weekday: weekday, hour: hour, minute: minute)
        case .monthly(let day, let hour, let minute):
            return .monthly(day: day, hour: hour, minute: minute)
        case .once(let at): return .once(at: at)
        }
    }

    static func report(for task: AgentScheduler.ScheduledTask, days: Int = ScheduleDSTCore.defaultWindowDays,
                       now: Date = Date()) -> Result<ScheduleDSTCore.Report, ScheduleDSTCore.Failure> {
        ScheduleDSTCore.report(rule: scheduleRule(task.recurrence), timeZone: task.timeZone,
                               after: now, windowDays: days, now: now)
    }

    static func reportAll(tasks: [AgentScheduler.ScheduledTask]? = nil,
                          days: Int = ScheduleDSTCore.defaultWindowDays,
                          onlyRisks: Bool = false, now: Date = Date())
        -> (tasks: [TaskReport], truncated: Bool, invalidDays: Bool) {
        guard days >= 1, days <= ScheduleDSTCore.maxWindowDays else {
            return ([], false, true)
        }
        let source = tasks ?? AgentScheduler.shared.tasks
        let truncated = source.count > 200
        var out: [TaskReport] = []
        for task in source.prefix(200) {
            guard case .success(let report) = ScheduleDSTCore.report(
                rule: scheduleRule(task.recurrence), timeZone: task.timeZone,
                after: now, windowDays: days, now: now) else { continue }
            if onlyRisks && report.riskLevel != .high { continue }
            out.append(TaskReport(taskID: task.id, name: task.name, enabled: task.isEnabled,
                                  timeZone: task.timeZone, report: report))
        }
        let order: [ScheduleDSTCore.RiskLevel: Int] = [.high: 0, .low: 1, .none: 2]
        out.sort {
            let l = order[$0.report.riskLevel] ?? 3
            let r = order[$1.report.riskLevel] ?? 3
            if l != r { return l < r }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return (out, truncated, false)
    }

    static func taskPayload(_ item: TaskReport) -> [String: Any] {
        var out = ScheduleDSTCore.reportPayload(item.report)
        out["id"] = item.taskID.uuidString
        out["name"] = item.name
        out["enabled"] = item.enabled
        out["riskLevel"] = item.report.riskLevel.rawValue
        return out
    }
}
