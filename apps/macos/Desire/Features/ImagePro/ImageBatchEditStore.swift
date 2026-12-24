import Combine
import CoreGraphics
import Foundation

/// 图片批量编辑（迭代 3 · v0.8.43；v0.9.33 I-05 增逐项 manifest / 取消 / 失败项补跑 / 回读）。
/// 对文件夹应用统一管线（preset + 缩放 + 格式），每文件独立状态；源文件只读，
/// 输出写入 `Edited/`，逐项更新 `Edited/manifest.json`（覆盖前留 `.bak`）。
@MainActor
final class ImageBatchEditStore: ObservableObject {
    static let shared = ImageBatchEditStore()

    struct RetryOutcome: Sendable {
        let jobID: UUID
        let retryOf: UUID
        let retried: Int
        let kept: Int
    }

    enum RetryFailure: Error, Equatable {
        case invalidJob
        case notImageBatch
        case jobActive
        case manifestMissing
        case manifestInvalid
        case noFailedItems
        case noRemainingItems
        case manifestWriteFailed(String)

        var code: String {
            switch self {
            case .invalidJob: return "invalid-job"
            case .notImageBatch: return "not-image-batch"
            case .jobActive: return "job-active"
            case .manifestMissing: return "manifest-missing"
            case .manifestInvalid: return "manifest-invalid"
            case .noFailedItems: return "no-failed-items"
            case .noRemainingItems: return "no-remaining-items"
            case .manifestWriteFailed: return "manifest-write-failed"
            }
        }

