import CryptoKit
import Foundation

/// 审批历史审计包纯逻辑（v0.9.43 A-14，Foundation-only）。
///
/// 只从 `ApprovalHistoryEntry` 派生脱敏条目：绝不输出原始 `decision` 自由文本
/// （可能嵌入 hook 文案）、工具参数、结果、prompt 或 hook 原文；只保留稳定
/// `decisionClass`、原因码与策略上下文白名单，生成可独立只读核验的
/// `audit.json` + `audit.md` + `manifest.json`。
nonisolated enum ApprovalHistoryAuditCore {
    static let schema = "approval-history-audit/1"
    static let manifestSchema = "approval-history-audit-pack/1"
    static let maxEntries = 200
    static let maxDateRangeDays = 366
    static let maxAuditBytes = 2 * 1024 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxManifestBytes = 64 * 1024
    static let maxIssues = 50
    static let redaction = "no-raw-decision-no-args-no-hook-text"

    enum DecisionClass: String, Codable, CaseIterable, Equatable, Sendable {
        case allowed, denied, held, other
    }

    struct Filter: Codable, Equatable, Sendable {
        var from: Date?
        var to: Date?
        var toolName: String?
        var decisionClass: DecisionClass?
        var source: String?
        var host: String?

        init(from: Date? = nil, to: Date? = nil, toolName: String? = nil,
             decisionClass: DecisionClass? = nil, source: String? = nil,
             host: String? = nil) {
            self.from = from
            self.to = to
            self.toolName = toolName
            self.decisionClass = decisionClass
            self.source = source
            self.host = host
        }
    }

    struct ExplanationView: Codable, Equatable, Sendable {
        var outcome: String             // allowed | denied | needs-confirmation
        var reasonCodes: [String]       // ApprovalDecisionCore.ReasonCode raw values
        var effectiveMode: String?
        var policyScope: String?
        var policyDecision: String?
    }

    struct Entry: Codable, Equatable, Sendable {
        var entryID: UUID
        var toolName: String
        var host: String?
        var decisionClass: DecisionClass
        var source: String              // normalized whitelist / length <= 32
        var createdAt: Date
        var explanation: ExplanationView?
    }

    struct Summary: Codable, Equatable, Sendable {
        var total: Int
        var byClass: [String: Int]
        var bySource: [String: Int]
        var byTool: [String: Int]
        var withExplanation: Int
        var withoutExplanation: Int

        var bridgeJSON: [String: Any] {
            [
                "total": total,
                "byClass": byClass,
                "bySource": bySource,
                "byTool": byTool,
                "withExplanation": withExplanation,
                "withoutExplanation": withoutExplanation,
            ]
        }
    }

    struct Audit: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var periodStart: Date
        var periodEnd: Date
        var filter: Filter
        var redaction: String
        var summary: Summary
        var entries: [Entry]
    }

    struct FileDigest: Codable, Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var entryCount: Int
        var entriesSHA256: String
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
        var entriesSHA256: String?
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
            if let entriesSHA256 { out["entriesSHA256"] = entriesSHA256 }
            return out
        }
    }

    enum AuditError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPeriod = "invalid-period"
        case noHistory = "no-history"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
        case invalidManifest = "invalid-manifest"
        case unsupportedSchema = "unsupported-schema"
        case missingFile = "missing-file"
        case bytesMismatch = "bytes-mismatch"
        case shaMismatch = "sha-mismatch"
        case entriesSHAMismatch = "entries-sha-mismatch"
        case countMismatch = "count-mismatch"
        case forbiddenField = "forbidden-field"
        case invalidJSON = "invalid-json"
    }

    // MARK: - Redaction / normalization

    private static let sourceWhitelist: Set<String> = [
        "ui", "bridge", "policy", "hook", "injection_guard",
        "agent", "remote", "simulation", "other",
    ]
    private static let outcomeWhitelist: Set<String> = [
        "allowed", "denied", "needs-confirmation",
    ]
    private static let effectiveModes: Set<String> = ["allow", "ask", "deny"]
    private static let policyScopes: Set<String> = ["site", "global"]
    private static let policyDecisions: Set<String> = ["allow", "deny"]
    private static let expectedPaths = ["audit.json", "audit.md"]
    private static let forbiddenKeys: Set<String> = [
        "decision", "arguments", "args", "result", "response",
        "prompt", "hookreason", "toolargs",
    ]

    /// 只按受控前缀/关键词归一化；原始 decision 自由文本绝不输出。
    static func decisionClass(_ raw: String) -> DecisionClass {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return .other }
        if lower.contains("deny") || lower.contains("denied") {
            return .denied
        }
        if lower.contains("hold") || lower.contains("held") || lower.contains("pending")
            || lower.contains("needs") || lower.contains("approval required")
            || lower.contains("approval-required") {
            return .held
        }
        if lower.contains("allow") || lower.contains("approv") {
            return .allowed
        }
        return .other
    }

    /// source 只保留已知白名单；大小写/分隔符归一，未知归 `other`。
    static func normalizeSource(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return "other" }
        let normalized = trimmed
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
            .split(separator: "_", omittingEmptySubsequences: true)
            .joined(separator: "_")
        guard sourceWhitelist.contains(normalized) else { return "other" }
        return String(normalized.prefix(32))
    }

    private static func whitelistedShort(_ raw: String?, allowed: Set<String>) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty, value.count <= 32, allowed.contains(value) else { return nil }
        return value
    }

    static func sanitizedExplanation(_ explanation: ApprovalDecisionCore.Explanation?)
        -> ExplanationView? {
        guard let explanation else { return nil }
        let outcomeRaw = explanation.outcome.rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let outcome = outcomeWhitelist.contains(outcomeRaw)
            ? outcomeRaw
            : ApprovalDecisionCore.Outcome.needsConfirmation.rawValue
        var seen = Set<String>()
        var codes: [String] = []
        for code in explanation.reasonCodes {
            let raw = code.rawValue
            if seen.insert(raw).inserted { codes.append(raw) }
        }
        return ExplanationView(
            outcome: outcome,
            reasonCodes: codes,
            effectiveMode: whitelistedShort(explanation.effectiveMode, allowed: effectiveModes),
            policyScope: whitelistedShort(explanation.policyScope, allowed: policyScopes),
            policyDecision: whitelistedShort(explanation.policyDecision, allowed: policyDecisions))
    }

    // MARK: - Filtering / entries / summary

    static func makeEntries(from history: [ApprovalHistoryEntry], filter: Filter,
                            defaultRange: (Date, Date), now: Date)
        -> Result<(entries: [Entry], period: (Date, Date)), AuditError> {
        let start = filter.from ?? defaultRange.0
        let end = filter.to ?? defaultRange.1
        let startEpoch = start.timeIntervalSince1970
        let endEpoch = end.timeIntervalSince1970
        guard startEpoch.isFinite, endEpoch.isFinite, start < end,
              end.timeIntervalSince(start) <= Double(maxDateRangeDays) * 86_400 else {
            return .failure(.invalidPeriod)
        }
        let toolFilter: String? = {
            guard let raw = filter.toolName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return nil }
            return raw
        }()
        let sourceFilter: String? = {
            guard let raw = filter.source?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return nil }
            return normalizeSource(raw)
        }()
        let hostFilter: String? = {
            guard let raw = filter.host, let normalized = ApprovalPolicy.normalizeHost(raw) else {
                return nil
            }
            return normalized
        }()

        var rows: [Entry] = []
        rows.reserveCapacity(min(history.count, maxEntries))
        for item in history {
            guard item.createdAt >= start, item.createdAt < end else { continue }
            if let toolFilter, item.toolName != toolFilter { continue }
            let cls = decisionClass(item.decision)
            if let wanted = filter.decisionClass, cls != wanted { continue }
            let source = normalizeSource(item.source)
            if let sourceFilter, source != sourceFilter { continue }
            let host = ApprovalPolicy.normalizeHost(item.host)
            if let hostFilter, host != hostFilter { continue }
            rows.append(Entry(
                entryID: item.id,
                toolName: item.toolName,
                host: host,
                decisionClass: cls,
                source: source,
                createdAt: item.createdAt,
                explanation: sanitizedExplanation(item.explanation)))
        }
        rows.sort { a, b in
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.entryID.uuidString < b.entryID.uuidString
        }
        if rows.count > maxEntries { rows = Array(rows.prefix(maxEntries)) }
        return .success((entries: rows, period: (start, end)))
    }

    static func summary(_ entries: [Entry]) -> Summary {
        var byClass: [String: Int] = [:]
        for cls in DecisionClass.allCases { byClass[cls.rawValue] = 0 }
        var bySource: [String: Int] = [:]
        var byTool: [String: Int] = [:]
        var withExplanation = 0
        for entry in entries {
            byClass[entry.decisionClass.rawValue, default: 0] += 1
            bySource[entry.source, default: 0] += 1
            byTool[entry.toolName, default: 0] += 1
            if entry.explanation != nil { withExplanation += 1 }
        }
        return Summary(
            total: entries.count,
            byClass: byClass,
            bySource: bySource,
            byTool: byTool,
            withExplanation: withExplanation,
            withoutExplanation: entries.count - withExplanation)
    }

    static func makeAudit(history: [ApprovalHistoryEntry], filter: Filter, now: Date)
        -> Result<Audit, AuditError> {
        let defaultRange = (now.addingTimeInterval(-30 * 86_400), now)
        switch makeEntries(from: history, filter: filter,
                           defaultRange: defaultRange, now: now) {
        case .failure(let error):
            return .failure(error)
        case .success(let result):
            guard !result.entries.isEmpty else { return .failure(.noHistory) }
            return .success(Audit(
                schema: schema,
                generatedAt: now,
                periodStart: result.period.0,
                periodEnd: result.period.1,
                filter: filter,
                redaction: redaction,
                summary: summary(result.entries),
                entries: result.entries))
        }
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

    static func auditJSON(_ audit: Audit) -> Data? {
        guard let data = try? encoder().encode(audit),
              data.count <= maxAuditBytes else { return nil }
        return data
    }

    static func manifestJSON(_ manifest: Manifest) -> Data? {
        guard let data = try? encoder().encode(manifest),
              data.count <= maxManifestBytes else { return nil }
        return data
    }

    static func entriesSHA256(_ entries: [Entry]) -> String {
        guard let data = try? encoder().encode(entries) else { return "" }
        return sha256Hex(data)
    }

    private static func markdownEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    static func auditMarkdown(_ audit: Audit) -> Data? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let format: (Date) -> String = { iso.string(from: $0) }
        let s = audit.summary
        var lines: [String] = []
        lines.append("# Approval History Audit")
        lines.append("")
        lines.append("- Schema: `\(audit.schema)`")
        lines.append("- Generated: \(format(audit.generatedAt))")
        lines.append("- Period: \(format(audit.periodStart)) → \(format(audit.periodEnd))")
        lines.append("- Redaction: `\(audit.redaction)` (no raw decision text, hook text, tool arguments or results)")
        lines.append("- Entries: \(s.total) · allowed \(s.byClass[DecisionClass.allowed.rawValue] ?? 0) · denied \(s.byClass[DecisionClass.denied.rawValue] ?? 0) · held \(s.byClass[DecisionClass.held.rawValue] ?? 0) · other \(s.byClass[DecisionClass.other.rawValue] ?? 0)")
        let sources = s.bySource.keys.sorted().map { "\($0) \(s.bySource[$0] ?? 0)" }.joined(separator: " · ")
        lines.append("- Sources: \(sources.isEmpty ? "—" : sources)")
        let tools = s.byTool.keys.sorted().map { "\($0) \(s.byTool[$0] ?? 0)" }.joined(separator: " · ")
        lines.append("- Tools: \(tools.isEmpty ? "—" : tools)")
        lines.append("- Explanation: with \(s.withExplanation) · without \(s.withoutExplanation)")
        lines.append("")
        lines.append("| Time | Tool | Host | Class | Source | Reason codes | Effective mode | Policy scope | Policy decision |")
        lines.append("|---|---|---|---|---|---|---|---|---|")
        for entry in audit.entries {
            let explanation = entry.explanation
            let row = [
                format(entry.createdAt),
                entry.toolName,
                entry.host ?? "—",
                entry.decisionClass.rawValue,
                entry.source,
                explanation?.reasonCodes.joined(separator: ",") ?? "—",
                explanation?.effectiveMode ?? "—",
                explanation?.policyScope ?? "—",
                explanation?.policyDecision ?? "—",
            ].map(markdownEscape).joined(separator: " | ")
            lines.append("| \(row) |")
        }
        lines.append("")
        guard let data = (lines.joined(separator: "\n") + "\n").data(using: .utf8),
              data.count <= maxMarkdownBytes else { return nil }
        return data
    }

    static func makeManifest(auditData: Data, markdownData: Data, audit: Audit,
                             now: Date) -> Manifest? {
        guard auditData.count <= maxAuditBytes, markdownData.count <= maxMarkdownBytes else {
            return nil
        }
        let files = [
            FileDigest(path: "audit.json", bytes: auditData.count,
                       sha256: sha256Hex(auditData)),
            FileDigest(path: "audit.md", bytes: markdownData.count,
                       sha256: sha256Hex(markdownData)),
        ]
        let manifest = Manifest(
            schema: manifestSchema,
            generatedAt: now,
            entryCount: audit.entries.count,
            entriesSHA256: entriesSHA256(audit.entries),
            files: files)
        guard let encoded = manifestJSON(manifest),
              encoded.count <= maxManifestBytes else { return nil }
        return manifest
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
                        severity: "error", code: AuditError.forbiddenField.rawValue,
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

    /// 只读校验：manifest + 两个文件数据 + 额外文件名。调用方负责读盘/目录限制。
    static func verify(manifestData: Data, auditData: Data, markdownData: Data,
                       extraFiles: [String] = []) -> VerifyReport {
        verifyPartial(manifestData: manifestData, auditData: auditData,
                      markdownData: markdownData, extraFiles: extraFiles)
    }

    /// 缺失文件（传 nil）的只读校验重载；缺文件记 `missing-file`。
    static func verify(manifestData: Data, auditData: Data?, markdownData: Data?,
                       extraFiles: [String] = []) -> VerifyReport {
        verifyPartial(manifestData: manifestData, auditData: auditData,
                      markdownData: markdownData, extraFiles: extraFiles)
    }

    /// 允许缺失文件（传 nil）的只读校验入口；缺文件记 `missing-file`。
    static func verifyPartial(manifestData: Data, auditData: Data?,
                              markdownData: Data?, extraFiles: [String] = []) -> VerifyReport {
        var issues: [VerifyIssue] = []
        func add(_ code: AuditError, _ path: String, _ detail: String) {
            guard issues.count < maxIssues else { return }
            issues.append(VerifyIssue(severity: "error", code: code.rawValue,
                                      path: path, detail: detail))
        }
        guard manifestData.count <= maxManifestBytes,
              let manifest = try? decoder().decode(Manifest.self, from: manifestData) else {
            add(.invalidManifest, "manifest.json", "Manifest is missing or not decodable")
            return VerifyReport(ok: false, entryCount: nil, summary: nil,
                                entriesSHA256: nil, issues: issues)
        }
        if manifest.schema != manifestSchema {
            add(.unsupportedSchema, "manifest.json", "Unsupported manifest schema")
        }
        if let manifestObject = try? JSONSerialization.jsonObject(with: manifestData) {
            scanForbiddenFields(manifestObject, path: "manifest.json", into: &issues)
        }

        var dataByPath: [String: Data] = [:]
        if let auditData { dataByPath["audit.json"] = auditData }
        if let markdownData { dataByPath["audit.md"] = markdownData }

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
                add(.missingFile, file.path, "Required audit file is missing")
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
            if !issues.contains(where: { $0.code == AuditError.missingFile.rawValue && $0.path == path }) {
                add(.missingFile, path, "Required audit file is missing")
            }
        }
        for path in expectedPaths where dataByPath[path] != nil && !manifestPaths.contains(path) {
            add(.invalidManifest, path, "Audit file missing from manifest")
        }
        for extra in extraFiles.sorted() where issues.count < maxIssues {
            issues.append(VerifyIssue(
                severity: "warning", code: "extra-files", path: extra,
                detail: "Extra file is not listed in manifest"))
        }

        var reportEntryCount: Int?
        var reportSummary: Summary?
        var reportSHA: String?
        if let auditData {
            if let object = try? JSONSerialization.jsonObject(with: auditData) {
                if let dict = object as? [String: Any] {
                    scanForbiddenFields(dict, path: "", into: &issues)
                } else {
                    add(.invalidJSON, "audit.json", "Audit JSON is not an object")
                }
            } else {
                add(.invalidJSON, "audit.json", "Audit JSON is invalid")
            }
            if let audit = try? decoder().decode(Audit.self, from: auditData) {
                reportEntryCount = audit.entries.count
                reportSummary = summary(audit.entries)
                reportSHA = entriesSHA256(audit.entries)
                if audit.schema != schema {
                    add(.unsupportedSchema, "audit.json", "Unsupported audit schema")
                }
                if audit.entries.count != manifest.entryCount {
                    add(.countMismatch, "audit.json", "Entry count differs from manifest")
                }
                if reportSHA != manifest.entriesSHA256 {
                    add(.entriesSHAMismatch, "audit.json", "Entries digest differs from manifest")
                }
                if audit.summary != reportSummary || audit.summary.total != audit.entries.count {
                    add(.countMismatch, "audit.json", "Summary differs from entries")
                }
                if audit.redaction != redaction {
                    add(.forbiddenField, "audit.json", "Unexpected redaction mode")
                }
                let sorted = zip(audit.entries, audit.entries.dropFirst()).allSatisfy { a, b in
                    a.createdAt <= b.createdAt
                }
                if !sorted {
                    add(.invalidJSON, "audit.json", "Entries are not in canonical order")
                }
            } else {
                add(.invalidJSON, "audit.json", "Audit JSON is not decodable")
            }
        }
        let ok = !issues.contains { $0.severity == "error" }
        return VerifyReport(ok: ok, entryCount: reportEntryCount, summary: reportSummary,
                            entriesSHA256: reportSHA, issues: issues)
    }
}
