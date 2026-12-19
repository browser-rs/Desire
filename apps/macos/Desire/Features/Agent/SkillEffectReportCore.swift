import CryptoKit
import Foundation

/// **技能使用效果报告**的纯逻辑半边（v0.9.44 A-15，Foundation-only，进 tests/run.sh）。
///
/// 只从 `SkillUsageRecord` 的**白名单字段**派生报告：name / count /
/// observedSamples / successes / failures / successRate / health /
/// recentFailureStreak / lastUsedAt / topTools（≤8）。**绝不读取或输出**
/// `triggers`（原始用户文本）、`lastUsedConversationId`（会话 ID）、会话正文、
/// 工具参数或结果——输出是手动构造的，不直接 encode `SkillUsageRecord`。
///
/// 健康口径与 `SkillHealth` 一致（样本阈值 5、连败阈值 3：连败预警早于样本阈值，
/// 样本不足绝不显示 0%）。
nonisolated enum SkillEffectReportCore {
    static let schema = "skill-effect-report/1"
    static let manifestSchema = "skill-effect-report-pack/1"
    static let sampleThreshold = 5
    static let failingStreakThreshold = 3
    static let windowSize = 20
    static let maxTopTools = 8
    static let maxToolNameLength = 64
    static let maxReportBytes = 1024 * 1024
    static let maxMarkdownBytes = 256 * 1024
    static let maxManifestBytes = 64 * 1024
    static let maxPackBytes = 1024 * 1024
    static let maxIssues = 50
    static let redaction = "no-triggers-no-user-text-no-conversation-id"

    enum Failure: String, Error, Equatable, Sendable {
        case noSkills = "no-skills"
        case invalidInput = "invalid-input"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verifyFailed = "verify-failed"
        case invalidManifest = "invalid-manifest"
        case unsupportedSchema = "unsupported-schema"
        case missingFile = "missing-file"
        case bytesMismatch = "bytes-mismatch"
        case shaMismatch = "sha-mismatch"
        case countMismatch = "count-mismatch"
        case forbiddenField = "forbidden-field"
        case invalidJSON = "invalid-json"
    }

    enum Health: String, Codable, CaseIterable, Equatable, Sendable {
        case unused = "unused"
        case insufficientSamples = "insufficient-samples"
        case healthy = "healthy"
        case failingStreak = "failing-streak"
    }

    struct ToolCount: Codable, Equatable, Sendable {
        var name: String
        var count: Int
    }

    struct Entry: Codable, Equatable, Sendable {
        var name: String
        var count: Int
        var observedSamples: Int
        var successes: Int
        var failures: Int
        var successRate: Double?
        var health: String
        var recentFailureStreak: Int
        var lastUsedAt: Date?
        var topTools: [ToolCount]
        var sampleWindow: Int

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "name": name,
                "count": count,
                "observedSamples": observedSamples,
                "successes": successes,
                "failures": failures,
                "health": health,
                "recentFailureStreak": recentFailureStreak,
                "sampleWindow": sampleWindow,
                "topTools": topTools.map { ["name": $0.name, "count": $0.count] },
            ]
            if let successRate {
                out["successRate"] = successRate
            } else {
                out["successRate"] = NSNull()
            }
            if let lastUsedAt {
                out["lastUsedAt"] = lastUsedAt.timeIntervalSince1970
            } else {
                out["lastUsedAt"] = NSNull()
            }
            return out
        }
    }

    struct Summary: Codable, Equatable, Sendable {
        var totalSkills: Int
        var withSamples: Int
        var insufficientSamples: Int
        var failing: Int
        var healthy: Int
        var unused: Int

        var bridgeJSON: [String: Any] {
            [
                "totalSkills": totalSkills,
                "withSamples": withSamples,
                "insufficientSamples": insufficientSamples,
                "failing": failing,
                "healthy": healthy,
                "unused": unused,
            ]
        }
    }

    struct Report: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var sampleThreshold: Int
        var windowSize: Int
        var entries: [Entry]
        var summary: Summary

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "schema": schema,
                "generatedAt": generatedAt.timeIntervalSince1970,
                "sampleThreshold": sampleThreshold,
                "windowSize": windowSize,
                "entryCount": entries.count,
                "empty": entries.isEmpty,
                "redaction": redaction,
                "summary": summary.bridgeJSON,
                "entries": entries.map(\.bridgeJSON),
            ]
        }
    }

    struct FileDigest: Codable, Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var reportSchema: String
        var entryCount: Int
        var files: [FileDigest]
    }

    struct VerifyIssue: Codable, Equatable, Sendable {
        var severity: String            // error | warning
        var code: String
        var path: String
        var detail: String
    }

    struct VerifyReport: Equatable, Sendable {
        var ok: Bool
        var entryCount: Int?
        var summary: Summary?
        var issues: [VerifyIssue]

        var warnings: Int {
            issues.reduce(0) { $0 + ($1.severity == "warning" ? 1 : 0) }
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "warnings": warnings,
                "issues": issues.map {
                    ["severity": $0.severity, "code": $0.code,
                     "path": $0.path, "detail": $0.detail]
                },
            ]
            if let entryCount { out["entryCount"] = entryCount }
            if let summary { out["summary"] = summary.bridgeJSON }
            return out
        }
    }

    /// verify 时拒绝的敏感字段名（小写比较；报告/清单里都不该出现）。
    private static let forbiddenKeys: Set<String> = [
        "triggers", "trigger", "triggersamples",
        "lastusedconversationid", "conversationid", "lastusedconversation",
        "conversation", "conversations",
        "content", "contents", "message", "messages",
        "usertext", "rawtext", "prompt", "prompttext", "body",
        "arguments", "args", "result", "response",
    ]

    private static let expectedPaths = ["report.json", "report.md"]

    // MARK: - Entry construction (manual whitelist)

    static func recentFailureStreak(_ outcomes: [Bool]) -> Int {
        var streak = 0
        for outcome in outcomes.reversed() {
            guard !outcome else { break }
            streak += 1
        }
        return streak
    }

    static func topTools(_ counts: [String: Int]?) -> [ToolCount] {
        guard let counts, !counts.isEmpty else { return [] }
        let rows = counts.compactMap { name, count -> ToolCount? in
            guard count > 0 else { return nil }
            let capped = String(name.prefix(maxToolNameLength))
            guard !capped.isEmpty else { return nil }
            return ToolCount(name: capped, count: count)
        }.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        return Array(rows.prefix(maxTopTools))
    }

    static func entry(name: String, usage: SkillUsageRecord?) -> Entry {
        let count = max(0, usage?.count ?? 0)
        let outcomes = Array((usage?.outcomes ?? []).suffix(windowSize))
        let observed = outcomes.count
        let successes = outcomes.filter { $0 }.count
        let failures = observed - successes
        let trailing = recentFailureStreak(outcomes)

        // 阈值与 SkillHealth 一致：连败预警早于样本阈值；样本不足不给 rate。
        let health: Health
        if count == 0 {
            health = .unused
        } else if trailing >= failingStreakThreshold {
            health = .failingStreak
        } else if observed < sampleThreshold {
            health = .insufficientSamples
        } else {
            health = .healthy
        }
        let rate: Double? = observed >= sampleThreshold
            ? Double(successes) / Double(observed)
            : nil
        return Entry(
            name: name,
            count: count,
            observedSamples: observed,
            successes: successes,
            failures: failures,
            successRate: rate,
            health: health.rawValue,
            recentFailureStreak: trailing,
            lastUsedAt: usage?.lastUsedAt,
            topTools: topTools(usage?.toolNames),
            sampleWindow: observed)
    }

    static func summary(_ entries: [Entry]) -> Summary {
        var healthy = 0
        var failing = 0
        var insufficient = 0
        var unused = 0
        var withSamples = 0
        for entry in entries {
            if entry.observedSamples > 0 { withSamples += 1 }
            switch entry.health {
            case Health.healthy.rawValue: healthy += 1
            case Health.failingStreak.rawValue: failing += 1
            case Health.insufficientSamples.rawValue: insufficient += 1
            default: unused += 1
            }
        }
        return Summary(
            totalSkills: entries.count,
            withSamples: withSamples,
            insufficientSamples: insufficient,
            failing: failing,
            healthy: healthy,
            unused: unused)
    }

    private static func healthRank(_ health: String) -> Int {
        switch health {
        case Health.failingStreak.rawValue: 0
        case Health.healthy.rawValue: 1
        case Health.insufficientSamples.rawValue: 2
        default: 3
        }
    }

    /// 固定排序：failing-streak → healthy → insufficient-samples → unused，
    /// 其次 count 降序、name 升序（稳定确定）。
    static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted { lhs, rhs in
            let lr = healthRank(lhs.health)
            let rr = healthRank(rhs.health)
            if lr != rr { return lr < rr }
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
    }

    /// 当前技能名集合 ∪ usage 记录名（已删除技能的旧记录也如实列出）。
    static func buildReport(skillNames: [String],
                            usage: [String: SkillUsageRecord],
                            now: Date = Date()) -> Report {
        var names = Set(skillNames)
        names.formUnion(usage.keys)
        let entries = sorted(names.map { entry(name: $0, usage: usage[$0]) })
        return Report(
            schema: schema,
            generatedAt: now,
            sampleThreshold: sampleThreshold,
            windowSize: windowSize,
            entries: entries,
            summary: summary(entries))
    }

    static func makeReport(skillNames: [String],
                           usage: [String: SkillUsageRecord],
                           now: Date = Date()) -> Result<Report, Failure> {
        let report = buildReport(skillNames: skillNames, usage: usage, now: now)
        guard !report.entries.isEmpty else { return .failure(.noSkills) }
        return .success(report)
    }

    // MARK: - Encoding

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func reportJSON(_ report: Report) -> Data? {
        guard let data = try? encoder().encode(report),
              data.count <= maxReportBytes else { return nil }
        return data
    }

    static func manifestJSON(_ manifest: Manifest) -> Data? {
        guard let data = try? encoder().encode(manifest),
              data.count <= maxManifestBytes else { return nil }
        return data
    }

    private static func markdownEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    private static func isoDate(_ date: Date) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.string(from: date)
    }

    private static func percentText(_ rate: Double) -> String {
        "\(Int((rate * 100).rounded()))%"
    }

    /// 可读 Markdown 表格（≤256KB；不含任何原始用户文本/会话 ID/触发样本）。
    static func markdown(_ report: Report) -> Data? {
        let s = report.summary
        var lines: [String] = []
        lines.append("# Skill Effect Report")
        lines.append("")
        lines.append("- Schema: `\(report.schema)`")
        lines.append("- Generated: \(isoDate(report.generatedAt))")
        lines.append("- Sample threshold: \(report.sampleThreshold) · Window size: \(report.windowSize)")
        lines.append("- Redaction: `\(redaction)` (no triggers, no raw user text, no conversation IDs)")
        lines.append("- Skills: \(s.totalSkills) · healthy \(s.healthy) · failing \(s.failing) · insufficient \(s.insufficientSamples) · unused \(s.unused) · with samples \(s.withSamples)")
        lines.append("")
        lines.append("| Skill | Health | Used | Samples | Successes | Failures | Success rate | Recent failures | Last used | Top tools |")
        lines.append("|---|---|---|---|---|---|---|---|---|---|")
        for entry in report.entries {
            let rateText = entry.successRate.map(percentText) ?? "insufficient samples"
            let lastUsed = entry.lastUsedAt.map(isoDate) ?? "—"
            let tools = entry.topTools.isEmpty
                ? "—"
                : entry.topTools.map { "\($0.name) \($0.count)" }.joined(separator: ", ")
            let cols = [
                entry.name,
                entry.health,
                String(entry.count),
                String(entry.observedSamples),
                String(entry.successes),
                String(entry.failures),
                rateText,
                String(entry.recentFailureStreak),
                lastUsed,
                tools,
            ].map(markdownEscape).joined(separator: " | ")
            lines.append("| \(cols) |")
        }
        lines.append("")
        guard let data = (lines.joined(separator: "\n") + "\n").data(using: .utf8),
              data.count <= maxMarkdownBytes else { return nil }
        return data
    }

    static func makeManifest(reportData: Data, markdownData: Data, report: Report,
                             now: Date) -> Manifest? {
        guard reportData.count <= maxReportBytes, markdownData.count <= maxMarkdownBytes,
              reportData.count + markdownData.count <= maxPackBytes else { return nil }
        let files = [
            FileDigest(path: "report.json", bytes: reportData.count,
                       sha256: sha256Hex(reportData)),
            FileDigest(path: "report.md", bytes: markdownData.count,
                       sha256: sha256Hex(markdownData)),
        ]
        let manifest = Manifest(
            schema: manifestSchema,
            generatedAt: now,
            reportSchema: report.schema,
            entryCount: report.entries.count,
            files: files)
        guard let encoded = manifestJSON(manifest),
              reportData.count + markdownData.count + encoded.count <= maxPackBytes else {
            return nil
        }
        return manifest
    }

    static func folderName(now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "SkillEffectReport-\(formatter.string(from: now))"
    }

    // MARK: - Verification (read-only)

    private static func scanForbiddenFields(_ value: Any, path: String,
                                            into issues: inout [VerifyIssue]) {
        guard issues.count < maxIssues else { return }
        if let dict = value as? [String: Any] {
            for (key, child) in dict {
                guard issues.count < maxIssues else { return }
                let lower = key.lowercased()
                let childPath = path.isEmpty ? key : "\(path).\(key)"
                if forbiddenKeys.contains(lower) {
                    issues.append(VerifyIssue(
                        severity: "error", code: Failure.forbiddenField.rawValue,
                        path: childPath, detail: "Forbidden sensitive field present"))
                }
                scanForbiddenFields(child, path: childPath, into: &issues)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                guard issues.count < maxIssues else { return }
                scanForbiddenFields(child, path: "\(path)[\(index)]", into: &issues)
            }
        }
    }

    static func verify(files: [String: Data], extraFiles: [String] = []) -> VerifyReport {
        verify(manifestData: files["manifest.json"],
               reportData: files["report.json"],
               markdownData: files["report.md"],
               extraFiles: extraFiles)
    }

    /// 只读校验：manifest + report.json/report.md 数据 + 额外文件名。缺文件传 nil；
    /// 调用方负责读盘/目录边界。不写任何文件。
    static func verify(manifestData: Data?, reportData: Data?, markdownData: Data?,
                       extraFiles: [String] = []) -> VerifyReport {
        var issues: [VerifyIssue] = []
        func add(_ failure: Failure, _ path: String, _ detail: String) {
            guard issues.count < maxIssues else { return }
            issues.append(VerifyIssue(severity: "error", code: failure.rawValue,
                                      path: path, detail: detail))
        }
        func hasIssue(_ failure: Failure, _ path: String) -> Bool {
            issues.contains { $0.code == failure.rawValue && $0.path == path }
        }

        guard let manifestData else {
            add(.missingFile, "manifest.json", "Manifest is missing")
            return VerifyReport(ok: false, entryCount: nil, summary: nil, issues: issues)
        }
        guard manifestData.count <= maxManifestBytes,
              let manifest = try? decoder().decode(Manifest.self, from: manifestData) else {
            add(.invalidManifest, "manifest.json", "Manifest is missing or not decodable")
            return VerifyReport(ok: false, entryCount: nil, summary: nil, issues: issues)
        }
        if manifest.schema != manifestSchema {
            add(.unsupportedSchema, "manifest.json", "Unsupported manifest schema")
        }
        if manifest.reportSchema != schema {
            add(.unsupportedSchema, "manifest.json", "Unsupported report schema")
        }
        if let manifestObject = try? JSONSerialization.jsonObject(with: manifestData) {
            scanForbiddenFields(manifestObject, path: "manifest.json", into: &issues)
        }

        var dataByPath: [String: Data] = [:]
        if let reportData { dataByPath["report.json"] = reportData }
        if let markdownData { dataByPath["report.md"] = markdownData }

        var manifestPaths = Set<String>()
        for file in manifest.files {
            guard manifestPaths.insert(file.path).inserted else {
                add(.invalidManifest, file.path, "Duplicate manifest file entry")
                continue
            }
            guard expectedPaths.contains(file.path) else {
                add(.invalidManifest, file.path, "Unexpected manifest file entry")
                continue
            }
            guard let data = dataByPath[file.path] else {
                add(.missingFile, file.path, "Required report file is missing")
                continue
            }
            if data.count != file.bytes {
                add(.bytesMismatch, file.path, "Byte count differs from manifest")
            }
            if sha256Hex(data) != file.sha256 {
                add(.shaMismatch, file.path, "SHA-256 differs from manifest")
            }
        }
        for path in expectedPaths where dataByPath[path] == nil {
            if !hasIssue(.missingFile, path) {
                add(.missingFile, path, "Required report file is missing")
            }
        }
        for path in expectedPaths where dataByPath[path] != nil && !manifestPaths.contains(path) {
            add(.invalidManifest, path, "Report file missing from manifest")
        }
        for extra in extraFiles.sorted() where issues.count < maxIssues {
            issues.append(VerifyIssue(
                severity: "warning", code: "extra-files", path: extra,
                detail: "Extra file is not listed in manifest"))
        }

        var reportEntryCount: Int?
        var reportSummary: Summary?
        if let reportData {
            if reportData.count > maxReportBytes {
                add(.invalidJSON, "report.json", "Report exceeds size limit")
            } else if let object = try? JSONSerialization.jsonObject(with: reportData) {
                if let dict = object as? [String: Any] {
                    scanForbiddenFields(dict, path: "report.json", into: &issues)
                } else {
                    add(.invalidJSON, "report.json", "Report JSON is not an object")
                }
                if let report = try? decoder().decode(Report.self, from: reportData) {
                    reportEntryCount = report.entries.count
                    let computed = summary(report.entries)
                    reportSummary = computed
                    if report.schema != schema {
                        add(.unsupportedSchema, "report.json", "Unsupported report schema")
                    }
                    if report.entries.count != manifest.entryCount {
                        add(.countMismatch, "report.json", "Entry count differs from manifest")
                    }
                    if report.summary != computed || report.summary.totalSkills != report.entries.count {
                        add(.countMismatch, "report.json", "Summary differs from entries")
                    }
                    if report.sampleThreshold != sampleThreshold
                        || report.windowSize != windowSize {
                        add(.unsupportedSchema, "report.json", "Unsupported sample threshold or window")
                    }
                    let allowedHealth = Set(Health.allCases.map(\.rawValue))
                    for entry in report.entries {
                        if !allowedHealth.contains(entry.health) {
                            add(.invalidJSON, "report.json", "Unknown health value for \(entry.name)")
                        }
                        if entry.observedSamples < 0 || entry.observedSamples > windowSize
                            || entry.sampleWindow != entry.observedSamples {
                            add(.countMismatch, "report.json",
                                "Sample counts invalid for \(entry.name)")
                        }
                        if entry.successes < 0 || entry.failures < 0
                            || entry.successes + entry.failures != entry.observedSamples {
                            add(.countMismatch, "report.json",
                                "Outcome counts differ for \(entry.name)")
                        }
                        if entry.observedSamples < sampleThreshold, entry.successRate != nil {
                            add(.countMismatch, "report.json",
                                "Success rate present below sample threshold for \(entry.name)")
                        }
                        if let rate = entry.successRate {
                            if !rate.isFinite || rate < 0 || rate > 1 {
                                add(.countMismatch, "report.json",
                                    "Success rate out of range for \(entry.name)")
                            } else if entry.observedSamples > 0 {
                                let expected = Double(entry.successes) / Double(entry.observedSamples)
                                if abs(rate - expected) > 0.000_001 {
                                    add(.countMismatch, "report.json",
                                        "Success rate differs from outcomes for \(entry.name)")
                                }
                            }
                        }
                        if entry.recentFailureStreak < 0
                            || entry.recentFailureStreak > entry.observedSamples {
                            add(.countMismatch, "report.json",
                                "Failure streak out of range for \(entry.name)")
                        }
                        if entry.topTools.count > maxTopTools {
                            add(.countMismatch, "report.json",
                                "Top tools exceed limit for \(entry.name)")
                        }
                    }
                } else {
                    add(.invalidJSON, "report.json", "Report JSON is not decodable")
                }
            } else {
                add(.invalidJSON, "report.json", "Report JSON is invalid")
            }
        }
        if let markdownData {
            if markdownData.count > maxMarkdownBytes {
                add(.bytesMismatch, "report.md", "Markdown exceeds size limit")
            }
            if String(data: markdownData, encoding: .utf8) == nil {
                add(.invalidJSON, "report.md", "Markdown is not valid UTF-8")
            }
        }
        let ok = !issues.contains { $0.severity == "error" }
        return VerifyReport(ok: ok, entryCount: reportEntryCount,
                            summary: reportSummary, issues: issues)
    }
}
