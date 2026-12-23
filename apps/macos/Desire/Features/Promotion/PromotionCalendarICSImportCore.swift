import CryptoKit
import Foundation

/// 运营日历 ICS 导入对照与只读外部事件层纯逻辑（v0.9.51 P-23，Foundation-only）。
/// - 只解析 RFC 5545 子集；RRULE/RDATE/EXDATE/RECURRENCE-ID 不展开，标记跳过。
/// - 对照报告只读：绝不修改本地草稿/已发帖/战役/Runbook。
/// - 外部层是独立 schema 文件模型，不并入 `PromotionCalendar.entries`。
nonisolated enum PromotionCalendarICSImportCore {
    static let layerSchema = "desire-promotion-external-calendar/1"
    static let maxBytes = 2_000_000
    static let maxEvents = 5000
    static let maxTitleChars = 500
    static let maxNotesChars = 2000
    static let maxLocationChars = 500
    static let maxUIDChars = 200
    static let maxLineUnfoldBytes = 1_000_000

    enum Failure: Error, Equatable, Sendable {
        case pathInvalid
        case readFailed
        case icsTooLarge
        case tooManyEvents
        case invalidICS
        case noEvents
        case confirmRequired
        case writeFailed
        case emptyLayer

        var code: String {
            switch self {
            case .pathInvalid: return "path-invalid"
            case .readFailed: return "read-failed"
            case .icsTooLarge: return "ics-too-large"
            case .tooManyEvents: return "too-many-events"
            case .invalidICS: return "invalid-ics"
            case .noEvents: return "no-events"
            case .confirmRequired: return "confirm-required"
            case .writeFailed: return "write-failed"
            case .emptyLayer: return "empty-layer"
            }
        }
    }

    struct SkippedRecurrence: Equatable, Sendable {
        var uid: String
        var summary: String
        var recurrence: String
    }

    struct InvalidRow: Equatable, Sendable {
        var index: Int
        var uid: String?
        var summary: String?
        var code: String
        var message: String
    }

    struct ParsedEvent: Equatable, Sendable {
        var uid: String
        var summary: String
        var location: String
        var notes: String
        var start: Date
        var end: Date
        var isAllDay: Bool
        var floating: Bool
        var timeZoneID: String?
        var warnings: [String]
    }

    struct ParseResult: Equatable, Sendable {
        var events: [ParsedEvent]
        var invalid: [InvalidRow]
        var skippedRecurrence: [SkippedRecurrence]
        var warnings: [String]
        var sourceSHA256: String
    }

    struct ExternalEvent: Codable, Equatable, Sendable {
        var uid: String
        var summary: String
        var location: String
        var notes: String
        var start: Date
        var end: Date
        var isAllDay: Bool
        var floating: Bool
        var timeZoneID: String?

        private enum CodingKeys: String, CodingKey {
            case uid, summary, location, notes, start, end, isAllDay, floating, timeZoneID
        }

        init(uid: String, summary: String, location: String = "", notes: String = "",
             start: Date, end: Date, isAllDay: Bool, floating: Bool = false,
             timeZoneID: String? = nil) {
            self.uid = uid
            self.summary = summary
            self.location = location
            self.notes = notes
            self.start = start
            self.end = end
            self.isAllDay = isAllDay
            self.floating = floating
            self.timeZoneID = timeZoneID
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            uid = try c.decodeIfPresent(String.self, forKey: .uid) ?? ""
            summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
            location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
            notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
            start = try c.decode(Date.self, forKey: .start)
            end = try c.decodeIfPresent(Date.self, forKey: .end) ?? start
            isAllDay = try c.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
            floating = try c.decodeIfPresent(Bool.self, forKey: .floating) ?? false
            timeZoneID = try c.decodeIfPresent(String.self, forKey: .timeZoneID)
        }

        init(from event: ParsedEvent) {
            self.init(uid: event.uid, summary: event.summary, location: event.location,
                      notes: event.notes, start: event.start, end: event.end,
                      isAllDay: event.isAllDay, floating: event.floating,
                      timeZoneID: event.timeZoneID)
        }
    }

    struct ExternalLayer: Codable, Equatable, Sendable {
        var schema: String = PromotionCalendarICSImportCore.layerSchema
        var sourceName: String
        var sourceSHA256: String
        var importedAt: Date
        var events: [ExternalEvent]

        init(sourceName: String, sourceSHA256: String, importedAt: Date, events: [ExternalEvent]) {
            self.sourceName = sourceName
            self.sourceSHA256 = sourceSHA256
            self.importedAt = importedAt
            self.events = events
        }

        private enum CodingKeys: String, CodingKey {
            case schema, sourceName, sourceSHA256, importedAt, events
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decodeIfPresent(String.self, forKey: .schema) ?? PromotionCalendarICSImportCore.layerSchema
            sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName) ?? ""
            sourceSHA256 = try c.decodeIfPresent(String.self, forKey: .sourceSHA256) ?? ""
            importedAt = try c.decodeIfPresent(Date.self, forKey: .importedAt) ?? Date()
            events = try c.decodeIfPresent([ExternalEvent].self, forKey: .events) ?? []
        }
    }

    struct LocalRef: Equatable, Sendable {
        var id: String
        var date: Date
        var kind: String
        var title: String
        var platform: String
    }

    enum ConflictKind: String, Codable, Equatable, Sendable {
        case sameTitleDifferentDay = "same-title-different-day"
        case timeOverlap = "time-overlap"
        case sameDayDifferentTitle = "same-day-different-title"
    }

    enum ComparisonStatus: String, Codable, Equatable, Sendable {
        case matched, conflict, new
    }

    struct Comparison: Equatable, Sendable {
        var event: ExternalEvent
        var status: ComparisonStatus
        var conflictKind: ConflictKind?
        var matchedLocalIDs: [String]
        var relatedLocalEntries: [LocalRef]
    }

    struct Counts: Equatable, Sendable {
        var parsed = 0
        var matched = 0
        var conflicts = 0
        var new = 0
        var invalid = 0
        var skippedRecurrence = 0
    }

    struct Report: Equatable, Sendable {
        var sourceName: String
        var sourceSHA256: String
        var generatedAt: Date
        var matched: [Comparison]
        var conflicts: [Comparison]
        var newEvents: [Comparison]
        var invalid: [InvalidRow]
        var skippedRecurrence: [SkippedRecurrence]
        var warnings: [String]
        var counts: Counts
    }

    private enum RowError: Error, Equatable {
        case invalidDate
        case unsupportedTZ

        var code: String {
            switch self {
            case .invalidDate: return "event-invalid-date"
            case .unsupportedTZ: return "unsupported-tz"
            }
        }

        var message: String {
            switch self {
            case .invalidDate: return "Invalid event date"
            case .unsupportedTZ: return "Unsupported TZID"
            }
        }
    }

    // MARK: - Parsing

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func gregorian(_ tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }

    static func unfoldedLines(_ text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let raw = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        out.reserveCapacity(raw.count)
        var total = 0
        for line in raw {
            if let first = line.unicodeScalars.first, first == " " || first == "\t",
               !out.isEmpty {
                out[out.count - 1] += String(line.dropFirst())
                total += line.utf8.count
            } else {
                out.append(line)
                total += line.utf8.count
            }
            if total > maxLineUnfoldBytes { break }
        }
        return out
    }

    private static func splitProperty(_ line: String) -> (name: String, params: [String: String], value: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let left = String(line[..<colon])
        let value = String(line[line.index(after: colon)...])
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        for ch in left {
            if ch == "\"" { inQuotes.toggle(); current.append(ch) }
            else if ch == ";" && !inQuotes { parts.append(current); current = "" }
            else { current.append(ch) }
        }
        parts.append(current)
        guard let name = parts.first, !name.isEmpty else { return nil }
        var params: [String: String] = [:]
        for part in parts.dropFirst() {
            guard let eq = part.firstIndex(of: "=") else { continue }
            let key = part[..<eq].trimmingCharacters(in: .whitespaces).uppercased()
            var val = part[part.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if val.hasPrefix("\"") && val.hasSuffix("\"") && val.count >= 2 {
                val = String(val.dropFirst().dropLast())
            }
            params[key] = val
        }
        return (name.uppercased(), params, value)
    }

    static func unescapeText(_ raw: String) -> String {
        var out = ""
        var iterator = raw.makeIterator()
        var pending: Character?
        while let ch = pending ?? iterator.next() {
            pending = nil
            if ch == "\\" {
                guard let next = iterator.next() else { break }
                switch next {
                case "n", "N": out.append("\n")
                case "\\": out.append("\\")
                case ",": out.append(",")
                case ";": out.append(";")
                default: out.append(next)
                }
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func parseDateValue(_ raw: String, params: [String: String],
                                       calendar: Calendar) -> Result<(Date, Bool, Bool, String?), RowError> {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let valueType = params["VALUE"]?.uppercased()
        if valueType == "DATE" || (value.count == 8 && !value.contains("T")) {
            guard value.count == 8, let date = parseYMD(value, calendar: calendar) else {
                return .failure(.invalidDate)
            }
            return .success((date, true, false, nil))
        }
        guard value.contains("T") else { return .failure(.invalidDate) }
        let hasZ = value.uppercased().hasSuffix("Z")
        let core = hasZ ? String(value.dropLast()) : value
        let parts = core.split(separator: "T", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0].count == 8 else { return .failure(.invalidDate) }
        let time = parts[1]
        guard time.count == 4 || time.count == 6 else { return .failure(.invalidDate) }
        let hh = Int(time.prefix(2)) ?? -1
        let mm = Int(time.dropFirst(2).prefix(2)) ?? -1
        let ss = time.count == 6 ? (Int(time.dropFirst(4).prefix(2)) ?? -1) : 0
        guard (0...23).contains(hh), (0...59).contains(mm), (0...60).contains(ss) else {
            return .failure(.invalidDate)
        }
        let tzIDParam = params["TZID"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasZ && tzIDParam != nil { return .failure(.invalidDate) }
        let zone: TimeZone
        let floating: Bool
        var tzID: String?
        if hasZ {
            zone = TimeZone(secondsFromGMT: 0)!
            floating = false
        } else if let tzIDParam, !tzIDParam.isEmpty {
            guard let parsed = TimeZone(identifier: tzIDParam) else {
                return .failure(.unsupportedTZ)
            }
            zone = parsed
            floating = false
            tzID = tzIDParam
        } else {
            zone = calendar.timeZone
            floating = true
        }
        guard let date = parseDateTime(parts[0], hh: hh, mm: mm, ss: min(59, ss), timeZone: zone) else {
            return .failure(.invalidDate)
        }
        return .success((date, false, floating, tzID))
    }

    private static func parseYMD(_ value: String, calendar: Calendar) -> Date? {
        guard value.count == 8,
              let y = Int(value.prefix(4)), let mo = Int(value.dropFirst(4).prefix(2)),
              let d = Int(value.dropFirst(6).prefix(2)),
              let date = gregorian(calendar.timeZone).date(from: DateComponents(
                year: y, month: mo, day: d, hour: 0, minute: 0)) else { return nil }
        let c = gregorian(calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        guard c.year == y, c.month == mo, c.day == d else { return nil }
        return date
    }

    private static func parseDateTime(_ ymd: String, hh: Int, mm: Int, ss: Int,
                                      timeZone: TimeZone) -> Date? {
        guard ymd.count == 8,
              let y = Int(ymd.prefix(4)), let mo = Int(ymd.dropFirst(4).prefix(2)),
              let d = Int(ymd.dropFirst(6).prefix(2)) else { return nil }
        let cal = gregorian(timeZone)
        guard let date = cal.date(from: DateComponents(year: y, month: mo, day: d,
                                                       hour: hh, minute: mm, second: ss)) else {
            return nil
        }
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard c.year == y, c.month == mo, c.day == d, c.hour == hh, c.minute == mm,
              c.second == ss else { return nil }
        return date
    }

    private static let durationPattern = try! NSRegularExpression(
        pattern: "^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$")

    static func parseDurationSeconds(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let ns = s as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let m = durationPattern.firstMatch(in: s, options: [], range: full) else { return nil }
        func int(_ idx: Int) -> Int {
            guard m.range(at: idx).location != NSNotFound else { return 0 }
            return Int(ns.substring(with: m.range(at: idx))) ?? 0
        }
        let sign = m.range(at: 1).location != NSNotFound && ns.substring(with: m.range(at: 1)) == "-" ? -1 : 1
        let weeks = int(2), days = int(3), hours = int(4), minutes = int(5), seconds = int(6)
        let total = (weeks * 7 * 86_400) + (days * 86_400) + (hours * 3_600)
            + (minutes * 60) + seconds
        guard total > 0 || s.contains("P0") else { return nil }
        return sign * total
    }

    static func parse(data: Data, calendar: Calendar = .current) -> Result<ParseResult, Failure> {
        guard data.count <= maxBytes else { return .failure(.icsTooLarge) }
        var bytes = data
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            bytes = bytes.dropFirst(3)
        }
        guard let text = String(data: bytes, encoding: .utf8) else { return .failure(.invalidICS) }
        let upper = text.uppercased()
        guard upper.contains("BEGIN:VCALENDAR"), upper.contains("END:VCALENDAR") else {
            return .failure(.invalidICS)
        }
        let lines = unfoldedLines(text)
        var events: [ParsedEvent] = []
        var invalid: [InvalidRow] = []
        var skipped: [SkippedRecurrence] = []
        var warnings: [String] = []
        var eventIndex = 0
        var inCalendar = false
        var inEvent = false
        var nestedDepth = 0
        var props: [String: (params: [String: String], value: String)] = [:]
        var recurrenceMarkers: [String] = []
        var missingUID = false

        func clampField(_ raw: String, _ limit: Int) -> String {
            raw.count <= limit ? raw : String(raw.prefix(limit))
        }

        func finalizeEvent() {
            let summaryRaw = props["SUMMARY"]?.value ?? ""
            let summary = clampField(unescapeText(summaryRaw), maxTitleChars)
            let location = clampField(unescapeText(props["LOCATION"]?.value ?? ""), maxLocationChars)
            let notes = clampField(unescapeText(props["DESCRIPTION"]?.value ?? ""), maxNotesChars)
            var uid = (props["UID"]?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if uid.isEmpty {
                uid = "synthetic-\(eventIndex)"
                missingUID = true
                warnings.append("missing-uid")
            }
            uid = clampField(uid, maxUIDChars)
            eventIndex += 1
            let hadMissingUID = missingUID
            missingUID = false
            if !recurrenceMarkers.isEmpty {
                skipped.append(SkippedRecurrence(uid: uid, summary: summary,
                                                 recurrence: recurrenceMarkers.joined(separator: ";")))
                return
            }
            guard let startProp = props["DTSTART"] else {
                invalid.append(InvalidRow(index: eventIndex - 1, uid: uid, summary: summary,
                                          code: "event-invalid-date",
                                          message: "Missing DTSTART"))
                return
            }
            let startResult = parseDateValue(startProp.value, params: startProp.params, calendar: calendar)
            let start: Date
            let isAllDay: Bool
            let floating: Bool
            let tzID: String?
            switch startResult {
            case .success(let v):
                start = v.0; isAllDay = v.1; floating = v.2; tzID = v.3
            case .failure(let err):
                invalid.append(InvalidRow(index: eventIndex - 1, uid: uid, summary: summary,
                                          code: err.code, message: err.message))
                return
            }
            var end: Date?
            if let endProp = props["DTEND"] {
                let endResult = parseDateValue(endProp.value, params: endProp.params, calendar: calendar)
                switch endResult {
                case .success(let v): end = v.0
                case .failure(let err):
                    invalid.append(InvalidRow(index: eventIndex - 1, uid: uid, summary: summary,
                                              code: err.code, message: err.message))
                    return
                }
            } else if let durProp = props["DURATION"], let seconds = parseDurationSeconds(durProp.value) {
                end = start.addingTimeInterval(Double(seconds))
            } else if props["DURATION"] != nil {
                invalid.append(InvalidRow(index: eventIndex - 1, uid: uid, summary: summary,
                                          code: "event-invalid-date", message: "Invalid DURATION"))
                return
            }
            if let end, end < start {
                invalid.append(InvalidRow(index: eventIndex - 1, uid: uid, summary: summary,
                                          code: "event-invalid-date", message: "DTEND before DTSTART"))
                return
            }
            let resolvedEnd: Date
            if let end { resolvedEnd = end }
            else if isAllDay {
                resolvedEnd = gregorian(calendar.timeZone).date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            } else {
                resolvedEnd = start
            }
            var eventWarnings: [String] = []
            if hadMissingUID { eventWarnings.append("missing-uid") }
            if floating { eventWarnings.append("floating") }
            let event = ParsedEvent(uid: uid, summary: summary, location: location, notes: notes,
                                    start: start, end: resolvedEnd, isAllDay: isAllDay,
                                    floating: floating, timeZoneID: tzID, warnings: eventWarnings)
            if events.count + invalid.count + skipped.count + 1 > maxEvents {
                invalid.append(InvalidRow(index: eventIndex - 1, uid: uid, summary: summary,
                                          code: "too-many-events", message: "Too many events"))
                return
            }
            events.append(event)
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let upperLine = trimmed.uppercased()
            if upperLine == "BEGIN:VCALENDAR" { inCalendar = true; continue }
            if upperLine == "END:VCALENDAR" { inCalendar = false; inEvent = false; continue }
            guard inCalendar else { continue }
            if !inEvent {
                if upperLine == "BEGIN:VEVENT" {
                    inEvent = true
                    nestedDepth = 0
                    props = [:]
                    recurrenceMarkers = []
                }
                continue
            }
            if upperLine.hasPrefix("BEGIN:") {
                nestedDepth += 1
                continue
            }
            if upperLine.hasPrefix("END:") {
                if nestedDepth > 0 {
                    nestedDepth -= 1
                    continue
                }
                if upperLine == "END:VEVENT" {
                    finalizeEvent()
                    inEvent = false
                    props = [:]
                    recurrenceMarkers = []
                }
                continue
            }
            if nestedDepth > 0 { continue }
            guard let prop = splitProperty(trimmed) else { continue }
            if ["RRULE", "RDATE", "EXDATE", "RECURRENCE-ID"].contains(prop.name) {
                recurrenceMarkers.append("\(prop.name)=\(prop.value)")
            }
            if props[prop.name] == nil { props[prop.name] = (prop.params, prop.value) }
        }
        if events.count > maxEvents || events.count + invalid.count + skipped.count > maxEvents {
            return .failure(.tooManyEvents)
        }
        return .success(ParseResult(events: events, invalid: invalid, skippedRecurrence: skipped,
                                    warnings: Array(Set(warnings)).sorted(),
                                    sourceSHA256: sha256Hex(data)))
    }

    // MARK: - External layer

    static func makeLayer(parse: ParseResult, sourceName: String, now: Date = Date()) -> ExternalLayer? {
        let external = parse.events.map(ExternalEvent.init(from:))
        guard !external.isEmpty else { return nil }
        let trimmed = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = trimmed.isEmpty ? "calendar.ics" : String(trimmed.prefix(200))
        return ExternalLayer(sourceName: safeName, sourceSHA256: parse.sourceSHA256,
                             importedAt: now, events: external)
    }

    static func encodeLayer(_ layer: ExternalLayer) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(layer)
    }

    static func decodeLayer(_ data: Data) -> ExternalLayer? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let layer = try? decoder.decode(ExternalLayer.self, from: data),
              layer.schema == layerSchema,
              layer.events.count <= maxEvents else { return nil }
        return layer
    }

    // MARK: - Compare

    static func normalizedTitle(_ raw: String) -> String {
        let folded = raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                 locale: .current)
        let parts = folded.split(whereSeparator: { $0.isWhitespace })
        return parts.joined(separator: " ").lowercased()
    }

    static func localRefs(_ entries: [PromotionCalendar.Entry]) -> [LocalRef] {
        entries.map {
            LocalRef(id: $0.id, date: $0.date, kind: $0.kind.rawValue, title: $0.title,
                     platform: $0.platform)
        }
    }

    static func compare(events: [ExternalEvent], localEntries: [PromotionCalendar.Entry],
                        calendar: Calendar = .current) -> (matched: [Comparison], conflicts: [Comparison], newEvents: [Comparison]) {
        let locals = localRefs(localEntries)
        let localsByDay = Dictionary(grouping: locals) { calendar.startOfDay(for: $0.date) }
        let localsByTitle = Dictionary(grouping: locals) { normalizedTitle($0.title) }
        var matched: [Comparison] = []
        var conflicts: [Comparison] = []
        var newEvents: [Comparison] = []
        for event in events {
            let day = calendar.startOfDay(for: event.start)
            let title = normalizedTitle(event.summary)
            let sameDay = localsByDay[day] ?? []
            if !title.isEmpty {
                let sameDaySameTitle = sameDay.filter { normalizedTitle($0.title) == title }
                if !sameDaySameTitle.isEmpty {
                    matched.append(Comparison(event: event, status: .matched, conflictKind: nil,
                                              matchedLocalIDs: sameDaySameTitle.map(\.id),
                                              relatedLocalEntries: Array(sameDaySameTitle.prefix(3))))
                    continue
                }
            }
            if !title.isEmpty {
                let sameTitleOtherDay = (localsByTitle[title] ?? []).filter {
                    calendar.startOfDay(for: $0.date) != day
                }
                if !sameTitleOtherDay.isEmpty {
                    conflicts.append(Comparison(event: event, status: .conflict,
                                                conflictKind: .sameTitleDifferentDay,
                                                matchedLocalIDs: [],
                                                relatedLocalEntries: Array(sameTitleOtherDay.prefix(3))))
                    continue
                }
            }
            if !event.isAllDay, event.end > event.start {
                let overlapping = sameDay.filter { $0.date >= event.start && $0.date < event.end }
                if !overlapping.isEmpty {
                    conflicts.append(Comparison(event: event, status: .conflict,
                                                conflictKind: .timeOverlap,
                                                matchedLocalIDs: [],
                                                relatedLocalEntries: Array(overlapping.prefix(3))))
                    continue
                }
            }
            if !sameDay.isEmpty {
                conflicts.append(Comparison(event: event, status: .conflict,
                                            conflictKind: .sameDayDifferentTitle,
                                            matchedLocalIDs: [],
                                            relatedLocalEntries: Array(sameDay.prefix(3))))
                continue
            }
            newEvents.append(Comparison(event: event, status: .new, conflictKind: nil,
                                        matchedLocalIDs: [], relatedLocalEntries: []))
        }
        return (matched, conflicts, newEvents)
    }

    static func report(parse: ParseResult, sourceName: String, localEntries: [PromotionCalendar.Entry],
                       now: Date = Date(), calendar: Calendar = .current) -> Report {
        let events = parse.events.map(ExternalEvent.init(from:))
        let compared = compare(events: events, localEntries: localEntries, calendar: calendar)
        var counts = Counts()
        counts.parsed = events.count
        counts.matched = compared.matched.count
        counts.conflicts = compared.conflicts.count
        counts.new = compared.newEvents.count
        counts.invalid = parse.invalid.count
        counts.skippedRecurrence = parse.skippedRecurrence.count
        return Report(sourceName: sourceName, sourceSHA256: parse.sourceSHA256, generatedAt: now,
                      matched: compared.matched, conflicts: compared.conflicts,
                      newEvents: compared.newEvents, invalid: parse.invalid,
                      skippedRecurrence: parse.skippedRecurrence, warnings: parse.warnings,
                      counts: counts)
    }

    static func comparisonPayload(_ c: Comparison, iso: ISO8601DateFormatter) -> [String: Any] {
        var out: [String: Any] = [
            "uid": c.event.uid,
            "summary": c.event.summary,
            "start": iso.string(from: c.event.start),
            "end": iso.string(from: c.event.end),
            "isAllDay": c.event.isAllDay,
            "floating": c.event.floating,
            "status": c.status.rawValue,
            "matchedLocalIDs": c.matchedLocalIDs,
        ]
        if let kind = c.conflictKind { out["conflictKind"] = kind.rawValue }
        if let tz = c.event.timeZoneID { out["timeZoneID"] = tz }
        out["relatedLocalEntries"] = c.relatedLocalEntries.map { l in
            ["id": l.id, "date": iso.string(from: l.date), "kind": l.kind, "title": l.title,
             "platform": l.platform]
        }
        return out
    }

    static func reportPayload(_ report: Report) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        return [
            "sourceName": report.sourceName,
            "sourceSHA256": report.sourceSHA256,
            "generatedAt": iso.string(from: report.generatedAt),
            "counts": [
                "parsed": report.counts.parsed,
                "matched": report.counts.matched,
                "conflicts": report.counts.conflicts,
                "new": report.counts.new,
                "invalid": report.counts.invalid,
                "skippedRecurrence": report.counts.skippedRecurrence,
            ],
            "matched": report.matched.map { comparisonPayload($0, iso: iso) },
            "conflicts": report.conflicts.map { comparisonPayload($0, iso: iso) },
            "new": report.newEvents.map { comparisonPayload($0, iso: iso) },
            "invalid": report.invalid.map {
                ["index": $0.index, "uid": $0.uid ?? "", "summary": $0.summary ?? "",
                 "code": $0.code, "message": $0.message] as [String: Any]
            },
            "skippedRecurrence": report.skippedRecurrence.map {
                ["uid": $0.uid, "summary": $0.summary, "recurrence": $0.recurrence] as [String: Any]
            },
            "warnings": report.warnings,
        ]
    }
}
