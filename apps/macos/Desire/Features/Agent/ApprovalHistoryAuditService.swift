import Foundation

/// 审批历史审计包导出与只读校验服务（v0.9.43 A-14）。
///
/// 只读取 `ApprovalPolicyStore.shared.history`（≤200 条）；绝不修改/清空历史、
/// 规则、审批状态、会话或设置，不触发 `recordHistory`，不访问网络。
/// 导出在目标父目录内临时目录写入 + 逐文件回读校验后原子改名；不覆盖已有目录，
/// 失败清理临时目录。校验只读目录、不跟随符号链接、不写任何文件。
@MainActor
enum ApprovalHistoryAuditService {
    struct Preview: Equatable, Sendable {
        var periodStart: Date
        var periodEnd: Date
        var entryCount: Int
        var summary: ApprovalHistoryAuditCore.Summary
        var redaction: String

        var isEmpty: Bool { entryCount == 0 }

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "periodStart": periodStart.timeIntervalSince1970,
                "periodEnd": periodEnd.timeIntervalSince1970,
                "entryCount": entryCount,
                "empty": entryCount == 0,
                "summary": summary.bridgeJSON,
                "redaction": redaction,
            ]
        }
    }

    struct ExportReceipt: Equatable, Sendable {
        var folderPath: String
        var manifestPath: String
        var entryCount: Int
        var summary: ApprovalHistoryAuditCore.Summary
        var files: [ApprovalHistoryAuditCore.FileDigest]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "folderPath": folderPath,
                "manifestPath": manifestPath,
                "entryCount": entryCount,
                "summary": summary.bridgeJSON,
                "files": files.map {
                    ["path": $0.path, "bytes": $0.bytes, "sha256": $0.sha256]
                },
            ]
        }
    }

    static func defaultRange(now: Date = Date()) -> (from: Date, to: Date) {
        (now.addingTimeInterval(-30 * 86_400), now)
    }

    private static func failure(_ error: ApprovalHistoryAuditCore.AuditError) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    private static func timestampUTC(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    // MARK: - Preview (read-only, never returns entries)

    static func previewReport(history: [ApprovalHistoryEntry],
                              filter: ApprovalHistoryAuditCore.Filter,
                              now: Date = Date())
        -> Result<Preview, ApprovalHistoryAuditCore.AuditError> {
        let range = defaultRange(now: now)
        switch ApprovalHistoryAuditCore.makeEntries(
            from: history, filter: filter, defaultRange: range, now: now) {
        case .failure(let error):
            return .failure(error)
        case .success(let result):
            return .success(Preview(
                periodStart: result.period.0,
                periodEnd: result.period.1,
                entryCount: result.entries.count,
                summary: ApprovalHistoryAuditCore.summary(result.entries),
                redaction: ApprovalHistoryAuditCore.redaction))
        }
    }

    static func preview(history: [ApprovalHistoryEntry],
                        filter: ApprovalHistoryAuditCore.Filter = ApprovalHistoryAuditCore.Filter(),
                        now: Date = Date()) -> [String: Any] {
        switch previewReport(history: history, filter: filter, now: now) {
        case .failure(let error):
            return failure(error)
        case .success(let preview):
            return preview.bridgeJSON
        }
    }

    static func preview(filter: ApprovalHistoryAuditCore.Filter = ApprovalHistoryAuditCore.Filter(),
                        now: Date = Date()) -> [String: Any] {
        preview(history: ApprovalPolicyStore.shared.history, filter: filter, now: now)
    }

    // MARK: - Export (atomic temp dir + readback + verify)

    static func export(history: [ApprovalHistoryEntry], directory rawDirectory: String,
                       filter: ApprovalHistoryAuditCore.Filter = ApprovalHistoryAuditCore.Filter(),
                       now: Date = Date())
        -> Result<ExportReceipt, ApprovalHistoryAuditCore.AuditError> {
        let raw = (rawDirectory as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("\0") else { return .failure(.invalidInput) }
        let directory = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true
        else {
            return .failure(.invalidInput)
        }

        let audit: ApprovalHistoryAuditCore.Audit
        switch ApprovalHistoryAuditCore.makeAudit(history: history, filter: filter, now: now) {
        case .failure(let error):
            return .failure(error)
        case .success(let value):
            audit = value
        }
        guard let auditData = ApprovalHistoryAuditCore.auditJSON(audit),
              let markdownData = ApprovalHistoryAuditCore.auditMarkdown(audit),
              let manifest = ApprovalHistoryAuditCore.makeManifest(
                  auditData: auditData, markdownData: markdownData, audit: audit, now: now),
              let manifestData = ApprovalHistoryAuditCore.manifestJSON(manifest) else {
            return .failure(.verificationFailed)
        }

        let folderName = "ApprovalAudit-\(timestampUTC(now))"
        let finalURL = directory.appendingPathComponent(folderName, isDirectory: true)
        guard !fileManager.fileExists(atPath: finalURL.path) else {
            return .failure(.outputExists)
        }
        let tempURL = directory.appendingPathComponent(
            ".\(folderName).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: tempURL, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
            let auditURL = tempURL.appendingPathComponent("audit.json")
            let markdownURL = tempURL.appendingPathComponent("audit.md")
            let manifestURL = tempURL.appendingPathComponent("manifest.json")
            try auditData.write(to: auditURL, options: .atomic)
            try markdownData.write(to: markdownURL, options: .atomic)
            try manifestData.write(to: manifestURL, options: .atomic)

            let readAudit = try Data(contentsOf: auditURL)
            let readMarkdown = try Data(contentsOf: markdownURL)
            let readManifest = try Data(contentsOf: manifestURL)
            guard readAudit == auditData, readMarkdown == markdownData,
                  readManifest == manifestData else {
                throw NSError(domain: "approvalAudit", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "verification-failed"])
            }
            let report = ApprovalHistoryAuditCore.verify(
                manifestData: readManifest, auditData: readAudit,
                markdownData: readMarkdown, extraFiles: [])
            guard report.ok, report.entryCount == audit.entries.count,
                  report.entriesSHA256 == manifest.entriesSHA256 else {
                throw NSError(domain: "approvalAudit", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "verification-failed"])
            }
            guard !fileManager.fileExists(atPath: finalURL.path) else {
                throw NSError(domain: "approvalAudit", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "output-exists"])
            }
            try fileManager.moveItem(at: tempURL, to: finalURL)
            let files = [
                ApprovalHistoryAuditCore.FileDigest(
                    path: "audit.json", bytes: auditData.count,
                    sha256: ApprovalHistoryAuditCore.sha256Hex(auditData)),
                ApprovalHistoryAuditCore.FileDigest(
                    path: "audit.md", bytes: markdownData.count,
                    sha256: ApprovalHistoryAuditCore.sha256Hex(markdownData)),
                ApprovalHistoryAuditCore.FileDigest(
                    path: "manifest.json", bytes: manifestData.count,
                    sha256: ApprovalHistoryAuditCore.sha256Hex(manifestData)),
            ]
            return .success(ExportReceipt(
                folderPath: finalURL.path,
                manifestPath: finalURL.appendingPathComponent("manifest.json").path,
                entryCount: audit.entries.count,
                summary: audit.summary,
                files: files))
        } catch {
            try? fileManager.removeItem(at: tempURL)
            let ns = error as NSError
            if let code = ns.userInfo[NSLocalizedDescriptionKey] as? String {
                if code == "output-exists" { return .failure(.outputExists) }
                if code == "verification-failed" { return .failure(.verificationFailed) }
            }
            return .failure(.writeFailed)
        }
    }

    static func export(directory: String,
                       filter: ApprovalHistoryAuditCore.Filter = ApprovalHistoryAuditCore.Filter(),
                       now: Date = Date())
        -> Result<ExportReceipt, ApprovalHistoryAuditCore.AuditError> {
        export(history: ApprovalPolicyStore.shared.history,
               directory: directory, filter: filter, now: now)
    }

    // MARK: - Verify (read-only)

    static func verifyReport(path rawPath: String) -> ApprovalHistoryAuditCore.VerifyReport {
        func missing(_ detail: String, path: String? = nil) -> ApprovalHistoryAuditCore.VerifyReport {
            ApprovalHistoryAuditCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil, entriesSHA256: nil,
                issues: [.init(severity: "error", code: "missing-file",
                               path: path ?? rawPath, detail: detail)])
        }
        let raw = (rawPath as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("\0") else {
            return ApprovalHistoryAuditCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil, entriesSHA256: nil,
                issues: [.init(severity: "error", code: "invalid-input",
                               path: rawPath, detail: "Path is empty or invalid")])
        }
        let directory = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return missing("Audit directory is missing")
        }
        if (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return missing("Audit directory is a symlink")
        }
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        let expected: Set<String> = ["manifest.json", "audit.json", "audit.md"]
        let extra = names.filter { !expected.contains($0) }.sorted()

        func readRegular(_ name: String, maxBytes: Int) -> Data? {
            let url = directory.appendingPathComponent(name)
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else {
                return nil
            }
            let limit = max(0, maxBytes)
            if let size = values.fileSize, size > limit {
                // 有界读取：至多 limit+1 字节，足以让 Core 的字节/哈希/JSON 校验失败，
                // 又不会把超大文件整份读入内存。
                guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
                defer { try? handle.close() }
                return try? handle.read(upToCount: limit + 1)
            }
            return try? Data(contentsOf: url)
        }

        guard let manifestData = readRegular(
            "manifest.json", maxBytes: ApprovalHistoryAuditCore.maxManifestBytes) else {
            return missing("Manifest is missing", path: "manifest.json")
        }
        let auditData = readRegular(
            "audit.json", maxBytes: ApprovalHistoryAuditCore.maxAuditBytes)
        let markdownData = readRegular(
            "audit.md", maxBytes: ApprovalHistoryAuditCore.maxMarkdownBytes)
        return ApprovalHistoryAuditCore.verifyPartial(
            manifestData: manifestData, auditData: auditData,
            markdownData: markdownData, extraFiles: extra)
    }

    static func verify(path rawPath: String) -> [String: Any] {
        verifyReport(path: rawPath).bridgeJSON
    }

    static func verifyPayload(path rawPath: String) -> [String: Any] {
        verify(path: rawPath)
    }
}
