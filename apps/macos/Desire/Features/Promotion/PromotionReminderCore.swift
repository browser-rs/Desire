import Foundation

/// 运营日历到期提醒纯逻辑（v0.9.49 P-21，Foundation-only 进 harness）。
nonisolated enum PromotionReminderCore {
    struct Config: Codable, Equatable, Sendable {
        var enabled: Bool = false
        var hour: Int = 9
        var minute: Int = 0

        private enum CodingKeys: String, CodingKey { case enabled, hour, minute }

        init(enabled: Bool = false, hour: Int = 9, minute: Int = 0) {
            self.enabled = enabled
            self.hour = hour
            self.minute = minute
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
            hour = (try? c.decodeIfPresent(Int.self, forKey: .hour)) ?? 9
            minute = (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? 0
        }
    }

    struct State: Codable, Equatable, Sendable {
        var lastEvaluatedDay: String? = nil
        var lastDeliveredDay: String? = nil
        var lastOutcome: String? = nil
        var lastFiredAt: Date? = nil

        private enum CodingKeys: String, CodingKey {
            case lastEvaluatedDay, lastDeliveredDay, lastOutcome, lastFiredAt
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            lastEvaluatedDay = try? c.decodeIfPresent(String.self, forKey: .lastEvaluatedDay)
            lastDeliveredDay = try? c.decodeIfPresent(String.self, forKey: .lastDeliveredDay)
            lastOutcome = try? c.decodeIfPresent(String.self, forKey: .lastOutcome)
            lastFiredAt = try? c.decodeIfPresent(Date.self, forKey: .lastFiredAt)
        }
    }

    struct Summary: Equatable, Sendable {
        var dayKey: String
        var total: Int
        var overdue: Int
        var draftCount: Int
        var runbookCount: Int
        var previewTitles: [String]
    }

    enum Decision: Equatable, Sendable {
        case skipped(String)
        case empty(Summary)
        case notify(Summary)
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidTime

        var code: String { "invalid-time" }
        var message: String { String(localized: "Enter a valid time (hour 0–23, minute 0–59).") }
    }

    static let maxPreviewTitles = 3
    static let maxPreviewChars = 60

    static func normalized(_ config: Config) -> Config? {
        guard (0...23).contains(config.hour), (0...59).contains(config.minute) else { return nil }
        return config
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func minutesSinceMidnight(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func isDueTime(_ config: Config, now: Date, calendar: Calendar = .current) -> Bool {
        let minutes = minutesSinceMidnight(now, calendar: calendar)
        return minutes >= config.hour * 60 + config.minute
    }

    static func summary(entries: [PromotionCalendar.Entry], now: Date,
                        calendar: Calendar = .current) -> Summary {
        let today = calendar.startOfDay(for: now)
        let due = entries.filter { entry in
            guard entry.kind == .draft || entry.kind == .runbook, !entry.done else { return false }
            return calendar.startOfDay(for: entry.date) <= today
        }.sorted { lhs, rhs in
            if lhs.overdue != rhs.overdue { return lhs.overdue }
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            let t = lhs.title.localizedStandardCompare(rhs.title)
            if t != .orderedSame { return t == .orderedAscending }
            return lhs.id < rhs.id
        }
        let titles = due.prefix(maxPreviewTitles).map { entry -> String in
            let t = entry.title.replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return t.count <= maxPreviewChars ? t : String(t.prefix(maxPreviewChars))
        }
        return Summary(dayKey: dayKey(now, calendar: calendar), total: due.count,
                       overdue: due.filter(\.overdue).count,
                       draftCount: due.filter { $0.kind == .draft }.count,
                       runbookCount: due.filter { $0.kind == .runbook }.count,
                       previewTitles: titles)
    }

    static func decide(config rawConfig: Config, state: State, entries: [PromotionCalendar.Entry],
                       now: Date, calendar: Calendar = .current, forceTime: Bool = false) -> Decision {
        guard let config = normalized(rawConfig), config.enabled else {
            return .skipped("disabled")
        }
        let day = dayKey(now, calendar: calendar)
        if state.lastEvaluatedDay == day { return .skipped("already-evaluated") }
        if !forceTime && !isDueTime(config, now: now, calendar: calendar) {
            return .skipped("before-time")
        }
        let summary = summary(entries: entries, now: now, calendar: calendar)
        if summary.total == 0 { return .empty(summary) }
        return .notify(summary)
    }

    static func markedEvaluated(_ state: State, day: String, outcome: String, now: Date) -> State {
        var next = state
        next.lastEvaluatedDay = day
        next.lastOutcome = outcome
        next.lastFiredAt = now
        return next
    }

    static func markedDelivered(_ state: State, day: String, now: Date) -> State {
        var next = markedEvaluated(state, day: day, outcome: "notified", now: now)
        next.lastDeliveredDay = day
        return next
    }

    static func decodeConfig(_ data: Data?) -> Config? {
        guard let data, let cfg = try? JSONDecoder().decode(Config.self, from: data) else { return nil }
        return normalized(cfg)
    }

    static func encodeConfig(_ config: Config) -> Data? {
        guard normalized(config) != nil else { return nil }
        return try? JSONEncoder().encode(config)
    }

    static func decodeState(_ data: Data?) -> State {
        guard let data else { return State() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(State.self, from: data)) ?? State()
    }

    static func encodeState(_ state: State) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(state)
    }
}
