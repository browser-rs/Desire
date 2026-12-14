import Foundation

/// 定时任务的下一次运行（v0.8.82 批 2）：纯时间算术，面板日历与桥共用。
/// 只回答“从 after 之后的 count 次应跑时刻”，不关心 lastFiredAt/补跑；
/// 补跑仍由 `ScheduleDue` 判定。
nonisolated enum TaskCalendar {
    /// 任务时区（v0.9.21 ④-2）：IANA 标识 → 时区；nil / 非法 → 本机。
    /// `valid == false` 时任务卡会标出"回退本机"。
    static func resolvedTimeZone(_ raw: String?) -> (identifier: String, valid: Bool) {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (TimeZone.current.identifier, true)
        }
        guard let zone = TimeZone(identifier: trimmed) else {
            return (TimeZone.current.identifier, false)
        }
        return (zone.identifier, true)
    }

    /// 按任务时区取日历（日/周任务的"每天 HH:MM"按这个时区算）。
    static func calendar(forTimeZone raw: String?) -> Calendar {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: Self.resolvedTimeZone(raw).identifier)
            ?? .current
        return calendar
    }

    static func upcoming(rule: ScheduleDue.Rule, after: Date, count: Int,
                         calendar: Calendar = .current) -> [Date] {
        guard count > 0 else { return [] }
        switch rule {
        case .everyMinutes(let minutes):
            let interval = Double(max(5, minutes)) * 60
            return (1...count).map { after.addingTimeInterval(interval * Double($0)) }

        case .daily(let hour, let minute):
            guard var candidate = occurrence(on: after, hour: hour, minute: minute,
                                             calendar: calendar) else { return [] }
            if candidate <= after {
                candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
            }
            var out: [Date] = []
            for _ in 0..<count {
                guard candidate > after else { break }
                out.append(candidate)
                candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
            }
            return out

        case .weekly(let weekday, let hour, let minute):
            guard let todayAt = occurrence(on: after, hour: hour, minute: minute,
                                           calendar: calendar) else { return [] }
            let delta = (weekday - calendar.component(.weekday, from: after) + 7) % 7
            var candidate = calendar.date(byAdding: .day, value: delta, to: todayAt) ?? todayAt
            if candidate <= after {
                candidate = calendar.date(byAdding: .day, value: 7, to: candidate) ?? candidate
            }
            var out: [Date] = []
            for _ in 0..<count {
                guard candidate > after else { break }
                out.append(candidate)
                candidate = calendar.date(byAdding: .day, value: 7, to: candidate) ?? candidate
            }
            return out

        case .monthly(let day, let hour, let minute):
            // 每月（v0.9.23 ④-1）：day 钳在 1–28（不跳月）；本月时刻已过就
            // 顺延到下月，再由 Calendar 逐月加（跨年自然进位）。
            let clamped = min(28, max(1, day))
            let parts = calendar.dateComponents([.year, .month], from: after)
            guard var candidate = calendar.date(from: DateComponents(
                year: parts.year, month: parts.month, day: clamped,
                hour: hour, minute: minute)) else { return [] }
            var guardCount = 0
            while candidate <= after, guardCount < 2400 {
                guard let next = calendar.date(byAdding: .month, value: 1, to: candidate) else {
                    return []
                }
                candidate = next
                guardCount += 1
            }
            guard candidate > after else { return [] }
            var out: [Date] = []
            for _ in 0..<count {
                out.append(candidate)
                guard let next = calendar.date(byAdding: .month, value: 1, to: candidate) else {
                    break
                }
                candidate = next
            }
            return out

        case .once(let at):
            // 一次性：只有一个应跑时刻；已经过去就没有"下一次"。
            return at > after ? [at] : []
        }
    }

    private static func occurrence(on date: Date, hour: Int, minute: Int,
                                   calendar: Calendar) -> Date? {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month,
                                                  day: parts.day, hour: hour, minute: minute))
    }
}
