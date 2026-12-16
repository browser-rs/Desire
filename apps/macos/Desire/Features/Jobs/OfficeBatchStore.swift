import Combine
import Foundation

/// Office 文件夹批量转换（v0.8.40；v0.9.33 W-06 增逐项 manifest / 取消 / 失败项补跑）。
/// 选目录 → 逐个文件转换到 `Converted*/`，每项独立状态，不覆盖原文件；逐项更新
/// `manifest.json`（覆盖前留 `.bak`）。长任务模式：立即返回 jobID。
@MainActor
final class OfficeBatchStore: ObservableObject {
    static let shared = OfficeBatchStore()

    struct RetryOutcome: Sendable {
        let jobID: UUID
        let retryOf: UUID
        let retried: Int
        let kept: Int
    }

    enum RetryFailure: Error, Equatable {
        case invalidJob
        case notOfficeBatch
        case jobActive
        case manifestMissing
        case manifestInvalid
        case noFailedItems
        case manifestWriteFailed(String)

        var code: String {
            switch self {
            case .invalidJob: return "invalid-job"
            case .notOfficeBatch: return "not-office-batch"
            case .jobActive: return "job-active"
            case .manifestMissing: return "manifest-missing"
            case .manifestInvalid: return "manifest-invalid"
            case .noFailedItems: return "no-failed-items"
            case .manifestWriteFailed: return "manifest-write-failed"
            }
        }

        var message: String {
            switch self {
            case .invalidJob: return String(localized: "No office batch job with that id.")
            case .notOfficeBatch: return String(localized: "That job is not an office batch.")
            case .jobActive: return String(localized: "That office batch is still running.")
            case .manifestMissing: return String(localized: "No manifest exists for that office batch.")
            case .manifestInvalid: return String(localized: "The office batch manifest is invalid.")
            case .noFailedItems: return String(localized: "There are no failed items to retry.")
            case .manifestWriteFailed(let detail):
                return String(localized: "Could not write the manifest") + ": \(detail)"
            }
        }
    }

