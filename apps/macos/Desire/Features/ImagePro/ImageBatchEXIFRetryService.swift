import Foundation

/// 批量 EXIF 失败项补跑 Service（v0.9.44 I-15）：读取输出目录 manifest.json
/// （≤2MB、拒绝 symlink），仅重试 failures 中仍存在的源（不重扫全目录、不改源文件），
/// 输出用 `uniqueOutputURL` 避让既有成功产物，写入 v2 manifest（先 `.bak`、
/// 再临时文件回读校验、最后原子替换；失败恢复旧 manifest 并清理本次新输出）。
@MainActor
enum ImageBatchEXIFRetryService {
    nonisolated struct FailureItem: Equatable, Sendable {
        var source: String
        var error: String
        var code: String

        init(source: String, error: String, code: String) {
            self.source = source
            self.error = error
            self.code = code
        }
    }

    nonisolated struct Preview: Equatable, Sendable {
        var manifestPath: String
        var output: String
        var attemptNumber: Int
        var maxAttempts: Int
        var processed: Int
        var total: Int
        var failures: [FailureItem]
        var operationMissing: Bool
        var warnings: [String]

        init(manifestPath: String, output: String, attemptNumber: Int,
             maxAttempts: Int, processed: Int, total: Int,
             failures: [FailureItem], operationMissing: Bool, warnings: [String]) {
            self.manifestPath = manifestPath
            self.output = output
            self.attemptNumber = attemptNumber
            self.maxAttempts = maxAttempts
            self.processed = processed
            self.total = total
            self.failures = failures
            self.operationMissing = operationMissing
            self.warnings = warnings
        }
    }

