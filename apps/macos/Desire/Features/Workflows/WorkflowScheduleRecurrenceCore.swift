import Foundation

/// 定时工作流完整周期纯逻辑（v0.9.49 W-21，Foundation-only 进 harness）。
nonisolated enum WorkflowScheduleRecurrenceCore {
    static let minIntervalMinutes = 5
    static let maxIntervalMinutes = 10080

    enum Spec: Equatable, Sendable {
        case everyMinutes(Int)
        case daily(hour: Int, minute: Int)
        case weekly(weekday: Int, hour: Int, minute: Int)
        case monthly(day: Int, hour: Int, minute: Int)
        case once(at: Date)
    }

    enum Failure: Error, Equatable, Sendable {
        case intervalOutOfRange
        case invalidTime
        case invalidWeekday
        case invalidDay
        case invalidDate
        case onceInPast

        var code: String {
            switch self {
            case .intervalOutOfRange: return "interval-out-of-range"
            case .invalidTime: return "invalid-time"
            case .invalidWeekday: return "invalid-weekday"
            case .invalidDay: return "invalid-day"
            case .invalidDate: return "invalid-date"
            case .onceInPast: return "once-in-past"
            }
        }

        var message: String {
            switch self {
            case .intervalOutOfRange:
                return String(localized: "Interval must be between 5 and 10080 minutes.")
            case .invalidTime:
                return String(localized: "Enter a valid hour (0–23) and minute (0–59).")
            case .invalidWeekday:
                return String(localized: "Choose a valid weekday.")
            case .invalidDay:
                return String(localized: "Monthly day must be between 1 and 28.")
            case .invalidDate:
                return String(localized: "Enter a valid one-time date.")
            case .onceInPast:
                return String(localized: "The one-time run must be in the future.")
            }
        }
    }

    static func validate(_ spec: Spec, now: Date = Date()) -> Failure? {
        switch spec {
        case .everyMinutes(let n):
            guard (minIntervalMinutes...maxIntervalMinutes).contains(n) else { return .intervalOutOfRange }
        case .daily(let hour, let minute):
            guard (0...23).contains(hour), (0...59).contains(minute) else { return .invalidTime }
        case .weekly(let weekday, let hour, let minute):
            guard (1...7).contains(weekday) else { return .invalidWeekday }
            guard (0...23).contains(hour), (0...59).contains(minute) else { return .invalidTime }
        case .monthly(let day, let hour, let minute):
            guard (1...28).contains(day) else { return .invalidDay }
            guard (0...23).contains(hour), (0...59).contains(minute) else { return .invalidTime }
        case .once(let at):
            guard at.timeIntervalSince1970.isFinite else { return .invalidDate }
            guard at > now else { return .onceInPast }
        }
        return nil
    }

    static func nextRun(after now: Date, spec: Spec, calendar: Calendar = .current) -> Date? {
        if validate(Spec.everyMinutes(5)) != nil { return nil }
        switch spec {
        case .everyMinutes(let n):
            guard (minIntervalMinutes...maxIntervalMinutes).contains(n) else { return nil }
            return now.addingTimeInterval(TimeInterval(n * 60))
        case .daily(let hour, let minute):
            guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
            let start = calendar.startOfDay(for: now)
            guard let today = date(day: start, hour: hour, minute: minute, calendar: calendar) else { return nil }
            if today > now { return today }
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
            return date(day: tomorrow, hour: hour, minute: minute, calendar: calendar)
        case .weekly(let weekday, let hour, let minute):
            guard (1...7).contains(weekday), (0...23).contains(hour), (0...59).contains(minute) else { return nil }
            let start = calendar.startOfDay(for: now)
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                      calendar.component(.weekday, from: day) == weekday,
                      let candidate = date(day: day, hour: hour, minute: minute, calendar: calendar) else { continue }
                if candidate > now { return candidate }
            }
            return nil
        case .monthly(let dayOfMonth, let hour, let minute):
            guard (1...28).contains(dayOfMonth), (0...23).contains(hour), (0...59).contains(minute) else { return nil }
            let comps = calendar.dateComponents([.year, .month], from: now)
            guard let first = calendar.date(from: comps) else { return nil }
            for offset in 0...2 {
                guard let month = calendar.date(byAdding: .month, value: offset, to: first) else { continue }
                var mc = calendar.dateComponents([.year, .month], from: month)
                mc.day = dayOfMonth
                guard let candidate = calendar.date(from: mc),
                      let timed = date(day: candidate, hour: hour, minute: minute, calendar: calendar) else { continue }
                if timed > now { return timed }
            }
            return nil
        case .once(let at):
            guard at.timeIntervalSince1970.isFinite, at > now else { return nil }
            return at
        }
    }

    private static func date(day: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)
    }
}
