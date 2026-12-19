import Foundation

/// 技能使用效果报告预览、本地导出与只读核验服务（v0.9.44 A-15）。
///
/// 只读取 `SkillStore.shared.skills` 的名字与 `SkillStore.shared.usage` 的只读快照：
/// 不调用 `recordUsage` / `recordOutcome` / `backfill*`，不写 usage、技能或配置，
/// 不联网、不调用模型。导出在目标父目录内临时目录写入 + 逐文件回读校验后原子改名；
/// 不覆盖已有目录，失败清理临时目录。校验只读目录、不跟随符号链接、不写任何文件。
@MainActor
enum SkillEffectReportService {
    struct Preview: Equatable, Sendable {
        var report: SkillEffectReportCore.Report
        var reportData: Data
        var markdownData: Data

        var bridgeJSON: [String: Any] { report.bridgeJSON }
    }

    struct ExportReceipt: Equatable, Sendable {
        var folderPath: String
        var manifestPath: String
        var reportPath: String
        var markdownPath: String
        var entryCount: Int
        var summary: SkillEffectReportCore.Summary
        var files: [SkillEffectReportCore.FileDigest]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "schema": SkillEffectReportCore.schema,
                "folderPath": folderPath,
                "manifestPath": manifestPath,
                "reportPath": reportPath,
                "markdownPath": markdownPath,
                "entryCount": entryCount,
                "summary": summary.bridgeJSON,
                "files": files.map {
                    ["path": $0.path, "bytes": $0.bytes, "sha256": $0.sha256]
                },
            ]
        }
    }

    private static func failure(_ error: SkillEffectReportCore.Failure) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    // MARK: - Preview (read-only)

    static func makePreview(skillNames: [String],
                            usage: [String: SkillUsageRecord],
                            now: Date = Date())
        -> Result<Preview, SkillEffectReportCore.Failure> {
        switch SkillEffectReportCore.makeReport(skillNames: skillNames, usage: usage, now: now) {
        case .failure(let error):
            return .failure(error)
        case .success(let report):
            guard let reportData = SkillEffectReportCore.reportJSON(report),
                  let markdownData = SkillEffectReportCore.markdown(report) else {
                return .failure(.verifyFailed)
            }
            return .success(Preview(report: report, reportData: reportData,
                                    markdownData: markdownData))
        }
    }

    static func preview(skillNames: [String],
                        usage: [String: SkillUsageRecord],
                        now: Date = Date()) -> [String: Any] {
        switch makePreview(skillNames: skillNames, usage: usage, now: now) {
        case .failure(let error):
            return failure(error)
        case .success(let preview):
            return preview.bridgeJSON
        }
    }

    static func preview(now: Date = Date()) -> [String: Any] {
        preview(skillNames: SkillStore.shared.skills.map(\.name),
                usage: SkillStore.shared.usage, now: now)
    }

    // MARK: - Export (atomic temp dir + readback + verify, never overwrites)

    /// `overwrite` is accepted for API/bridge compatibility, but packs are never
    /// overwritten: an existing target directory always yields `output-exists`.
    static func export(skillNames: [String],
                       usage: [String: SkillUsageRecord],
                       directory rawDirectory: String,
                       overwrite: Bool = false,
                       now: Date = Date())
        -> Result<ExportReceipt, SkillEffectReportCore.Failure> {
        _ = overwrite
        let raw = (rawDirectory as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("\0"), raw.hasPrefix("/") else {
            return .failure(.invalidInput)
        }
        let components = raw.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.contains(where: { $0 == ".." }) else {
            return .failure(.invalidInput)
        }
        let directory = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true
        else {
            return .failure(.invalidInput)
        }

        let report: SkillEffectReportCore.Report
        switch SkillEffectReportCore.makeReport(skillNames: skillNames, usage: usage, now: now) {
        case .failure(let error):
            return .failure(error)
        case .success(let value):
            report = value
        }
        guard let reportData = SkillEffectReportCore.reportJSON(report),
              let markdownData = SkillEffectReportCore.markdown(report),
              let manifest = SkillEffectReportCore.makeManifest(
                  reportData: reportData, markdownData: markdownData,
                  report: report, now: now),
              let manifestData = SkillEffectReportCore.manifestJSON(manifest) else {
            return .failure(.verifyFailed)
        }

        let folderName = SkillEffectReportCore.folderName(now: now)
        let finalURL = directory.appendingPathComponent(folderName, isDirectory: true)
        if fileManager.fileExists(atPath: finalURL.path)
            || (try? fileManager.destinationOfSymbolicLink(atPath: finalURL.path)) != nil {
            return .failure(.outputExists)
        }
        let tempURL = directory.appendingPathComponent(
            ".\(folderName).tmp-\(UUID().uuidString)", isDirectory: true)

        do {
            try fileManager.createDirectory(at: tempURL, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
            let reportURL = tempURL.appendingPathComponent("report.json")
            let markdownURL = tempURL.appendingPathComponent("report.md")
            let manifestURL = tempURL.appendingPathComponent("manifest.json")
            try reportData.write(to: reportURL, options: .atomic)
            try markdownData.write(to: markdownURL, options: .atomic)
            try manifestData.write(to: manifestURL, options: .atomic)

            let readReport = try Data(contentsOf: reportURL)
            let readMarkdown = try Data(contentsOf: markdownURL)
            let readManifest = try Data(contentsOf: manifestURL)
            guard readReport == reportData, readMarkdown == markdownData,
                  readManifest == manifestData else {
                throw SkillEffectReportCore.Failure.verifyFailed
            }
            let verification = SkillEffectReportCore.verify(
                manifestData: readManifest, reportData: readReport,
                markdownData: readMarkdown, extraFiles: [])
            guard verification.ok, verification.entryCount == report.entries.count,
                  verification.warnings == 0 else {
                throw SkillEffectReportCore.Failure.verifyFailed
            }
            if fileManager.fileExists(atPath: finalURL.path)
                || (try? fileManager.destinationOfSymbolicLink(atPath: finalURL.path)) != nil {
                throw SkillEffectReportCore.Failure.outputExists
            }
            try fileManager.moveItem(at: tempURL, to: finalURL)
            let files = [
                SkillEffectReportCore.FileDigest(
                    path: "report.json", bytes: reportData.count,
                    sha256: SkillEffectReportCore.sha256Hex(reportData)),
                SkillEffectReportCore.FileDigest(
                    path: "report.md", bytes: markdownData.count,
                    sha256: SkillEffectReportCore.sha256Hex(markdownData)),
                SkillEffectReportCore.FileDigest(
                    path: "manifest.json", bytes: manifestData.count,
                    sha256: SkillEffectReportCore.sha256Hex(manifestData)),
            ]
            return .success(ExportReceipt(
                folderPath: finalURL.path,
                manifestPath: finalURL.appendingPathComponent("manifest.json").path,
                reportPath: finalURL.appendingPathComponent("report.json").path,
                markdownPath: finalURL.appendingPathComponent("report.md").path,
                entryCount: report.entries.count,
                summary: report.summary,
                files: files))
        } catch let error as SkillEffectReportCore.Failure {
            try? fileManager.removeItem(at: tempURL)
            return .failure(error)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            return .failure(.writeFailed)
        }
    }

    static func export(directory: String,
                       overwrite: Bool = false,
                       now: Date = Date())
        -> Result<ExportReceipt, SkillEffectReportCore.Failure> {
        export(skillNames: SkillStore.shared.skills.map(\.name),
               usage: SkillStore.shared.usage,
               directory: directory, overwrite: overwrite, now: now)
    }

    // MARK: - Verify (read-only)

    static func verifyReport(path rawPath: String) -> SkillEffectReportCore.VerifyReport {
        func invalid(_ detail: String, path: String) -> SkillEffectReportCore.VerifyReport {
            SkillEffectReportCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil,
                issues: [.init(severity: "error",
                               code: SkillEffectReportCore.Failure.invalidInput.rawValue,
                               path: path, detail: detail)])
        }
        func missing(_ detail: String, path: String? = nil) -> SkillEffectReportCore.VerifyReport {
            SkillEffectReportCore.VerifyReport(
                ok: false, entryCount: nil, summary: nil,
                issues: [.init(severity: "error",
                               code: SkillEffectReportCore.Failure.missingFile.rawValue,
                               path: path ?? rawPath, detail: detail)])
        }
        let raw = (rawPath as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("\0") else {
            return invalid("Path is empty or invalid", path: rawPath)
        }
        let directory = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return missing("Report directory is missing")
        }
        if (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return missing("Report directory is a symlink")
        }
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        let expected: Set<String> = ["manifest.json", "report.json", "report.md"]
        let extra = names.filter { !expected.contains($0) }.sorted()

        func readRegular(_ name: String, maxBytes: Int) -> Data? {
            let url = directory.appendingPathComponent(name)
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else {
                return nil
            }
            if let size = values.fileSize, size > maxBytes {
                // 有界读取：至多 maxBytes+1 字节，足以让 Core 的大小/字节/哈希校验失败，
                // 又不会把超大文件整份读入内存。
                guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
                defer { try? handle.close() }
                return try? handle.read(upToCount: maxBytes + 1)
            }
            return try? Data(contentsOf: url)
        }

        guard let manifestData = readRegular(
            "manifest.json", maxBytes: SkillEffectReportCore.maxManifestBytes) else {
            return missing("Manifest is missing", path: "manifest.json")
        }
        let reportData = readRegular(
            "report.json", maxBytes: SkillEffectReportCore.maxReportBytes)
        let markdownData = readRegular(
            "report.md", maxBytes: SkillEffectReportCore.maxMarkdownBytes)
        return SkillEffectReportCore.verify(
            manifestData: manifestData, reportData: reportData,
            markdownData: markdownData, extraFiles: extra)
    }

    static func verify(path rawPath: String) -> [String: Any] {
        verifyReport(path: rawPath).bridgeJSON
    }
}
