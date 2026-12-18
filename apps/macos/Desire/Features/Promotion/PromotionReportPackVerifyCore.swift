import CryptoKit
import Foundation

/// 运营周报交付包独立只读核验（v0.9.38 P-10，Foundation-only 进 harness）。
///
/// 只核验已导出的 `promotion-report-pack/1` 目录内容：manifest schema/字段、
/// 每文件字节数与 SHA-256、`report.json` 快照校验、快照与 manifest 的一致性，
/// 以及 `report.md` 与快照 Markdown 逐字节一致。绝不修改/修复原包。
nonisolated enum PromotionReportPackVerifyCore {
    static let schema = "promotion-report-pack/1"
    static let maxManifestBytes = 64 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxReportJSONBytes = 5 * 1024 * 1024
    static let fixedPaths: Set<String> = ["report.md", "report.json"]
    static let maxIssues = 50

    enum Severity: String, Codable, Equatable, Sendable {
        case error, warning
    }

    struct Issue: Codable, Equatable, Sendable {
        var severity: Severity
        var code: String
        var path: String
        var detail: String

        var bridgeJSON: [String: Any] {
            ["severity": severity.rawValue, "code": code, "path": path, "detail": detail]
        }
    }

    struct Report: Equatable, Sendable {
        var ok: Bool
        var schema: String?
        var snapshotID: UUID?
        var checkedFiles: Int
        var missingCount: Int
        var sizeMismatchCount: Int
        var hashMismatchCount: Int
        var warningCount: Int
        var errorCount: Int
        var issues: [Issue]

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "checkedFiles": checkedFiles,
                "missingCount": missingCount,
                "sizeMismatchCount": sizeMismatchCount,
                "hashMismatchCount": hashMismatchCount,
                "warningCount": warningCount,
                "errorCount": errorCount,
                "issues": issues.map(\.bridgeJSON),
            ]
            if let schema { out["schema"] = schema }
            if let snapshotID { out["snapshotID"] = snapshotID.uuidString }
            return out
        }
    }

    private struct ManifestFile: Decodable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    private struct Manifest: Decodable {
        var schema: String
        var snapshotID: String
        var snapshotContentSHA256: String
        var periodDays: Int
        var files: [ManifestFile]
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func normalizedDigest(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count == 64,
              value.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 102)
              }) else { return nil }
        return value
    }

    static func makeReport(issues rawIssues: [Issue], checkedFiles: Int = 0,
                           schema: String? = nil, snapshotID: UUID? = nil) -> Report {
        let capped = Array(rawIssues.prefix(maxIssues))
        let errors = capped.filter { $0.severity == .error }
        let warnings = capped.filter { $0.severity == .warning }
        func count(_ code: String) -> Int {
            capped.filter { $0.code == code }.count
        }
        return Report(
            ok: errors.isEmpty,
            schema: schema,
            snapshotID: snapshotID,
            checkedFiles: checkedFiles,
            missingCount: count("missing-file"),
            sizeMismatchCount: count("size-mismatch"),
            hashMismatchCount: count("hash-mismatch"),
            warningCount: warnings.count,
            errorCount: errors.count,
            issues: capped)
    }

    static func verify(manifestData: Data, markdownData: Data, reportJSONData: Data,
                       extraPaths: [String] = [], checkedFiles: Int = 2) -> Report {
        var issues: [Issue] = []
        var schemaOut: String?
        var snapshotIDOut: UUID?

        if manifestData.count > maxManifestBytes {
            issues.append(.init(severity: .error, code: "file-too-large",
                                path: "manifest.json",
                                detail: "manifest exceeds \(maxManifestBytes) bytes"))
            return makeReport(issues: issues, checkedFiles: checkedFiles)
        }
        if markdownData.count > maxMarkdownBytes {
            issues.append(.init(severity: .error, code: "file-too-large",
                                path: "report.md",
                                detail: "report.md exceeds \(maxMarkdownBytes) bytes"))
        }
        if reportJSONData.count > maxReportJSONBytes {
            issues.append(.init(severity: .error, code: "file-too-large",
                                path: "report.json",
                                detail: "report.json exceeds \(maxReportJSONBytes) bytes"))
        }

        let decoder = JSONDecoder()
        let manifest: Manifest
        do {
            manifest = try decoder.decode(Manifest.self, from: manifestData)
        } catch {
            // schema 字段可读但类型错误时仍优先报 unsupported-schema。
            if let raw = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
               let declared = raw["schema"] as? String, declared != schema {
                issues.append(.init(severity: .error, code: "unsupported-schema",
                                    path: "manifest.json",
                                    detail: "unsupported schema \(declared)"))
            } else {
                issues.append(.init(severity: .error, code: "manifest-invalid",
                                    path: "manifest.json",
                                    detail: "manifest is not valid JSON for this schema"))
            }
            return makeReport(issues: issues, checkedFiles: checkedFiles)
        }
        schemaOut = manifest.schema
        if manifest.schema != schema {
            issues.append(.init(severity: .error, code: "unsupported-schema",
                                path: "manifest.json",
                                detail: "unsupported schema \(manifest.schema)"))
            return makeReport(issues: issues, checkedFiles: checkedFiles, schema: schemaOut)
        }

        let manifestDigest = normalizedDigest(manifest.snapshotContentSHA256)
        if let id = UUID(uuidString: manifest.snapshotID) {
            snapshotIDOut = id
        } else {
            issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                path: "manifest.json", detail: "snapshotID must be a UUID"))
        }
        if manifestDigest == nil {
            issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                path: "manifest.json",
                                detail: "snapshotContentSHA256 must be 64 hex chars"))
        }
        if !(PromotionReportArchiveCore.minPeriodDays...PromotionReportArchiveCore.maxPeriodDays)
            .contains(manifest.periodDays) {
            issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                path: "manifest.json",
                                detail: "periodDays must be between \(PromotionReportArchiveCore.minPeriodDays) and \(PromotionReportArchiveCore.maxPeriodDays)"))
        }

        var entries: [String: ManifestFile] = [:]
        for file in manifest.files {
            let path = file.path
            guard self.validateRelativePath(path) else {
                issues.append(.init(severity: .error, code: "unsafe-path",
                                    path: path, detail: "manifest file path must be relative and safe"))
                continue
            }
            guard fixedPaths.contains(path) else {
                issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                    path: path, detail: "unexpected file in manifest"))
                continue
            }
            guard entries[path] == nil else {
                issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                    path: path, detail: "duplicate manifest entry"))
                continue
            }
            guard file.bytes >= 0, normalizedDigest(file.sha256) != nil else {
                issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                    path: path, detail: "invalid bytes or sha256"))
                continue
            }
            entries[path] = file
        }
        for expected in fixedPaths.sorted() where entries[expected] == nil {
            issues.append(.init(severity: .error, code: "invalid-manifest-entry",
                                path: expected, detail: "manifest is missing this file entry"))
        }

        let actuals: [String: Data] = ["report.md": markdownData, "report.json": reportJSONData]
        for path in fixedPaths.sorted() {
            guard let entry = entries[path], let data = actuals[path] else { continue }
            if entry.bytes != data.count {
                issues.append(.init(severity: .error, code: "size-mismatch", path: path,
                                    detail: "expected \(entry.bytes) bytes, got \(data.count)"))
            }
            if let expectedDigest = normalizedDigest(entry.sha256),
               sha256Hex(data) != expectedDigest {
                issues.append(.init(severity: .error, code: "hash-mismatch", path: path,
                                    detail: "file SHA-256 does not match manifest"))
            }
        }

        if let snapshot = PromotionReportArchiveCore.decode(reportJSONData),
           PromotionReportArchiveCore.verify(snapshot) {
            let markdownBytes = Data(snapshot.markdown.utf8)
            let markdownDigest = sha256Hex(markdownData)
            if let idOut = snapshotIDOut, snapshot.id != idOut {
                issues.append(.init(severity: .error, code: "snapshot-mismatch",
                                    path: "manifest.json",
                                    detail: "snapshot id does not match manifest"))
            }
            if let digest = manifestDigest, snapshot.contentSHA256 != digest {
                issues.append(.init(severity: .error, code: "snapshot-mismatch",
                                    path: "manifest.json",
                                    detail: "snapshot content SHA-256 does not match manifest"))
            }
            if snapshot.periodDays != manifest.periodDays {
                issues.append(.init(severity: .error, code: "snapshot-mismatch",
                                    path: "manifest.json",
                                    detail: "snapshot periodDays does not match manifest"))
            }
            if markdownData != markdownBytes
                || snapshot.markdownSHA256 != markdownDigest
                || snapshot.markdownSHA256 != PromotionReportArchiveCore.sha256Hex(markdownBytes) {
                issues.append(.init(severity: .error, code: "report-md-mismatch",
                                    path: "report.md",
                                    detail: "report.md is not the snapshot Markdown"))
            }
        } else {
            issues.append(.init(severity: .error, code: "snapshot-invalid",
                                path: "report.json",
                                detail: "report.json snapshot failed verification"))
        }

        for extra in extraPaths.sorted() {
            issues.append(.init(severity: .warning, code: "unexpected-file",
                                path: extra, detail: "extra file is not part of the report pack"))
        }
        return makeReport(issues: issues, checkedFiles: checkedFiles,
                          schema: schemaOut, snapshotID: snapshotIDOut)
    }

    static func validateRelativePath(_ raw: String) -> Bool {
        guard !raw.isEmpty, !raw.hasPrefix("/"), !raw.contains("\\"),
              !raw.contains("\0") else { return false }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
