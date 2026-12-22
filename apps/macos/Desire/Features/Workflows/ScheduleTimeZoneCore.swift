import CryptoKit
import Foundation

/// 定时任务/工作流时区与批量偏移纯逻辑（v0.9.50 W-22，Foundation-only）。
nonisolated enum ScheduleTimeZoneCore {
    static let maxShiftMinutes = 720
    static let minShiftMinutes = -720
    static let defaultPlanTTL: TimeInterval = 600

    struct Recurrence: Equatable, Sendable {
        enum Kind: String, Sendable { case everyMinutes, daily, weekly, monthly, once }
        var kind: Kind
        var minutes: Int? = nil
        var weekday: Int? = nil
        var day: Int? = nil
        var hour: Int? = nil
        var minute: Int? = nil
        var at: Date? = nil
    }

    struct TaskInput: Equatable, Sendable {
        var id: UUID
        var name: String
        var recurrence: Recurrence
        var timeZone: String?
        var isEnabled: Bool = true
    }

    struct Request: Equatable, Sendable {
        var taskIDs: [UUID]? = nil
        var names: [String]? = nil
        var setTimeZone: Bool = false
        var timeZone: String? = nil
        var shiftMinutes: Int? = nil
    }

    struct PlanItem: Equatable, Sendable {
        var taskID: UUID
        var name: String
        var oldRecurrence: Recurrence
        var newRecurrence: Recurrence
        var oldTimeZone: String?
        var newTimeZone: String?
        var oldNextRun: Date?
        var newNextRun: Date?
        var action: String       // update | skip
        var reason: String?
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var planHash: String
        var createdAt: Date
        var expiresAt: Date
        var request: Request
        var items: [PlanItem]
        var updateCount: Int
        var skipCount: Int
    }

    struct TaskEdit: Equatable, Sendable {
        var taskID: UUID
        var recurrence: Recurrence
        var setTimeZone: Bool
        var timeZone: String?
    }

    struct UndoEdit: Equatable, Sendable {
        var taskID: UUID
        var recurrence: Recurrence
        var timeZone: String?
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidTimeZone
        case invalidShift
        case noTargets
        case noChanges
        case invalidSelection
        case planNotFound
        case planExpired
        case planStale
        case undoMissing
        case undoStale

        var code: String {
            switch self {
            case .invalidTimeZone: return "invalid-timezone"
            case .invalidShift: return "invalid-shift"
            case .noTargets: return "no-targets"
            case .noChanges: return "no-changes"
            case .invalidSelection: return "invalid-selection"
            case .planNotFound: return "plan-not-found"
            case .planExpired: return "plan-expired"
            case .planStale: return "plan-stale"
            case .undoMissing: return "undo-missing"
            case .undoStale: return "undo-stale"
            }
        }

        var message: String {
            switch self {
            case .invalidTimeZone:
                return String(localized: "Enter a valid IANA time zone, or leave empty for this Mac.")
            case .invalidShift:
                return String(localized: "Time shift must be a multiple of 5 minutes between -720 and 720.")
            case .noTargets:
                return String(localized: "Select at least one scheduled task.")
            case .noChanges:
                return String(localized: "No selected task needs a time zone or time change.")
            case .invalidSelection:
                return String(localized: "The selected tasks include skipped or unknown items; preview again.")
            case .planNotFound:
                return String(localized: "The schedule preview is no longer available.")
            case .planExpired:
                return String(localized: "The schedule preview expired; preview it again.")
            case .planStale:
                return String(localized: "A scheduled task changed after preview; preview again.")
            case .undoMissing:
                return String(localized: "There is no recent schedule edit to undo.")
            case .undoStale:
                return String(localized: "A scheduled task changed after apply; undo was not applied.")
            }
        }
    }

    static let commonZones: [String] = [
        "UTC", "Asia/Shanghai", "Asia/Tokyo", "Asia/Singapore", "Asia/Hong_Kong",
        "America/New_York", "America/Los_Angeles", "America/Chicago", "Europe/London",
        "Europe/Berlin", "Europe/Paris", "Australia/Sydney",
    ]

    // MARK: - Validation / conversion

    static func validatedTimeZone(_ raw: String?) -> Result<String?, Failure> {
        guard let raw else { return .success(nil) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success(nil) }
        guard let zone = TimeZone(identifier: trimmed) else { return .failure(.invalidTimeZone) }
        return .success(zone.identifier)
    }

    static func validatedShift(_ raw: Int?) -> Result<Int, Failure> {
        guard let raw else { return .success(0) }
        guard raw >= minShiftMinutes, raw <= maxShiftMinutes, raw % 5 == 0 else {
            return .failure(.invalidShift)
        }
        return .success(raw)
    }

    static func validRecurrence(_ recurrence: Recurrence) -> Bool {
        switch recurrence.kind {
        case .everyMinutes:
            guard let m = recurrence.minutes else { return false }
            return (5...10080).contains(m)
        case .daily:
            guard let h = recurrence.hour, let m = recurrence.minute else { return false }
            return (0...23).contains(h) && (0...59).contains(m)
        case .weekly:
            guard let w = recurrence.weekday, let h = recurrence.hour, let m = recurrence.minute else { return false }
            return (1...7).contains(w) && (0...23).contains(h) && (0...59).contains(m)
        case .monthly:
            guard let d = recurrence.day, let h = recurrence.hour, let m = recurrence.minute else { return false }
            return (1...28).contains(d) && (0...23).contains(h) && (0...59).contains(m)
        case .once:
            return recurrence.at != nil
        }
    }

    static func shifted(_ recurrence: Recurrence, by delta: Int, now: Date) -> Result<Recurrence, Failure> {
        let d = delta
        switch recurrence.kind {
        case .everyMinutes:
            if d == 0 { return .success(recurrence) }
            return .success(recurrence) // interval is absolute; shift is a no-op (not an error)
        case .daily:
            let h = recurrence.hour ?? 0, m = recurrence.minute ?? 0
            let total = ((h * 60 + m + d) % 1440 + 1440) % 1440
            return .success(Recurrence(kind: .daily, hour: total / 60, minute: total % 60))
        case .weekly:
            let w = recurrence.weekday ?? 1, h = recurrence.hour ?? 0, m = recurrence.minute ?? 0
            let total = (((w - 1) * 1440 + h * 60 + m + d) % 10080 + 10080) % 10080
            return .success(Recurrence(kind: .weekly, weekday: total / 1440 + 1,
                                       hour: (total % 1440) / 60, minute: total % 60))
        case .monthly:
            let h = recurrence.hour ?? 0, m = recurrence.minute ?? 0
            let total = h * 60 + m + d
            guard (0..<1440).contains(total) else { return .failure(.invalidShift) }
            return .success(Recurrence(kind: .monthly, day: recurrence.day,
                                       hour: total / 60, minute: total % 60))
        case .once:
            guard let at = recurrence.at else { return .failure(.invalidShift) }
            let shiftedDate = at.addingTimeInterval(TimeInterval(d * 60))
            if d != 0, shiftedDate <= now { return .failure(.invalidShift) }
            return .success(Recurrence(kind: .once, at: shiftedDate))
        }
    }

    static func nextRun(after now: Date, recurrence: Recurrence, timeZone: String?) -> Date? {
        guard validRecurrence(recurrence) else { return nil }
        let calendar = TaskCalendar.calendar(forTimeZone: timeZone)
        switch recurrence.kind {
        case .everyMinutes:
            guard let m = recurrence.minutes else { return nil }
            return now.addingTimeInterval(TimeInterval(m * 60))
        case .daily:
            guard let h = recurrence.hour, let m = recurrence.minute else { return nil }
            return TaskCalendar.upcoming(rule: .daily(hour: h, minute: m), after: now,
                                         count: 1, calendar: calendar).first
        case .weekly:
            guard let w = recurrence.weekday, let h = recurrence.hour, let m = recurrence.minute else { return nil }
            return TaskCalendar.upcoming(rule: .weekly(weekday: w, hour: h, minute: m), after: now,
                                         count: 1, calendar: calendar).first
        case .monthly:
            guard let d = recurrence.day, let h = recurrence.hour, let m = recurrence.minute else { return nil }
            return TaskCalendar.upcoming(rule: .monthly(day: d, hour: h, minute: m), after: now,
                                         count: 1, calendar: calendar).first
        case .once:
            guard let at = recurrence.at, at > now else { return nil }
            return at
        }
    }

    // MARK: - Planning / apply

    static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func recurrenceText(_ recurrence: Recurrence) -> String {
        switch recurrence.kind {
        case .everyMinutes:
            return String(format: String(localized: "every %lld min"), Int64(recurrence.minutes ?? 0))
        case .daily:
            return String(format: String(localized: "daily at %02d:%02d"), recurrence.hour ?? 0, recurrence.minute ?? 0)
        case .weekly:
            let symbols = Calendar.current.weekdaySymbols
            let idx = max(0, min(symbols.count - 1, (recurrence.weekday ?? 1) - 1))
            return String(format: String(localized: "weekly on %@ at %02d:%02d"),
                          symbols.isEmpty ? "\(recurrence.weekday ?? 1)" : symbols[idx],
                          recurrence.hour ?? 0, recurrence.minute ?? 0)
        case .monthly:
            return String(format: String(localized: "monthly on day %02d at %02d:%02d"),
                          min(28, max(1, recurrence.day ?? 1)), recurrence.hour ?? 0, recurrence.minute ?? 0)
        case .once:
            let date = recurrence.at ?? Date()
            return String(format: String(localized: "once at %@"),
                          DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short))
        }
    }

    static func fingerprint(_ task: TaskInput) -> String {
        let rec: String
        switch task.recurrence.kind {
        case .everyMinutes:
            rec = "every:\(task.recurrence.minutes ?? -1)"
        case .daily:
            rec = "daily:\(task.recurrence.hour ?? -1):\(task.recurrence.minute ?? -1)"
        case .weekly:
            rec = "weekly:\(task.recurrence.weekday ?? -1):\(task.recurrence.hour ?? -1):\(task.recurrence.minute ?? -1)"
        case .monthly:
            rec = "monthly:\(task.recurrence.day ?? -1):\(task.recurrence.hour ?? -1):\(task.recurrence.minute ?? -1)"
        case .once:
            rec = "once:\(Int64((task.recurrence.at ?? Date(timeIntervalSince1970: 0)).timeIntervalSince1970 * 1000))"
        }
        return "\(task.id.uuidString)|\(task.name)|\(rec)|\(task.timeZone ?? "")"
    }

    private static func planHash(request: Request, items: [PlanItem], now: Date) -> String {
        var lines: [String] = [
            "desire-schedule-timezone-plan/1",
            "setTimeZone=\(request.setTimeZone ? 1 : 0)",
            "timeZone=\(request.timeZone ?? "")",
            "shift=\(request.shiftMinutes ?? 0)",
        ]
        for item in items {
            lines.append("\(item.taskID.uuidString)|\(fingerprint(TaskInput(id: item.taskID, name: item.name, recurrence: item.oldRecurrence, timeZone: item.oldTimeZone)))|\(item.action)|\(item.reason ?? "")|\(recurrenceText(item.newRecurrence))|\(item.newTimeZone ?? "")")
        }
        return sha256Hex(lines.joined(separator: "\n"))
    }

    private static func selectedTasks(_ tasks: [TaskInput], request: Request) -> [TaskInput] {
        if let ids = request.taskIDs, !ids.isEmpty {
            let set = Set(ids)
            return tasks.filter { set.contains($0.id) }
        }
        if let names = request.names?.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }),
           !names.isEmpty {
            let set = Set(names)
            return tasks.filter { set.contains($0.name.lowercased()) }
        }
        return tasks
    }

    static func buildPlan(tasks: [TaskInput], request: Request, now: Date = Date(),
                          ttl: TimeInterval = defaultPlanTTL) -> Result<Plan, Failure> {
        let targetZone: String?
        switch validatedTimeZone(request.setTimeZone ? request.timeZone : nil) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): targetZone = value
        }
        let shift: Int
        switch validatedShift(request.shiftMinutes) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): shift = value
        }
        let selected = selectedTasks(tasks, request: request)
        guard !selected.isEmpty else { return .failure(.noTargets) }
        let normalizedRequest = Request(taskIDs: request.taskIDs, names: request.names,
                                        setTimeZone: request.setTimeZone, timeZone: targetZone,
                                        shiftMinutes: request.shiftMinutes == nil ? nil : shift)
        var items: [PlanItem] = []
        for task in selected {
            let oldZoneResolved = TaskCalendar.resolvedTimeZone(task.timeZone)
            let oldZone = task.timeZone
            let newZone = request.setTimeZone ? targetZone : oldZone
            let oldNext = nextRun(after: now, recurrence: task.recurrence, timeZone: oldZone)
            if !validRecurrence(task.recurrence) {
                items.append(PlanItem(taskID: task.id, name: task.name,
                                      oldRecurrence: task.recurrence, newRecurrence: task.recurrence,
                                      oldTimeZone: oldZone, newTimeZone: newZone,
                                      oldNextRun: oldNext, newNextRun: oldNext,
                                      action: "skip", reason: "invalid-recurrence"))
                continue
            }
            let shiftResult = shifted(task.recurrence, by: shift, now: now)
            var newRecurrence = task.recurrence
            var skipReason: String? = nil
            switch shiftResult {
            case .failure(let failure):
                skipReason = failure == .invalidShift && task.recurrence.kind == .once
                    ? "once-in-past"
                    : (task.recurrence.kind == .monthly ? "day-carry-unsupported" : "shift-unsupported")
            case .success(let value):
                if task.recurrence.kind == .everyMinutes, shift != 0 { skipReason = "shift-unsupported" }
                newRecurrence = value
            }
            let zoneChanged = (newZone ?? "").lowercased() != (oldZone ?? "").lowercased()
                && (newZone != nil || oldZone != nil)
            let recurrenceChanged = newRecurrence != task.recurrence
            if skipReason != nil {
                items.append(PlanItem(taskID: task.id, name: task.name,
                                      oldRecurrence: task.recurrence, newRecurrence: task.recurrence,
                                      oldTimeZone: oldZone, newTimeZone: newZone,
                                      oldNextRun: oldNext, newNextRun: oldNext,
                                      action: "skip", reason: skipReason))
                continue
            }
            if !zoneChanged && !recurrenceChanged {
                items.append(PlanItem(taskID: task.id, name: task.name,
                                      oldRecurrence: task.recurrence, newRecurrence: task.recurrence,
                                      oldTimeZone: oldZone, newTimeZone: newZone,
                                      oldNextRun: oldNext, newNextRun: oldNext,
                                      action: "skip", reason: "unchanged"))
                continue
            }
            let newNext = nextRun(after: now, recurrence: newRecurrence, timeZone: newZone)
            // Keep oldZoneResolved referenced? resolved only used for legacy fallback validation.
            _ = oldZoneResolved
            items.append(PlanItem(taskID: task.id, name: task.name,
                                  oldRecurrence: task.recurrence, newRecurrence: newRecurrence,
                                  oldTimeZone: oldZone, newTimeZone: newZone,
                                  oldNextRun: oldNext, newNextRun: newNext,
                                  action: "update", reason: nil))
        }
        let updates = items.filter { $0.action == "update" }.count
        let skips = items.count - updates
        let hash = planHash(request: normalizedRequest, items: items, now: now)
        return .success(Plan(planID: UUID(), planHash: hash, createdAt: now,
                             expiresAt: now.addingTimeInterval(ttl),
                             request: normalizedRequest, items: items,
                             updateCount: updates, skipCount: skips))
    }

    static func apply(plan: Plan, tasks: [TaskInput], selectedTaskIDs: [UUID]? = nil,
                      now: Date = Date()) -> Result<[TaskEdit], Failure> {
        guard now <= plan.expiresAt else { return .failure(.planExpired) }
        let candidates = selectedTaskIDs ?? plan.items.filter { $0.action == "update" }.map(\.taskID)
        guard !candidates.isEmpty else { return .failure(.noChanges) }
        var seen = Set<UUID>()
        var edits: [TaskEdit] = []
        for id in candidates {
            guard seen.insert(id).inserted,
                  let item = plan.items.first(where: { $0.taskID == id }) else {
                return .failure(.invalidSelection)
            }
            guard item.action == "update" else { return .failure(.invalidSelection) }
            guard let current = tasks.first(where: { $0.id == id }) else { return .failure(.planStale) }
            let oldFingerprint = fingerprint(TaskInput(id: item.taskID, name: item.name,
                                                       recurrence: item.oldRecurrence,
                                                       timeZone: item.oldTimeZone))
            guard fingerprint(current) == oldFingerprint else { return .failure(.planStale) }
            edits.append(TaskEdit(taskID: id, recurrence: item.newRecurrence,
                                  setTimeZone: plan.request.setTimeZone,
                                  timeZone: item.newTimeZone))
        }
        guard !edits.isEmpty else { return .failure(.noChanges) }
        return .success(edits)
    }
}
