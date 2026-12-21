import Foundation

/// 运营日历 `.ics` 导出纯逻辑（v0.9.48 P-20，Foundation-only 进 harness）。
nonisolated enum PromotionCalendarICSCore {
    struct Options: Equatable, Sendable {
        var drafts = true
        var published = false
        var campaigns = false
        var runbook = true
        var runbookDone = false
    }

    struct Counts: Equatable, Sendable {
        var drafts = 0
        var published = 0
        var campaigns = 0
        var runbook = 0
        var total: Int { drafts + published + campaigns + runbook }
    }

    struct Preview: Equatable, Sendable {
        var counts: Counts
        var firstDate: Date?
        var lastDate: Date?
        var truncated = false
    }

    enum Failure: Error, Equatable, Sendable {
        case emptySelection
        case tooManyEvents
        case tooLarge

        var code: String {
            switch self {
            case .emptySelection: return "empty-selection"
            case .tooManyEvents: return "too-many-events"
            case .tooLarge: return "too-large"
            }
        }
    }

    static let maxEvents = 5000
    static let maxBytes = 2_000_000
    static let maxTitleChars = 500

    static func included(_ entry: PromotionCalendar.Entry, options: Options) -> Bool {
        switch entry.kind {
        case .draft: return options.drafts
        case .published: return options.published
        case .campaign: return options.campaigns
        case .runbook: return options.runbook && (entry.done ? options.runbookDone : true)
        }
    }

    static func filtered(_ entries: [PromotionCalendar.Entry], options: Options) -> [PromotionCalendar.Entry] {
        entries.filter { included($0, options: options) }.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            if lhs.kind != rhs.kind { return "\(lhs.kind)".localizedCaseInsensitiveCompare("\(rhs.kind)") == .orderedAscending }
            if lhs.title != rhs.title { return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    static func preview(_ entries: [PromotionCalendar.Entry], options: Options) -> Preview {
        let list = filtered(entries, options: options)
        let limited = Array(list.prefix(maxEvents))
        var counts = Counts()
        for e in limited {
            switch e.kind {
            case .draft: counts.drafts += 1
            case .published: counts.published += 1
            case .campaign: counts.campaigns += 1
            case .runbook: counts.runbook += 1
            }
        }
        return Preview(counts: counts, firstDate: limited.first?.date,
                       lastDate: limited.last?.date, truncated: list.count > maxEvents)
    }

    static func escapeText(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 92: out += "\\\\"
            case 44: out += "\\,"
            case 59: out += "\\;"
            case 13: continue
            case 10: out += "\\n"
            case 0..<32, 127: continue
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// RFC 5545 折行：每行 UTF-8 ≤75 字节，不拆 UTF-8 字符；续行以单空格开头。
    static func fold(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        var currentBytes = 0
        let limit = 75
        for ch in line {
            let bytes = String(ch).utf8.count
            let reserve = out.isEmpty ? 0 : 1
            if currentBytes + bytes + reserve > limit, !current.isEmpty {
                out.append((out.isEmpty ? "" : " ") + current)
                current = ""
                currentBytes = 0
            }
            current.append(ch)
            currentBytes += bytes
        }
        out.append((out.isEmpty ? "" : " ") + current)
        return out
    }

    static func dateStamp(_ date: Date, calendar: Calendar) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.calendar = calendar
        fmt.timeZone = calendar.timeZone
        fmt.dateFormat = "yyyyMMdd"
        return fmt.string(from: date)
    }

    static func utcStamp(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return fmt.string(from: date)
    }

    private static func kindRaw(_ kind: PromotionCalendar.Kind) -> String {
        switch kind {
        case .campaign: return "campaign"
        case .draft: return "draft"
        case .runbook: return "runbook"
        case .published: return "published"
        }
    }

    private static func uid(for entry: PromotionCalendar.Entry) -> String {
        if let postID = entry.postID { return "post-\(postID.uuidString)@desire.local" }
        if let stepID = entry.stepID { return "step-\(stepID.uuidString)@desire.local" }
        if let campaignID = entry.campaignID { return "campaign-\(campaignID.uuidString)@desire.local" }
        return "\(entry.id)@desire.local"
    }

    static func build(_ entries: [PromotionCalendar.Entry], options: Options,
                      now: Date = Date(), calendar: Calendar = .current) -> Result<String, Failure> {
        let list = filtered(entries, options: options)
        guard !list.isEmpty else { return .failure(.emptySelection) }
        guard list.count <= maxEvents else { return .failure(.tooManyEvents) }
        var lines: [String] = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Desire//Promotion Calendar//EN",
            "CALSCALE:GREGORIAN",
            "METHOD:PUBLISH",
            "X-WR-CALNAME:Desire Promotion Calendar",
            "X-WR-CALDESC:Local export from Desire",
        ]
        let stamp = utcStamp(now)
        for entry in list {
            let start = calendar.startOfDay(for: entry.date)
            let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            let title = String(entry.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTitleChars))
            let kind = kindRaw(entry.kind)
            var description = "Kind: \(kind)"
            if !entry.platform.isEmpty { description += " · Platform: \(entry.platform)" }
            if entry.done { description += " · Done" }
            if entry.overdue { description += " · Overdue" }
            let fields: [String] = [
                "BEGIN:VEVENT",
                "UID:\(uid(for: entry))",
                "DTSTAMP:\(stamp)",
                "DTSTART;VALUE=DATE:\(dateStamp(start, calendar: calendar))",
                "DTEND;VALUE=DATE:\(dateStamp(next, calendar: calendar))",
                "SUMMARY:\(title.isEmpty ? String(localized: "Untitled") : title)",
                "DESCRIPTION:\(description)",
                "CATEGORIES:promotion,\(kind)",
                "X-DESIRE-KIND:\(kind)",
                "X-DESIRE-OVERDUE:\(entry.overdue ? "true" : "false")",
                "X-DESIRE-DONE:\(entry.done ? "true" : "false")",
                "TRANSP:TRANSPARENT",
                "END:VEVENT",
            ]
            for field in fields {
                lines.append(contentsOf: fold(escapeICS(field)))
            }
        }
        lines.append("END:VCALENDAR")
        let text = lines.joined(separator: "\r\n") + "\r\n"
        guard text.utf8.count <= maxBytes else { return .failure(.tooLarge) }
        return .success(text)
    }

    /// 只转义字段冒号后的值（属性名/分隔符不能转义）；整行中冒号只转义一次首个值部分。
    private static func escapeICS(_ line: String) -> String {
        guard let idx = line.firstIndex(of: ":") else { return line }
        let name = String(line[..<idx])
        let value = String(line[line.index(after: idx)...])
        return name + ":" + escapeText(value)
    }
}
