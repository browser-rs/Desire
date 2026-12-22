import Foundation

/// 运营日历提醒纯逻辑（v0.9.49 P-21，v0.9.50 P-22 多时段/星期）。
/// Foundation-only 进 harness；兼容旧 Config/State/decide API。
nonisolated enum PromotionReminderCore {
    static let maxSlots = 4
    static let allWeekdays: [Int] = Array(1...7)
    static let maxPreviewTitles = 3
    static let maxPreviewChars = 60

    struct Slot: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var hour: Int
        var minute: Int

        init(id: String = UUID().uuidString, hour: Int, minute: Int) {
            self.id = id
            self.hour = hour
            self.minute = minute
        }

        private enum CodingKeys: String, CodingKey { case id, hour, minute }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
            hour = (try? c.decodeIfPresent(Int.self, forKey: .hour)) ?? 9
            minute = (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? 0
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(hour, forKey: .hour)
            try c.encode(minute, forKey: .minute)
        }

        var minutesOfDay: Int { hour * 60 + minute }
    }

    struct Config: Codable, Equatable, Sendable {
        var enabled: Bool
        var slots: [Slot]
        var weekdays: [Int]

        /// 旧字段镜像：读取当前第一时段，方便旧调用方/桥兼容；显式 hour/minute 构造会建单时段配置。
        var hour: Int { slots.first?.hour ?? 9 }
        var minute: Int { slots.first?.minute ?? 0 }

        init(enabled: Bool = false) {
            self.enabled = enabled
            self.slots = [Slot(id: "legacy-09-00", hour: 9, minute: 0)]
            self.weekdays = PromotionReminderCore.allWeekdays
        }

        init(enabled: Bool, hour: Int, minute: Int) {
            self.enabled = enabled
            self.slots = [Slot(id: "legacy-\(hour)-\(minute)", hour: hour, minute: minute)]
            self.weekdays = PromotionReminderCore.allWeekdays
        }

        init(enabled: Bool, slots: [Slot], weekdays: [Int]) {
            self.enabled = enabled
            self.slots = slots
            self.weekdays = weekdays
        }

        private enum CodingKeys: String, CodingKey {
            case enabled, slots, weekdays, hour, minute
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
            weekdays = (try? c.decodeIfPresent([Int].self, forKey: .weekdays))
                ?? PromotionReminderCore.allWeekdays
            if let decoded = try? c.decodeIfPresent([Slot].self, forKey: .slots) {
                slots = decoded
            } else {
                let h = (try? c.decodeIfPresent(Int.self, forKey: .hour)) ?? 9
                let m = (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? 0
                slots = [Slot(id: "legacy-\(h)-\(m)", hour: h, minute: m)]
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(enabled, forKey: .enabled)
            try c.encode(slots, forKey: .slots)
            try c.encode(weekdays, forKey: .weekdays)
            try c.encode(hour, forKey: .hour)
            try c.encode(minute, forKey: .minute)
        }
    }

    struct State: Codable, Equatable, Sendable {
        var lastEvaluatedDay: String? = nil
        var lastDeliveredDay: String? = nil
        var lastOutcome: String? = nil
        var lastFiredAt: Date? = nil
        var handledSlotKeys: [String]? = nil

        private enum CodingKeys: String, CodingKey {
            case lastEvaluatedDay, lastDeliveredDay, lastOutcome, lastFiredAt, handledSlotKeys
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            lastEvaluatedDay = try? c.decodeIfPresent(String.self, forKey: .lastEvaluatedDay)
            lastDeliveredDay = try? c.decodeIfPresent(String.self, forKey: .lastDeliveredDay)
            lastOutcome = try? c.decodeIfPresent(String.self, forKey: .lastOutcome)
            lastFiredAt = try? c.decodeIfPresent(Date.self, forKey: .lastFiredAt)
            handledSlotKeys = try? c.decodeIfPresent([String].self, forKey: .handledSlotKeys)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(lastEvaluatedDay, forKey: .lastEvaluatedDay)
            try c.encodeIfPresent(lastDeliveredDay, forKey: .lastDeliveredDay)
            try c.encodeIfPresent(lastOutcome, forKey: .lastOutcome)
            try c.encodeIfPresent(lastFiredAt, forKey: .lastFiredAt)
            try c.encodeIfPresent(handledSlotKeys, forKey: .handledSlotKeys)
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

    /// 旧 P-21 API（决定值）——保留给既有调用/测试；Store 使用 SlotDecision。
    enum Decision: Equatable, Sendable {
        case skipped(String)
        case empty(Summary)
        case notify(Summary)
    }

    enum SlotDecision: Equatable, Sendable {
        case skipped(String)
        case empty(Summary, Slot)
        case notify(Summary, Slot)
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidTime
        case tooManySlots
        case noSlots
        case duplicateSlot
        case invalidWeekday
        case noWeekdays
        case invalidInput

        var code: String {
            switch self {
            case .invalidTime: return "invalid-time"
            case .tooManySlots: return "too-many-slots"
            case .noSlots: return "no-slots"
            case .duplicateSlot: return "duplicate-slot"
            case .invalidWeekday: return "invalid-weekday"
            case .noWeekdays: return "no-weekdays"
            case .invalidInput: return "invalid-input"
            }
        }

        var message: String {
            switch self {
            case .invalidTime:
                return String(localized: "Enter a valid time (hour 0–23, minute 0–59).")
            case .tooManySlots:
                return String(localized: "Use at most 4 reminder times.")
            case .noSlots:
                return String(localized: "Add at least one reminder time.")
            case .duplicateSlot:
                return String(localized: "Reminder times must be different.")
            case .invalidWeekday:
                return String(localized: "Choose valid weekdays.")
            case .noWeekdays:
                return String(localized: "Choose at least one weekday.")
            case .invalidInput:
                return String(localized: "The reminder configuration is invalid.")
            }
        }
    }

    static func normalized(_ config: Config) -> Config? {
        guard !config.slots.isEmpty else { return nil }
        guard config.slots.count <= maxSlots else { return nil }
        var seenTimes = Set<Int>()
        var seenIDs = Set<String>()
        var slots: [Slot] = []
        for slot in config.slots {
            guard (0...23).contains(slot.hour), (0...59).contains(slot.minute) else { return nil }
            let key = slot.hour * 60 + slot.minute
            guard seenTimes.insert(key).inserted else { return nil }
            var id = slot.id.trimmingCharacters(in: .whitespacesAndNewlines)
            if id.isEmpty { id = "slot-\(slot.hour)-\(slot.minute)" }
            guard seenIDs.insert(id).inserted else { return nil }
            slots.append(Slot(id: id, hour: slot.hour, minute: slot.minute))
        }
        slots.sort { ($0.hour, $0.minute, $0.id) < ($1.hour, $1.minute, $1.id) }
        var days = Set<Int>()
        for day in config.weekdays {
            guard (1...7).contains(day) else { return nil }
            days.insert(day)
        }
        guard !days.isEmpty else { return nil }
        return Config(enabled: config.enabled, slots: slots, weekdays: days.sorted())
    }

    static func validate(config: Config) -> Failure? {
        guard !config.slots.isEmpty else { return .noSlots }
        guard config.slots.count <= maxSlots else { return .tooManySlots }
        var seenTimes = Set<Int>()
        var seenIDs = Set<String>()
        for slot in config.slots {
            guard (0...23).contains(slot.hour), (0...59).contains(slot.minute) else { return .invalidTime }
            guard seenTimes.insert(slot.hour * 60 + slot.minute).inserted else { return .duplicateSlot }
            let id = slot.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seenIDs.insert(id).inserted else { return .invalidInput }
        }
        guard !config.weekdays.isEmpty else { return .noWeekdays }
        for day in config.weekdays {
            guard (1...7).contains(day) else { return .invalidWeekday }
        }
        return nil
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

    static func slotKey(day: String, slotID: String) -> String {
        "\(day)#\(slotID)"
    }

    static func handledKeys(_ state: State, day: String, config: Config) -> Set<String> {
        var keys = Set((state.handledSlotKeys ?? []).filter { $0.hasPrefix(day + "#") })
        // v0.9.49 旧 State 无 handledSlotKeys：若今天已发过且配置仍为单时段，视为该时段已处理。
        if state.handledSlotKeys == nil,
           state.lastDeliveredDay == day,
           let first = normalized(config)?.slots.first {
            keys.insert(slotKey(day: day, slotID: first.id))
        }
        return keys
    }

    static func prunedState(_ state: State, day: String) -> State {
        var next = state
        if let keys = state.handledSlotKeys {
            next.handledSlotKeys = keys.filter { $0.hasPrefix(day + "#") }.sorted()
        }
        return next
    }

    /// 选中某时段时要标记为已处理的所有已过时段（含选中时段，防止迟到补发/删时段后旧时段复活）。
    static func keysThrough(config: Config, selected: Slot, day: String) -> [String] {
        let ordered = normalized(config)?.slots ?? config.slots
        let limit = selected.hour * 60 + selected.minute
        return ordered.filter { $0.hour * 60 + $0.minute <= limit }
            .map { slotKey(day: day, slotID: $0.id) }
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

    /// v0.9.50 P-22 多时段/星期决策。
    static func decideForSlot(config rawConfig: Config, state: State, entries: [PromotionCalendar.Entry],
                              now: Date, calendar: Calendar = .current, forceTime: Bool = false,
                              forcedSlotID: String? = nil) -> SlotDecision {
        guard let config = normalized(rawConfig) else { return .skipped("invalid-config") }
        guard config.enabled else { return .skipped("disabled") }
        let day = dayKey(now, calendar: calendar)
        let weekday = calendar.component(.weekday, from: now)
        guard config.weekdays.contains(weekday) else { return .skipped("weekday-skipped") }
        let handled = handledKeys(state, day: day, config: config)
        let nowMinutes = minutesSinceMidnight(now, calendar: calendar)

        let selected: Slot
        if let forcedSlotID, !forcedSlotID.isEmpty {
            guard let slot = config.slots.first(where: { $0.id == forcedSlotID }) else {
                return .skipped("unknown-slot")
            }
            if !forceTime, nowMinutes < slot.minutesOfDay { return .skipped("before-time") }
            if handled.contains(slotKey(day: day, slotID: slot.id)) {
                return .skipped("already-evaluated")
            }
            selected = slot
        } else if forceTime {
            guard let slot = config.slots.first(where: { !handled.contains(slotKey(day: day, slotID: $0.id)) }) else {
                return .skipped("already-evaluated")
            }
            selected = slot
        } else {
            let elapsed = config.slots.filter { $0.minutesOfDay <= nowMinutes }
            guard let latest = elapsed.last else { return .skipped("before-time") }
            if handled.contains(slotKey(day: day, slotID: latest.id)) {
                return .skipped("already-evaluated")
            }
            selected = latest
        }
        let summary = summary(entries: entries, now: now, calendar: calendar)
        if summary.total == 0 { return .empty(summary, selected) }
        return .notify(summary, selected)
    }

    static func nextOccurrence(after now: Date, config rawConfig: Config,
                               calendar: Calendar = .current) -> Date? {
        guard let config = normalized(rawConfig), config.enabled else { return nil }
        let start = calendar.startOfDay(for: now)
        for dayOffset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: start) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            guard config.weekdays.contains(weekday) else { continue }
            for slot in config.slots.sorted(by: { $0.minutesOfDay < $1.minutesOfDay }) {
                var comps = calendar.dateComponents([.year, .month, .day], from: day)
                comps.hour = slot.hour
                comps.minute = slot.minute
                comps.second = 0
                if let candidate = calendar.date(from: comps), candidate > now { return candidate }
            }
        }
        return nil
    }

    // MARK: - Legacy v0.9.49 API (kept for existing callers/tests)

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
