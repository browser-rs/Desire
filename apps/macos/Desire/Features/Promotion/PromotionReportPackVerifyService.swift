import Foundation
import os

/// 运营周报交付包独立只读核验服务（v0.9.38 P-10）。
///
/// 绝不写文件、不修复、不改 mtime；只读取固定三文件并调用 Core 聚合问题。
@MainActor
enum PromotionReportPackVerifyService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "promotion-report-pack")

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    static func payload(for report: PromotionReportPackVerifyCore.Report) -> [String: Any] {
        var out = report.bridgeJSON
        if let first = report.issues.first(where: { $0.severity == .error }) {
            out["code"] = first.code
            out["error"] = "Error: \(first.code)"
        }
        return out
    }

    static func verifyReport(directory rawDirectory: String) -> PromotionReportPackVerifyCore.Report {
        let trimmed = (rawDirectory as NSString).expandingTildeInPath
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PromotionReportPackVerifyCore.makeReport(issues: [
                .init(severity: .error, code: "invalid-input", path: "",
                      detail: "directory is required"),
            ])
        }
        let directory = URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir) else {
            return PromotionReportPackVerifyCore.makeReport(issues: [
                .init(severity: .error, code: "not-found", path: directory.path,
                      detail: "directory does not exist"),
            ])
        }
        guard isDir.boolValue else {
            return PromotionReportPackVerifyCore.makeReport(issues: [
                .init(severity: .error, code: "not-directory", path: directory.path,
                      detail: "path is not a directory"),
            ])
        }

        let limits: [String: Int] = [
            "manifest.json": PromotionReportPackVerifyCore.maxManifestBytes,
            "report.md": PromotionReportPackVerifyCore.maxMarkdownBytes,
            "report.json": PromotionReportPackVerifyCore.maxReportJSONBytes,
        ]
        let fixedNames = ["manifest.json", "report.md", "report.json"]
        var issues: [PromotionReportPackVerifyCore.Issue] = []
        var data: [String: Data] = [:]
        var readable = 0
        for name in fixedNames {
            let url = directory.appendingPathComponent(name)
            if isSymlink(url) {
                issues.append(.init(severity: .error, code: "unsafe-path", path: name,
                                    detail: "symbolic links are not allowed in a report pack"))
                continue
            }
            var isFile: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isFile) else {
                if name == "manifest.json" {
                    issues.append(.init(severity: .error, code: "manifest-not-found", path: name,
                                        detail: "manifest.json is missing"))
                } else {
                    issues.append(.init(severity: .error, code: "missing-file", path: name,
                                        detail: "required report pack file is missing"))
                }
                continue
            }
            guard !isFile.boolValue else {
                issues.append(.init(severity: .error, code: "unsafe-path", path: name,
                                    detail: "expected a regular file"))
                continue
            }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
            if let limit = limits[name], size > limit {
                issues.append(.init(severity: .error, code: "file-too-large", path: name,
                                    detail: "file exceeds \(limit) bytes"))
                continue
            }
            do {
                let bytes = try Data(contentsOf: url)
                data[name] = bytes
                if name != "manifest.json" { readable += 1 }
            } catch {
                issues.append(.init(severity: .error, code: "read-failed", path: name,
                                    detail: error.localizedDescription))
            }
        }

        var extraPaths: [String] = []
        if let names = try? fm.contentsOfDirectory(atPath: directory.path) {
            let known: Set<String> = ["manifest.json", "report.md", "report.json", ".DS_Store"]
            extraPaths = names.filter { !known.contains($0) }.sorted()
        }
        for extra in extraPaths {
            issues.append(.init(severity: .warning, code: "unexpected-file", path: extra,
                                detail: "extra file is not part of the report pack"))
        }

        if !issues.contains(where: { $0.severity == .error }),
           let manifest = data["manifest.json"],
           let markdown = data["report.md"],
           let reportJSON = data["report.json"] {
            let report = PromotionReportPackVerifyCore.verify(
                manifestData: manifest, markdownData: markdown,
                reportJSONData: reportJSON, extraPaths: extraPaths,
                checkedFiles: readable)
            if !report.ok {
                log.info("report pack verification failed: \(report.errorCount) error(s)")
            }
            return report
        }

        let manifestObject: [String: Any]? = data["manifest.json"].flatMap {
            (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
        }
        let schemaName = manifestObject?["schema"] as? String
        let manifestSnapshotID = (manifestObject?["snapshotID"] as? String)
            .flatMap { UUID(uuidString: $0) }
        return PromotionReportPackVerifyCore.makeReport(
            issues: issues, checkedFiles: readable,
            schema: schemaName, snapshotID: manifestSnapshotID)
    }
}
