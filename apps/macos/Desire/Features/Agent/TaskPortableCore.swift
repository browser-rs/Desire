import Foundation

/// 定时任务配置 JSON 往返纯逻辑（v0.9.53 W-25，Foundation-only 进 harness）。
///
/// schema `desire-tasks/2`：补全 timeZone / trigger(仅 deeplink，秘密与路径型标 redacted) /
/// contextPacks（按名）/ retryLimit / dailyTokenBudget / deferInQuietHours /
/// builtin / jobTemplate / isEnabled / chainTo / dependsOn。
/// 兼容 legacy v1（`{"tasks":[{name,prompt,everyMinutes|daily|weekly|monthly|onceAt,...}]}`）。
/// 不导出 webhook token/signingSecret/previousSigningSecret 或本机绝对路径。
nonisolated enum TaskPortableCore {
    static let schema = "desire-tasks/2"
    static let maxTasks = 200
    static let maxBytes = 1_000_000
    static let maxPromptBytes = 65_536
    static let maxNameChars = 120
    static let allowedBuiltins: Set<String> = [
        "weeklyReport", "dailyBrief", "promotionMentionScan", "operationsLoop", "bookmarkLinkCheck",
    ]

    enum Failure: Error, Equatable, Sendable {
        case invalidInput
        case invalidPack
        case unsupportedSchema
        case tooLarge
        case tooMany
        case invalidRecurrence
        case invalidBuiltin
        case dagInvalid

        var code: String {
            switch self {
            case .invalidInput: return "invalid-input"
            case .invalidPack: return "invalid-pack"
            case .unsupportedSchema: return "unsupported-schema"
            case .tooLarge: return "too-large"
            case .tooMany: return "too-many"
            case .invalidRecurrence: return "invalid-recurrence"
            case .invalidBuiltin: return "invalid-builtin"
            case .dagInvalid: return "dag-invalid"
            }
        }

        var message: String {
            switch self {
            case .invalidInput: return String(localized: "The task file is invalid.")
            case .invalidPack: return String(localized: "This file is not a Desire task export.")
            case .unsupportedSchema: return String(localized: "This task export uses an unsupported schema.")
            case .tooLarge: return String(localized: "The task file is too large.")
            case .tooMany: return String(localized: "The task file has too many tasks.")
            case .invalidRecurrence: return String(localized: "A task schedule is invalid.")
            case .invalidBuiltin: return String(localized: "A built-in task type is not supported.")
            case .dagInvalid: return String(localized: "Task dependencies would form a loop.")
            }
        }
    }

    struct RecurrenceRow: Codable, Equatable, Sendable {
        var kind: String // everyMinutes | daily | weekly | monthly | once
        var minutes: Int? = nil
        var hour: Int? = nil
        var minute: Int? = nil
        var weekday: Int? = nil // 1 = Sunday … 7 = Saturday (Calendar convention)
        var day: Int? = nil
        var at: String? = nil // ISO8601

        private enum CodingKeys: String, CodingKey {
            case kind, minutes, hour, minute, weekday, day, at
        }

        init(kind: String, minutes: Int? = nil, hour: Int? = nil, minute: Int? = nil,
             weekday: Int? = nil, day: Int? = nil, at: String? = nil) {
            self.kind = kind
            self.minutes = minutes
            self.hour = hour
            self.minute = minute
            self.weekday = weekday
            self.day = day
            self.at = at
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
            minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
            hour = try? c.decodeIfPresent(Int.self, forKey: .hour)
            minute = try? c.decodeIfPresent(Int.self, forKey: .minute)
            weekday = try? c.decodeIfPresent(Int.self, forKey: .weekday)
            day = try? c.decodeIfPresent(Int.self, forKey: .day)
            at = try? c.decodeIfPresent(String.self, forKey: .at)
        }
    }

    struct TriggerRow: Codable, Equatable, Sendable {
        var kind: String = "deeplink"
        var value: String
        var debounceSeconds: Int? = nil
        var minIntervalSeconds: Int? = nil
        var keywords: [String]? = nil
        var keywordMode: String? = nil
        var excludeKeywords: [String]? = nil
        var requireTimestamp: Bool? = nil

        private enum CodingKeys: String, CodingKey {
            case kind, value, debounceSeconds, minIntervalSeconds, keywords,
                 keywordMode, excludeKeywords, requireTimestamp
        }

        init(kind: String = "deeplink", value: String,
             debounceSeconds: Int? = nil, minIntervalSeconds: Int? = nil,
             keywords: [String]? = nil, keywordMode: String? = nil,
             excludeKeywords: [String]? = nil, requireTimestamp: Bool? = nil) {
            self.kind = kind
            self.value = value
            self.debounceSeconds = debounceSeconds
            self.minIntervalSeconds = minIntervalSeconds
            self.keywords = keywords
            self.keywordMode = keywordMode
            self.excludeKeywords = excludeKeywords
            self.requireTimestamp = requireTimestamp
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "deeplink"
            value = (try? c.decodeIfPresent(String.self, forKey: .value)) ?? ""
            debounceSeconds = try? c.decodeIfPresent(Int.self, forKey: .debounceSeconds)
            minIntervalSeconds = try? c.decodeIfPresent(Int.self, forKey: .minIntervalSeconds)
            keywords = try? c.decodeIfPresent([String].self, forKey: .keywords)
            keywordMode = try? c.decodeIfPresent(String.self, forKey: .keywordMode)
            excludeKeywords = try? c.decodeIfPresent([String].self, forKey: .excludeKeywords)
            requireTimestamp = try? c.decodeIfPresent(Bool.self, forKey: .requireTimestamp)
        }
    }

    struct TaskRow: Codable, Equatable, Sendable {
        var name: String
        var prompt: String
        var isEnabled: Bool = true
        var builtin: String? = nil
        var jobTemplate: String? = nil
        var retryLimit: Int? = nil
        var dailyTokenBudget: Int? = nil
        var timeZone: String? = nil
        var deferInQuietHours: Bool? = nil
        var chainTo: String? = nil
        var dependsOn: [String]? = nil
        var contextPacks: [String]? = nil
        var trigger: TriggerRow? = nil
        var recurrence: RecurrenceRow
        var redacted: [String] = []

        private enum CodingKeys: String, CodingKey {
            case name, prompt, isEnabled, builtin, jobTemplate, retryLimit, dailyTokenBudget,
                 timeZone, deferInQuietHours, chainTo, dependsOn, contextPacks, trigger,
                 recurrence, redacted
        }

        init(name: String, prompt: String, isEnabled: Bool = true, builtin: String? = nil,
             jobTemplate: String? = nil, retryLimit: Int? = nil, dailyTokenBudget: Int? = nil,
             timeZone: String? = nil, deferInQuietHours: Bool? = nil, chainTo: String? = nil,
             dependsOn: [String]? = nil, contextPacks: [String]? = nil,
             trigger: TriggerRow? = nil, recurrence: RecurrenceRow, redacted: [String] = []) {
            self.name = name
            self.prompt = prompt
            self.isEnabled = isEnabled
            self.builtin = builtin
            self.jobTemplate = jobTemplate
            self.retryLimit = retryLimit
            self.dailyTokenBudget = dailyTokenBudget
            self.timeZone = timeZone
            self.deferInQuietHours = deferInQuietHours
            self.chainTo = chainTo
            self.dependsOn = dependsOn
            self.contextPacks = contextPacks
            self.trigger = trigger
            self.recurrence = recurrence
            self.redacted = redacted
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            prompt = (try? c.decodeIfPresent(String.self, forKey: .prompt)) ?? ""
            isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
            builtin = try? c.decodeIfPresent(String.self, forKey: .builtin)
            jobTemplate = try? c.decodeIfPresent(String.self, forKey: .jobTemplate)
            retryLimit = try? c.decodeIfPresent(Int.self, forKey: .retryLimit)
            dailyTokenBudget = try? c.decodeIfPresent(Int.self, forKey: .dailyTokenBudget)
            timeZone = try? c.decodeIfPresent(String.self, forKey: .timeZone)
            deferInQuietHours = try? c.decodeIfPresent(Bool.self, forKey: .deferInQuietHours)
            chainTo = try? c.decodeIfPresent(String.self, forKey: .chainTo)
            dependsOn = try? c.decodeIfPresent([String].self, forKey: .dependsOn)
            contextPacks = try? c.decodeIfPresent([String].self, forKey: .contextPacks)
            trigger = try? c.decodeIfPresent(TriggerRow.self, forKey: .trigger)
            recurrence = (try? c.decodeIfPresent(RecurrenceRow.self, forKey: .recurrence))
                ?? RecurrenceRow(kind: "")
            redacted = (try? c.decodeIfPresent([String].self, forKey: .redacted)) ?? []
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String = TaskPortableCore.schema
        var exportedAt: Date
        var appVersion: String
        var tasks: [TaskRow]
    }

    struct DecodedRow: Equatable, Sendable {
        var row: TaskRow
        var fromLegacy: Bool
        var warnings: [String]
    }

    struct Decoded: Equatable, Sendable {
        var rows: [DecodedRow]
        var warnings: [String]
    }

    // MARK: - Encode / decode

    static func canonicalEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(isoString(date))
        }
        return encoder
    }

    static func isoString(_ date: Date) -> String {
        let whole = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        let base = ISO8601DateFormatter()
        base.formatOptions = [.withInternetDateTime]
        return base.string(from: whole)
    }

    static func parseISO(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = full.date(from: trimmed) { return d }
        let base = ISO8601DateFormatter()
        base.formatOptions = [.withInternetDateTime]
        return base.date(from: trimmed)
    }

    static func encode(_ pack: Pack) -> Data? {
        try? canonicalEncoder().encode(pack)
    }

    static func sanitizeTrigger(kind: String, value: String,
                                debounceSeconds: Int? = nil, minIntervalSeconds: Int? = nil,
                                keywords: [String]? = nil, keywordMode: String? = nil,
                                excludeKeywords: [String]? = nil,
                                requireTimestamp: Bool? = nil) -> (trigger: TriggerRow?, redacted: String?) {
        let trimmedKind = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedKind == "deeplink", !trimmedValue.isEmpty else {
            let label = trimmedKind.isEmpty ? "trigger" : "trigger.\(trimmedKind)"
            return (nil, label)
        }
        return (TriggerRow(kind: "deeplink", value: trimmedValue,
                           debounceSeconds: debounceSeconds, minIntervalSeconds: minIntervalSeconds,
                           keywords: keywords, keywordMode: keywordMode,
                           excludeKeywords: excludeKeywords,
                           requireTimestamp: requireTimestamp), nil)
    }

    static func normalizeContextPacks(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for value in raw {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let clipped = String(trimmed.prefix(maxNameChars))
            guard seen.insert(clipped.lowercased()).inserted else { continue }
            out.append(clipped)
            if out.count >= 20 { break }
        }
        return out
    }

    static func validateRecurrence(_ row: RecurrenceRow, now: Date = Date()) -> String? {
        switch row.kind {
        case "everyMinutes":
            guard let m = row.minutes, m >= 1, m <= 10_080 else { return "invalid-recurrence" }
        case "daily":
            guard let h = row.hour, let mi = row.minute, (0...23).contains(h), (0...59).contains(mi) else {
                return "invalid-recurrence"
            }
        case "weekly":
            guard let wd = row.weekday, let h = row.hour, let mi = row.minute,
                  (1...7).contains(wd), (0...23).contains(h), (0...59).contains(mi) else {
                return "invalid-recurrence"
            }
        case "monthly":
            guard let d = row.day, let h = row.hour, let mi = row.minute,
                  (1...28).contains(d), (0...23).contains(h), (0...59).contains(mi) else {
                return "invalid-recurrence"
            }
        case "once":
            guard let raw = row.at, let date = parseISO(raw) else { return "invalid-recurrence" }
            _ = date
            _ = now
        default:
            return "invalid-recurrence"
        }
        return nil
    }

    private static func legacyRecurrence(from row: [String: Any]) -> RecurrenceRow? {
        if let m = row["everyMinutes"] as? Int {
            return RecurrenceRow(kind: "everyMinutes", minutes: m)
        }
        if let pair = row["daily"] as? [Int], pair.count == 2 {
            return RecurrenceRow(kind: "daily", hour: pair[0], minute: pair[1])
        }
        if let triple = row["weekly"] as? [Int], triple.count == 3 {
            return RecurrenceRow(kind: "weekly", hour: triple[1], minute: triple[2], weekday: triple[0])
        }
        if let triple = row["monthly"] as? [Int], triple.count == 3 {
            return RecurrenceRow(kind: "monthly", hour: triple[1], minute: triple[2], day: triple[0])
        }
        if let raw = row["onceAt"] as? String {
            return RecurrenceRow(kind: "once", at: raw)
        }
        return nil
    }

    static func decode(_ data: Data) -> Result<Decoded, Failure> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.invalidPack)
        }
        var warnings: [String] = []
        if let rawSchema = object["schema"] as? String {
            if rawSchema == schema || rawSchema == "desire-tasks/1" {
                // v2 (or v1 with explicit schema)
            } else {
                return .failure(.unsupportedSchema)
            }
        }
        guard let rawTasks = object["tasks"] as? [[String: Any]] else {
            return .failure(.invalidPack)
        }
        guard rawTasks.count <= maxTasks else { return .failure(.tooMany) }
        var rows: [DecodedRow] = []
        for raw in rawTasks {
            // v2 row: has `recurrence` object
            if let recDict = raw["recurrence"] as? [String: Any] {
                guard let recData = try? JSONSerialization.data(withJSONObject: recDict),
                      let rec = try? JSONDecoder().decode(RecurrenceRow.self, from: recData) else {
                    return .failure(.invalidPack)
                }
                var row = TaskRow(name: raw["name"] as? String ?? "",
                                  prompt: raw["prompt"] as? String ?? "",
                                  isEnabled: raw["isEnabled"] as? Bool ?? true,
                                  builtin: raw["builtin"] as? String,
                                  jobTemplate: raw["jobTemplate"] as? String,
                                  retryLimit: raw["retryLimit"] as? Int,
                                  dailyTokenBudget: raw["dailyTokenBudget"] as? Int,
                                  timeZone: raw["timeZone"] as? String,
                                  deferInQuietHours: raw["deferInQuietHours"] as? Bool,
                                  chainTo: raw["chainTo"] as? String,
                                  dependsOn: raw["dependsOn"] as? [String],
                                  contextPacks: (raw["contextPacks"] as? [String]).map(normalizeContextPacks),
                                  trigger: nil,
                                  recurrence: rec,
                                  redacted: raw["redacted"] as? [String] ?? [])
                if let trigDict = raw["trigger"] as? [String: Any],
                   let trigData = try? JSONSerialization.data(withJSONObject: trigDict),
                   let trig = try? JSONDecoder().decode(TriggerRow.self, from: trigData),
                   trig.kind == "deeplink" {
                    row.trigger = trig
                }
                rows.append(DecodedRow(row: row, fromLegacy: false, warnings: []))
            } else {
                // legacy v1 row
                guard let name = raw["name"] as? String, let prompt = raw["prompt"] as? String else {
                    continue
                }
                guard let rec = legacyRecurrence(from: raw) else { continue }
                // legacy v1 导入恒启用（旧 importJSON -> add() 的行为）
                let row = TaskRow(name: name, prompt: prompt,
                                  isEnabled: true,
                                  builtin: nil,
                                  jobTemplate: raw["jobTemplate"] as? String,
                                  retryLimit: nil,
                                  dailyTokenBudget: raw["dailyTokenBudget"] as? Int,
                                  timeZone: nil,
                                  deferInQuietHours: raw["deferQuiet"] as? Bool,
                                  chainTo: raw["chainTo"] as? String,
                                  dependsOn: raw["dependsOn"] as? [String],
                                  contextPacks: nil,
                                  trigger: nil,
                                  recurrence: rec,
                                  redacted: [])
                rows.append(DecodedRow(row: row, fromLegacy: true, warnings: []))
            }
        }
        if rows.isEmpty && !rawTasks.isEmpty {
            warnings.append("no-importable-rows")
        }
        return .success(Decoded(rows: rows, warnings: warnings))
    }

    // MARK: - Row validation (per-row, caller decides skip)

    /// 返回 skip reason（nil = 行可导入）。
    static func rowSkipReason(_ row: TaskRow, now: Date = Date()) -> String? {
        let name = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name.count > maxNameChars { return "invalid-name" }
        if row.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || row.prompt.utf8.count > maxPromptBytes { return "invalid-prompt" }
        if let builtin = row.builtin, !allowedBuiltins.contains(builtin) {
            return "invalid-builtin"
        }
        if validateRecurrence(row.recurrence, now: now) != nil { return "invalid-recurrence" }
        return nil
    }

    /// 纯 DAG 环检测（与 AgentScheduler 的 TaskDAGCore 同口径，仅用于 harness / 导入前校验）。
    static func hasCycle(_ edges: [String: [String]]) -> Bool {
        var state: [String: Int] = [:] // 0 unvisited, 1 visiting, 2 done
        func visit(_ node: String) -> Bool {
            switch state[node] ?? 0 {
            case 1: return true
            case 2: return false
            default:
                state[node] = 1
                for next in edges[node] ?? [] where visit(next) { return true }
                state[node] = 2
                return false
            }
        }
        for node in edges.keys where visit(node) { return true }
        return false
    }
}