        var message: String {
            switch self {
            case .invalidJob: return String(localized: "No batch edit job with that id.")
            case .notImageBatch: return String(localized: "That job is not an image batch edit.")
            case .jobActive: return String(localized: "That batch edit is still running.")
            case .manifestMissing: return String(localized: "No manifest exists for that batch edit.")
            case .manifestInvalid: return String(localized: "The batch edit manifest is invalid.")
            case .noFailedItems: return String(localized: "There are no failed items to retry.")
            case .noRemainingItems: return String(localized: "There are no cancelled items to continue.")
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
        let operation: ImageBatchEditManifestCore.Operation
        let summary: ImageBatchEditManifestCore.Summary
        let items: [ImageBatchEditManifestCore.Item]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "jobID": jobID.uuidString,
                "batchID": batchID.uuidString,
                "folder": folder,
                "outputDir": outputDir,
                "format": operation.format,
                "version": ImageBatchEditManifestCore.currentVersion,
                "summary": summary.bridgeJSON,
                "items": items.map { item -> [String: Any] in
                    var row: [String: Any] = [
                        "id": item.id.uuidString,
                        "source": item.sourceRelativePath,
                        "state": item.state.rawValue,
                        "attempts": item.attempts,
                        "override": !(item.override == nil),
                        "effectiveSource": ImageBatchEditManifestCore.effectiveSource(for: item),
                    ]
                    if let override = item.override,
                       let code = ImageBatchEditManifestCore.overrideValidationCode(override) {
                        row["invalidOverrideCode"] = code
                    }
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

    // MARK: - 启动

    func start(folder: URL, format: String, quality: Double,
               longEdge: Int?, recursive: Bool,
               presetName: String?, inlineAdjust: ImageAdjustParams? = nil,
               cutout: Bool = false,
               conversationID: UUID?, traceID: UUID? = nil,
               inlineAdjustJSON: String? = nil,
               inlineFilterRaw: String? = nil) -> Result<UUID, CommandLaunchError> {
        let fmt = format.lowercased()
        if let error = ImageBatchEditCore.validationError(folder: folder, format: fmt) {
            return .failure(CommandLaunchError(error))
        }
        // 抠图输出透明背景：只有 PNG 能表达 alpha（JPEG/HEIC 会被压成实底）。
        if cutout && fmt != "png" {
            return .failure(CommandLaunchError(
                String(localized: "Batch cutout writes transparent PNG — set format to png")))
        }
        // 参数优先级：内联 adjust（AI 看样张定参）> 批量预设内联 JSON（v0.9.53 I-24）> 保存的 preset。
        let editorPreset = presetName.flatMap { ImageAdjustPresetStore.shared.preset(named: $0) }
        let legacyPreset = presetName.flatMap { name -> ImageAdjustParams? in
            ImageEditPresetStore.shared.presets
                .first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?
                .params
        }
        let params = inlineAdjust ?? editorPreset?.params ?? legacyPreset
        let resolvedAdjustJSON: String?
        if let inlineAdjust {
            resolvedAdjustJSON = Self.encodeAdjust(inlineAdjust)
        } else if let inlineAdjustJSON, !inlineAdjustJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedAdjustJSON = inlineAdjustJSON
        } else {
            resolvedAdjustJSON = Self.encodeAdjust(params)
        }
        let resolvedFilterRaw: String?
        if inlineAdjust != nil {
            resolvedFilterRaw = nil
        } else if let inlineFilterRaw, !inlineFilterRaw.isEmpty {
            resolvedFilterRaw = inlineFilterRaw
        } else {
            resolvedFilterRaw = editorPreset?.filterRaw
        }
        let operation = ImageBatchEditManifestCore.Operation(
            format: fmt, quality: quality, longEdge: longEdge,
            presetName: presetName?.isEmpty == false ? presetName : nil,
            filterRaw: resolvedFilterRaw, cutout: cutout,
            adjustJSON: resolvedAdjustJSON)
        let jobID = JobStore.shared.start(
            title: String(localized: "Batch edit \(folder.lastPathComponent)"),
            kind: .office,
            detail: String(localized: "Scanning…"),
            source: "image-batch-edit",
            conversationID: conversationID,
            traceID: traceID)
        launchNew(jobID: jobID, folder: folder, recursive: recursive,
                  operation: operation)
        return .success(jobID)
    }

    private func launchNew(jobID: UUID, folder: URL, recursive: Bool,
                           operation: ImageBatchEditManifestCore.Operation) {
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.runNew(jobID: jobID, folder: folder,
                              recursive: recursive, operation: operation)
        }
        tasks[jobID] = task
    }

    /// 只补失败项：新 Job（retryOf 原 job、复制 traceID），复用 manifest.operation，
    /// 已完成项不重读/不覆盖；无失败项或坏 manifest 稳定拒绝。
    func retryFailed(jobID: UUID) -> Result<RetryOutcome, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "image-batch-edit" else {
            return .failure(.notImageBatch)
        }
        guard !job.state.isActive else {
            return .failure(.jobActive)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outputDir = URL(fileURLWithPath: outputPath)
        let manifest: ImageBatchEditManifestCore.Manifest
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        let indices = ImageBatchEditManifestCore.retryIndices(manifest)
        guard !indices.isEmpty else { return .failure(.noFailedItems) }
        let kept = ImageBatchEditManifestCore.summary(manifest).done
        let newJob = JobStore.shared.start(
            title: job.title, kind: .office, detail: String(localized: "Retrying failed items…"),
            source: "image-batch-edit", conversationID: job.conversationID,
            retryOf: jobID, traceID: job.traceID ?? jobID)
        let folder = URL(fileURLWithPath: manifest.folder)
        launchRetry(jobID: newJob, folder: folder, outputDir: outputDir,
                    manifest: manifest, indices: indices)
        return .success(RetryOutcome(jobID: newJob, retryOf: jobID,
                                     retried: indices.count, kept: kept))
    }

    /// 取消后继续剩余项（v0.9.52 I-23）：只重跑 `cancelled`/`pending` 项；done 产物
    /// 不重跑也不覆盖；failed 仍由 `retryFailed` 处理。新 Job（retryOf 原 job）。
    func resume(jobID: UUID) -> Result<RetryOutcome, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "image-batch-edit" else {
            return .failure(.notImageBatch)
        }
        guard !job.state.isActive else {
            return .failure(.jobActive)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outputDir = URL(fileURLWithPath: outputPath)
        let manifest: ImageBatchEditManifestCore.Manifest
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        let indices = ImageBatchEditManifestCore.resumeIndices(manifest)
        guard !indices.isEmpty else { return .failure(.noRemainingItems) }
        let kept = ImageBatchEditManifestCore.summary(manifest).done
        let newJob = JobStore.shared.start(
            title: job.title, kind: .office, detail: String(localized: "Continuing remaining items…"),
            source: "image-batch-edit", conversationID: job.conversationID,
            retryOf: jobID, traceID: job.traceID ?? jobID)
        let folder = URL(fileURLWithPath: manifest.folder)
        launchRetry(jobID: newJob, folder: folder, outputDir: outputDir,
                    manifest: manifest, indices: indices)
        return .success(RetryOutcome(jobID: newJob, retryOf: jobID,
                                     retried: indices.count, kept: kept))
    }

    // MARK: - Per-item overrides (v0.9.52 I-23)

    /// 为单项设置/清空覆盖参数（`operation == nil` 即清空）。运行中 `job-active` 零写；
    /// done 项 `item-done`；无效参数 `invalid-override`。
    func updateOverride(jobID: UUID, itemID: UUID,
                        operation: ImageBatchEditManifestCore.Operation?)
        -> Result<Void, ImageBatchEditManifestCore.OverrideFailure> {
        switch prepareManifestForEdit(jobID: jobID) {
        case .failure(let gate):
            return .failure(gate.mapFailure())
        case .success(let context):
            var manifest = context.manifest
            let result: Result<Void, ImageBatchEditManifestCore.OverrideFailure>
            if let operation {
                result = ImageBatchEditManifestCore.setOverride(itemID: itemID, operation: operation, in: &manifest)
            } else {
                switch ImageBatchEditManifestCore.clearOverride(itemID: itemID, in: &manifest) {
                case .success: result = .success(())
                case .failure(let failure): result = .failure(failure)
                }
            }
            guard case .success = result else { return result }
            do {
                try writeManifest(manifest, to: context.outputDir)
            } catch {
                return .failure(.invalidParams("manifest-write-failed"))
            }
            return .success(())
        }
    }

    /// 修改基础参数（保留既有逐图覆盖）。
    func updateBaseOperation(jobID: UUID, operation: ImageBatchEditManifestCore.Operation)
        -> Result<Int, ImageBatchEditManifestCore.OverrideFailure> {
        switch prepareManifestForEdit(jobID: jobID) {
        case .failure(let gate):
            return .failure(gate.mapFailure())
        case .success(let context):
            var manifest = context.manifest
            let result = ImageBatchEditManifestCore.setBaseOperation(operation, in: &manifest)
            guard case .success(let affected) = result else { return result }
            do {
                try writeManifest(manifest, to: context.outputDir)
            } catch {
                return .failure(.invalidParams("manifest-write-failed"))
            }
            return .success(affected)
        }
    }

    /// 清空所有未完成项的逐图覆盖（done 项不动）；运行中 `job-active` 零写。
    func clearAllOverrides(jobID: UUID) -> Result<Int, ImageBatchEditManifestCore.OverrideFailure> {
        switch prepareManifestForEdit(jobID: jobID) {
        case .failure(let gate):
            return .failure(gate.mapFailure())
        case .success(let context):
            var manifest = context.manifest
            let count = ImageBatchEditManifestCore.clearAllOverrides(in: &manifest)
            do {
                try writeManifest(manifest, to: context.outputDir)
            } catch {
                return .failure(.invalidParams("manifest-write-failed"))
            }
            return .success(count)
        }
    }

    /// 读取完整 manifest（供 Overrides Sheet 渲染；不改写）。
    func manifestSnapshot(jobID: UUID) -> Result<ImageBatchEditManifestCore.Manifest, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "image-batch-edit" else {
            return .failure(.notImageBatch)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        return loadManifest(outputDir: URL(fileURLWithPath: outputPath))
    }

    private struct EditGateError: Error {
        var code: String

        func mapFailure() -> ImageBatchEditManifestCore.OverrideFailure {
            switch code {
            case "invalid-job": return .jobNotFound
            case "not-image-batch": return .notImageBatch
            case "job-active": return .jobActive
            case "manifest-missing": return .manifestMissing
            case "manifest-invalid": return .manifestInvalid
            default: return .invalidParams(code)
            }
        }
    }

    private func prepareManifestForEdit(jobID: UUID)
        -> Result<(manifest: ImageBatchEditManifestCore.Manifest, outputDir: URL), EditGateError> {
        guard let job = JobStore.shared.job(id: jobID) else { return .failure(EditGateError(code: "invalid-job")) }
        guard job.source == "image-batch-edit" else { return .failure(EditGateError(code: "not-image-batch")) }
        guard !job.state.isActive else { return .failure(EditGateError(code: "job-active")) }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(EditGateError(code: "manifest-missing"))
        }
        let outputDir = URL(fileURLWithPath: outputPath)
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error): return .failure(EditGateError(code: error.code))
        case .success(let manifest): return .success((manifest, outputDir))
        }
    }

    private func launchRetry(jobID: UUID, folder: URL, outputDir: URL,
                             manifest: ImageBatchEditManifestCore.Manifest,
                             indices: [Int]) {
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.runExisting(jobID: jobID, folder: folder, outputDir: outputDir,
                                   initialManifest: manifest, indices: indices,
                                   isRetry: true)
        }
        tasks[jobID] = task
    }

    // MARK: - Manifest 读取

    func manifestView(jobID: UUID) -> Result<ManifestView, RetryFailure> {
        guard let job = JobStore.shared.job(id: jobID) else {
            return .failure(.invalidJob)
        }
        guard job.source == "image-batch-edit" else {
            return .failure(.notImageBatch)
        }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outputDir = URL(fileURLWithPath: outputPath)
        switch loadManifest(outputDir: outputDir) {
        case .failure(let error):
            return .failure(error)
        case .success(let manifest):
            return .success(ManifestView(
                jobID: jobID, batchID: manifest.batchID, folder: manifest.folder,
                outputDir: outputDir.path, operation: manifest.operation,
                summary: ImageBatchEditManifestCore.summary(manifest),
                items: manifest.items))
        }
    }

    private func loadManifest(outputDir: URL) -> Result<ImageBatchEditManifestCore.Manifest, RetryFailure> {
        let url = outputDir.appendingPathComponent(ImageBatchEditManifestCore.manifestFileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return .failure(.manifestMissing) }
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(ImageBatchEditManifestCore.Manifest.self,
                                                        from: data) else {
            return .failure(.manifestInvalid)
        }
        if ImageBatchEditManifestCore.validate(manifest) != nil {
            return .failure(.manifestInvalid)
        }
        return .success(manifest)
    }

    private func writeManifest(_ manifest: ImageBatchEditManifestCore.Manifest,
                               to outputDir: URL) throws {
        let fm = FileManager.default
        let url = outputDir.appendingPathComponent(ImageBatchEditManifestCore.manifestFileName)
        if fm.fileExists(atPath: url.path) {
            let bak = outputDir.appendingPathComponent(ImageBatchEditManifestCore.backupFileName)
            if fm.fileExists(atPath: bak.path) { try? fm.removeItem(at: bak) }
            try fm.copyItem(at: url, to: bak)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        try data.write(to: url, options: .atomic)
    }

    // MARK: - 取消

    @discardableResult
    func cancel(jobID: UUID) -> Bool {
        guard tasks[jobID] != nil else { return false }
        cancelledJobs.insert(jobID)
        return true
    }

    // MARK: - 执行

    private func runNew(jobID: UUID, folder: URL, recursive: Bool,
                        operation: ImageBatchEditManifestCore.Operation) async {
        let outputDir = folder.appendingPathComponent("Edited", isDirectory: true)
        let files = ImageBatchEditCore.inputFiles(in: folder, recursive: recursive)
        let manifest = ImageBatchEditManifestCore.makeManifest(
            batchID: jobID, folder: folder, outputDirName: outputDir.lastPathComponent,
            operation: operation, files: files)
        await execute(jobID: jobID, folder: folder, outputDir: outputDir,
                      initialManifest: manifest, indices: Array(manifest.items.indices),
                      isRetry: false)
    }

    private func runExisting(jobID: UUID, folder: URL, outputDir: URL,
                             initialManifest: ImageBatchEditManifestCore.Manifest,
                             indices: [Int], isRetry: Bool) async {
        await execute(jobID: jobID, folder: folder, outputDir: outputDir,
                      initialManifest: initialManifest, indices: indices, isRetry: isRetry)
    }

    private func execute(jobID: UUID, folder: URL, outputDir: URL,
                         initialManifest: ImageBatchEditManifestCore.Manifest,
                         indices: [Int], isRetry: Bool) async {
        defer {
            tasks[jobID] = nil
            cancelledJobs.remove(jobID)
        }
        var manifest = initialManifest
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        } catch {
            finishFailure(jobID, error: "output-create-failed: \(error.localizedDescription)",
                          detail: String(localized: "Could not create Edited folder"),
                          artifactURL: outputDir.path)
            return
        }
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
            finishFailure(jobID, error: "no-inputs: " + String(localized: "No image files found"),
                          detail: String(localized: "No image files found"),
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
            let sourceURL = ImageBatchEditManifestCore.resolveInside(
                folder, relative: item.sourceRelativePath)
            JobStore.shared.update(
                jobID,
                detail: "\(cursor + 1)/\(total) · \(item.sourceRelativePath)",
                progress: total > 0 ? Double(cursor) / Double(total) : 0)
            let effectiveOp = ImageBatchEditManifestCore.effectiveOperation(for: item, manifest: manifest)
            // v0.9.52 I-23：无效逐图覆盖直接失败 invalid-override，零输出，不静默回退到 base。
            if item.override != nil,
               ImageBatchEditManifestCore.overrideValidationCode(effectiveOp) != nil {
                let marked = ImageBatchEditManifestCore.mark(
                    &manifest, index: index, state: .failed,
                    errorCode: .invalidOverride, now: Date())
                if !marked { _ = marked }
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
                continue
            }
            let params = Self.decodeAdjust(effectiveOp.adjustJSON)
                ?? resolvedParams(for: effectiveOp)
            let filterRaw = effectiveOp.filterRaw
            let outcome = await processItem(
                sourceURL: sourceURL, sourceName: item.sourceRelativePath,
                folder: folder, outputDir: outputDir, operation: effectiveOp,
                params: params, filterRaw: filterRaw)
            let marked = ImageBatchEditManifestCore.mark(
                &manifest, index: index, state: outcome.state,
                errorCode: outcome.errorCode,
                outputRelativePath: outcome.outputRelativePath, now: Date())
            if !marked {
                _ = ImageBatchEditManifestCore.mark(
                    &manifest, index: index, state: .failed,
                    errorCode: .verifyFailed, now: Date())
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
                ImageBatchEditManifestCore.cancelPending(&manifest, now: Date())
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
            let summary = ImageBatchEditManifestCore.summary(manifest)
            let receipt = Self.receipt(manifest: manifest, summary: summary,
                                       outputDir: outputDir)
            JobStore.shared.finish(
                jobID, state: .cancelled,
                detail: String(localized: "\(summary.done)/\(summary.total) edited"),
                receipt: receipt, artifactURL: outputDir.path, error: nil)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }

        let summary = ImageBatchEditManifestCore.summary(manifest)
        let succeeded = summary.done
        let state: JobRecord.State
        if isRetry {
            let retriedDone = indices.filter { manifest.items[$0].state == .done }.count
            state = retriedDone > 0 ? .done : .failed
        } else {
            state = succeeded == 0 ? .failed : .done
        }
        let receipt = Self.receipt(manifest: manifest, summary: summary, outputDir: outputDir)
        JobStore.shared.finish(
            jobID, state: state,
            detail: String(localized: "\(succeeded)/\(summary.total) edited"),
            receipt: receipt,
            artifactURL: outputDir.path,
            error: state == .failed ? String(localized: "All edits failed") : nil)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
    }

    private struct ItemOutcome {
        let state: ImageBatchEditManifestCore.ItemState
        let errorCode: ImageBatchEditManifestCore.ErrorCode?
        let outputRelativePath: String?
    }

    private func processItem(sourceURL: URL?, sourceName: String, folder: URL,
                             outputDir: URL,
                             operation: ImageBatchEditManifestCore.Operation,
                             params: ImageAdjustParams?,
                             filterRaw: String?) async -> ItemOutcome {
        guard let file = sourceURL else {
            return ItemOutcome(state: .failed, errorCode: .sourceMissing,
                               outputRelativePath: nil)
        }
        guard let resolved = ImageBatchEditManifestCore.resolveInside(folder, relative: sourceName),
              resolved.standardizedFileURL.path == file.standardizedFileURL.path,
              FileManager.default.fileExists(atPath: file.path) else {
            return ItemOutcome(state: .failed, errorCode: .sourceMissing,
                               outputRelativePath: nil)
        }
        // 大图护栏：批量按文件头预检，超限跳过并记 manifest。
        if let size = LargeImageGuard.pixelSize(of: file),
           LargeImagePolicy.decide(pixels: size.width * size.height) != .normal {
            return ItemOutcome(state: .failed, errorCode: .largeImageLimit,
                               outputRelativePath: nil)
        }
        guard let original = ImageTransforms.load(from: file) else {
            return ItemOutcome(state: .failed, errorCode: .loadFailed,
                               outputRelativePath: nil)
        }
        var output = ImagePipelineRenderer.render(base: original, pipeline: {
            var pipeline = ImageEditPipeline()
            if let params { _ = pipeline.append(.adjust(params)) }
            if let filterRaw, ImageFilterPreset(rawValue: filterRaw) != nil,
               filterRaw != ImageFilterPreset.none.rawValue {
                _ = pipeline.append(.filter(filterRaw))
            }
            return pipeline
        }()) ?? original
        if let edge = operation.longEdge, edge >= 16 {
            let long = max(output.width, output.height)
            if long > edge {
                let scale = Double(edge) / Double(long)
                let width = max(1, Int((Double(output.width) * scale).rounded()))
                let height = max(1, Int((Double(output.height) * scale).rounded()))
                output = ImageTransforms.resized(output, width: width,
                                                 height: height) ?? output
            }
        }
        if operation.cutout {
            guard let mask = await ImageAICore.subjectMask(output),
                  let bounds = ImageEditorRaster.maskBounds(mask),
                  bounds.width >= 4, bounds.height >= 4 else {
                return ItemOutcome(state: .failed, errorCode: .cutoutNoSubject,
                                   outputRelativePath: nil)
            }
            guard let cut = ImageAICore.cutout(image: output, mask: mask,
                                               background: nil) else {
                return ItemOutcome(state: .failed, errorCode: .cutoutFailed,
                                   outputRelativePath: nil)
            }
            output = cut
        }
        let dest = ImageBatchEditCore.outputURL(for: file, in: outputDir,
                                                format: operation.format)
        do {
            try ImageTransforms.save(output, to: dest, quality: operation.quality)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            return ItemOutcome(state: .failed, errorCode: .writeFailed,
                               outputRelativePath: nil)
        }
        let readback: ImageBatchEditManifestCore.Readback
        if let decoded = ImageTransforms.load(from: dest) {
            readback = ImageBatchEditManifestCore.Readback(
                readable: true, width: decoded.width, height: decoded.height,
                format: dest.pathExtension.lowercased(),
                hasAlpha: Self.hasAlpha(decoded))
        } else {
            readback = ImageBatchEditManifestCore.Readback(
                readable: false, width: 0, height: 0,
                format: dest.pathExtension.lowercased(), hasAlpha: false)
        }
        let expectation = ImageBatchEditManifestCore.ReadbackExpectation(
            sourceWidth: original.width, sourceHeight: original.height,
            format: operation.format, longEdge: operation.longEdge,
            cutout: operation.cutout)
        if let verifyError = ImageBatchEditManifestCore.verifyReadback(
            expectation: expectation, actual: readback) {
            try? FileManager.default.removeItem(at: dest)
            return ItemOutcome(state: .failed, errorCode: verifyError,
                               outputRelativePath: nil)
        }
        let relative = ImageBatchEditManifestCore.relativePath(of: dest, in: outputDir)
            ?? dest.lastPathComponent
        return ItemOutcome(state: .done, errorCode: nil, outputRelativePath: relative)
    }

    private func finishFailure(_ jobID: UUID, error: String, detail: String,
                               artifactURL: String) {
        JobStore.shared.finish(jobID, state: .failed, detail: detail,
                               artifactURL: artifactURL, error: error)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
    }

    private func waitIfHeld(_ jobID: UUID) async {
        let deadline = Date().addingTimeInterval(10)
        while ImageBatchEditHold.shared.isHeld(jobID) {
            if Task.isCancelled || cancelledJobs.contains(jobID) || Date() >= deadline {
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func resolvedParams(for operation: ImageBatchEditManifestCore.Operation)
        -> ImageAdjustParams? {
        guard let name = operation.presetName, !name.isEmpty else { return nil }
        return ImageAdjustPresetStore.shared.preset(named: name)?.params
            ?? ImageEditPresetStore.shared.presets
                .first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.params
    }

    private static func encodeAdjust(_ params: ImageAdjustParams?) -> String? {
        guard let params, let data = try? JSONEncoder().encode(params) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeAdjust(_ raw: String?) -> ImageAdjustParams? {
        guard let raw, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ImageAdjustParams.self, from: data)
    }

    private static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            return true
        }
    }

    private static func receipt(manifest: ImageBatchEditManifestCore.Manifest,
                                summary: ImageBatchEditManifestCore.Summary,
                                outputDir: URL) -> String {
        let base = summary.done == summary.total
            ? String(localized: "Edited \(summary.done) image(s) → \(outputDir.path)")
            : String(localized: "Edited \(summary.done)/\(summary.total) image(s) → \(outputDir.path)")
        let failures = manifest.items.compactMap { item -> String? in
            guard item.state == .failed else { return nil }
            let code = item.errorCode?.rawValue ?? "unknown"
            return "\(item.sourceRelativePath): \(code)"
        }
        return base + (failures.isEmpty ? "" : "\n" + failures.prefix(6).joined(separator: "\n"))
    }
}

/// DEBUG/E2E 批处理暂停门闩（写入一个条目后、处理下一项前）；10s 自动放行。
final class ImageBatchEditHold: @unchecked Sendable {
    static let shared = ImageBatchEditHold()
    private let lock = NSLock()
    private var held: [UUID: Date] = [:]
    private var nextJob = false
    private static let timeout: TimeInterval = 10

    private init() {}

    /// 预先把"下一个到达 waitIfHeld 的任务"挂起（避免 E2E 启动后再设置 hold 的竞争）。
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
