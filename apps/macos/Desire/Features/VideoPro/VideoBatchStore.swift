import AVFoundation
import Combine
import Foundation
import os

/// 批量剪辑（v0.8.48 批 3；v0.9.45 W-17 增逐项 manifest / 取消 / 失败项补跑）。
/// 对一个文件夹里的视频做 trim（可选裁头尾）或 concat（按名称顺序拼成一条）。
/// 走 `Jobs` 台账（立即返回 job id，进度/产物/失败逐项可见），底层复用
/// `TimelineCore` + `VideoEditorStore.export` 的离线合成路径（与 `editTimeline`
/// 同一引擎）。trim/audio 逐项写入 `<outputDir>/manifest.json`（覆盖前留 `.bak`），
/// 源文件只读；concat 保持原子操作，只记录逐源失败与合并输出。
@MainActor
final class VideoBatchStore {
    static let shared = VideoBatchStore()

    enum BatchError: Error {
        case message(String)
    }

    struct Options {
        var folder: URL
        var start: Double?
        var end: Double?
        var concat: Bool
        var recursive: Bool
        var height: Double?
        /// 仅音频：视频文件 → m4a（`Audio/` 目录；concat 时合并成 merged.m4a）。
        var audioOnly: Bool = false

        var outputDirectoryName: String {
            if audioOnly { return "Audio" }
            return concat ? "Merged" : "Trimmed"
        }

        var mode: VideoBatchManifestCore.Mode {
            if concat { return .concat }
            return audioOnly ? .audio : .trim
        }

        var manifestOptions: VideoBatchManifestCore.Options {
            VideoBatchManifestCore.Options(
                start: start, end: end, recursive: recursive, height: height)
        }
    }

    struct RetryOutcome: Sendable {
        let jobID: UUID
        let retryOf: UUID
        let retried: Int
        let kept: Int
    }

    enum RetryFailure: Error, Equatable {
        case invalidJob
        case notVideoBatch
        case jobActive
        case manifestMissing
        case manifestInvalid
        case badManifest
        case sourceFolderMismatch
        case pathEscape
        case concatNotRetryable
        case noFailedItems
        case retryBusy
        case manifestWriteFailed(String)
        case writeFailed(String)

        var code: String {
            switch self {
            case .invalidJob: return "invalid-job"
            case .notVideoBatch: return "not-video-batch"
            case .jobActive: return "job-active"
            case .manifestMissing: return "manifest-missing"
            case .manifestInvalid: return "manifest-invalid"
            case .badManifest: return "bad-manifest"
            case .sourceFolderMismatch: return "source-folder-mismatch"
            case .pathEscape: return "path-escape"
            case .concatNotRetryable: return "concat-not-retryable"
            case .noFailedItems: return "no-failed-items"
            case .retryBusy: return "retry-busy"
            case .manifestWriteFailed: return "manifest-write-failed"
            case .writeFailed: return "write-failed"
            }
        }

        var message: String {
            switch self {
            case .invalidJob:
                return String(localized: "No video batch job with that id.")
            case .notVideoBatch:
                return String(localized: "That job is not a video batch.")
            case .jobActive:
                return String(localized: "That video batch is still running.")
            case .manifestMissing:
                return String(localized: "No manifest exists for that video batch.")
            case .manifestInvalid:
                return String(localized: "The video batch manifest is invalid.")
            case .badManifest:
                return String(localized: "The video batch manifest does not match its output folder.")
            case .sourceFolderMismatch:
                return String(localized: "The source folder for that video batch is missing or invalid.")
            case .pathEscape:
                return String(localized: "The video batch manifest contains an unsafe path.")
            case .concatNotRetryable:
                return String(localized: "Video batch merge cannot be retried; run a new batch instead.")
            case .noFailedItems:
                return String(localized: "There are no failed items to retry.")
            case .retryBusy:
                return String(localized: "A video batch retry is already running.")
            case .manifestWriteFailed(let detail):
                return String(localized: "Could not write the manifest") + ": \(detail)"
            case .writeFailed(let detail):
                return String(localized: "Could not write the manifest") + ": \(detail)"
            }
        }
    }

