import CryptoKit
import Foundation

/// 自然月用量/成本报告 + 本地导出包（v0.9.47 A-17，Foundation-only 进 harness）。
nonisolated enum MonthlyUsageReportCore {
    static let reportSchema = "desire-usage-report/1"
    static let packSchema = "desire-usage-report-pack/1"
    static let manifestSchema = "desire-usage-report-pack/1"
    static let reportFileName = "report.json"
    static let csvFileName = "report.csv"
    static let manifestFileName = "manifest.json"
    static let csvHeader = "date,model,tokens,promptTokens,completionTokens,cachedTokens,turns,costUSD,costState"
    static let unattributedModelKey = "__unattributed__"

    enum Failure: String, Error, Equatable, Sendable {
        case invalidMonth = "invalid-month"
        case invalidInput = "invalid-input"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    struct Totals: Codable, Equatable, Sendable {
        var tokens: Int = 0
        var promptTokens: Int = 0
        var completionTokens: Int = 0
        var cachedTokens: Int = 0
        var cacheHitRate: Double = 0
        var bypassTokens: Int = 0
        var turns: Int = 0
        var activeDays: Int = 0
        var conversations: Int = 0
    }

    struct MonthCost: Codable, Equatable, Sendable {
        var state: String = "known"
        var totalUSD: Double? = 0
        var knownUSD: Double? = 0
        var unpricedTokens: Int = 0
        var unpricedCalls: Int = 0
        var unpricedModels: [String] = []
    }

    struct ModelRow: Codable, Equatable, Sendable {
        var model: String
        var tokens: Int
        var promptTokens: Int
        var completionTokens: Int
        var cachedTokens: Int
        var cacheHitRate: Double
        var costUSD: Double?
        var costState: String
        var unpricedTokens: Int
    }

    struct DayRow: Codable, Equatable, Sendable, Identifiable {
        var date: String
        var tokens: Int
        var turns: Int
        var costUSD: Double?
        var costState: String
        var id: String { date }
    }

    struct Budget: Codable, Equatable, Sendable {
        var limit: Double
        var spent: Double?
        var state: String
        var limitIsCurrentSetting: Bool
    }

    struct Report: Codable, Equatable, Sendable {
        var schema: String = MonthlyUsageReportCore.reportSchema
        var month: String
        var periodStart: Date
        var periodEnd: Date
        var generatedAt: Date
        var appVersion: String?
        var totals: Totals
        var cost: MonthCost
        var models: [ModelRow]
        var days: [DayRow]
        var budget: Budget?
        var contentSHA256: String = ""
    }

    struct CSVRow: Equatable, Sendable {
        var date: String
        var model: String
        var tokens: Int
        var promptTokens: Int
        var completionTokens: Int
        var cachedTokens: Int
        var turns: Int
        var costUSD: Double?
        var costState: String
    }

    struct Built: Equatable, Sendable {
        var report: Report
        var csvRows: [CSVRow]
    }

    struct ManifestFile: Codable, Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var createdAt: Date
        var month: String
        var reportContentSHA256: String
        var files: [ManifestFile]
    }

    struct VerifyResult: Equatable, Sendable {
        var valid: Bool
        var errors: [String]
        var month: String?
        var manifestSHA256: String?
    }

    // MARK: - Date helpers

    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    static func monthWindow(_ raw: String, calendar: Calendar = .current) -> (start: Date, end: Date, month: String)? {
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]),
              (1970...2100).contains(year), (1...12).contains(month) else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        guard let start = calendar.date(from: comps) else { return nil }
        guard let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
        return (calendar.startOfDay(for: start), calendar.startOfDay(for: end), String(format: "%04d-%02d", year, month))
    }

    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func parseISO(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Derivation

    private struct DayBucket {
        var tokens = 0
        var prompt = 0
        var completion = 0
        var cached = 0
        var turns = 0
        var cost = 0.0
        var pricedCalls = 0
        var unpriced = false
        var unpricedTokens = 0
        var unpricedCalls = 0
        var byModel: [String: Int] = [:]
    }

    private struct DayModelBucket {
        var tokens = 0
        var prompt = 0
        var completion = 0
        var cached = 0
        var cost = 0.0
        var pricedCalls = 0
        var unpriced = false
        var unpricedTokens = 0
    }

    private struct ModelBucket {
        var tokens = 0
        var prompt = 0
        var completion = 0
        var cached = 0
        var cost = 0.0
        var pricedCalls = 0
        var unpriced = false
        var unpricedTokens = 0
    }

    static func build(conversations: [Conversation], price: (String?) -> ModelPrice?,
                      month rawMonth: String?, now: Date = Date(),
                      monthlyLimit: Double? = nil, appVersion: String? = nil,
                      calendar: Calendar = .current) -> Result<Built, Failure> {
        let monthRaw = rawMonth ?? monthKey(now, calendar: calendar)
        guard let window = monthWindow(monthRaw, calendar: calendar) else {
            return .failure(.invalidMonth)
        }
        let month = window.month
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"

        var days: [String: DayBucket] = [:]
        var dayModels: [String: [String: DayModelBucket]] = [:]
        var models: [String: ModelBucket] = [:]
        var seenConversations: Set<UUID> = []
        var totalBypass = 0

        func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }
        func dateFromDayKey(_ key: String) -> Date? {
            dayFormatter.date(from: key).map { calendar.startOfDay(for: $0) }
        }
        func add(day: String, model: String, prompt: Int, completion: Int,
                 cached: Int, cost: Double?, unpricedCalls: Int = 1) {
            let tokens = prompt + completion
            if tokens > 0 {
                var d = days[day] ?? DayBucket()
                d.tokens += tokens
                d.prompt += prompt
                d.completion += completion
                d.cached += cached
                d.byModel[model, default: 0] += tokens
                var dm = dayModels[day, default: [:]][model] ?? DayModelBucket()
                dm.tokens += tokens
                dm.prompt += prompt
                dm.completion += completion
                dm.cached += cached
                var m = models[model] ?? ModelBucket()
                m.tokens += tokens
                m.prompt += prompt
                m.completion += completion
                m.cached += cached
                if let cost {
                    d.cost += cost
                    d.pricedCalls += 1
                    dm.cost += cost
                    dm.pricedCalls += 1
                    m.cost += cost
                    m.pricedCalls += 1
                } else {
                    d.unpriced = true
                    d.unpricedTokens += tokens
                    d.unpricedCalls += unpricedCalls
                    dm.unpriced = true
                    dm.unpricedTokens += tokens
                    m.unpriced = true
                    m.unpricedTokens += tokens
                }
                dayModels[day, default: [:]][model] = dm
                models[model] = m
                days[day] = d
            }
        }
        func attribute(day: String, model: String, prompt: Int, completion: Int,
                       cached: Int, calls: Int = 1) {
            guard prompt > 0 || completion > 0 else { return }
            let known = price(model == MonthlyUsageReportCore.unattributedModelKey ? nil : model)?
                .cost(promptTokens: prompt, completionTokens: completion)
            add(day: day, model: model, prompt: prompt, completion: completion,
                cached: cached, cost: known, unpricedCalls: calls)
        }

        for conversation in conversations {
            guard !conversation.messages.isEmpty
                    || !(conversation.compactedUsage?.isEmpty ?? true) else { continue }
            var participates = false
            for message in conversation.messages {
                guard message.createdAt >= window.start, message.createdAt < window.end else { continue }
                participates = true
                let day = dayKey(message.createdAt)
                if message.role == .user {
                    days[day, default: DayBucket()].turns += 1
                }
                let prompt = message.promptTokens ?? 0
                let completion = message.completionTokens ?? 0
                let cached = min(prompt, message.cachedPromptTokens ?? 0)
                let bypass = message.bypassUsage ?? []
                let bypassPrompt = bypass.reduce(0) { $0 + $1.promptTokens }
                let bypassCompletion = bypass.reduce(0) { $0 + $1.completionTokens }
                totalBypass += bypassPrompt + bypassCompletion
                let modelKey: (String?) -> String = { raw in
                    guard let raw, !raw.isEmpty else { return MonthlyUsageReportCore.unattributedModelKey }
                    return raw
                }
                attribute(day: day, model: modelKey(message.model),
                          prompt: max(0, prompt - bypassPrompt),
                          completion: max(0, completion - bypassCompletion),
                          cached: cached)
                for record in bypass {
                    attribute(day: day, model: modelKey(record.model),
                              prompt: record.promptTokens, completion: record.completionTokens,
                              cached: 0)
                }
            }
            if let ledger = conversation.compactedUsage, !ledger.isEmpty {
                for entry in ledger.entries where entry.dayKey.hasPrefix(month) {
                    participates = true
                    let tokens = entry.promptTokens + entry.completionTokens
                    guard tokens > 0 || entry.cachedPromptTokens > 0 || entry.calls > 0 else { continue }
                    let model = entry.model.isEmpty ? MonthlyUsageReportCore.unattributedModelKey : entry.model
                    attribute(day: entry.dayKey, model: model,
                              prompt: entry.promptTokens, completion: entry.completionTokens,
                              cached: min(entry.promptTokens, entry.cachedPromptTokens),
                              calls: max(1, entry.calls))
                }
                for (day, turns) in ledger.turnsByDay where day.hasPrefix(month) && turns > 0 {
                    participates = true
                    days[day, default: DayBucket()].turns += turns
                }
                if ledger.entries.contains(where: { $0.dayKey.hasPrefix(month) }) {
                    totalBypass += ledger.bypassTokens
                }
            }
            if participates { seenConversations.insert(conversation.id) }
        }

        // Fill every day of the month.
        var dayRows: [DayRow] = []
        var cursor = window.start
        while cursor < window.end {
            let key = dayKey(cursor)
            let bucket = days[key] ?? DayBucket()
            let dayCost: Double? = bucket.unpriced ? nil : bucket.cost
            let dayState: String
            if bucket.unpriced {
                dayState = bucket.cost > 0 ? "partial" : "unknown"
            } else {
                dayState = "known"
            }
            dayRows.append(DayRow(date: key, tokens: bucket.tokens, turns: bucket.turns,
                                  costUSD: dayCost, costState: dayState))
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? window.end
        }

        var modelRows: [ModelRow] = models.map { key, bucket in
            let state: String
            let cost: Double?
            if bucket.unpriced {
                state = bucket.cost > 0 ? "partial" : "unknown"
                cost = nil
            } else {
                state = "known"
                cost = bucket.cost
            }
            let rate = bucket.prompt > 0 ? Double(min(bucket.prompt, bucket.cached)) / Double(bucket.prompt) : 0
            return ModelRow(model: key, tokens: bucket.tokens, promptTokens: bucket.prompt,
                            completionTokens: bucket.completion, cachedTokens: bucket.cached,
                            cacheHitRate: rate, costUSD: cost, costState: state,
                            unpricedTokens: bucket.unpricedTokens)
        }.sorted { lhs, rhs in
            if lhs.tokens != rhs.tokens { return lhs.tokens > rhs.tokens }
            return lhs.model < rhs.model
        }
        if modelRows.isEmpty { modelRows = [] }

        var totals = Totals()
        totals.bypassTokens = totalBypass
        totals.conversations = seenConversations.count
        for d in dayRows {
            totals.tokens += d.tokens
            totals.turns += d.turns
            if d.tokens > 0 { totals.activeDays += 1 }
        }
        for (_, bucket) in days {
            totals.promptTokens += bucket.prompt
            totals.completionTokens += bucket.completion
            totals.cachedTokens += bucket.cached
        }
        totals.cacheHitRate = PromptCacheAccounting.hitRate(cached: totals.cachedTokens, prompt: totals.promptTokens)

        var cost = MonthCost()
        var knownUSD: Double = 0
        var anyPriced = false
        var anyUnpriced = false
        var unpricedTokens = 0
        var unpricedCalls = 0
        var unpricedModels: Set<String> = []
        for (key, bucket) in models {
            if bucket.unpriced {
                anyUnpriced = true
                unpricedTokens += bucket.unpricedTokens
                unpricedModels.insert(key)
            }
            if bucket.pricedCalls > 0 {
                anyPriced = true
                knownUSD += bucket.cost
            }
        }
        for (_, bucket) in days {
            unpricedCalls += bucket.unpricedCalls
        }
        cost.unpricedTokens = unpricedTokens
        cost.unpricedCalls = unpricedCalls
        cost.unpricedModels = unpricedModels.sorted()
        if anyUnpriced {
            cost.state = anyPriced ? "partial" : "unknown"
            cost.totalUSD = nil
            cost.knownUSD = anyPriced ? knownUSD : nil
        } else {
            cost.state = "known"
            cost.totalUSD = knownUSD
            cost.knownUSD = knownUSD
        }

        var budget: Budget?
        if let monthlyLimit, monthlyLimit > 0, month == monthKey(now, calendar: calendar) {
            let spent = cost.totalUSD
            let state: String
            if spent == nil {
                state = "unknown-unenforced"
            } else {
                state = CostBudgetCore.evaluate(spent: spent ?? 0, limit: monthlyLimit).level.rawValue
            }
            budget = Budget(limit: monthlyLimit, spent: spent, state: state, limitIsCurrentSetting: true)
        }

        var csvRows: [CSVRow] = []
        for day in dayRows {
            guard let buckets = dayModels[day.date], !buckets.isEmpty else {
                if day.turns > 0 {
                    csvRows.append(CSVRow(date: day.date, model: "*", tokens: 0, promptTokens: 0,
                                          completionTokens: 0, cachedTokens: 0, turns: day.turns,
                                          costUSD: day.costUSD, costState: day.costState))
                }
                continue
            }
            let keys = buckets.keys.sorted()
            for (index, key) in keys.enumerated() {
                let b = buckets[key] ?? DayModelBucket()
                let state = b.unpriced ? (b.cost > 0 ? "partial" : "unknown") : "known"
                csvRows.append(CSVRow(
                    date: day.date, model: key, tokens: b.tokens,
                    promptTokens: b.prompt, completionTokens: b.completion,
                    cachedTokens: b.cached, turns: index == 0 ? day.turns : 0,
                    costUSD: b.unpriced ? nil : b.cost, costState: state))
            }
        }

        let generatedAt = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970))
        var report = Report(
            month: month,
            periodStart: window.start,
            periodEnd: window.end,
            generatedAt: generatedAt,
            appVersion: appVersion,
            totals: totals,
            cost: cost,
            models: modelRows,
            days: dayRows,
            budget: budget,
            contentSHA256: "")
        report.contentSHA256 = contentHash(report)
        return .success(Built(report: report, csvRows: csvRows))
    }

    // MARK: - Encoding / hash

    static func makeEncoder(pretty: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty
            ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            : [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(iso(date))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            guard let date = parseISO(raw) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date")
            }
            return date
        }
        return decoder
    }

    static func contentHash(_ report: Report) -> String {
        var copy = report
        copy.contentSHA256 = ""
        guard let data = try? makeEncoder().encode(copy) else { return "" }
        return sha256Hex(data)
    }

    static func encodeReport(_ report: Report) -> Data? {
        try? makeEncoder(pretty: true).encode(report)
    }

    static func decodeReport(_ data: Data) -> Report? {
        try? makeDecoder().decode(Report.self, from: data)
    }

    // MARK: - CSV

    static func csvCell(_ raw: String) -> String {
        var value = raw
        if let first = value.first, ["=", "+", "-", "@"].contains(String(first)) {
            value = "'" + value
        }
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    static func csv(_ rows: [CSVRow]) -> String {
        var lines = [csvHeader]
        for row in rows {
            let cost = row.costUSD.map { String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
            lines.append([
                csvCell(row.date), csvCell(row.model), String(row.tokens),
                String(row.promptTokens), String(row.completionTokens), String(row.cachedTokens),
                String(row.turns), cost, csvCell(row.costState),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Pack export / verify

    static func writePack(report: Report, csvRows: [CSVRow], parentDirectory: URL,
                          now: Date = Date()) -> Result<URL, Failure> {
        let fm = FileManager.default
        let target = parentDirectory.standardizedFileURL
            .appendingPathComponent("UsageReport-\(report.month)", isDirectory: true)
        guard !fm.fileExists(atPath: target.path) else { return .failure(.outputExists) }
        guard let reportData = encodeReport(report),
              let csvData = csv(report: report, rows: csvRows).data(using: .utf8) else {
            return .failure(.writeFailed)
        }
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            try reportData.write(to: target.appendingPathComponent(reportFileName), options: .atomic)
            try csvData.write(to: target.appendingPathComponent(csvFileName), options: .atomic)
            let createdAt = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970))
            let manifest = Manifest(
                schema: packSchema, createdAt: createdAt, month: report.month,
                reportContentSHA256: report.contentSHA256,
                files: [
                    ManifestFile(path: reportFileName, bytes: reportData.count,
                                 sha256: sha256Hex(reportData)),
                    ManifestFile(path: csvFileName, bytes: csvData.count,
                                 sha256: sha256Hex(csvData)),
                ])
            let manifestData = try makeEncoder(pretty: true).encode(manifest)
            try manifestData.write(to: target.appendingPathComponent(manifestFileName), options: .atomic)
            for name in [reportFileName, csvFileName, manifestFileName] {
                try fm.setAttributes([.posixPermissions: 0o600],
                                     ofItemAtPath: target.appendingPathComponent(name).path)
            }
            let verify = verifyPack(at: target)
            guard verify.valid else {
                try? fm.removeItem(at: target)
                return .failure(.verificationFailed)
            }
            return .success(target)
        } catch {
            try? fm.removeItem(at: target)
            return .failure(.writeFailed)
        }
    }

    static func csv(report: Report, rows: [CSVRow]) -> String {
        _ = report
        return csv(rows)
    }

    static func verifyPack(at directory: URL) -> VerifyResult {
        let fm = FileManager.default
        let dir = directory.standardizedFileURL
        var errors: [String] = []
        var info = ObjCBool(false)
        guard fm.fileExists(atPath: dir.path, isDirectory: &info), info.boolValue else {
            return VerifyResult(valid: false, errors: ["pack-not-found"], month: nil, manifestSHA256: nil)
        }
        let expectedNames = Set([reportFileName, csvFileName, manifestFileName])
        let actualNames: Set<String>
        do {
            actualNames = Set(try fm.contentsOfDirectory(atPath: dir.path))
        } catch {
            return VerifyResult(valid: false, errors: ["unreadable-pack"], month: nil, manifestSHA256: nil)
        }
        if let extra = actualNames.subtracting(expectedNames).sorted().first {
            errors.append("unexpected-file:\(extra)")
        }
        for missing in expectedNames.subtracting(actualNames).sorted() {
            errors.append("missing-file:\(missing)")
        }
        guard errors.isEmpty else {
            return VerifyResult(valid: false, errors: errors.sorted(), month: nil, manifestSHA256: nil)
        }
        let manifestData = try? Data(contentsOf: dir.appendingPathComponent(manifestFileName))
        let reportData = try? Data(contentsOf: dir.appendingPathComponent(reportFileName))
        let csvData = try? Data(contentsOf: dir.appendingPathComponent(csvFileName))
        guard let manifestData, let reportData, let csvData else {
            return VerifyResult(valid: false, errors: ["missing-file"], month: nil, manifestSHA256: nil)
        }
        guard let manifest = try? makeDecoder().decode(Manifest.self, from: manifestData) else {
            return VerifyResult(valid: false, errors: ["invalid-manifest"], month: nil,
                                manifestSHA256: sha256Hex(manifestData))
        }
        if manifest.schema != manifestSchema { errors.append("invalid-manifest-schema") }
        let filesByName = Dictionary(manifest.files.map { ($0.path, $0) },
                                     uniquingKeysWith: { first, _ in first })
        if Set(filesByName.keys) != Set([reportFileName, csvFileName]) {
            errors.append("manifest-file-set-mismatch")
        }
        let actualData: [String: Data] = [reportFileName: reportData, csvFileName: csvData]
        for (name, data) in actualData {
            guard let entry = filesByName[name] else { continue }
            if entry.bytes != data.count { errors.append("bytes-mismatch:\(name)") }
            if entry.sha256 != sha256Hex(data) { errors.append("sha-mismatch:\(name)") }
        }
        guard let report = decodeReport(reportData) else {
            errors.append("invalid-report")
            return VerifyResult(valid: false, errors: errors.sorted(), month: manifest.month,
                                manifestSHA256: sha256Hex(manifestData))
        }
        if report.schema != reportSchema { errors.append("invalid-report-schema") }
        if report.month != manifest.month { errors.append("month-mismatch") }
        if report.contentSHA256 != manifest.reportContentSHA256 { errors.append("report-hash-mismatch") }
        if contentHash(report) != report.contentSHA256 { errors.append("report-content-mismatch") }
        let csvText = String(data: csvData, encoding: .utf8) ?? ""
        if csvText.split(separator: "\n", omittingEmptySubsequences: false).first != Substring(csvHeader) {
            errors.append("invalid-csv-header")
        }
        if manifest.month != monthKey(report.periodStart) && !report.month.isEmpty {
            errors.append("report-month-mismatch")
        }
        return VerifyResult(valid: errors.isEmpty, errors: errors.sorted(), month: report.month,
                            manifestSHA256: sha256Hex(manifestData))
    }
}
