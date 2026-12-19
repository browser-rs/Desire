import CryptoKit
import Foundation

/// 运营发布审计包纯逻辑（v0.9.42 P-14，Foundation-only）。
///
/// 只从已持久化的 `PromotionPublicationAttempt` 派生脱敏条目：绝不包含
/// title/body/Cookie/请求头/密钥，origin/URL 去路径查询凭据；生成不可变
/// audit.json + audit.md + manifest.json 并支持只读校验。
nonisolated enum PromotionPublicationAuditCore {
    static let schema = "promotion-publication-audit/1"
    static let manifestSchema = "promotion-publication-audit-pack/1"
    static let maxEntries = 100
    static let maxDateRangeDays = 366
    static let maxAuditBytes = 2 * 1024 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxManifestBytes = 64 * 1024
    static let maxIssues = 50
    static let redaction = "no-body-no-title-no-secrets"

    enum AuditError: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPeriod = "invalid-period"
        case noAttempts = "no-attempts"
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

    struct Entry: Codable, Equatable, Sendable {
        var attemptID: UUID
        var accountID: UUID
        var postID: UUID
        var username: String
        var origin: String
        var categoryID: Int
        var contentHash: String
        var bindingHash: String
        var state: String
        var code: String?
        var createdAt: Date
        var updatedAt: Date
        var submittedAt: Date?
        var approvedUntil: Date?
        var remotePostID: Int?
        var remoteTopicID: Int?
        var verifiedURL: String?
        var ledgerStatus: String?
        var ledgerCallID: String?
        var ledgerUpdatedAt: Date?
        var jobID: UUID?
    }

    struct Summary: Codable, Equatable, Sendable {
        var total: Int
        var byState: [String: Int]
        var verified: Int
        var outcomeUnknown: Int
        var pendingModeration: Int
        var rejected: Int
        var invalidated: Int
        var needsApproval: Int
        var ledgerByStatus: [String: Int]
    }

    struct Audit: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var periodStart: Date
        var periodEnd: Date
        var accountID: UUID?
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
        var severity: String   // error | warning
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

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "issues": issues.map {
                    ["severity": $0.severity, "code": $0.code, "path": $0.path, "detail": $0.detail]
                },
            ]
            if let entryCount { out["entryCount"] = entryCount }
            if let summary {
                out["summary"] = [
                    "total": summary.total, "byState": summary.byState,
                    "verified": summary.verified, "outcomeUnknown": summary.outcomeUnknown,
                    "pendingModeration": summary.pendingModeration,
                    "rejected": summary.rejected, "invalidated": summary.invalidated,
                    "needsApproval": summary.needsApproval,
                    "ledgerByStatus": summary.ledgerByStatus,
                ]
            }
            if let entriesSHA256 { out["entriesSHA256"] = entriesSHA256 }
            return out
        }
    }

    private static let stateNames = [
        "needsApproval", "submitting", "outcomeUnknown", "pendingModeration",
        "verified", "rejected", "invalidated",
    ]
    private static let ledgerNames = ["started", "completed", "failed", "unknown"]
    private static let forbiddenKeys: Set<String> = [
        "title", "body", "cookie", "cookies", "authorization", "apikey",
        "api_key", "secret", "password", "token", "set-cookie",
    ]

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sanitizedOrigin(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(), !scheme.isEmpty,
              let host = comps.host?.lowercased(), !host.isEmpty else { return "" }
        if let port = comps.port { return "\(scheme)://\(host):\(port)" }
        return "\(scheme)://\(host)"
    }

    static func sanitizedURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = comps.host?.lowercased(), !host.isEmpty else { return nil }
        var out = "\(scheme)://\(host)"
        if let port = comps.port { out += ":\(port)" }
        let path = comps.percentEncodedPath
        if !path.isEmpty { out += path }
        return String(out.prefix(512))
    }

    static func entry(from attempt: PromotionPublicationAttempt) -> Entry {
        Entry(
            attemptID: attempt.id,
            accountID: attempt.accountID,
            postID: attempt.postID,
            username: attempt.username,
            origin: sanitizedOrigin(attempt.origin),
            categoryID: attempt.categoryID,
            contentHash: attempt.contentHash,
            bindingHash: attempt.bindingHash,
            state: attempt.state.rawValue,
            code: attempt.code,
            createdAt: attempt.createdAt,
            updatedAt: attempt.updatedAt,
            submittedAt: attempt.submittedAt,
            approvedUntil: attempt.approvedUntil,
            remotePostID: attempt.remotePostID,
            remoteTopicID: attempt.remoteTopicID,
            verifiedURL: sanitizedURL(attempt.verifiedURL),
            ledgerStatus: attempt.ledger?.status.rawValue,
            ledgerCallID: attempt.ledger?.callID,
            ledgerUpdatedAt: attempt.ledger?.updatedAt,
            jobID: attempt.jobID)
    }

    static func entries(from attempts: [PromotionPublicationAttempt],
                        periodStart: Date, periodEnd: Date,
                        accountID: UUID? = nil) -> [Entry] {
        let filtered = attempts.filter { attempt in
            guard attempt.createdAt >= periodStart, attempt.createdAt < periodEnd else { return false }
            if let accountID, attempt.accountID != accountID { return false }
            return true
        }
        let sorted = filtered.sorted { a, b in
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
        return Array(sorted.prefix(maxEntries)).map(entry(from:))
    }

    static func summary(_ entries: [Entry]) -> Summary {
        var byState: [String: Int] = [:]
        for name in stateNames { byState[name] = 0 }
        var ledger: [String: Int] = [:]
        for name in ledgerNames { ledger[name] = 0 }
        for entry in entries {
            byState[entry.state, default: 0] += 1
            if let status = entry.ledgerStatus { ledger[status, default: 0] += 1 }
        }
        return Summary(
            total: entries.count, byState: byState,
            verified: byState["verified"] ?? 0,
            outcomeUnknown: byState["outcomeUnknown"] ?? 0,
            pendingModeration: byState["pendingModeration"] ?? 0,
            rejected: byState["rejected"] ?? 0,
            invalidated: byState["invalidated"] ?? 0,
            needsApproval: byState["needsApproval"] ?? 0,
            ledgerByStatus: ledger)
    }

    static func makeAudit(attempts: [PromotionPublicationAttempt],
                          periodStart: Date, periodEnd: Date,
                          accountID: UUID? = nil,
                          now: Date = Date()) -> Result<Audit, AuditError> {
        guard periodStart < periodEnd else { return .failure(.invalidPeriod) }
        guard periodEnd.timeIntervalSince(periodStart) <= Double(maxDateRangeDays) * 86400 else {
            return .failure(.invalidPeriod)
        }
        let rows = entries(from: attempts, periodStart: periodStart,
                           periodEnd: periodEnd, accountID: accountID)
        guard !rows.isEmpty else { return .failure(.noAttempts) }
        return .success(Audit(
            schema: schema, generatedAt: now,
            periodStart: periodStart, periodEnd: periodEnd,
            accountID: accountID, redaction: redaction,
            summary: summary(rows), entries: rows))
    }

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

    static func auditJSON(_ audit: Audit) -> Data? {
        try? encoder().encode(audit)
    }

    static func manifestJSON(_ manifest: Manifest) -> Data? {
        try? encoder().encode(manifest)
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
        let fmt: (Date) -> String = { iso.string(from: $0) }
        var lines: [String] = []
        lines.append("# Publication Audit")
        lines.append("")
        lines.append("- Schema: `\(audit.schema)`")
        lines.append("- Generated: \(fmt(audit.generatedAt))")
        lines.append("- Period: \(fmt(audit.periodStart)) → \(fmt(audit.periodEnd))")
        if let accountID = audit.accountID { lines.append("- Account: `\(accountID.uuidString)`") }
        lines.append("- Redaction: `\(audit.redaction)` (no post title/body, cookies, headers or keys)")
        let s = audit.summary
        lines.append("- Entries: \(s.total) · verified \(s.verified) · outcomeUnknown \(s.outcomeUnknown) · pendingModeration \(s.pendingModeration) · rejected \(s.rejected) · invalidated \(s.invalidated) · needsApproval \(s.needsApproval)")
        lines.append("- Ledger: " + ledgerNames.map { "\($0) \(s.ledgerByStatus[$0] ?? 0)" }.joined(separator: " · "))
        lines.append("")
        lines.append("| Attempt | Created | Account | Origin | State | Code | Remote | Ledger |")
        lines.append("|---|---|---|---|---|---|---|---|")
        for entry in audit.entries {
            let remote: String
            if let post = entry.remotePostID, let topic = entry.remoteTopicID {
                remote = "post \(post) / topic \(topic)"
            } else if let post = entry.remotePostID {
                remote = "post \(post)"
            } else if let topic = entry.remoteTopicID {
                remote = "topic \(topic)"
            } else {
                remote = "—"
            }
            let row = [
                entry.attemptID.uuidString,
                fmt(entry.createdAt),
                entry.username,
                entry.origin,
                entry.state,
                entry.code ?? "—",
                remote,
                entry.ledgerStatus ?? "none",
            ].map(markdownEscape).joined(separator: " | ")
            lines.append("| \(row) |")
        }
        lines.append("")
        return (lines.joined(separator: "\n") + "\n").data(using: .utf8)
    }

    static func makeManifest(auditData: Data, markdownData: Data,
                             audit: Audit, now: Date) -> Manifest? {
        guard auditData.count <= maxAuditBytes, markdownData.count <= maxMarkdownBytes else { return nil }
        let files = [
            FileDigest(path: "audit.json", bytes: auditData.count, sha256: sha256Hex(auditData)),
            FileDigest(path: "audit.md", bytes: markdownData.count, sha256: sha256Hex(markdownData)),
        ]
        let manifest = Manifest(
            schema: manifestSchema, generatedAt: now,
            entryCount: audit.entries.count,
            entriesSHA256: entriesSHA256(audit.entries), files: files)
        guard let encoded = manifestJSON(manifest), encoded.count <= maxManifestBytes else { return nil }
        return manifest
    }

    private static func scanForbiddenFields(_ value: Any, path: String, into issues: inout [VerifyIssue]) {
        if issues.count >= maxIssues { return }
        if let dict = value as? [String: Any] {
            for (key, child) in dict {
                let lower = key.lowercased()
                if forbiddenKeys.contains(lower) {
                    issues.append(VerifyIssue(
                        severity: "error", code: AuditError.forbiddenField.rawValue,
                        path: path.isEmpty ? key : "\(path).\(key)",
                        detail: "Forbidden sensitive field present"))
                }
                scanForbiddenFields(child, path: path.isEmpty ? key : "\(path).\(key)", into: &issues)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                scanForbiddenFields(child, path: "\(path)[\(index)]", into: &issues)
            }
        }
    }

    /// 只读校验：manifest + 两个文件数据 + 额外文件名。调用方负责读盘/目录限制。
    static func verify(manifestData: Data, auditData: Data?, markdownData: Data?,
                       extraFiles: [String] = []) -> VerifyReport {
        var issues: [VerifyIssue] = []
        func add(_ code: AuditError, _ path: String, _ detail: String) {
            guard issues.count < maxIssues else { return }
            issues.append(VerifyIssue(severity: "error", code: code.rawValue, path: path, detail: detail))
        }
        guard manifestData.count <= maxManifestBytes,
              let manifest = try? decoder().decode(Manifest.self, from: manifestData) else {
            add(.invalidManifest, "manifest.json", "Manifest is missing or not decodable")
            return VerifyReport(ok: false, entryCount: nil, summary: nil, entriesSHA256: nil, issues: issues)
        }
        if manifest.schema != manifestSchema {
            add(.unsupportedSchema, "manifest.json", "Unsupported manifest schema")
        }
        let expectedPaths: Set<String> = ["audit.json", "audit.md"]
        var dataByPath: [String: Data] = [:]
        if let auditData { dataByPath["audit.json"] = auditData }
        if let markdownData { dataByPath["audit.md"] = markdownData }
        for path in expectedPaths.sorted() where dataByPath[path] == nil {
            add(.missingFile, path, "Required audit file is missing")
        }
        var manifestPaths = Set<String>()
        for file in manifest.files {
            if !manifestPaths.insert(file.path).inserted {
                add(.invalidManifest, file.path, "Duplicate manifest file entry")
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
        for path in dataByPath.keys where !manifestPaths.contains(path) {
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
        if let auditData,
           let object = try? JSONSerialization.jsonObject(with: auditData) {
            if let dict = object as? [String: Any] {
                scanForbiddenFields(dict, path: "", into: &issues)
                if let rawSchema = dict["schema"] as? String, rawSchema != schema {
                    add(.unsupportedSchema, "audit.json", "Unsupported audit schema")
                }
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
                let sortedOK = zip(audit.entries, audit.entries.dropFirst()).allSatisfy { a, b in
                    a.createdAt < b.createdAt || (a.createdAt == b.createdAt && a.attemptID.uuidString < b.attemptID.uuidString)
                }
                if !sortedOK {
                    add(.invalidJSON, "audit.json", "Entries are not in canonical order")
                }
            } else {
                add(.invalidJSON, "audit.json", "Audit JSON is not decodable")
            }
        } else if auditData != nil {
            add(.invalidJSON, "audit.json", "Audit JSON is invalid")
        }
        let ok = !issues.contains { $0.severity == "error" }
        return VerifyReport(ok: ok, entryCount: reportEntryCount, summary: reportSummary,
                            entriesSHA256: reportSHA, issues: issues)
    }
}
