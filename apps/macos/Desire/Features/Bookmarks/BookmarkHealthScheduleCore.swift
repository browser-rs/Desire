import Foundation

/// 书签健康巡检计划纯逻辑（v0.9.49 B-22，Foundation-only 进 harness）。
/// 只做配置归一、到期与下次运行计算；不读网络/书签/磁盘。
nonisolated enum BookmarkHealthScheduleCore {
    enum Frequency: String, Codable, Equatable, Sendable {
        case daily
        case weekly
    }

    struct Schedule: Codable, Equatable, Sendable {
        var enabled: Bool = false
        var frequency: Frequency = .daily
        /// 1=Sunday … 7=Saturday（Calendar 口径），仅 weekly 使用。
        var weekday: Int = 2
        var hour: Int = 9
        var minute: Int = 0
        var limit: Int = 100

        private enum CodingKeys: String, CodingKey {
            case enabled, frequency, weekday, hour, minute, limit
        }

        init(enabled: Bool = false, frequency: Frequency = .daily,
             weekday: Int = 2, hour: Int = 9, minute: Int = 0, limit: Int = 100) {
            self.enabled = enabled
            self.frequency = frequency
            self.weekday = weekday
            self.hour = hour
            self.minute = minute
            self.limit = limit
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
            frequency = try c.decodeIfPresent(Frequency.self, forKey: .frequency) ?? .daily
            weekday = try c.decodeIfPresent(Int.self, forKey: .weekday) ?? 2
            hour = try c.decodeIfPresent(Int.self, forKey: .hour) ?? 9
            minute = try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0
            limit = try c.decodeIfPresent(Int.self, forKey: .limit) ?? 100
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidSchedule

        var code: String { "invalid-schedule" }
    }

    static let allowedLimits = [50, 100, 200]

    static func normalized(_ s: Schedule) -> Schedule? {
        guard (0...23).contains(s.hour), (0...59).contains(s.minute),
              (1...7).contains(s.weekday), allowedLimits.contains(s.limit) else { return nil }
        return s
    }

    static func normalizedOrNil(_ raw: Data?) -> Schedule? {
        guard let raw, let decoded = try? JSONDecoder().decode(Schedule.self, from: raw) else { return nil }
        return normalized(decoded)
    }

    static func encode(_ schedule: Schedule) -> Data? {
        guard normalized(schedule) != nil else { return nil }
        return try? JSONEncoder().encode(schedule)
    }

    private static func scheduledTime(for day: Date, schedule: Schedule, calendar: Calendar) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = schedule.hour
        comps.minute = schedule.minute
        comps.second = 0
        return calendar.date(from: comps)
    }

    private static func latestScheduled(atOrBefore now: Date, schedule: Schedule, calendar: Calendar) -> Date? {
        let todayStart = calendar.startOfDay(for: now)
        guard var candidate = scheduledTime(for: todayStart, schedule: schedule, calendar: calendar) else { return nil }
        if schedule.frequency == .daily {
            if candidate > now { candidate = calendar.date(byAdding: .day, value: -1, to: candidate) ?? candidate }
            return candidate
        }
        let targetWeekday = schedule.weekday
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart),
                  let time = scheduledTime(for: day, schedule: schedule, calendar: calendar) else { continue }
            if calendar.component(.weekday, from: day) == targetWeekday, time <= now { return time }
        }
        return nil
    }

    static func nextRun(after now: Date, schedule raw: Schedule,
                        calendar: Calendar = .current) -> Date? {
        guard let schedule = normalized(raw), schedule.enabled else { return nil }
        let todayStart = calendar.startOfDay(for: now)
        if schedule.frequency == .daily {
            guard let today = scheduledTime(for: todayStart, schedule: schedule, calendar: calendar) else { return nil }
            if today > now { return today }
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) else { return nil }
            return scheduledTime(for: tomorrow, schedule: schedule, calendar: calendar)
        }
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: todayStart),
                  calendar.component(.weekday, from: day) == schedule.weekday,
                  let time = scheduledTime(for: day, schedule: schedule, calendar: calendar) else { continue }
            if time > now { return time }
        }
        return nil
    }

    /// 到期判定：仅在 enabled、最近计划时刻存在且 lastScheduledAt 早于该时刻（或为空）时 true。
    /// 错过多周期只触发一次，不返回次数。
    static func isDue(_ raw: Schedule, now: Date, lastScheduledAt: Date?,
                      calendar: Calendar = .current) -> Bool {
        guard let schedule = normalized(raw), schedule.enabled else { return false }
        if let last = lastScheduledAt {
            guard let latest = latestScheduled(atOrBefore: now, schedule: schedule, calendar: calendar) else { return false }
            return last < latest
        }
        // 首次无历史：只在今天正好是计划日且今天计划时刻已到才触发，避免启用即补跑“昨天”。
        let todayStart = calendar.startOfDay(for: now)
        if schedule.frequency == .weekly,
           calendar.component(.weekday, from: todayStart) != schedule.weekday { return false }
        guard let today = scheduledTime(for: todayStart, schedule: schedule, calendar: calendar) else { return false }
        return today <= now
    }
}
