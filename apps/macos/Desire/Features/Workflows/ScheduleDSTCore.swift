import Foundation

/// 定时任务/工作流 DST 风险报告纯逻辑（v0.9.51 W-23，Foundation-only 进 harness）。
/// 只描述现状：`scheduledAt` 一律复用 `TaskCalendar.upcoming` 的实际解析结果，
/// 本文件只负责识别请求本地时间是否落在春季 gap / 秋季 overlap 并报告，不改调度。
nonisolated enum ScheduleDSTCore {
    static let maxOccurrences = 8
    static let defaultWindowDays = 365
    static let maxWindowDays = 400

    enum Failure: Error, Equatable, Sendable {
        case invalidDays

        var code: String {
            switch self {
            case .invalidDays: return "invalid-days"
            }
        }
    }

    enum Classification: String, Codable, Equatable, Sendable {
        case normal
        case gapShifted = "gap-shifted"
        case ambiguousFirst = "ambiguous-first"
        case ambiguousSecond = "ambiguous-second"
        case none
        case intervalUnaffected = "interval-unaffected"
    }

    enum RiskLevel: String, Codable, Equatable, Hashable, Sendable {
        case none, low, high
    }

    struct Transition: Codable, Equatable, Sendable {
        var kind: String // gap | overlap
        var instant: Date
        var fromOffsetSeconds: Int
        var toOffsetSeconds: Int
        var localBefore: String
        var localAfter: String
    }

    struct Occurrence: Equatable, Sendable {
        var requestedLocal: String
        var scheduledAt: Date
        var actualLocal: String
        var classification: Classification
        var deltaMinutes: Int
        var transition: Transition?
    }

    struct Report: Equatable, Sendable {
        var timeZone: String
        var validTimeZone: Bool
        var fallbackUsed: Bool
        var windowDays: Int
        var occurrences: [Occurrence]
        var transitions: [Transition]
        var riskLevel: RiskLevel
        var warnings: [String]
    }

    // MARK: - Formatting helpers

    private static func gregorian(_ tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }

    private static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }()

    static func formatLocal(_ date: Date, timeZone: TimeZone) -> String {
        let c = gregorian(timeZone).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d",
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    private static func formatWall(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> String {
        String(format: "%04d-%02d-%02d %02d:%02d", y, mo, d, h, mi)
    }

    private static func daySerial(_ y: Int, _ mo: Int, _ d: Int) -> Int? {
        guard let date = utcCalendar.date(from: DateComponents(year: y, month: mo, day: d)) else {
            return nil
        }
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    private static func wallUTC(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date? {
        utcCalendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))
    }

    // MARK: - Transitions

    static func transitions(from start: Date, to end: Date, timeZone: TimeZone) -> [Transition] {
        var out: [Transition] = []
        var cursor = start
        var guardCount = 0
        while guardCount < 16 {
            guard let next = timeZone.nextDaylightSavingTimeTransition(after: cursor),
                  next <= end else { break }
            guardCount += 1
            let beforeOffset = timeZone.secondsFromGMT(for: next.addingTimeInterval(-1))
            let afterOffset = timeZone.secondsFromGMT(for: next)
            if beforeOffset != afterOffset {
                let kind = afterOffset > beforeOffset ? "gap" : "overlap"
                out.append(Transition(kind: kind, instant: next,
                                      fromOffsetSeconds: beforeOffset,
                                      toOffsetSeconds: afterOffset,
                                      localBefore: formatLocal(next.addingTimeInterval(-1), timeZone: timeZone),
                                      localAfter: formatLocal(next, timeZone: timeZone)))
            }
            cursor = next.addingTimeInterval(1)
        }
        return out
    }

    private static func fallbackTransition(around wall: Date, timeZone: TimeZone) -> Transition? {
        // Sample offsets around the wall time in 30-minute steps over ±2 days.
        var previous: (Date, Int)?
        var cursor = wall.addingTimeInterval(-2 * 86_400)
        let end = wall.addingTimeInterval(2 * 86_400)
        while cursor <= end {
            let offset = timeZone.secondsFromGMT(for: cursor)
            if let prev = previous, prev.1 != offset {
                let kind = offset > prev.1 ? "gap" : "overlap"
                return Transition(kind: kind, instant: cursor,
                                  fromOffsetSeconds: prev.1, toOffsetSeconds: offset,
                                  localBefore: formatLocal(cursor.addingTimeInterval(-1), timeZone: timeZone),
                                  localAfter: formatLocal(cursor, timeZone: timeZone))
            }
            previous = (cursor, offset)
            cursor = cursor.addingTimeInterval(1_800)
        }
        return nil
    }

    // MARK: - Occurrence classification

    private static func requestedWall(for occurrence: Date, rule: ScheduleDue.Rule,
                                      timeZone: TimeZone) -> (Int, Int, Int, Int, Int)? {
        let actual = gregorian(timeZone).dateComponents([.year, .month, .day, .hour, .minute], from: occurrence)
        guard let y = actual.year, let mo = actual.month, let d = actual.day else { return nil }
        switch rule {
        case .everyMinutes:
            return (y, mo, d, actual.hour ?? 0, actual.minute ?? 0)
        case .daily(let hour, let minute):
            return (y, mo, d, hour, minute)
        case .weekly(_, let hour, let minute):
            return (y, mo, d, hour, minute)
        case .monthly(let day, let hour, let minute):
            let clamped = min(28, max(1, day))
            return (y, mo, clamped, hour, minute)
        case .once:
            return (y, mo, d, actual.hour ?? 0, actual.minute ?? 0)
        }
    }

    private static func classify(requested: (Int, Int, Int, Int, Int), scheduledAt: Date,
                                 timeZone: TimeZone, transitions: [Transition]) -> (Classification, Int, Transition?) {
        let (y, mo, d, h, mi) = requested
        guard let wall = wallUTC(y, mo, d, h, mi) else { return (.normal, 0, nil) }
        // Collect distinct offsets visible in a ±3-day window and test which ones
        // map the requested wall clock back to the same local components.
        var offsets = Set<Int>()
        for hours in stride(from: -72, through: 72, by: 3) {
            offsets.insert(timeZone.secondsFromGMT(for: wall.addingTimeInterval(Double(hours) * 3_600)))
        }
        offsets.insert(timeZone.secondsFromGMT(for: wall))
        var candidates: [Date] = []
        let cal = gregorian(timeZone)
        for offset in offsets {
            let candidate = wall.addingTimeInterval(-Double(offset))
            guard timeZone.secondsFromGMT(for: candidate) == offset else { continue }
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: candidate)
            if c.year == y, c.month == mo, c.day == d, c.hour == h, c.minute == mi {
                if !candidates.contains(candidate) { candidates.append(candidate) }
            }
        }
        candidates.sort()
        if candidates.count >= 2 {
            let first = candidates[0]
            let second = candidates[1]
            let firstIsChosen = abs(scheduledAt.timeIntervalSince(first)) <= abs(scheduledAt.timeIntervalSince(second))
            let trans = transitions.first { $0.kind == "overlap" && abs($0.instant.timeIntervalSince(wall)) < 3 * 86_400 }
                ?? fallbackTransition(around: wall, timeZone: timeZone)
            return (firstIsChosen ? .ambiguousFirst : .ambiguousSecond, 0, trans)
        }
        if candidates.count == 1 {
            let chosen = candidates[0]
            if abs(scheduledAt.timeIntervalSince(chosen)) < 60 {
                return (.normal, 0, nil)
            }
            // Existing TaskCalendar arithmetic can carry a post-gap shift into
            // later occurrences (e.g. 02:30 -> 03:30 for following days). Report
            // the real requested-vs-actual difference honestly.
            let actual = cal.dateComponents([.year, .month, .day, .hour, .minute], from: scheduledAt)
            var delta = 0
            if let ay = actual.year, let amo = actual.month, let ad = actual.day,
               let ah = actual.hour, let ami = actual.minute,
               let reqSerial = daySerial(y, mo, d), let actSerial = daySerial(ay, amo, ad) {
                delta = (actSerial - reqSerial) * 1440 + (ah * 60 + ami) - (h * 60 + mi)
            }
            let trans = transitions.first { $0.kind == "gap" && abs($0.instant.timeIntervalSince(wall)) < 3 * 86_400 }
                ?? fallbackTransition(around: wall, timeZone: timeZone)
            return (.gapShifted, delta, trans)
        }
        // No valid mapping => requested wall time falls in a spring-forward gap.
        let trans = transitions.first { $0.kind == "gap" && abs($0.instant.timeIntervalSince(wall)) < 3 * 86_400 }
            ?? fallbackTransition(around: wall, timeZone: timeZone)
        let actual = cal.dateComponents([.year, .month, .day, .hour, .minute], from: scheduledAt)
        var delta = 0
        if let ay = actual.year, let amo = actual.month, let ad = actual.day,
           let ah = actual.hour, let ami = actual.minute,
           let reqSerial = daySerial(y, mo, d), let actSerial = daySerial(ay, amo, ad) {
            delta = (actSerial - reqSerial) * 1440 + (ah * 60 + ami) - (h * 60 + mi)
        }
        return (.gapShifted, delta, trans)
    }

    // MARK: - Report

    static func report(rule: ScheduleDue.Rule, timeZone rawTimeZone: String?,
                       after: Date, windowDays: Int = defaultWindowDays,
                       now: Date = Date()) -> Result<Report, Failure> {
        guard windowDays >= 1, windowDays <= maxWindowDays else { return .failure(.invalidDays) }
        let resolved = TaskCalendar.resolvedTimeZone(rawTimeZone)
        let zone = TimeZone(identifier: resolved.identifier) ?? .current
        let calendar = gregorian(zone)
        let start = after
        let end = start.addingTimeInterval(Double(windowDays) * 86_400)
        let transitions = transitions(from: start, to: end, timeZone: zone)
        var warnings: [String] = []
        if !resolved.valid { warnings.append("timezone-fallback") }

        var occurrences: [Occurrence] = []
        switch rule {
        case .everyMinutes(let minutes):
            let interval = Double(max(5, minutes)) * 60
            for i in 1...3 {
                let at = start.addingTimeInterval(interval * Double(i))
                let local = formatLocal(at, timeZone: zone)
                occurrences.append(Occurrence(requestedLocal: local, scheduledAt: at,
                                              actualLocal: local,
                                              classification: .intervalUnaffected,
                                              deltaMinutes: 0, transition: nil))
            }
            return .success(Report(timeZone: zone.identifier, validTimeZone: resolved.valid,
                                   fallbackUsed: !resolved.valid, windowDays: windowDays,
                                   occurrences: occurrences, transitions: transitions,
                                   riskLevel: .none, warnings: warnings))
        case .once(let at):
            if at > start {
                let local = formatLocal(at, timeZone: zone)
                occurrences.append(Occurrence(requestedLocal: local, scheduledAt: at,
                                              actualLocal: local, classification: .none,
                                              deltaMinutes: 0, transition: nil))
            }
            return .success(Report(timeZone: zone.identifier, validTimeZone: resolved.valid,
                                   fallbackUsed: !resolved.valid, windowDays: windowDays,
                                   occurrences: occurrences, transitions: transitions,
                                   riskLevel: .none, warnings: warnings))
        case .daily, .weekly, .monthly:
            let dates = TaskCalendar.upcoming(rule: rule, after: start,
                                              count: maxOccurrences, calendar: calendar)
            for date in dates where date <= end {
                guard let requested = requestedWall(for: date, rule: rule, timeZone: zone) else { continue }
                let (classification, delta, transition) = classify(
                    requested: requested, scheduledAt: date,
                    timeZone: zone, transitions: transitions)
                occurrences.append(Occurrence(
                    requestedLocal: formatWall(requested.0, requested.1, requested.2, requested.3, requested.4),
                    scheduledAt: date,
                    actualLocal: formatLocal(date, timeZone: zone),
                    classification: classification,
                    deltaMinutes: delta,
                    transition: transition))
            }
        }
        let risky = occurrences.contains {
            $0.classification == .gapShifted || $0.classification == .ambiguousFirst
                || $0.classification == .ambiguousSecond
        }
        let risk: RiskLevel = risky ? .high : (transitions.isEmpty ? .none : .low)
        return .success(Report(timeZone: zone.identifier, validTimeZone: resolved.valid,
                               fallbackUsed: !resolved.valid, windowDays: windowDays,
                               occurrences: occurrences, transitions: transitions,
                               riskLevel: risk, warnings: warnings))
    }

    static func reportPayload(_ report: Report) -> [String: Any] {
        let occ: [[String: Any]] = report.occurrences.map { o in
            var d: [String: Any] = [
                "requestedLocal": o.requestedLocal,
                "scheduledAt": ISO8601DateFormatter().string(from: o.scheduledAt),
                "actualLocal": o.actualLocal,
                "classification": o.classification.rawValue,
                "deltaMinutes": o.deltaMinutes,
            ]
            if let t = o.transition { d["transition"] = transitionPayload(t) }
            return d
        }
        let tr: [[String: Any]] = report.transitions.map(transitionPayload)
        return [
            "timeZone": report.timeZone,
            "validTimeZone": report.validTimeZone,
            "fallbackUsed": report.fallbackUsed,
            "windowDays": report.windowDays,
            "riskLevel": report.riskLevel.rawValue,
            "warnings": report.warnings,
            "occurrences": occ,
            "transitions": tr,
        ]
    }

    private static func transitionPayload(_ t: Transition) -> [String: Any] {
        [
            "kind": t.kind,
            "instant": ISO8601DateFormatter().string(from: t.instant),
            "fromOffsetSeconds": t.fromOffsetSeconds,
            "toOffsetSeconds": t.toOffsetSeconds,
            "localBefore": t.localBefore,
            "localAfter": t.localAfter,
        ]
    }
}