    struct ManifestView: Sendable {
        let jobID: UUID
        let mode: VideoBatchManifestCore.Mode
        let options: VideoBatchManifestCore.Options
        let outputDirectoryName: String
        let outputDir: String
        let summary: VideoBatchManifestCore.Summary
        let items: [VideoBatchManifestCore.Item]
        let concatOutputRelativePath: String?
        let createdAt: Date
        let updatedAt: Date

        var manifestRelativePath: String {
            "\(outputDirectoryName)/\(VideoBatchManifestCore.manifestFileName)"
        }

        var failedItems: [VideoBatchManifestCore.Item] {
            items.filter { $0.state == .failed }
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": true,
                "jobID": jobID.uuidString,
                "version": VideoBatchManifestCore.currentVersion,
                "mode": mode.rawValue,
                "outputDirectoryName": outputDirectoryName,
                "manifestRelativePath": manifestRelativePath,
                "manifestPath": manifestRelativePath,
                "options": VideoBatchManifestCore.optionsBridgeJSON(options),
                "summary": summary.bridgeJSON,
                "items": items.enumerated().map {
                    VideoBatchManifestCore.itemBridgeJSON(index: $0.offset, item: $0.element)
                },
                "createdAt": ISO8601DateFormatter().string(from: createdAt),
                "updatedAt": ISO8601DateFormatter().string(from: updatedAt),
            ]
            if let concat = concatOutputRelativePath {
                out["concatOutputRelativePath"] = concat
            } else {
                out["concatOutputRelativePath"] = NSNull()
            }
            return out
        }
    }

    private nonisolated static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var cancelledJobs = Set<UUID>()
    private var retryBusy = false

    @discardableResult
    func start(options: Options, conversationID: UUID?,
               traceID: UUID? = nil) -> Result<UUID, BatchError> {
        let files = Self.collectVideos(in: options.folder, recursive: options.recursive)
        guard !files.isEmpty else {
            return .failure(.message(
                "No video files (mp4/mov/m4v) in \(options.folder.path)"))
        }
        let jobID = JobStore.shared.start(
            title: options.audioOnly
                ? String(localized: "Batch audio extraction")
                : options.concat
                    ? String(localized: "Video batch merge")
                    : String(localized: "Video batch trim"),
            kind: .media,
            detail: "\(files.count) file(s)",
            source: "videoBatch",
            conversationID: conversationID,
            traceID: traceID)
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.run(jobID: jobID, files: files, options: options)
        }
        tasks[jobID] = task
        return .success(jobID)
    }

    // MARK: - 失败项补跑

    /// 只补跑 manifest 里的 failed 项；done 项不重读/不覆盖；concat 拒绝。
    func retryFailed(jobID: UUID) -> Result<RetryOutcome, RetryFailure> {
        guard !retryBusy else { return .failure(.retryBusy) }
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "videoBatch" else {
            return .failure(.notVideoBatch)
        }
        guard !job.state.isActive else {
            return .failure(.jobActive)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let fm = FileManager.default
        let outputDir = URL(fileURLWithPath: outputPath, isDirectory: true)
            .standardizedFileURL
        guard isSafeDirectory(outputDir) else {
            return .failure(.manifestMissing)
        }
        let sourceDir = outputDir.deletingLastPathComponent().standardizedFileURL
        guard isSafeDirectory(sourceDir) else {
            return .failure(.sourceFolderMismatch)
        }
        let manifest: VideoBatchManifestCore.Manifest
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        guard manifest.outputDirectoryName == outputDir.lastPathComponent else {
            return .failure(.badManifest)
        }
        guard manifest.mode != .concat else {
            return .failure(.concatNotRetryable)
        }
        let indices = VideoBatchManifestCore.retryIndices(manifest)
        guard !indices.isEmpty else { return .failure(.noFailedItems) }
        for index in indices {
            let item = manifest.items[index]
            guard let resolved = VideoBatchManifestCore.resolveInside(
                sourceDir, relative: item.sourceRelativePath) else {
                return .failure(.pathEscape)
            }
            if fm.fileExists(atPath: resolved.path),
               resolvesOutside(resolved, base: sourceDir) {
                return .failure(.pathEscape)
            }
        }
        let kept = VideoBatchManifestCore.summary(manifest).done
        let newJob = JobStore.shared.start(
            title: job.title, kind: .media,
            detail: String(localized: "Retrying failed items…"),
            source: "videoBatch", conversationID: job.conversationID,
            retryOf: jobID, traceID: job.traceID ?? jobID)
        let options = Options(
            folder: sourceDir,
            start: manifest.options.start, end: manifest.options.end,
            concat: false, recursive: manifest.options.recursive,
            height: manifest.options.height,
            audioOnly: manifest.mode == .audio)
        retryBusy = true
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.execute(
                jobID: newJob, sourceDir: sourceDir, outputDir: outputDir,
                options: options, initialManifest: manifest, indices: indices,
                isRetry: true)
        }
        tasks[newJob] = task
        return .success(RetryOutcome(jobID: newJob, retryOf: jobID,
                                     retried: indices.count, kept: kept))
    }

    func manifestView(jobID: UUID) -> Result<ManifestView, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "videoBatch" else {
            return .failure(.notVideoBatch)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outputDir = URL(fileURLWithPath: outputPath, isDirectory: true)
            .standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: outputDir.path, isDirectory: &isDir),
              isDir.boolValue else {
            return .failure(.manifestMissing)
        }
        let manifest: VideoBatchManifestCore.Manifest
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        guard manifest.outputDirectoryName == outputDir.lastPathComponent else {
            return .failure(.badManifest)
        }
        return .success(ManifestView(
            jobID: jobID, mode: manifest.mode, options: manifest.options,
            outputDirectoryName: manifest.outputDirectoryName,
            outputDir: outputDir.path,
            summary: VideoBatchManifestCore.summary(manifest),
            items: manifest.items,
            concatOutputRelativePath: manifest.concatOutputRelativePath,
            createdAt: manifest.createdAt, updatedAt: manifest.updatedAt))
    }

    private func loadManifest(outputDir: URL) -> Result<VideoBatchManifestCore.Manifest, RetryFailure> {
        let url = outputDir.appendingPathComponent(VideoBatchManifestCore.manifestFileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return .failure(.manifestMissing) }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.manifestInvalid)
        }
        switch VideoBatchManifestCore.decodeAndValidate(data) {
        case .success(let manifest):
            return .success(manifest)
        case .failure(let failure):
            if failure == .pathEscape { return .failure(.pathEscape) }
            return .failure(.manifestInvalid)
        }
    }

    /// 临时文件写入 → 回读解析校验 → 备份旧 manifest（`.bak`）→ 原子替换。
    /// 备份失败或校验失败时不触碰现有 manifest。
    private func writeManifest(_ manifest: VideoBatchManifestCore.Manifest,
                               to outputDir: URL) throws {
        let fm = FileManager.default
        let data = try VideoBatchManifestCore.encode(manifest)
        guard case .success(let validated) = VideoBatchManifestCore.decodeAndValidate(data),
              validated == manifest else {
            throw VideoBatchManifestCore.ValidationFailure.manifestInvalid
        }
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let tempURL = outputDir.appendingPathComponent(
            "manifest.json.tmp-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tempURL) }
        try data.write(to: tempURL, options: .atomic)
        let readback = try Data(contentsOf: tempURL)
        guard case .success(let decoded) = VideoBatchManifestCore.decodeAndValidate(readback),
              decoded == manifest else {
            throw VideoBatchManifestCore.ValidationFailure.manifestInvalid
        }
        let url = outputDir.appendingPathComponent(VideoBatchManifestCore.manifestFileName)
        if fm.fileExists(atPath: url.path) {
            let bak = outputDir.appendingPathComponent(VideoBatchManifestCore.backupFileName)
            let bakTemp = outputDir.appendingPathComponent(
                "manifest.json.bak.tmp-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: bakTemp) }
            try fm.copyItem(at: url, to: bakTemp)
            if fm.fileExists(atPath: bak.path) {
                _ = try fm.replaceItemAt(bak, withItemAt: bakTemp)
            } else {
                try fm.moveItem(at: bakTemp, to: bak)
            }
        }
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: url)
        }
    }

    // MARK: - 取消

    @discardableResult
    func cancel(jobID: UUID) -> Bool {
        guard tasks[jobID] != nil else { return false }
        cancelledJobs.insert(jobID)
        tasks[jobID]?.cancel()
        return true
    }

    // MARK: - 执行

    private func run(jobID: UUID, files: [URL], options: Options) async {
        let fm = FileManager.default
        let outputDir = options.folder
            .appendingPathComponent(options.outputDirectoryName, isDirectory: true)
        do {
            try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        } catch {
            finishFailure(jobID, error: "manifest-write-failed: \(error.localizedDescription)",
                          detail: String(localized: "Could not create output folder"),
                          artifactURL: outputDir.path)
            tasks[jobID] = nil
            cancelledJobs.remove(jobID)
            return
        }
        let log = Logger(subsystem: "me.siwi.Desire", category: "video")
        log.info("videoBatch: \(files.count) file(s) -> \(outputDir.path, privacy: .public)")
        let relatives = files.compactMap {
            VideoBatchManifestCore.relativePath(of: $0, in: options.folder)
        }
        let manifest = VideoBatchManifestCore.makeManifest(
            relativePaths: relatives, options: options.manifestOptions,
            mode: options.mode, outputDirectoryName: options.outputDirectoryName,
            now: Date())
        if options.concat {
            await runConcat(jobID: jobID, sourceDir: options.folder,
                            outputDir: outputDir, options: options,
                            initialManifest: manifest)
            return
        }
        await execute(jobID: jobID, sourceDir: options.folder, outputDir: outputDir,
                      options: options, initialManifest: manifest,
                      indices: Array(manifest.items.indices), isRetry: false)
    }

    private func execute(jobID: UUID, sourceDir: URL, outputDir: URL, options: Options,
                         initialManifest: VideoBatchManifestCore.Manifest,
                         indices: [Int], isRetry: Bool) async {
        defer {
            tasks[jobID] = nil
            cancelledJobs.remove(jobID)
            if isRetry { retryBusy = false }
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
        let total = indices.count
        var cursor = 0
        for index in indices {
            if Task.isCancelled || cancelledJobs.contains(jobID) { break }
            guard manifest.items.indices.contains(index) else { continue }
            guard let job = JobStore.shared.job(id: jobID), job.state == .running else { break }
            let item = manifest.items[index]
            JobStore.shared.update(
                jobID,
                detail: "\(cursor + 1)/\(total): \(item.sourceRelativePath)",
                progress: total > 0 ? Double(cursor) / Double(total) : 0)
            let reserved = Set(manifest.items.compactMap { $0.outputRelativePath }
                .map { $0.lowercased() })
            let outcome = await processItem(
                sourceRelativePath: item.sourceRelativePath,
                sourceDir: sourceDir, outputDir: outputDir,
                options: options, mode: manifest.mode, reserved: reserved)
            let marked = VideoBatchManifestCore.mark(
                &manifest, index: index, state: outcome.state,
                outputRelativePath: outcome.outputRelativePath,
                errorCode: outcome.errorCode, now: Date())
            if !marked {
                _ = VideoBatchManifestCore.mark(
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
                VideoBatchManifestCore.cancelPending(&manifest, now: Date())
                if !saveManifest(manifest, to: outputDir, jobID: jobID) { return }
            }
            let summary = VideoBatchManifestCore.summary(manifest)
            let receipt = Self.receipt(manifest: manifest)
            JobStore.shared.finish(
                jobID, state: .cancelled,
                detail: Self.detailText(summary: summary, outputDir: outputDir),
                receipt: receipt, artifactURL: outputDir.path, error: nil)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }

        let summary = VideoBatchManifestCore.summary(manifest)
        let state: JobRecord.State = summary.failed == 0 ? .done : .failed
        let errors = Self.failedLines(manifest)
        JobStore.shared.finish(
            jobID, state: state,
            detail: Self.detailText(summary: summary, outputDir: outputDir),
            receipt: Self.receipt(manifest: manifest),
            artifactURL: outputDir.path,
            error: state == .failed ? errors : nil)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
        Self.notifyFinished(doneCount: summary.done, failedCount: summary.failed,
                            outputDir: outputDir)
    }

    private struct ItemOutcome {
        let state: VideoBatchManifestCore.ItemState
        let errorCode: VideoBatchManifestCore.ErrorCode?
        let outputRelativePath: String?
    }

    private func processItem(sourceRelativePath: String, sourceDir: URL, outputDir: URL,
                             options: Options, mode: VideoBatchManifestCore.Mode,
                             reserved: Set<String>) async -> ItemOutcome {
        let fm = FileManager.default
        guard let file = VideoBatchManifestCore.resolveInside(
            sourceDir, relative: sourceRelativePath) else {
            return ItemOutcome(state: .failed, errorCode: .sourceMissing,
                               outputRelativePath: nil)
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: file.path, isDirectory: &isDir), !isDir.boolValue else {
            return ItemOutcome(state: .failed, errorCode: .sourceMissing,
                               outputRelativePath: nil)
        }
        guard !resolvesOutside(file, base: sourceDir) else {
            return ItemOutcome(state: .failed, errorCode: .readFailed,
                               outputRelativePath: nil)
        }
        guard fm.isReadableFile(atPath: file.path) else {
            return ItemOutcome(state: .failed, errorCode: .readFailed,
                               outputRelativePath: nil)
        }
        let duration = await MediaEditProbe.duration(file) ?? 0
        guard duration.isFinite, duration > 0 else {
            return ItemOutcome(state: .failed, errorCode: .readFailed,
                               outputRelativePath: nil)
        }
        let start = max(0, options.start ?? 0)
        let end = min(options.end ?? duration, duration)
        let clipDuration = max(0.1, end - start)
        var project = TimelineCore.Project()
        project.title = file.deletingPathExtension().lastPathComponent
        let wantedKind: TimelineCore.TrackKind = options.audioOnly ? .audio : .video
        guard let track = project.tracks.first(where: { $0.kind == wantedKind }) else {
            return ItemOutcome(state: .failed, errorCode: .renderFailed,
                               outputRelativePath: nil)
        }
        let clip = TimelineCore.Clip(start: 0, duration: clipDuration,
                                     sourceStart: start, sourceURL: file,
                                     label: file.lastPathComponent)
        guard let next = TimelineCore.upsertClip(project, trackID: track.id, clip: clip) else {
            return ItemOutcome(state: .failed, errorCode: .renderFailed,
                               outputRelativePath: nil)
        }
        project = next
        let rendered: URL
        do {
            rendered = try await VideoEditorStore.export(
                project: project, progress: { _ in },
                targetHeight: options.height, forceAudioOnly: options.audioOnly)
        } catch {
            let log = Logger(subsystem: "me.siwi.Desire", category: "video")
            log.error("videoBatch failed \(sourceRelativePath, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return ItemOutcome(state: .failed, errorCode: .renderFailed,
                               outputRelativePath: nil)
        }
        defer { try? fm.removeItem(at: rendered) }
        let relative = uniqueOutputRelativePath(
            sourceRelativePath: sourceRelativePath, mode: mode,
            outputDir: outputDir, reserved: reserved)
        let destination = outputDir.appendingPathComponent(relative)
        do {
            try fm.moveItem(at: rendered, to: destination)
        } catch {
            return ItemOutcome(state: .failed, errorCode: .writeFailed,
                               outputRelativePath: nil)
        }
        if let attrs = try? fm.attributesOfItem(atPath: destination.path),
           let size = attrs[.size] as? NSNumber, size.int64Value > 0 {
            return ItemOutcome(state: .done, errorCode: nil,
                               outputRelativePath: relative)
        }
        try? fm.removeItem(at: destination)
        return ItemOutcome(state: .failed, errorCode: .writeFailed,
                           outputRelativePath: nil)
    }

    private func uniqueOutputRelativePath(sourceRelativePath: String,
                                          mode: VideoBatchManifestCore.Mode,
                                          outputDir: URL,
                                          reserved: Set<String>) -> String {
        let fm = FileManager.default
        var counter = 1
        while true {
            let name = VideoBatchManifestCore.outputFileName(
                sourceRelativePath: sourceRelativePath, mode: mode, counter: counter)
            let exists = fm.fileExists(
                atPath: outputDir.appendingPathComponent(name).path)
            if !exists && !reserved.contains(name.lowercased()) {
                return name
            }
            counter += 1
            if counter > 100_000 {
                return VideoBatchManifestCore.outputFileName(
                    sourceRelativePath: sourceRelativePath, mode: mode, counter: counter)
            }
        }
    }

    // MARK: - 合并（原子，不参与逐项补跑）

    private func runConcat(jobID: UUID, sourceDir: URL, outputDir: URL,
                           options: Options,
                           initialManifest: VideoBatchManifestCore.Manifest) async {
        defer {
            tasks[jobID] = nil
            cancelledJobs.remove(jobID)
        }
        var manifest = initialManifest
        guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
        var project = TimelineCore.Project()
        project.title = "merged"
        let wantedKind: TimelineCore.TrackKind = options.audioOnly ? .audio : .video
        guard let track = project.tracks.first(where: { $0.kind == wantedKind }) else {
            finishFailure(jobID, error: "No \(wantedKind.rawValue) track in project",
                          detail: "No \(wantedKind.rawValue) track in project",
                          artifactURL: outputDir.path)
            return
        }
        JobStore.shared.update(jobID, detail: "Collecting clips…", progress: 0.1)
        let fm = FileManager.default
        var at = 0.0
        for index in manifest.items.indices {
            if Task.isCancelled || cancelledJobs.contains(jobID) { break }
            guard let job = JobStore.shared.job(id: jobID), job.state == .running else { break }
            let item = manifest.items[index]
            guard let file = VideoBatchManifestCore.resolveInside(
                sourceDir, relative: item.sourceRelativePath) else {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .sourceMissing, now: Date())
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
                continue
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: file.path, isDirectory: &isDir),
                  !isDir.boolValue else {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .sourceMissing, now: Date())
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
                continue
            }
            guard !resolvesOutside(file, base: sourceDir),
                  fm.isReadableFile(atPath: file.path) else {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .readFailed, now: Date())
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
                continue
            }
            let duration = await MediaEditProbe.duration(file) ?? 0
            guard duration.isFinite, duration > 0 else {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .readFailed, now: Date())
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
                continue
            }
            let start = max(0, options.start ?? 0)
            let end = min(options.end ?? duration, duration)
            let clipDuration = max(0.1, end - start)
            let clip = TimelineCore.Clip(start: at, duration: clipDuration,
                                         sourceStart: start, sourceURL: file,
                                         label: file.lastPathComponent)
            if let next = TimelineCore.upsertClip(project, trackID: track.id, clip: clip) {
                project = next
                at += clipDuration
            } else {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .renderFailed, now: Date())
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
            }
            await waitIfHeld(jobID)
        }

        let cancelled = Task.isCancelled || cancelledJobs.contains(jobID)
        if cancelled {
            VideoBatchManifestCore.cancelPending(&manifest, now: Date())
            guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
            let summary = VideoBatchManifestCore.summary(manifest)
            JobStore.shared.finish(
                jobID, state: .cancelled,
                detail: Self.detailText(summary: summary, outputDir: outputDir),
                receipt: Self.receipt(manifest: manifest),
                artifactURL: outputDir.path, error: nil)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }
        guard at > 0.1 else {
            for index in manifest.items.indices where manifest.items[index].state == .pending {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .renderFailed, now: Date())
            }
            guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
            let summary = VideoBatchManifestCore.summary(manifest)
            JobStore.shared.finish(
                jobID, state: .failed,
                detail: Self.detailText(summary: summary, outputDir: outputDir),
                receipt: Self.receipt(manifest: manifest),
                artifactURL: outputDir.path,
                error: Self.failedLines(manifest).isEmpty ? "Nothing to merge"
                    : Self.failedLines(manifest))
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }
        JobStore.shared.update(
            jobID, detail: "Rendering \(MediaEditCore.formatClock(at))…", progress: 0.3)
        do {
            let rendered = try await VideoEditorStore.export(
                project: project,
                progress: { fraction in
                    Task { @MainActor in
                        JobStore.shared.update(jobID, progress: 0.3 + fraction * 0.7)
                    }
                },
                targetHeight: options.height,
                forceAudioOnly: options.audioOnly)
            let name = VideoBatchManifestCore.concatOutputFileName(
                audioOnly: options.audioOnly)
            let output = outputDir.appendingPathComponent(name)
            try? fm.removeItem(at: output)
            do {
                try fm.moveItem(at: rendered, to: output)
            } catch {
                try? fm.removeItem(at: rendered)
                for index in manifest.items.indices where manifest.items[index].state == .pending {
                    _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                    errorCode: .writeFailed, now: Date())
                }
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
                JobStore.shared.finish(
                    jobID, state: .failed,
                    detail: Self.detailText(
                        summary: VideoBatchManifestCore.summary(manifest),
                        outputDir: outputDir),
                    receipt: Self.receipt(manifest: manifest),
                    artifactURL: outputDir.path, error: error.localizedDescription)
                JobEventCenter.shared.recordTerminal(jobID: jobID)
                return
            }
            let now = Date()
            for index in manifest.items.indices where manifest.items[index].state == .pending {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .skipped,
                                                errorCode: nil, now: now)
            }
            manifest.concatOutputRelativePath = name
            guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
            let summary = VideoBatchManifestCore.summary(manifest)
            let state: JobRecord.State = summary.failed == 0 ? .done : .failed
            let detail = "1 done · \(summary.failed) failed · \(outputDir.lastPathComponent)/"
            JobStore.shared.finish(
                jobID, state: state, detail: detail,
                receipt: Self.receipt(manifest: manifest),
                artifactURL: outputDir.path,
                error: state == .failed ? Self.failedLines(manifest) : nil)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            Self.notifyFinished(doneCount: 1, failedCount: summary.failed,
                                outputDir: outputDir)
        } catch {
            if Task.isCancelled || cancelledJobs.contains(jobID) {
                VideoBatchManifestCore.cancelPending(&manifest, now: Date())
                guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
                JobStore.shared.finish(
                    jobID, state: .cancelled,
                    detail: Self.detailText(
                        summary: VideoBatchManifestCore.summary(manifest),
                        outputDir: outputDir),
                    receipt: Self.receipt(manifest: manifest),
                    artifactURL: outputDir.path, error: nil)
                JobEventCenter.shared.recordTerminal(jobID: jobID)
                return
            }
            for index in manifest.items.indices where manifest.items[index].state == .pending {
                _ = VideoBatchManifestCore.mark(&manifest, index: index, state: .failed,
                                                errorCode: .renderFailed, now: Date())
            }
            guard saveManifest(manifest, to: outputDir, jobID: jobID) else { return }
            JobStore.shared.finish(
                jobID, state: .failed,
                detail: Self.detailText(
                    summary: VideoBatchManifestCore.summary(manifest),
                    outputDir: outputDir),
                receipt: Self.receipt(manifest: manifest),
                artifactURL: outputDir.path, error: error.localizedDescription)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
        }
    }

    // MARK: - 辅助

    private func saveManifest(_ manifest: VideoBatchManifestCore.Manifest,
                              to outputDir: URL, jobID: UUID) -> Bool {
        do {
            try writeManifest(manifest, to: outputDir)
            return true
        } catch {
            let log = Logger(subsystem: "me.siwi.Desire", category: "video")
            log.error("videoBatch manifest write failed: \(error.localizedDescription, privacy: .public)")
            finishFailure(jobID, error: "manifest-write-failed: \(error.localizedDescription)",
                          detail: String(localized: "Could not write the manifest"),
                          artifactURL: outputDir.path)
            return false
        }
    }

    private func finishFailure(_ jobID: UUID, error: String, detail: String,
                               artifactURL: String) {
        JobStore.shared.finish(jobID, state: .failed, detail: detail,
                               artifactURL: artifactURL, error: error)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
    }

    private func isSafeDirectory(_ url: URL) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        if let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
           values.isSymbolicLink == true {
            return false
        }
        return true
    }

    private func resolvesOutside(_ file: URL, base: URL) -> Bool {
        let basePath = base.resolvingSymlinksInPath().standardizedFileURL.path
        let filePath = file.resolvingSymlinksInPath().standardizedFileURL.path
        return !(filePath == basePath || filePath.hasPrefix(basePath + "/"))
    }

    private static func detailText(summary: VideoBatchManifestCore.Summary,
                                   outputDir: URL) -> String {
        "\(summary.done) done · \(summary.failed) failed · \(outputDir.lastPathComponent)/"
    }

    private static func failedLines(_ manifest: VideoBatchManifestCore.Manifest) -> String {
        manifest.items.compactMap { item -> String? in
            guard item.state == .failed else { return nil }
            return "\(item.sourceRelativePath): \(item.errorCode?.rawValue ?? "unknown")"
        }.joined(separator: "\n")
    }

    private static func receipt(manifest: VideoBatchManifestCore.Manifest) -> String {
        var lines: [String] = []
        if manifest.mode == .concat {
            if let concat = manifest.concatOutputRelativePath { lines.append(concat) }
        } else {
            lines.append(contentsOf: manifest.items.compactMap { item -> String? in
                guard item.state == .done, let output = item.outputRelativePath else {
                    return nil
                }
                return (output as NSString).lastPathComponent
            })
        }
        let failures = failedLines(manifest)
        if !failures.isEmpty { lines.append(failures) }
        return lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func notifyFinished(doneCount: Int, failedCount: Int,
                                       outputDir: URL) {
        guard doneCount > 0 else { return }
        AgentScheduler.shared.deliveryTarget?.appendExternalNote(
            "Video batch finished: \(doneCount) file(s), \(failedCount) failed. Output: \(outputDir.path)")
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Video batch finished"),
            body: String(localized: "Open the Jobs panel to see the results."),
            tier: .routine)
    }

    private func waitIfHeld(_ jobID: UUID) async {
#if DEBUG
        let deadline = Date().addingTimeInterval(10)
        while VideoBatchHold.shared.isHeld(jobID) {
            if Task.isCancelled || cancelledJobs.contains(jobID) || Date() >= deadline {
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
#endif
    }

    // MARK: - 收集

    nonisolated static func collectVideos(in folder: URL, recursive: Bool) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys,
            options: recursive ? [] : [.skipsSubdirectoryDescendants]) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator {
            guard videoExtensions.contains(url.pathExtension.lowercased()) else { continue }
            // 输出目录不参与收集（重跑不会把上次的产物再处理一遍）。
            if url.pathComponents.contains("Trimmed") || url.pathComponents.contains("Merged") {
                continue
            }
            files.append(url)
        }
        return files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

#if DEBUG
/// DEBUG/E2E 视频批处理暂停门闩（完成一项、处理下一项前）；默认 10s 自动放行。
final class VideoBatchHold: @unchecked Sendable {
    static let shared = VideoBatchHold()
    private let lock = NSLock()
    private var held: [UUID: Date] = [:]
    private var delays: [UUID: TimeInterval] = [:]
    private var nextJob = false
    private var nextDelay: TimeInterval?
    private static let defaultTimeout: TimeInterval = 10
    private static let maxTimeout: TimeInterval = 30

    private init() {}

    private static func clampDelay(_ delayMs: Int?) -> TimeInterval? {
        guard let delayMs, delayMs > 0 else { return nil }
        return min(TimeInterval(delayMs) / 1000.0, maxTimeout)
    }

    func armNext(delayMs: Int? = nil) {
        lock.lock()
        nextJob = true
        nextDelay = Self.clampDelay(delayMs)
        lock.unlock()
    }

    func clear() {
        lock.lock()
        held.removeAll()
        delays.removeAll()
        nextJob = false
        nextDelay = nil
        lock.unlock()
    }

    func hold(_ jobID: UUID, delayMs: Int? = nil) {
        lock.lock()
        held[jobID] = Date()
        if let delay = Self.clampDelay(delayMs) {
            delays[jobID] = delay
        } else {
            delays.removeValue(forKey: jobID)
        }
        lock.unlock()
    }

    func release(_ jobID: UUID) {
        lock.lock()
        held.removeValue(forKey: jobID)
        delays.removeValue(forKey: jobID)
        lock.unlock()
    }

    func isHeld(_ jobID: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if nextJob {
            nextJob = false
            held[jobID] = Date()
            if let nextDelay {
                delays[jobID] = nextDelay
                self.nextDelay = nil
            }
            return true
        }
        guard let since = held[jobID] else { return false }
        let timeout = delays[jobID] ?? Self.defaultTimeout
        if Date().timeIntervalSince(since) >= timeout {
            held.removeValue(forKey: jobID)
            delays.removeValue(forKey: jobID)
            return false
        }
        return true
    }
}
#endif
