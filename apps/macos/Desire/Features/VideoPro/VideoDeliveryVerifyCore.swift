import Foundation

/// 渠道交付包完整性校验核心（v0.9.37 V-09，Foundation-only 进 harness）。
///
/// 只读校验 manifest 状态/路径安全/文件存在/字节/哈希；不修复、不重写任何文件。
nonisolated enum VideoDeliveryVerifyCore {
    static let supportedSchema = "video-channel-export/1"

    struct FileFact: Equatable, Sendable {
        var exists: Bool
        var bytes: Int64
        var isSymlink: Bool
        var sha256: String?

        init(exists: Bool = false, bytes: Int64 = 0, isSymlink: Bool = false,
             sha256: String? = nil) {
            self.exists = exists
            self.bytes = bytes
            self.isSymlink = isSymlink
            self.sha256 = sha256
        }
    }

    struct Issue: Equatable, Codable, Sendable {
        var code: String
        var severity: String      // error | warning | info
        var path: String?
        var message: String

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["code": code, "severity": severity, "message": message]
            if let path { out["path"] = path }
            return out
        }
    }

    struct Report: Equatable, Sendable {
        var ok: Bool
        var schema: String?
        var deep: Bool
        var checkedFiles: Int
        var missingCount: Int
        var sizeMismatchCount: Int
        var hashMismatchCount: Int
        var unsafePathCount: Int
        var statusIssueCount: Int
        var issues: [Issue]
        var summary: String

        var errorCount: Int { issues.filter { $0.severity == "error" }.count }
        var warningCount: Int { issues.filter { $0.severity == "warning" }.count }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "deep": deep,
                "checkedFiles": checkedFiles,
                "missingCount": missingCount,
                "sizeMismatchCount": sizeMismatchCount,
                "hashMismatchCount": hashMismatchCount,
                "unsafePathCount": unsafePathCount,
                "statusIssueCount": statusIssueCount,
                "errorCount": errorCount,
                "warningCount": warningCount,
                "issues": issues.map(\.bridgeJSON),
                "summary": summary,
            ]
            if let schema { out["schema"] = schema }
            return out
        }
    }

    static func safeRelativePath(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.count <= 500 else { return false }
        if raw.hasPrefix("/") || raw.contains("\\") || raw.contains("\0") { return false }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty else { return false }
        for part in parts {
            guard !part.isEmpty, part != ".", part != ".." else { return false }
            if part.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
                return false
            }
        }
        return true
    }

    private static func isHexDigest(_ raw: String) -> Bool {
        raw.count == 64 && raw.allSatisfy { $0.isHexDigit }
    }

    static func verify(manifest: VideoChannelExportCore.Manifest,
                       files: [String: FileFact], deep: Bool) -> Report {
        var issues: [Issue] = []
        var checkedPaths = Set<String>()
        var missing = 0
        var sizeMismatch = 0
        var hashMismatch = 0
        var unsafeCount = 0
        var statusIssues = 0

        func add(_ code: String, _ severity: String, _ path: String?, _ message: String) {
            issues.append(Issue(code: code, severity: severity, path: path, message: message))
        }
        if manifest.schema != supportedSchema {
            statusIssues += 1
            add("manifest-schema-unsupported", "error", "manifest.json",
                "Unsupported schema: \(manifest.schema)")
        }
        if manifest.status != "done" {
            statusIssues += 1
            add("manifest-not-done", "error", "manifest.json",
                "Export status is \(manifest.status), not done")
        }
        if manifest.records.isEmpty {
            statusIssues += 1
            add("manifest-empty", "error", "manifest.json", "Manifest has no channel records")
        }
        if manifest.projectChangedDuringRun {
            add("project-changed-during-run", "warning", "manifest.json",
                "Project fingerprint changed during export")
        }

        func checkFile(path rawPath: String, expectedBytes: Int?, expectedSHA: String?,
                       kind: String, requireBytes: Bool = true) {
            let path = rawPath
            checkedPaths.insert(path)
            guard safeRelativePath(path) else {
                unsafeCount += 1
                add("unsafe-path", "error", path, "\(kind) path is not a safe relative path")
                return
            }
            let fact = files[path]
            if fact?.isSymlink == true {
                unsafeCount += 1
                add("unsafe-path", "error", path, "\(kind) path traverses a symlink")
                return
            }
            guard let fact, fact.exists else {
                missing += 1
                add("missing-file", "error", path, "\(kind) file is missing")
                return
            }
            let expectedDigest: String
            if let expectedSHA, isHexDigest(expectedSHA) {
                expectedDigest = expectedSHA.lowercased()
            } else {
                expectedDigest = ""
                statusIssues += 1
                add("missing-digest", "error", path, "\(kind) is missing a valid SHA-256 digest")
            }
            if requireBytes {
                if let expectedBytes {
                    guard fact.bytes == Int64(expectedBytes) else {
                        sizeMismatch += 1
                        add("size-mismatch", "error", path,
                            "\(kind) size \(fact.bytes) != manifest \(expectedBytes)")
                        return
                    }
                } else {
                    statusIssues += 1
                    add("missing-digest", "error", path, "\(kind) is missing a byte count")
                }
            }
            if deep, !expectedDigest.isEmpty {
                if fact.sha256?.lowercased() != expectedDigest {
                    hashMismatch += 1
                    add("hash-mismatch", "error", path, "\(kind) SHA-256 differs from manifest")
                }
            }
        }

        for record in manifest.records {
            let slug = record.channelSlug
            if record.status != "done" {
                statusIssues += 1
                add("record-not-done", "error", record.file,
                    "Channel \(slug) status is \(record.status)")
                continue
            }
            checkFile(path: record.file, expectedBytes: record.byteCount,
                      expectedSHA: record.sha256, kind: "channel \(slug)")
            for cover in record.coverFiles {
                checkFile(path: cover.path, expectedBytes: nil,
                          expectedSHA: cover.sha256, kind: "cover \(cover.label)",
                          requireBytes: false)
            }
        }
        if let sidecars = manifest.sidecars {
            for sidecar in sidecars {
                if sidecar.status == "skipped" {
                    continue
                }
                if sidecar.status != "done" {
                    statusIssues += 1
                    add("sidecar-not-done", "error", sidecar.file,
                        "Sidecar \(sidecar.kind) status is \(sidecar.status)")
                    continue
                }
                checkFile(path: sidecar.file, expectedBytes: sidecar.byteCount,
                          expectedSHA: sidecar.sha256, kind: "sidecar \(sidecar.kind)")
            }
        }
        let errors = issues.filter { $0.severity == "error" }.count
        let warnings = issues.filter { $0.severity == "warning" }.count
        let ok = errors == 0
        let summary: String
        if ok && warnings == 0 {
            summary = "ok · \(checkedPaths.count) file(s) verified"
        } else if ok {
            summary = "ok · \(checkedPaths.count) file(s) · \(warnings) warning(s)"
        } else {
            summary = "\(errors) problem(s) · \(missing) missing · \(sizeMismatch) size · \(hashMismatch) hash"
        }
        return Report(ok: ok, schema: manifest.schema, deep: deep,
                      checkedFiles: checkedPaths.count,
                      missingCount: missing, sizeMismatchCount: sizeMismatch,
                      hashMismatchCount: hashMismatch, unsafePathCount: unsafeCount,
                      statusIssueCount: statusIssues, issues: issues, summary: summary)
    }
}
