import Foundation

/// 批量 EXIF 失败项补跑纯逻辑（v0.9.44 I-15，Foundation-only 进 harness）：
/// v2 manifest 解码/校验、失败源路径守卫、重试计划、v2 manifest 合并与 attempt 摘要；
/// 写文件与执行 `ImageEXIF.writeCopy` 在 ImageBatchEXIFRetryService。
nonisolated enum ImageBatchEXIFRetryCore {
    typealias Manifest = ImageBatchEXIFCore.Manifest
    typealias Job = ImageBatchEXIFCore.Job
    typealias Attempt = ImageBatchEXIFCore.Attempt
    typealias FailureRow = ImageBatchEXIFCore.FailureRow
    typealias FileRow = ImageBatchEXIFCore.FileRow

    static let maxAttempts = 10
    static let maxRetrySources = ImageBatchEXIFCore.maxFiles
    static let maxManifestBytes = 2 * 1024 * 1024
    static let manifestFileName = "manifest.json"
    static let backupFileName = "manifest.json.bak"
    static let tempFileName = "manifest.json.tmp"
    static let sourceMissingCode = "source-missing"
    static let writeFailedCode = "write-failed"

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidManifest = "invalid-manifest"
        case unsupportedVersion = "unsupported-version"
        case noFailures = "no-failures"
        case missingOperationSnapshot = "missing-operation-snapshot"
        case attemptLimit = "attempt-limit"
        case sourceOutsideFolder = "source-outside-folder"
        case pathEscape = "path-escape"
        case outputInvalid = "output-invalid"
        case writeFailed = "write-failed"
        case manifestWriteFailed = "manifest-write-failed"
        case verificationFailed = "verification-failed"

        var message: String {
            switch self {
            case .invalidInput: return "invalid input"
            case .invalidManifest: return "invalid manifest"
            case .unsupportedVersion: return "unsupported manifest version"
            case .noFailures: return "no failed items to retry"
            case .missingOperationSnapshot:
                return "manifest has no saved operation snapshot (provide an explicit job override)"
            case .attemptLimit: return "retry attempt limit reached (\(ImageBatchEXIFRetryCore.maxAttempts))"
            case .sourceOutsideFolder: return "failed source is outside the source folder"
            case .pathEscape: return "failed source path is unsafe"
            case .outputInvalid: return "output folder is invalid"
            case .writeFailed: return "could not write retry output"
            case .manifestWriteFailed: return "manifest write failed"
            case .verificationFailed: return "manifest verification failed"
            }
        }
    }

    struct Inspection: Equatable, Sendable {
        var manifestPath: String
        var output: String
        var failedSources: [String]
        var existingOutputs: [String]
        var attemptNumber: Int
        var warnings: [String]

        init(manifestPath: String, output: String, failedSources: [String],
             existingOutputs: [String], attemptNumber: Int, warnings: [String]) {
            self.manifestPath = manifestPath
            self.output = output
            self.failedSources = failedSources
            self.existingOutputs = existingOutputs
            self.attemptNumber = attemptNumber
            self.warnings = warnings
        }
    }

    struct RetryPlan: Equatable, Sendable {
        var manifestPath: String
        var output: String
        var job: Job
        var failedSources: [String]
        var existingOutputs: [String]
        var attemptNumber: Int
        var warnings: [String]

        init(manifestPath: String, output: String, job: Job,
             failedSources: [String], existingOutputs: [String],
             attemptNumber: Int, warnings: [String]) {
            self.manifestPath = manifestPath
            self.output = output
            self.job = job
            self.failedSources = failedSources
            self.existingOutputs = existingOutputs
            self.attemptNumber = attemptNumber
            self.warnings = warnings
        }
    }

    struct ItemResult: Equatable, Sendable {
        var source: String
        var success: Bool
        var output: String? = nil
        var renamed: Bool? = nil
        var code: String? = nil

        init(source: String, success: Bool, output: String? = nil,
             renamed: Bool? = nil, code: String? = nil) {
            self.source = source
            self.success = success
            self.output = output
            self.renamed = renamed
            self.code = code
        }
    }

    // MARK: - Path helpers

    static func resolvePath(_ raw: String, folder: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let base = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
            .standardizedFileURL
        let expanded = (trimmed as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL.path
        }
        return base.appendingPathComponent(expanded).standardizedFileURL.path
    }

    private static func relativePath(of path: String, base: String) -> String? {
        let basePath = URL(fileURLWithPath: base).standardizedFileURL.path
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        if target == basePath { return "" }
        let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        guard target.hasPrefix(prefix) else { return nil }
        return String(target.dropFirst(prefix.count))
    }

    /// macOS 顶层短路径统一为 `/private` 形式；缺失的叶子文件不会让前缀失去归一。
    private static func normalizedMacOSPath(_ path: String) -> String {
        let std = URL(fileURLWithPath: path).standardizedFileURL.path
        for short in ["var", "tmp", "etc"] {
            if std == "/" + short { return "/private/" + short }
            if std.hasPrefix("/" + short + "/") { return "/private" + std }
        }
        return std
    }

    private static func lexicalRelativePath(of path: String, base: String) -> String? {
        let basePath = base.hasSuffix("/") ? String(base.dropLast()) : base
        if path == basePath { return "" }
        let prefix = basePath + "/"
        guard path.hasPrefix(prefix) else { return nil }
        return String(path.dropFirst(prefix.count))
    }

    /// 相对路径判定：先按字面比较，再按 macOS `/var` ↔ `/private/var`、
    /// `/tmp` ↔ `/private/tmp` 归一，最后尝试解析符号链接（缺失路径也可判）。
    private static func relativePathResolvingSymlinks(_ path: String, base: String) -> String? {
        if let rel = relativePath(of: path, base: base) { return rel }
        // 直接用归一后的纯字符串比较，避免 URL.standardizedFileURL 对存在/缺失
        // 路径的 `/private` 前缀处理不一致再次破坏对齐。
        let normalizedPath = normalizedMacOSPath(path)
        let normalizedBase = normalizedMacOSPath(base)
        if let rel = lexicalRelativePath(of: normalizedPath, base: normalizedBase) {
            return rel
        }
        let resolvedBase = normalizedMacOSPath(
            URL(fileURLWithPath: normalizedBase).resolvingSymlinksInPath().path)
        let resolvedPath = normalizedMacOSPath(
            URL(fileURLWithPath: normalizedPath).resolvingSymlinksInPath().path)
        return lexicalRelativePath(of: resolvedPath, base: resolvedBase)
    }

    private static func isSymlink(_ url: URL, fileManager: FileManager) -> Bool {
        if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func containsSymlinkBelow(base: URL, relative: String,
                                             fileManager: FileManager) -> Bool {
        guard !relative.isEmpty else { return false }
        var cursor = base
        for part in relative.split(separator: "/") {
            cursor.appendPathComponent(String(part))
            if isSymlink(cursor, fileManager: fileManager) { return true }
        }
        return false
    }

    private static func unsafePathComponents(_ raw: String) -> Bool {
        if raw.contains("\\") || raw.contains("\0") { return true }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        let meaningful = raw.hasPrefix("/") ? Array(parts.dropFirst()) : Array(parts)
        return meaningful.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    private static func hasDotComponents(_ raw: String) -> Bool {
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        let meaningful = raw.hasPrefix("/") ? Array(parts.dropFirst()) : Array(parts)
        return meaningful.contains { $0 == "." || $0 == ".." }
    }

    /// 把失败源解析为 folder 内的规范绝对路径；拒绝 `..` / 绝对越界 / 符号链接组件。
    static func canonicalSource(_ raw: String, folder: URL,
                                fileManager: FileManager = .default)
        -> Result<String, Failure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        if trimmed.hasPrefix("~") || unsafePathComponents(trimmed) {
            return .failure(.pathEscape)
        }
        let folderStd = folder.standardizedFileURL
        let expanded = (trimmed as NSString).expandingTildeInPath
        let target = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded).standardizedFileURL
            : folderStd.appendingPathComponent(expanded).standardizedFileURL
        let relative = relativePathResolvingSymlinks(target.path, base: folderStd.path)
        guard let relative, !relative.isEmpty else {
            return .failure(expanded.hasPrefix("/") ? .sourceOutsideFolder : .pathEscape)
        }
        let resolvedFolder = folderStd.resolvingSymlinksInPath()
        if containsSymlinkBelow(base: resolvedFolder, relative: relative,
                                fileManager: fileManager) {
            return .failure(.pathEscape)
        }
        let canonical = folderStd.appendingPathComponent(relative)
            .standardizedFileURL.path
        return .success(canonical)
    }

    // MARK: - Decode / validate

    private struct VersionProbe: Decodable {
        let version: Int?
    }

    static func decodeManifest(_ data: Data) -> Result<Manifest, Failure> {
        guard data.count <= maxManifestBytes else { return .failure(.invalidManifest) }
        guard let probe = try? JSONDecoder().decode(VersionProbe.self, from: data),
              let version = probe.version else {
            return .failure(.invalidManifest)
        }
        guard version == 1 || version == 2 else { return .failure(.unsupportedVersion) }
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            guard manifest.version == 1 || manifest.version == 2 else {
                return .failure(.unsupportedVersion)
            }
            return .success(manifest)
        } catch {
            return .failure(.invalidManifest)
        }
    }

    static func validate(_ manifest: Manifest) -> Failure? {
        guard manifest.version == 1 || manifest.version == 2 else {
            return .unsupportedVersion
        }
        let folderRaw = manifest.folder.trimmingCharacters(in: .whitespacesAndNewlines)
        let outputRaw = manifest.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folderRaw.isEmpty, !outputRaw.isEmpty else { return .invalidManifest }
        guard manifest.processed >= 0, manifest.total >= 0 else { return .invalidManifest }
        guard folderRaw.hasPrefix("/") || folderRaw.hasPrefix("~"),
              !hasDotComponents(folderRaw) else {
            return .invalidManifest
        }
        guard outputRaw.hasPrefix("/") || outputRaw.hasPrefix("~"),
              !hasDotComponents(outputRaw) else {
            return .outputInvalid
        }
        let folderPath = URL(fileURLWithPath: (folderRaw as NSString).expandingTildeInPath)
            .standardizedFileURL.path
        let outputPath = URL(fileURLWithPath: (outputRaw as NSString).expandingTildeInPath)
            .standardizedFileURL.path
        guard folderPath != "/", outputPath != "/" else { return .invalidManifest }
        if outputPath == folderPath { return .outputInvalid }
        if folderPath.hasPrefix(outputPath + "/") { return .outputInvalid }
        if isSymlink(URL(fileURLWithPath: outputPath), fileManager: .default) {
            return .outputInvalid
        }

        if let attempts = manifest.attempts {
            if attempts.count > maxAttempts { return .attemptLimit }
            for attempt in attempts {
                guard attempt.number > 0, attempt.retriedSources >= 0,
                      attempt.succeeded >= 0, attempt.failed >= 0 else {
                    return .invalidManifest
                }
                if let codes = attempt.failureCodes,
                   codes.values.contains(where: { $0 < 0 }) {
                    return .invalidManifest
                }
            }
        }

        for failure in manifest.failures {
            let raw = failure.source.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return .invalidManifest }
            if raw.hasPrefix("~") || unsafePathComponents(raw) {
                return .pathEscape
            }
            let resolved = resolvePath(raw, folder: folderPath)
            guard let relative = relativePathResolvingSymlinks(resolved, base: folderPath),
                  !relative.isEmpty else {
                return .sourceOutsideFolder
            }
        }

        for file in manifest.files {
            let sourceRaw = file.source.trimmingCharacters(in: .whitespacesAndNewlines)
            let outputRow = file.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sourceRaw.isEmpty, !outputRow.isEmpty else { return .invalidManifest }
            if unsafePathComponents(sourceRaw) || unsafePathComponents(outputRow) {
                return .pathEscape
            }
            let sourceResolved = resolvePath(sourceRaw, folder: folderPath)
            guard let sourceRel = relativePathResolvingSymlinks(
                sourceResolved, base: folderPath), !sourceRel.isEmpty else {
                return .sourceOutsideFolder
            }
            let outputResolved = resolvePath(outputRow, folder: outputPath)
            guard let outputRel = relativePathResolvingSymlinks(
                outputResolved, base: outputPath), !outputRel.isEmpty else {
                return .pathEscape
            }
        }
        return nil
    }

    // MARK: - Inspect / plan

    static func inspect(manifest: Manifest, manifestPath: URL,
                        fileManager: FileManager = .default)
        -> Result<Inspection, Failure> {
        if let error = validate(manifest) { return .failure(error) }
        if manifest.failures.isEmpty { return .failure(.noFailures) }
        let attemptCount = manifest.attempts?.count ?? 0
        guard attemptCount < maxAttempts else { return .failure(.attemptLimit) }

        let folderRaw = manifest.folder.trimmingCharacters(in: .whitespacesAndNewlines)
        let outputRaw = manifest.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = URL(fileURLWithPath: (folderRaw as NSString).expandingTildeInPath)
            .standardizedFileURL
        let output = URL(fileURLWithPath: (outputRaw as NSString).expandingTildeInPath)
            .standardizedFileURL
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDir),
              isDir.boolValue, !isSymlink(folder, fileManager: fileManager) else {
            return .failure(.invalidManifest)
        }
        if isSymlink(output, fileManager: fileManager) { return .failure(.outputInvalid) }
        if output.path == folder.path { return .failure(.outputInvalid) }
        if folder.path.hasPrefix(output.path + "/") { return .failure(.outputInvalid) }
        if fileManager.fileExists(atPath: output.path, isDirectory: &isDir) {
            guard isDir.boolValue else { return .failure(.outputInvalid) }
        } else {
            let parent = output.deletingLastPathComponent()
            if fileManager.fileExists(atPath: parent.path, isDirectory: &isDir),
               !isDir.boolValue {
                return .failure(.outputInvalid)
            }
        }
        if let rel = relativePath(of: output.path, base: folder.path),
           containsSymlinkBelow(base: folder.resolvingSymlinksInPath(),
                                relative: rel, fileManager: fileManager) {
            return .failure(.outputInvalid)
        }

        var existingOutputs: [String] = []
        for file in manifest.files {
            let resolved = resolvePath(file.output, folder: output.path)
            guard let rel = relativePath(of: resolved, base: output.path), !rel.isEmpty else {
                return .failure(.pathEscape)
            }
            existingOutputs.append(resolved)
        }

        var failedSources: [String] = []
        var seen = Set<String>()
        var warnings: [String] = []
        for failure in manifest.failures {
            let canonical: String
            switch canonicalSource(failure.source, folder: folder,
                                   fileManager: fileManager) {
            case .failure(let error): return .failure(error)
            case .success(let path): canonical = path
            }
            guard seen.insert(canonical).inserted else { continue }
            if failedSources.count >= maxRetrySources {
                warnings.append("retry-limit:\(manifest.failures.count)")
                break
            }
            failedSources.append(canonical)
            let values = try? URL(fileURLWithPath: canonical).resourceValues(
                forKeys: [.isRegularFileKey])
            if values?.isRegularFile != true {
                warnings.append("source-missing:\(canonical)")
            }
        }
        return .success(Inspection(
            manifestPath: manifestPath.standardizedFileURL.path,
            output: output.path,
            failedSources: failedSources,
            existingOutputs: existingOutputs,
            attemptNumber: attemptCount + 1,
            warnings: warnings))
    }

    static func plan(manifest: Manifest, jobOverride: Job? = nil)
        -> Result<RetryPlan, Failure> {
        let output = URL(fileURLWithPath: (manifest.output as NSString).expandingTildeInPath,
                         isDirectory: true)
        let manifestURL = output.appendingPathComponent(manifestFileName)
        return plan(manifest: manifest, manifestPath: manifestURL,
                    jobOverride: jobOverride)
    }

    static func plan(manifest: Manifest, manifestPath: URL,
                     jobOverride: Job? = nil,
                     fileManager: FileManager = .default)
        -> Result<RetryPlan, Failure> {
        let inspection: Inspection
        switch inspect(manifest: manifest, manifestPath: manifestPath,
                       fileManager: fileManager) {
        case .failure(let error): return .failure(error)
        case .success(let value): inspection = value
        }
        let folder = URL(fileURLWithPath: (manifest.folder.trimmingCharacters(
            in: .whitespacesAndNewlines) as NSString).expandingTildeInPath)
            .standardizedFileURL
        let output = URL(fileURLWithPath: (manifest.output.trimmingCharacters(
            in: .whitespacesAndNewlines) as NSString).expandingTildeInPath)
            .standardizedFileURL
        let selected: Job
        let isOverride: Bool
        if let jobOverride {
            selected = jobOverride
            isOverride = true
        } else if let operation = manifest.operation {
            selected = operation
            isOverride = false
        } else {
            return .failure(.missingOperationSnapshot)
        }
        switch normalizedOperation(selected, isOverride: isOverride,
                                   folder: folder, output: output) {
        case .failure(let error):
            return .failure(error)
        case .success(let job):
            return .success(RetryPlan(
                manifestPath: inspection.manifestPath,
                output: output.path,
                job: job,
                failedSources: inspection.failedSources,
                existingOutputs: inspection.existingOutputs,
                attemptNumber: inspection.attemptNumber,
                warnings: inspection.warnings))
        }
    }

    private static func normalizedOperation(_ job: Job, isOverride: Bool,
                                            folder: URL, output: URL)
        -> Result<Job, Failure> {
        let error: Failure = isOverride ? .invalidInput : .invalidManifest
        if isOverride {
            let rawFolder = job.folder.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawFolder.isEmpty {
                let resolved = URL(fileURLWithPath: (rawFolder as NSString).expandingTildeInPath)
                    .standardizedFileURL.path
                guard resolved == folder.path else { return .failure(.invalidInput) }
            }
            let rawOutput = (job.output ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawOutput.isEmpty {
                let resolved = ImageBatchEXIFCore.outputURL(
                    folder: folder, output: rawOutput).standardizedFileURL.path
                guard resolved == output.path else { return .failure(.invalidInput) }
            }
        }
        guard (1...ImageBatchEXIFCore.maxFiles).contains(job.limit) else {
            return .failure(error)
        }
        let value = ImageBatchEXIFCore.normalized(job)
        if !value.clearAll {
            let fields: [String?] = [value.title, value.artist,
                                     value.copyright, value.description]
            for raw in fields {
                if let raw, raw.count > ImageBatchEXIFCore.maxFieldLength {
                    return .failure(error)
                }
            }
            let hasFields = value.title != nil || value.artist != nil
                || value.copyright != nil || value.description != nil
                || !value.keywords.isEmpty
            if !hasFields && !value.clearGPS { return .failure(error) }
        }
        var out = job
        out.folder = folder.path
        out.output = output.path
        out.title = value.title
        out.artist = value.artist
        out.copyright = value.copyright
        out.description = value.description
        out.keywords = value.keywords
        out.clearGPS = value.clearGPS
        out.clearAll = value.clearAll
        return .success(out)
    }

    // MARK: - Apply manifest

    static func errorText(for code: String?) -> String {
        switch code {
        case sourceMissingCode: return "source missing"
        case writeFailedCode: return "write failed"
        default: return code ?? "write failed"
        }
    }

    /// 纯函数：保留既有成功 files、追加新增成功、更新/保留 failures，
    /// 追加 attempt 摘要并 prune 到 10 条，保存规范化 operation 与 retryOfBatchID。
    static func applyManifest(_ manifest: Manifest, plan: RetryPlan,
                              results: [ItemResult],
                              startedAt: Date, finishedAt: Date = Date()) -> Manifest {
        let folderPath = URL(fileURLWithPath: (manifest.folder as NSString).expandingTildeInPath)
            .standardizedFileURL.path
        let outputPath = URL(fileURLWithPath: (manifest.output as NSString).expandingTildeInPath)
            .standardizedFileURL.path

        var cleaned: [ItemResult] = []
        for raw in results {
            var item = raw
            if item.success
                && (item.output ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                item.success = false
                item.code = item.code ?? writeFailedCode
            }
            cleaned.append(item)
        }

        func matchKey(_ raw: String, folder: String) -> String {
            normalizedMacOSPath(resolvePath(raw, folder: folder))
        }
        var successBySource: [String: ItemResult] = [:]
        var failureBySource: [String: ItemResult] = [:]
        var orderedSuccesses: [ItemResult] = []
        var orderedFailures: [ItemResult] = []
        for item in cleaned {
            let key = matchKey(item.source, folder: folderPath)
            if item.success {
                successBySource[key] = item
                orderedSuccesses.append(item)
            } else {
                failureBySource[key] = item
                orderedFailures.append(item)
            }
        }

        var updatedFailures: [FailureRow] = []
        var handled = Set<String>()
        for row in manifest.failures {
            let key = matchKey(row.source, folder: folderPath)
            if successBySource[key] != nil {
                handled.insert(key)
                continue
            }
            if let failure = failureBySource[key] {
                handled.insert(key)
                var updated = row
                updated.error = errorText(for: failure.code)
                updated.code = failure.code ?? writeFailedCode
                updatedFailures.append(updated)
            } else {
                updatedFailures.append(row)
            }
        }
        for item in orderedFailures {
            let key = matchKey(item.source, folder: folderPath)
            guard !handled.contains(key) else { continue }
            handled.insert(key)
            updatedFailures.append(FailureRow(
                source: key, error: errorText(for: item.code),
                code: item.code ?? writeFailedCode))
        }

        var updatedFiles = manifest.files
        var existingOutputs = Set(manifest.files.map {
            matchKey($0.output, folder: outputPath)
        })
        for item in orderedSuccesses {
            guard let rawOutput = item.output else { continue }
            let sourceKey = matchKey(item.source, folder: folderPath)
            if updatedFiles.contains(where: {
                matchKey($0.source, folder: folderPath) == sourceKey
            }) {
                continue
            }
            let outputMatch = matchKey(rawOutput, folder: outputPath)
            guard !existingOutputs.contains(outputMatch) else { continue }
            existingOutputs.insert(outputMatch)
            updatedFiles.append(FileRow(
                source: resolvePath(item.source, folder: folderPath),
                output: resolvePath(rawOutput, folder: outputPath),
                renamed: item.renamed == true ? true : nil,
                retried: true))
        }

        let existingAttempts = manifest.attempts ?? []
        let attemptNumber = max(plan.attemptNumber,
                                (existingAttempts.map(\.number).max() ?? 0) + 1)
        let succeededCount = orderedSuccesses.count
        let failedCount = orderedFailures.count
        var codeCounts: [String: Int] = [:]
        for item in orderedFailures {
            codeCounts[item.code ?? writeFailedCode, default: 0] += 1
        }
        let attempt = Attempt(
            number: attemptNumber,
            startedAt: startedAt,
            finishedAt: finishedAt,
            retriedSources: cleaned.count,
            succeeded: succeededCount,
            failed: failedCount,
            failureCodes: codeCounts.isEmpty ? nil : codeCounts)
        var attempts = existingAttempts
        attempts.append(attempt)
        if attempts.count > maxAttempts {
            attempts = Array(attempts.suffix(maxAttempts))
        }

        let retryOf = manifest.retryOfBatchID ?? manifest.operation?.id
        return Manifest(
            version: 2,
            folder: manifest.folder,
            output: manifest.output,
            processed: updatedFiles.count,
            total: manifest.total,
            skipped: manifest.skipped,
            failures: updatedFailures,
            files: updatedFiles,
            fieldsApplied: ImageBatchEXIFCore.fieldsApplied(plan.job),
            cleared: ImageBatchEXIFCore.cleared(plan.job),
            operation: plan.job,
            retryOfBatchID: retryOf,
            attempts: attempts)
    }
}