    nonisolated struct Receipt: Equatable, Sendable {
        var attempt: Int
        var retried: Int
        var succeeded: Int
        var failed: Int
        var remainingFailures: Int
        var manifestPath: String
        var warnings: [String]
        var failureCodes: [String: Int]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "attempt": attempt,
                "retried": retried,
                "succeeded": succeeded,
                "failed": failed,
                "remainingFailures": remainingFailures,
                "manifestPath": manifestPath,
                "warnings": warnings,
                "failureCodes": failureCodes,
            ]
        }

        init(attempt: Int, retried: Int, succeeded: Int, failed: Int,
             remainingFailures: Int, manifestPath: String, warnings: [String],
             failureCodes: [String: Int]) {
            self.attempt = attempt
            self.retried = retried
            self.succeeded = succeeded
            self.failed = failed
            self.remainingFailures = remainingFailures
            self.manifestPath = manifestPath
            self.warnings = warnings
            self.failureCodes = failureCodes
        }
    }

    private struct LoadedManifest: Sendable {
        var manifest: ImageBatchEXIFCore.Manifest
        var data: Data
        var manifestURL: URL
    }

    static func failurePayload(_ error: ImageBatchEXIFRetryCore.Failure) -> [String: Any] {
        [
            "ok": false,
            "code": error.rawValue,
            "error": "Error: \(error.rawValue)",
            "message": failureMessage(error),
        ]
    }

    static func failureMessage(_ error: ImageBatchEXIFRetryCore.Failure) -> String {
        switch error {
        case .invalidInput:
            return String(localized: "Invalid input")
        case .invalidManifest:
            return String(localized: "The batch EXIF manifest is invalid.")
        case .unsupportedVersion:
            return String(localized: "Unsupported manifest version.")
        case .noFailures:
            return String(localized: "There are no failed items to retry.")
        case .missingOperationSnapshot:
            return String(localized: "This manifest has no saved operation parameters. Re-enter the EXIF settings to retry.")
        case .attemptLimit:
            return String(localized: "Retry limit reached (10 attempts).")
        case .sourceOutsideFolder:
            return String(localized: "The source path is outside the source folder.")
        case .pathEscape:
            return String(localized: "The source path contains an unsafe path component.")
        case .outputInvalid:
            return String(localized: "The output path is invalid or not allowed.")
        case .writeFailed:
            return String(localized: "Write failed")
        case .manifestWriteFailed:
            return String(localized: "Could not write the manifest")
        case .verificationFailed:
            return String(localized: "Output failed verification")
        }
    }

    // MARK: - Preview

    static func preview(manifestPath: String) async
        -> Result<Preview, ImageBatchEXIFRetryCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            previewSync(manifestPath)
        }.value
    }

    private nonisolated static func previewSync(_ manifestPath: String)
        -> Result<Preview, ImageBatchEXIFRetryCore.Failure> {
        let loaded: LoadedManifest
        switch loadManifest(manifestPath) {
        case .failure(let error): return .failure(error)
        case .success(let value): loaded = value
        }
        let folder = URL(fileURLWithPath: (loaded.manifest.folder as NSString)
            .expandingTildeInPath).standardizedFileURL
        let inspection: ImageBatchEXIFRetryCore.Inspection
        switch ImageBatchEXIFRetryCore.inspect(
            manifest: loaded.manifest, manifestPath: loaded.manifestURL) {
        case .failure(let error): return .failure(error)
        case .success(let value): inspection = value
        }
        let missingPrefix = "source-missing:"
        let missing = Set(inspection.warnings.compactMap { warning -> String? in
            guard warning.hasPrefix(missingPrefix) else { return nil }
            return String(warning.dropFirst(missingPrefix.count))
        })
        let allowed = Set(inspection.failedSources)
        var failures: [FailureItem] = []
        for row in loaded.manifest.failures {
            let canonical: String
            switch ImageBatchEXIFRetryCore.canonicalSource(row.source, folder: folder) {
            case .success(let path): canonical = path
            case .failure:
                canonical = ImageBatchEXIFRetryCore.resolvePath(
                    row.source, folder: folder.path)
            }
            guard allowed.contains(canonical) else { continue }
            let code = missing.contains(canonical)
                ? ImageBatchEXIFRetryCore.sourceMissingCode
                : (row.code ?? ImageBatchEXIFRetryCore.writeFailedCode)
            failures.append(FailureItem(source: row.source, error: row.error, code: code))
        }
        return .success(Preview(
            manifestPath: inspection.manifestPath,
            output: inspection.output,
            attemptNumber: inspection.attemptNumber,
            maxAttempts: ImageBatchEXIFRetryCore.maxAttempts,
            processed: loaded.manifest.processed,
            total: loaded.manifest.total,
            failures: failures,
            operationMissing: loaded.manifest.operation == nil,
            warnings: inspection.warnings))
    }

    // MARK: - Retry

    static func retry(manifestPath: String,
                      jobOverride: ImageBatchEXIFCore.Job? = nil) async
        -> Result<Receipt, ImageBatchEXIFRetryCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            retrySync(manifestPath, jobOverride: jobOverride)
        }.value
    }

    private nonisolated static func loadManifest(_ rawPath: String)
        -> Result<LoadedManifest, ImageBatchEXIFRetryCore.Failure> {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.invalidManifest)
        }
        guard !isSymlink(url) else { return .failure(.invalidManifest) }
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.intValue,
              size <= ImageBatchEXIFRetryCore.maxManifestBytes else {
            return .failure(.invalidManifest)
        }
        guard let data = try? Data(contentsOf: url),
              data.count <= ImageBatchEXIFRetryCore.maxManifestBytes else {
            return .failure(.invalidManifest)
        }
        switch ImageBatchEXIFRetryCore.decodeManifest(data) {
        case .failure(let error): return .failure(error)
        case .success(let manifest):
            return .success(LoadedManifest(manifest: manifest, data: data, manifestURL: url))
        }
    }

    private nonisolated static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private nonisolated static func retrySync(
        _ manifestPath: String, jobOverride: ImageBatchEXIFCore.Job?
    ) -> Result<Receipt, ImageBatchEXIFRetryCore.Failure> {
        let loaded: LoadedManifest
        switch loadManifest(manifestPath) {
        case .failure(let error): return .failure(error)
        case .success(let value): loaded = value
        }
        let plan: ImageBatchEXIFRetryCore.RetryPlan
        switch ImageBatchEXIFRetryCore.plan(
            manifest: loaded.manifest, manifestPath: loaded.manifestURL,
            jobOverride: jobOverride) {
        case .failure(let error): return .failure(error)
        case .success(let value): plan = value
        }

        let fm = FileManager.default
        let outputURL = URL(fileURLWithPath: plan.output, isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: outputURL.path, isDirectory: &isDir) {
            guard isDir.boolValue, !isSymlink(outputURL) else {
                return .failure(.outputInvalid)
            }
        } else {
            do {
                try fm.createDirectory(at: outputURL, withIntermediateDirectories: true)
            } catch {
                return .failure(.writeFailed)
            }
        }

        let startedAt = Date()
        let value = ImageBatchEXIFCore.normalized(plan.job)
        var reserved = Set(plan.existingOutputs.map {
            URL(fileURLWithPath: $0).lastPathComponent.lowercased()
        })
        var results: [ImageBatchEXIFRetryCore.ItemResult] = []
        for sourcePath in plan.failedSources {
            let sourceURL = URL(fileURLWithPath: sourcePath)
            let sourceValues = try? sourceURL.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard sourceValues?.isRegularFile == true,
                  sourceValues?.isSymbolicLink != true else {
                results.append(ImageBatchEXIFRetryCore.ItemResult(
                    source: sourcePath, success: false,
                    code: ImageBatchEXIFRetryCore.sourceMissingCode))
                continue
            }
            let target = ImageBatchEXIFCore.uniqueOutputURL(
                for: sourceURL, in: outputURL, reserved: &reserved)
            let written = ImageEXIF.writeCopy(
                from: sourceURL, to: target.url,
                title: value.title, artist: value.artist,
                copyright: value.copyright, description: value.description,
                keywords: value.keywords,
                clearGPS: value.clearGPS, clearAll: value.clearAll)
            var verified = false
            if written,
               let attrs = try? fm.attributesOfItem(atPath: target.url.path),
               let size = (attrs[.size] as? NSNumber)?.intValue,
               size > 0 {
                verified = true
            }
            if written && verified {
                results.append(ImageBatchEXIFRetryCore.ItemResult(
                    source: sourcePath, success: true,
                    output: target.url.path,
                    renamed: target.renamed ? true : nil))
            } else {
                try? fm.removeItem(at: target.url)
                results.append(ImageBatchEXIFRetryCore.ItemResult(
                    source: sourcePath, success: false,
                    code: ImageBatchEXIFRetryCore.writeFailedCode))
            }
        }

        let finishedAt = Date()
        let newManifest = ImageBatchEXIFRetryCore.applyManifest(
            loaded.manifest, plan: plan, results: results,
            startedAt: startedAt, finishedAt: finishedAt)
        let newOutputs = results.compactMap { $0.success ? $0.output : nil }
        switch writeManifest(newManifest, originalData: loaded.data,
                             manifestURL: loaded.manifestURL) {
        case .failure(let error):
            for path in newOutputs {
                try? fm.removeItem(atPath: path)
            }
            return .failure(error)
        case .success:
            var codes: [String: Int] = [:]
            var succeeded = 0
            for result in results {
                if result.success {
                    succeeded += 1
                } else {
                    codes[result.code ?? ImageBatchEXIFRetryCore.writeFailedCode,
                          default: 0] += 1
                }
            }
            let failed = results.count - succeeded
            return .success(Receipt(
                attempt: plan.attemptNumber,
                retried: results.count,
                succeeded: succeeded,
                failed: failed,
                remainingFailures: newManifest.failures.count,
                manifestPath: loaded.manifestURL.path,
                warnings: plan.warnings,
                failureCodes: codes))
        }
    }

    private nonisolated static func verifyEncoded(_ data: Data,
                                                  matches manifest: ImageBatchEXIFCore.Manifest)
        -> Bool {
        guard data.count <= ImageBatchEXIFRetryCore.maxManifestBytes else { return false }
        switch ImageBatchEXIFRetryCore.decodeManifest(data) {
        case .failure: return false
        case .success(let decoded):
            return decoded.version == 2
                && decoded.processed == manifest.processed
                && decoded.total == manifest.total
                && decoded.failures.count == manifest.failures.count
                && decoded.files.count == manifest.files.count
                && decoded.attempts?.count == manifest.attempts?.count
                && decoded.operation?.id == manifest.operation?.id
                && decoded.folder == manifest.folder
                && decoded.output == manifest.output
        }
    }

    private nonisolated static func writeManifest(
        _ manifest: ImageBatchEXIFCore.Manifest,
        originalData: Data,
        manifestURL: URL
    ) -> Result<Void, ImageBatchEXIFRetryCore.Failure> {
        let fm = FileManager.default
        let directory = manifestURL.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(ImageBatchEXIFRetryCore.tempFileName)
        let backupURL = directory.appendingPathComponent(ImageBatchEXIFRetryCore.backupFileName)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(manifest)
            if fm.fileExists(atPath: tempURL.path) {
                try? fm.removeItem(at: tempURL)
            }
            try data.write(to: tempURL, options: [])
            guard let verifyData = try? Data(contentsOf: tempURL),
                  verifyEncoded(verifyData, matches: manifest) else {
                try? fm.removeItem(at: tempURL)
                return .failure(.verificationFailed)
            }
            do {
                try originalData.write(to: backupURL, options: .atomic)
            } catch {
                try? fm.removeItem(at: tempURL)
                return .failure(.manifestWriteFailed)
            }
            do {
                if fm.fileExists(atPath: manifestURL.path) {
                    _ = try fm.replaceItemAt(manifestURL, withItemAt: tempURL)
                } else {
                    try fm.moveItem(at: tempURL, to: manifestURL)
                }
            } catch {
                try? fm.removeItem(at: tempURL)
                try? originalData.write(to: manifestURL, options: .atomic)
                return .failure(.manifestWriteFailed)
            }
            guard let finalData = try? Data(contentsOf: manifestURL),
                  verifyEncoded(finalData, matches: manifest) else {
                try? originalData.write(to: manifestURL, options: .atomic)
                return .failure(.verificationFailed)
            }
            return .success(())
        } catch {
            try? fm.removeItem(at: tempURL)
            try? originalData.write(to: manifestURL, options: .atomic)
            return .failure(.manifestWriteFailed)
        }
    }
}
