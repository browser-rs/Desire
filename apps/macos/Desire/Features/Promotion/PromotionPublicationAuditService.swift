import Foundation

/// 运营发布审计包导出与只读校验服务（v0.9.42 P-14）。
///
/// 只从已持久化 attempts 生成；包目录含 audit.json / audit.md / manifest.json；
/// 新目录临时写+回读校验后原子改名，不覆盖既有输出、不改 attempts/journal。
@MainActor
enum PromotionPublicationAuditService {
    struct ExportReceipt: Equatable, Sendable {
        var folderPath: String
        var manifestPath: String
        var entryCount: Int
        var summary: PromotionPublicationAuditCore.Summary
        var files: [PromotionPublicationAuditCore.FileDigest]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "folderPath": folderPath,
                "manifestPath": manifestPath,
                "entryCount": entryCount,
                "summary": [
                    "total": summary.total, "byState": summary.byState,
                    "verified": summary.verified, "outcomeUnknown": summary.outcomeUnknown,
                    "pendingModeration": summary.pendingModeration,
                    "rejected": summary.rejected, "invalidated": summary.invalidated,
                    "needsApproval": summary.needsApproval,
                    "ledgerByStatus": summary.ledgerByStatus,
                ],
                "files": files.map { ["path": $0.path, "bytes": $0.bytes, "sha256": $0.sha256] },
            ]
        }
    }

    static func defaultRange(now: Date = Date()) -> (from: Date, to: Date) {
        (now.addingTimeInterval(-30 * 86400), now)
    }

    private static func timestampUTC(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    static func previewPayload(attempts: [PromotionPublicationAttempt],
                               from: Date? = nil, to rawTo: Date? = nil,
                               accountID: UUID? = nil, now: Date = Date()) -> [String: Any] {
        let range = defaultRange(now: now)
        let start = from ?? range.from
        let end = rawTo ?? range.to
        switch PromotionPublicationAuditCore.makeAudit(
            attempts: attempts, periodStart: start, periodEnd: end,
            accountID: accountID, now: now) {
        case .failure(let error):
            return ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
        case .success(let audit):
            return [
                "ok": true,
                "periodStart": audit.periodStart.timeIntervalSince1970,
                "periodEnd": audit.periodEnd.timeIntervalSince1970,
                "entryCount": audit.entries.count,
                "redaction": audit.redaction,
                "summary": [
                    "total": audit.summary.total, "byState": audit.summary.byState,
                    "verified": audit.summary.verified, "outcomeUnknown": audit.summary.outcomeUnknown,
                    "pendingModeration": audit.summary.pendingModeration,
                    "rejected": audit.summary.rejected, "invalidated": audit.summary.invalidated,
                    "needsApproval": audit.summary.needsApproval,
                    "ledgerByStatus": audit.summary.ledgerByStatus,
                ],
            ]
        }
    }

    static func export(attempts: [PromotionPublicationAttempt],
                       directory rawDirectory: String, from: Date? = nil, to rawTo: Date? = nil,
                       accountID: UUID? = nil, now: Date = Date())
        -> Result<ExportReceipt, PromotionPublicationAuditCore.AuditError> {
        let raw = (rawDirectory as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .failure(.invalidInput) }
        let directory = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue,
              (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true else {
            return .failure(.invalidInput)
        }
        let range = defaultRange(now: now)
        let start = from ?? range.from
        let end = rawTo ?? range.to
        let audit: PromotionPublicationAuditCore.Audit
        switch PromotionPublicationAuditCore.makeAudit(
            attempts: attempts, periodStart: start, periodEnd: end,
            accountID: accountID, now: now) {
        case .failure(let error): return .failure(error)
        case .success(let value): audit = value
        }
        guard let auditData = PromotionPublicationAuditCore.auditJSON(audit),
              let markdownData = PromotionPublicationAuditCore.auditMarkdown(audit),
              let manifest = PromotionPublicationAuditCore.makeManifest(
                auditData: auditData, markdownData: markdownData, audit: audit, now: now),
              let manifestData = PromotionPublicationAuditCore.manifestJSON(manifest) else {
            return .failure(.verificationFailed)
        }
        let folderName = "PublicationAudit-\(timestampUTC(now))"
        let finalURL = directory.appendingPathComponent(folderName, isDirectory: true)
        guard !fm.fileExists(atPath: finalURL.path) else { return .failure(.outputExists) }
        let tempURL = directory.appendingPathComponent(
            ".\(folderName).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempURL, withIntermediateDirectories: true)
            let auditURL = tempURL.appendingPathComponent("audit.json")
            let markdownURL = tempURL.appendingPathComponent("audit.md")
            let manifestURL = tempURL.appendingPathComponent("manifest.json")
            try auditData.write(to: auditURL, options: .atomic)
            try markdownData.write(to: markdownURL, options: .atomic)
            try manifestData.write(to: manifestURL, options: .atomic)

            let readAudit = try Data(contentsOf: auditURL)
            let readMarkdown = try Data(contentsOf: markdownURL)
            let readManifest = try Data(contentsOf: manifestURL)
            let report = PromotionPublicationAuditCore.verify(
                manifestData: readManifest, auditData: readAudit,
                markdownData: readMarkdown, extraFiles: [])
            guard report.ok,
                  readAudit == auditData, readMarkdown == markdownData,
                  readManifest == manifestData else {
                throw NSError(domain: "publicationAudit", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "verification-failed"])
            }
            guard !fm.fileExists(atPath: finalURL.path) else {
                throw NSError(domain: "publicationAudit", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "output-exists"])
            }
            try fm.moveItem(at: tempURL, to: finalURL)
            let files = [
                PromotionPublicationAuditCore.FileDigest(
                    path: "audit.json", bytes: auditData.count,
                    sha256: PromotionPublicationAuditCore.sha256Hex(auditData)),
                PromotionPublicationAuditCore.FileDigest(
                    path: "audit.md", bytes: markdownData.count,
                    sha256: PromotionPublicationAuditCore.sha256Hex(markdownData)),
                PromotionPublicationAuditCore.FileDigest(
                    path: "manifest.json", bytes: manifestData.count,
                    sha256: PromotionPublicationAuditCore.sha256Hex(manifestData)),
            ]
            return .success(ExportReceipt(
                folderPath: finalURL.path,
                manifestPath: finalURL.appendingPathComponent("manifest.json").path,
                entryCount: audit.entries.count,
                summary: audit.summary, files: files))
        } catch {
            try? fm.removeItem(at: tempURL)
            let ns = error as NSError
            if let code = ns.userInfo[NSLocalizedDescriptionKey] as? String {
                if code == "output-exists" { return .failure(.outputExists) }
                if code == "verification-failed" { return .failure(.verificationFailed) }
            }
            return .failure(.writeFailed)
        }
    }

    static func verifyPayload(path rawPath: String) -> [String: Any] {
        let raw = (rawPath as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let dir = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            let report = PromotionPublicationAuditCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil, entriesSHA256: nil,
                issues: [.init(severity: "error", code: "missing-file",
                               path: dir.path, detail: "Audit directory is missing")])
            return report.bridgeJSON
        }
        if (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            let report = PromotionPublicationAuditCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil, entriesSHA256: nil,
                issues: [.init(severity: "error", code: "missing-file",
                               path: dir.path, detail: "Audit directory is a symlink")])
            return report.bridgeJSON
        }
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let expected: Set<String> = ["manifest.json", "audit.json", "audit.md"]
        let extra = names.filter { !expected.contains($0) }.sorted()
        func readRegular(_ name: String) -> Data? {
            let url = dir.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return try? Data(contentsOf: url)
        }
        guard let manifestData = readRegular("manifest.json") else {
            let report = PromotionPublicationAuditCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil, entriesSHA256: nil,
                issues: [.init(severity: "error", code: "missing-file",
                               path: "manifest.json", detail: "Manifest is missing")])
            return report.bridgeJSON
        }
        let auditData = readRegular("audit.json")
        let markdownData = readRegular("audit.md")
        let report = PromotionPublicationAuditCore.verify(
            manifestData: manifestData, auditData: auditData,
            markdownData: markdownData, extraFiles: extra)
        return report.bridgeJSON
    }
}