    struct ManifestView: Sendable {
        let jobID: UUID
        let batchID: UUID
        let folder: String
        let outputDir: String
        let format: String
        let recursive: Bool
        let summary: OfficeBatchManifestCore.Summary
        let items: [OfficeBatchManifestCore.Item]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "jobID": jobID.uuidString,
                "batchID": batchID.uuidString,
                "folder": folder,
                "outputDir": outputDir,
                "format": format,
                "recursive": recursive,
                "summary": summary.bridgeJSON,
                "items": items.map { item -> [String: Any] in
                    var row: [String: Any] = [
                        "id": item.id.uuidString,
                        "source": item.sourceRelativePath,
                        "state": item.state.rawValue,
                        "attempts": item.attempts,
                    ]
                    if let output = item.outputRelativePath {
                        row["output"] = output
                    } else {
                        row["output"] = NSNull()
                    }
                    if let code = item.errorCode { row["errorCode"] = code.rawValue }
                    if let at = item.lastAttemptAt {
                        row["lastAttemptAt"] = ISO8601DateFormatter().string(from: at)
                    }
                    return row
                },
            ]
        }
    }

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var cancelledJobs = Set<UUID>()

    private init() {}

    private nonisolated static let sourceExtensions: Set<String> = [
        "pdf", "docx", "doc", "rtf", "rtfd", "odt", "html", "htm",
        "csv", "tsv", "xlsx", "pptx", "json", "jsonl", "ndjson",
        "png", "jpg", "jpeg", "heic", "tiff", "gif", "webp",
    ]

    @discardableResult
    func start(folder: URL, format: String, recursive: Bool,
               conversationID: UUID?, report: JobWatch.Mode?,
               traceID: UUID? = nil) -> Result<UUID, CommandLaunchError> {
        let fmt = format.lowercased()
        guard DocumentConvert.formats.contains(fmt) else {
            return .failure(CommandLaunchError(String(localized: "Unsupported target format: \(fmt)")))
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir),
              isDir.boolValue else {
            return .failure(CommandLaunchError(String(localized: "Folder does not exist: \(folder.path)")))
        }
        let jobID = JobStore.shared.start(
            title: String(localized: "Convert \(folder.lastPathComponent) → \(fmt)"),
            kind: .office,
            detail: String(localized: "Scanning…"),
            source: "office-batch",
            conversationID: conversationID,
            traceID: traceID)
        if let report {
            _ = JobWatchStore.shared.register(
                jobIDs: [jobID.uuidString], conversationID: conversationID,
                mode: report, reason: String(localized: "Office batch"))
        }
        launchNew(jobID: jobID, folder: folder, format: fmt, recursive: recursive)
        return .success(jobID)
    }

    private func launchNew(jobID: UUID, folder: URL, format: String, recursive: Bool) {
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.runNew(jobID: jobID, folder: folder, format: format,
                              recursive: recursive)
        }
        tasks[jobID] = task
    }

    /// 只补失败项：新 Job（retryOf 原 job、复制 traceID），复用 manifest.format/recursive，
    /// done 项不重读/不覆盖；无失败项或坏 manifest 稳定拒绝。
    func retryFailed(jobID: UUID) -> Result<RetryOutcome, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "office-batch" else {
            return .failure(.notOfficeBatch)
        }
        guard !job.state.isActive else {
            return .failure(.jobActive)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outputDir = URL(fileURLWithPath: outputPath)
        let manifest: OfficeBatchManifestCore.Manifest
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        let indices = OfficeBatchManifestCore.retryIndices(manifest)
        guard !indices.isEmpty else { return .failure(.noFailedItems) }
        let kept = OfficeBatchManifestCore.summary(manifest).done
        let newJob = JobStore.shared.start(
            title: job.title, kind: .office,
            detail: String(localized: "Retrying failed items…"),
            source: "office-batch", conversationID: job.conversationID,
            retryOf: jobID, traceID: job.traceID ?? jobID)
        let folder = URL(fileURLWithPath: manifest.folder)
        launchRetry(jobID: newJob, folder: folder, outputDir: outputDir,
                    manifest: manifest, indices: indices)
        return .success(RetryOutcome(jobID: newJob, retryOf: jobID,
                                     retried: indices.count, kept: kept))
    }

    private func launchRetry(jobID: UUID, folder: URL, outputDir: URL,
                             manifest: OfficeBatchManifestCore.Manifest,
                             indices: [Int]) {
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.runExisting(jobID: jobID, folder: folder, outputDir: outputDir,
                                   initialManifest: manifest, indices: indices)
        }
        tasks[jobID] = task
    }

    func manifestView(jobID: UUID) -> Result<ManifestView, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "office-batch" else {
            return .failure(.notOfficeBatch)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outputDir = URL(fileURLWithPath: outputPath)
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(error)
        case .success(let manifest):
            return .success(ManifestView(
                jobID: jobID, batchID: manifest.batchID, folder: manifest.folder,
                outputDir: outputDir.path, format: manifest.format,
                recursive: manifest.recursive,
                summary: OfficeBatchManifestCore.summary(manifest),
                items: manifest.items))
        }
    }

    private func loadManifest(outputDir: URL) -> Result<OfficeBatchManifestCore.Manifest, RetryFailure> {
        let url = outputDir.appendingPathComponent(OfficeBatchManifestCore.manifestFileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return .failure(.manifestMissing) }
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(OfficeBatchManifestCore.Manifest.self,
                                                        from: data) else {
            return .failure(.manifestInvalid)
        }
        if OfficeBatchManifestCore.validate(manifest) != nil {
            return .failure(.manifestInvalid)
        }
        return .success(manifest)
    }

    private func writeManifest(_ manifest: OfficeBatchManifestCore.Manifest,
                               to outputDir: URL) throws {
        let fm = FileManager.default
        let url = outputDir.appendingPathComponent(OfficeBatchManifestCore.manifestFileName)
        if fm.fileExists(atPath: url.path) {
            let bak = outputDir.appendingPathComponent(OfficeBatchManifestCore.backupFileName)
            if fm.fileExists(atPath: bak.path) { try? fm.removeItem(at: bak) }
            try fm.copyItem(at: url, to: bak)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        try data.write(to: url, options: .atomic)
    }

    @discardableResult
    func cancel(jobID: UUID) -> Bool {
        guard tasks[jobID] != nil else { return false }
        cancelledJobs.insert(jobID)
        return true
    }

    // MARK: - 执行

    private func runNew(jobID: UUID, folder: URL, format: String,
                        recursive: Bool) async {
        let fm = FileManager.default
        let files = Self.files(in: folder, recursive: recursive)
        guard !files.isEmpty else {
            JobStore.shared.finish(
                jobID, state: .failed,
                detail: String(localized: "No convertible files found"),
                error: "no-inputs: " + String(localized: "No convertible files found"))
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }
        let outputDir = uniqueDirectory(folder.appendingPathComponent("Converted",
                                                                       isDirectory: true))
        do {
            try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        } catch {
            JobStore.shared.finish(
                jobID, state: .failed,
                detail: String(localized: "Could not create Converted folder"),
                error: "output-create-failed: \(error.localizedDescription)")
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }
        let manifest = OfficeBatchManifestCore.makeManifest(
            batchID: jobID, folder: folder, outputDirName: outputDir.lastPathComponent,
            format: format, recursive: recursive, files: files)
        await execute(jobID: jobID, folder: folder, outputDir: outputDir,
                      initialManifest: manifest, indices: Array(manifest.items.indices),
                      isRetry: false)
    }

    private func runExisting(jobID: UUID, folder: URL, outputDir: URL,
                             initialManifest: OfficeBatchManifestCore.Manifest,
                             indices: [Int]) async {
        await execute(jobID: jobID, folder: folder, outputDir: outputDir,
                      initialManifest: initialManifest, indices: indices, isRetry: true)
    }

    private func execute(jobID: UUID, folder: URL, outputDir: URL,
                         initialManifest: OfficeBatchManifestCore.Manifest,
                         indices: [Int], isRetry: Bool) async {
        defer {
            tasks[jobID] = nil
            cancelledJobs.remove(jobID)
        }
        var manifest = initialManifest
        if !isRetry {
            do {
                try writeManifest(manifest, to: outputDir)
            } catch {
                finishFailure(jobID, error: "manifest-write-failed: \(error.localizedDescription)",
                              detail: String(localized: "Could not write the manifest"),
                              artifactURL: outputDir.path)
                return
            }
        }
        if manifest.items.isEmpty {
            finishFailure(jobID, error: "no-inputs: " + String(localized: "No convertible files found"),
                          detail: String(localized: "No convertible files found"),
                          artifactURL: outputDir.path)
            return
        }
        let total = indices.count
        var cursor = 0
        for index in indices {
            if Task.isCancelled || cancelledJobs.contains(jobID) { break }
            guard manifest.items.indices.contains(index) else { continue }
            guard let job = JobStore.shared.job(id: jobID), job.state == .running else { break }
            let item = manifest.items[index]
            JobStore.shared.update(
                jobID,
                detail: "\(cursor + 1)/\(total) · \(item.sourceRelativePath)",
                progress: total > 0 ? Double(cursor) / Double(total) : 0)
            let outcome = await processItem(
                sourceName: item.sourceRelativePath, folder: folder,
                outputDir: outputDir, format: manifest.format)
            let marked = OfficeBatchManifestCore.mark(
                &manifest, index: index, state: outcome.state,
                errorCode: outcome.errorCode,
                outputRelativePath: outcome.outputRelativePath, now: Date())
            if !marked {
                _ = OfficeBatchManifestCore.mark(
                    &manifest, index: index, state: .failed,
                    errorCode: .writeFailed, now: Date())
            }
            do {
                try writeManifest(manifest, to: outputDir)
            } catch {
                finishFailure(jobID,
                              error: "manifest-write-failed: \(error.localizedDescription)",
                              detail: String(localized: "Could not write the manifest"),
                              artifactURL: outputDir.path)
                return
            }
            cursor += 1
            await waitIfHeld(jobID)
        }

        let cancelled = Task.isCancelled || cancelledJobs.contains(jobID)
        if cancelled {
            if !isRetry {
                OfficeBatchManifestCore.cancelPending(&manifest, now: Date())
                do {
                    try writeManifest(manifest, to: outputDir)
                } catch {
                    finishFailure(jobID,
                                  error: "manifest-write-failed: \(error.localizedDescription)",
                                  detail: String(localized: "Could not write the manifest"),
                                  artifactURL: outputDir.path)
                    return
                }
            }
            let summary = OfficeBatchManifestCore.summary(manifest)
            let receipt = Self.receipt(manifest: manifest, summary: summary,
                                       outputDir: outputDir)
            JobStore.shared.finish(
                jobID, state: .cancelled,
                detail: String(localized: "\(summary.done)/\(summary.total) converted"),
                receipt: receipt, artifactURL: outputDir.path, error: nil)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }

        let summary = OfficeBatchManifestCore.summary(manifest)
        let done = summary.done
        let state: JobRecord.State
        if isRetry {
            let retriedDone = indices.filter { manifest.items[$0].state == .done }.count
            state = retriedDone > 0 ? .done : .failed
        } else {
            state = done == 0 ? .failed : .done
        }
        let receipt = Self.receipt(manifest: manifest, summary: summary, outputDir: outputDir)
        JobStore.shared.finish(
            jobID, state: state,
            detail: String(localized: "\(done)/\(summary.total) converted"),
            receipt: receipt, artifactURL: outputDir.path,
            error: state == .failed ? String(localized: "All conversions failed") : nil)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
    }

    private struct ItemOutcome {
        let state: OfficeBatchManifestCore.ItemState
        let errorCode: OfficeBatchManifestCore.ErrorCode?
        let outputRelativePath: String?
    }

    private func processItem(sourceName: String, folder: URL, outputDir: URL,
                             format: String) async -> ItemOutcome {
        guard let file = OfficeBatchManifestCore.resolveInside(folder, relative: sourceName),
              FileManager.default.fileExists(atPath: file.path) else {
            return ItemOutcome(state: .failed, errorCode: .sourceMissing,
                               outputRelativePath: nil)
        }
        guard Self.sourceExtensions.contains(file.pathExtension.lowercased()) else {
            return ItemOutcome(state: .failed, errorCode: .unsupportedFormat,
                               outputRelativePath: nil)
        }
        guard FileManager.default.isReadableFile(atPath: file.path) else {
            return ItemOutcome(state: .failed, errorCode: .readFailed,
                               outputRelativePath: nil)
        }
        let dest = uniqueFile(in: outputDir,
                              base: file.deletingPathExtension().lastPathComponent,
                              ext: format)
        let outcome = await DocumentConvert.convert(sources: [file], format: format, to: dest)
        if outcome.ok {
            let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if size <= 0 {
                try? FileManager.default.removeItem(at: dest)
                return ItemOutcome(state: .failed, errorCode: .writeFailed,
                                   outputRelativePath: nil)
            }
            let relative = OfficeBatchManifestCore.relativePath(of: dest, in: outputDir)
                ?? dest.lastPathComponent
            return ItemOutcome(state: .done, errorCode: nil,
                               outputRelativePath: relative)
        }
        try? FileManager.default.removeItem(at: dest)
        return ItemOutcome(state: .failed, errorCode: .conversionFailed,
                           outputRelativePath: nil)
    }

    private func finishFailure(_ jobID: UUID, error: String, detail: String,
                               artifactURL: String) {
        JobStore.shared.finish(jobID, state: .failed, detail: detail,
                               artifactURL: artifactURL, error: error)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
    }

    private func waitIfHeld(_ jobID: UUID) async {
        let deadline = Date().addingTimeInterval(10)
        while OfficeBatchHold.shared.isHeld(jobID) {
            if Task.isCancelled || cancelledJobs.contains(jobID) || Date() >= deadline {
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func receipt(manifest: OfficeBatchManifestCore.Manifest,
                                summary: OfficeBatchManifestCore.Summary,
                                outputDir: URL) -> String {
        let base = summary.done == summary.total
            ? String(localized: "Converted \(summary.done) file(s) → \(outputDir.path)")
            : String(localized: "Converted \(summary.done)/\(summary.total) file(s) → \(outputDir.path)")
        let failures = manifest.items.compactMap { item -> String? in
            guard item.state == .failed else { return nil }
            let code = item.errorCode?.rawValue ?? "unknown"
            return "\(item.sourceRelativePath): \(code)"
        }
        return base + (failures.isEmpty ? "" : "\n" + failures.prefix(8).joined(separator: "\n"))
    }

    private func uniqueDirectory(_ url: URL) -> URL {
        var candidate = url
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url.deletingLastPathComponent()
                .appendingPathComponent("Converted-\(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }

    private func uniqueFile(in dir: URL, base: String, ext: String) -> URL {
        var candidate = dir.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base)-\(n).\(ext)")
            n += 1
        }
        return candidate
    }

    /// 源扫描（internal：工具箱 UI 卡预览计数复用同一口径，v0.8.64 批 5）。
    nonisolated static func files(in folder: URL, recursive: Bool) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        if recursive {
            guard let enumerator = fm.enumerator(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]) else { return [] }
            for case let url as URL in enumerator {
                if sourceExtensions.contains(url.pathExtension.lowercased()) {
                    result.append(url)
                }
            }
        } else {
            let children = (try? fm.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles])) ?? []
            result = children.filter {
                sourceExtensions.contains($0.pathExtension.lowercased())
            }
        }
        return result.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// DEBUG/E2E 批处理暂停门闩（写入一个条目后、处理下一项前）；10s 自动放行。
final class OfficeBatchHold: @unchecked Sendable {
    static let shared = OfficeBatchHold()
    private let lock = NSLock()
    private var held: [UUID: Date] = [:]
    private var nextJob = false
    private static let timeout: TimeInterval = 10

    private init() {}

    func armNext() {
        lock.lock()
        nextJob = true
        lock.unlock()
    }

    func clear() {
        lock.lock()
        held.removeAll()
        nextJob = false
        lock.unlock()
    }

    func hold(_ jobID: UUID) {
        lock.lock()
        held[jobID] = Date()
        lock.unlock()
    }

    func release(_ jobID: UUID) {
        lock.lock()
        held.removeValue(forKey: jobID)
        lock.unlock()
    }

    func isHeld(_ jobID: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if nextJob {
            nextJob = false
            held[jobID] = Date()
            return true
        }
        guard let since = held[jobID] else { return false }
        if Date().timeIntervalSince(since) >= Self.timeout {
            held.removeValue(forKey: jobID)
            return false
        }
        return true
    }
}
