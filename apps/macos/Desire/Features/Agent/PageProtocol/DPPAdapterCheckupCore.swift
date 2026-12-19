import CryptoKit
import Foundation

/// DPP 适配器审核包纯逻辑（v0.9.42 F-13，Foundation-only）。
///
/// 包内只含适配器公开定义、校验摘要、脱敏选择器健康快照与回归 diff；
/// 不包含页面文本/输入值/rect/URL query/原始错误文本；校验只读不安装。
nonisolated enum DPPAdapterCheckupCore {
    static let schema = "dpp-adapter-checkup/1"
    static let packSchema = "dpp-adapter-checkup-pack/1"
    static let maxAdapterBytes = 1024 * 1024
    static let maxCheckupBytes = 2 * 1024 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxManifestBytes = 64 * 1024
    static let maxHealthEntries = 10
    static let maxIssues = 50

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case adapterNotFound = "adapter-not-found"
        case snapshotNotFound = "snapshot-not-found"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
        case checkupTooLarge = "checkup-too-large"
        case invalidManifest = "invalid-manifest"
        case unsupportedSchema = "unsupported-schema"
        case missingFile = "missing-file"
        case bytesMismatch = "bytes-mismatch"
        case shaMismatch = "sha-mismatch"
        case countMismatch = "count-mismatch"
        case forbiddenField = "forbidden-field"
        case invalidJSON = "invalid-json"
    }

    struct ValidationInfo: Codable, Equatable, Sendable {
        var valid: Bool
        var errors: Int
        var warnings: Int
        var diagnostics: [DPPStudioValidationCore.Diagnostic]
    }

    struct Summary: Codable, Equatable, Sendable {
        var targetCount: Int
        var healthCount: Int
        var states: DPPSelectorHealthCore.Counts
        var regressions: Int
        var recovered: Int
        var newMissing: Int
        var newInvalid: Int
        var newAmbiguous: Int
        var hasDiff: Bool
    }

    struct Checkup: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var adapter: DPPAdapter
        var validation: ValidationInfo
        var health: [DPPSelectorHealthCore.Snapshot]
        var diff: DPPSelectorHealthDiffCore.Report?
        var summary: Summary
    }

    struct FileDigest: Codable, Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    struct PackManifest: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var adapterName: String
        var healthCount: Int
        var hasDiff: Bool
        var files: [FileDigest]
    }

    struct VerifyIssue: Codable, Equatable, Sendable {
        var severity: String
        var code: String
        var path: String
        var detail: String
    }

    struct VerifyReport: Equatable, Sendable {
        var ok: Bool
        var adapterName: String?
        var generatedAt: Date?
        var healthCount: Int?
        var hasDiff: Bool?
        var warnings: Int
        var issues: [VerifyIssue]

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "warnings": warnings,
                "issues": issues.map {
                    ["severity": $0.severity, "code": $0.code,
                     "path": $0.path, "detail": $0.detail]
                },
            ]
            if let adapterName { out["adapterName"] = adapterName }
            if let generatedAt { out["generatedAt"] = generatedAt.timeIntervalSince1970 }
            if let healthCount { out["healthCount"] = healthCount }
            if let hasDiff { out["hasDiff"] = hasDiff }
            return out
        }
    }

    private static let forbiddenKeys: Set<String> = [
        "cookie", "cookies", "authorization", "apikey", "api_key",
        "password", "secret", "set-cookie", "rect", "pagetext",
        "inputvalue", "pagehtml", "html",
    ]

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func sanitizedURLString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = comps.host?.lowercased(), !host.isEmpty else { return nil }
        var out = "\(scheme)://\(host)"
        if let port = comps.port { out += ":\(port)" }
        if !comps.percentEncodedPath.isEmpty { out += comps.percentEncodedPath }
        return String(out.prefix(512))
    }

    static func sanitizedAdapter(_ adapter: DPPAdapter) -> DPPAdapter {
        var out = adapter
        out.sourceURL = sanitizedURLString(out.sourceURL)
        out.loginURL = sanitizedURLString(out.loginURL)
        return out
    }

    static func healthForExport(_ entries: [DPPSelectorHealthCore.Snapshot]) -> [DPPSelectorHealthCore.Snapshot] {
        let sorted = entries.sorted { a, b in
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id.uuidString < b.id.uuidString
        }
        return Array(sorted.prefix(maxHealthEntries))
    }

    static func validationInfo(_ report: DPPStudioValidationCore.Report) -> ValidationInfo {
        ValidationInfo(valid: report.valid, errors: report.errorsCount,
                       warnings: report.warningsCount, diagnostics: report.diagnostics)
    }

    static func makeCheckup(adapter: DPPAdapter, validation: DPPStudioValidationCore.Report,
                            health: [DPPSelectorHealthCore.Snapshot],
                            diff: DPPSelectorHealthDiffCore.Report?,
                            now: Date = Date()) -> Checkup {
        let safeAdapter = sanitizedAdapter(adapter)
        let kept = healthForExport(health)
        let latest = kept.first
        let summary = Summary(
            targetCount: latest?.targets.count ?? 0,
            healthCount: kept.count,
            states: latest?.counts ?? .init(),
            regressions: diff?.summary.regressed ?? 0,
            recovered: diff?.summary.recovered ?? 0,
            newMissing: diff?.summary.newMissing ?? 0,
            newInvalid: diff?.summary.newInvalid ?? 0,
            newAmbiguous: diff?.summary.newAmbiguous ?? 0,
            hasDiff: diff != nil)
        return Checkup(
            schema: schema, generatedAt: now, adapter: safeAdapter,
            validation: validationInfo(validation), health: kept,
            diff: diff, summary: summary)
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

    static func adapterJSON(_ adapter: DPPAdapter) -> Data? {
        try? encoder().encode(adapter)
    }

    static func checkupJSON(_ checkup: Checkup) -> Data? {
        try? encoder().encode(checkup)
    }

    static func manifestJSON(_ manifest: PackManifest) -> Data? {
        try? encoder().encode(manifest)
    }

    static func markdownEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }

    static func markdown(_ checkup: Checkup) -> Data? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines: [String] = []
        lines.append("# DPP Adapter Checkup")
        lines.append("")
        lines.append("- Adapter: `\(markdownEscape(checkup.adapter.name))`")
        lines.append("- Schema: `\(checkup.schema)`")
        lines.append("- Generated: \(iso.string(from: checkup.generatedAt))")
        lines.append("- Hosts: \(checkup.adapter.hosts.map(markdownEscape).joined(separator: ", "))")
        lines.append("- Path prefixes: \(checkup.adapter.pathPrefixes.isEmpty ? "all" : checkup.adapter.pathPrefixes.map(markdownEscape).joined(separator: ", "))")
        lines.append("- Validation: \(checkup.validation.valid ? "valid" : "invalid") · errors \(checkup.validation.errors) · warnings \(checkup.validation.warnings)")
        let s = checkup.summary
        lines.append("- Health snapshots: \(s.healthCount) · targets \(s.targetCount) · visible \(s.states.visible) · hidden \(s.states.hidden) · ambiguous \(s.states.ambiguous) · missing \(s.states.missing) · invalid \(s.states.invalid)")
        if let diff = checkup.diff {
            lines.append("- Regression baseline: `\(diff.baselineID.uuidString)` → current `\(diff.currentID.uuidString)` · fingerprintChanged \(diff.fingerprintChanged)")
            lines.append("- Diff: regressed \(diff.summary.regressed) · improved \(diff.summary.improved) · appeared \(diff.summary.appeared) · disappeared \(diff.summary.disappeared) · newMissing \(diff.summary.newMissing) · newInvalid \(diff.summary.newInvalid)")
            lines.append("")
            lines.append("| Direction | Severity | Path | Selector | From | To |")
            lines.append("|---|---|---|---|---|---|")
            for change in diff.changes.prefix(60) {
                let row = [
                    change.direction, change.severity, change.path,
                    change.selector, change.fromState ?? "—", change.toState ?? "—",
                ].map(markdownEscape).joined(separator: " | ")
                lines.append("| \(row) |")
            }
        } else {
            lines.append("- Diff: no comparable baseline snapshot")
        }
        if !checkup.validation.diagnostics.isEmpty {
            lines.append("")
            lines.append("## Validation diagnostics")
            for d in checkup.validation.diagnostics.prefix(40) {
                lines.append("- \(d.severity.rawValue.uppercased()) `\(d.code)` \(d.path): \(markdownEscape(d.message))")
            }
        }
        lines.append("")
        return (lines.joined(separator: "\n") + "\n").data(using: .utf8)
    }

    static func makeManifest(adapterData: Data, checkupData: Data, markdownData: Data,
                             checkup: Checkup, now: Date) -> PackManifest? {
        guard adapterData.count <= maxAdapterBytes,
              checkupData.count <= maxCheckupBytes,
              markdownData.count <= maxMarkdownBytes else { return nil }
        let manifest = PackManifest(
            schema: packSchema, generatedAt: now,
            adapterName: checkup.adapter.name,
            healthCount: checkup.health.count,
            hasDiff: checkup.diff != nil,
            files: [
                FileDigest(path: "adapter.json", bytes: adapterData.count,
                           sha256: sha256Hex(adapterData)),
                FileDigest(path: "checkup.json", bytes: checkupData.count,
                           sha256: sha256Hex(checkupData)),
                FileDigest(path: "checkup.md", bytes: markdownData.count,
                           sha256: sha256Hex(markdownData)),
            ])
        guard let encoded = manifestJSON(manifest), encoded.count <= maxManifestBytes else {
            return nil
        }
        return manifest
    }

    private static func scanForbidden(_ value: Any, path: String, into issues: inout [VerifyIssue]) {
        guard issues.count < maxIssues else { return }
        if let dict = value as? [String: Any] {
            for (key, child) in dict {
                let lower = key.lowercased()
                if forbiddenKeys.contains(lower) {
                    issues.append(VerifyIssue(
                        severity: "error", code: Failure.forbiddenField.rawValue,
                        path: path.isEmpty ? key : "\(path).\(key)",
                        detail: "Forbidden sensitive field present"))
                }
                scanForbidden(child, path: path.isEmpty ? key : "\(path).\(key)", into: &issues)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                scanForbidden(child, path: "\(path)[\(index)]", into: &issues)
            }
        }
    }

    static func verify(manifestData: Data, adapterData: Data?, checkupData: Data?,
                       markdownData: Data?, extraFiles: [String] = []) -> VerifyReport {
        var issues: [VerifyIssue] = []
        func add(_ error: Failure, _ path: String, _ detail: String) {
            guard issues.count < maxIssues else { return }
            issues.append(VerifyIssue(severity: "error", code: error.rawValue,
                                      path: path, detail: detail))
        }
        guard manifestData.count <= maxManifestBytes,
              let manifest = try? decoder().decode(PackManifest.self, from: manifestData) else {
            add(.invalidManifest, "manifest.json", "Manifest is missing or not decodable")
            return VerifyReport(ok: false, adapterName: nil, generatedAt: nil,
                                healthCount: nil, hasDiff: nil, warnings: 0, issues: issues)
        }
        if manifest.schema != packSchema {
            add(.unsupportedSchema, "manifest.json", "Unsupported manifest schema")
        }
        let dataByPath: [String: Data] = {
            var out: [String: Data] = [:]
            if let adapterData { out["adapter.json"] = adapterData }
            if let checkupData { out["checkup.json"] = checkupData }
            if let markdownData { out["checkup.md"] = markdownData }
            return out
        }()
        for file in manifest.files {
            guard let data = dataByPath[file.path] else {
                add(.missingFile, file.path, "Required checkup file is missing")
                continue
            }
            if data.count != file.bytes {
                add(.bytesMismatch, file.path, "Byte count differs from manifest")
            }
            if sha256Hex(data) != file.sha256 {
                add(.shaMismatch, file.path, "SHA-256 differs from manifest")
            }
        }
        let expectedPaths: Set<String> = ["adapter.json", "checkup.json", "checkup.md"]
        for path in expectedPaths.sorted() where dataByPath[path] == nil {
            add(.missingFile, path, "Required checkup file is missing")
        }
        var warningCount = 0
        for extra in extraFiles.sorted() where issues.count < maxIssues {
            warningCount += 1
            issues.append(VerifyIssue(severity: "warning", code: "extra-files",
                                      path: extra, detail: "Extra file is not listed in manifest"))
        }
        var reportAdapterName: String? = manifest.adapterName
        var reportGeneratedAt: Date? = manifest.generatedAt
        var reportHealthCount: Int? = manifest.healthCount
        var reportHasDiff: Bool? = manifest.hasDiff
        if let adapterData {
            if let object = try? JSONSerialization.jsonObject(with: adapterData) {
                scanForbidden(object, path: "adapter.json", into: &issues)
            }
            if let adapter = try? decoder().decode(DPPAdapter.self, from: adapterData) {
                if adapter.name != manifest.adapterName {
                    add(.countMismatch, "adapter.json", "Adapter name differs from manifest")
                }
            } else {
                add(.invalidJSON, "adapter.json", "Adapter JSON is not decodable")
            }
        }
        if let checkupData {
            if let object = try? JSONSerialization.jsonObject(with: checkupData) {
                scanForbidden(object, path: "checkup.json", into: &issues)
            }
            if let checkup = try? decoder().decode(Checkup.self, from: checkupData) {
                reportAdapterName = checkup.adapter.name
                reportGeneratedAt = checkup.generatedAt
                reportHealthCount = checkup.health.count
                reportHasDiff = checkup.diff != nil
                if checkup.schema != schema {
                    add(.unsupportedSchema, "checkup.json", "Unsupported checkup schema")
                }
                if checkup.adapter.name != manifest.adapterName {
                    add(.countMismatch, "checkup.json", "Checkup adapter name differs from manifest")
                }
                if checkup.health.count != manifest.healthCount {
                    add(.countMismatch, "checkup.json", "Health count differs from manifest")
                }
                if (checkup.diff != nil) != manifest.hasDiff {
                    add(.countMismatch, "checkup.json", "Diff presence differs from manifest")
                }
                let latest = checkup.health.first
                let expectedStates = latest?.counts ?? .init()
                let expectedTargets = latest?.targets.count ?? 0
                if checkup.summary.healthCount != checkup.health.count
                    || checkup.summary.states != expectedStates
                    || checkup.summary.targetCount != expectedTargets
                    || checkup.summary.hasDiff != (checkup.diff != nil) {
                    add(.countMismatch, "checkup.json", "Summary differs from health snapshots")
                }
                if let diff = checkup.diff {
                    if !checkup.health.contains(where: { $0.id == diff.baselineID })
                        || !checkup.health.contains(where: { $0.id == diff.currentID }) {
                        add(.countMismatch, "checkup.json", "Diff snapshot ids are not present in health")
                    }
                    if checkup.summary.regressions != diff.summary.regressed
                        || checkup.summary.recovered != diff.summary.recovered {
                        add(.countMismatch, "checkup.json", "Diff summary differs")
                    }
                }
            } else {
                add(.invalidJSON, "checkup.json", "Checkup JSON is not decodable")
            }
        }
        let ok = !issues.contains { $0.severity == "error" }
        return VerifyReport(
            ok: ok, adapterName: reportAdapterName, generatedAt: reportGeneratedAt,
            healthCount: reportHealthCount, hasDiff: reportHasDiff,
            warnings: warningCount, issues: issues)
    }
}
