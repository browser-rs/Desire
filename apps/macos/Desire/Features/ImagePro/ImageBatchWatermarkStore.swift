import Combine
import Foundation

/// 图片批量水印作业 Store（v0.9.48 I-19）：逐项 manifest / 取消 / 补跑；
/// UI 与 Agent `batchWatermarkImages` 共用同一实现。
@MainActor
final class ImageBatchWatermarkStore: ObservableObject {
    static let shared = ImageBatchWatermarkStore()

    struct RetryOutcome: Sendable {
        var jobID: UUID
        var retried: Int
    }

    struct ManifestView {
        var manifest: ImageBatchWatermarkManifestCore.Manifest
        var outputDir: URL
    }

    func manifestView(jobID: UUID) -> Result<ManifestView, Failure> {
        guard let job = JobStore.shared.job(id: jobID),
              job.source == "image-batch-watermark",
              let artifact = job.artifactURL, !artifact.isEmpty else {
            return .failure(.invalidJob)
        }
        let outDir = URL(fileURLWithPath: artifact)
        switch Self.loadManifest(outputDir: outDir) {
        case .failure(let error): return .failure(error)
        case .success(let manifest): return .success(ManifestView(manifest: manifest, outputDir: outDir))
        }
    }

    enum Failure: LocalizedError, Equatable {
        case invalidFolder
        case invalidParams(String)
        case noImageFiles
        case manifestMissing
        case manifestInvalid(String)
        case noFailedItems
        case jobActive
        case invalidJob
        case writeFailed
        case itemNotFound
        case itemDone
        case invalidOverride(String)

        var code: String {
            switch self {
            case .invalidFolder: return "invalid-input"
            case .invalidParams(let code): return code
            case .noImageFiles: return "no-image-files"
            case .manifestMissing: return "manifest-missing"
            case .manifestInvalid(let code): return code
            case .noFailedItems: return "no-failed-items"
            case .jobActive: return "job-active"
            case .invalidJob: return "invalid-job"
            case .writeFailed: return "manifest-write-failed"
            case .itemNotFound: return "item-not-found"
            case .itemDone: return "item-done"
            case .invalidOverride: return "invalid-override"
            }
        }

        var errorDescription: String? {
            switch self {
            case .invalidFolder: return String(localized: "Choose a folder containing images.")
            case .invalidParams(let code): return ImageWatermarkValidation.message(for: code)
            case .noImageFiles: return String(localized: "No image files found")
            case .manifestMissing: return String(localized: "No manifest exists for that batch watermark.")
            case .manifestInvalid(let detail): return String(localized: "The batch watermark manifest is invalid") + ": \(detail)"
            case .noFailedItems: return String(localized: "There are no failed items to retry.")
            case .jobActive: return String(localized: "That batch watermark is still running.")
            case .invalidJob: return String(localized: "No batch watermark job with that id.")
            case .writeFailed: return String(localized: "Could not write the manifest.")
            case .itemNotFound: return String(localized: "That item no longer exists in the manifest.")
            case .itemDone: return String(localized: "Completed items cannot be changed.")
            case .invalidOverride(let code): return ImageWatermarkValidation.message(for: code)
            }
        }
    }

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var cancelledJobs = Set<UUID>()

    private init() {
        ensurePresetsLoaded()
    }

    // MARK: - Presets

    struct Preset: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        var name: String
        var params: ImageWatermarkParams
        var updatedAt = Date()
    }

    @Published private(set) var presets: [Preset] = []
    private static let presetsKey = "imageWatermarkPresets"
    private var presetsLoaded = false

    private func ensurePresetsLoaded() {
        guard !presetsLoaded else { return }
        presetsLoaded = true
        var loaded = DiskStore.load([Preset].self, key: Self.presetsKey) ?? []
        loaded = loaded.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            .prefix(30).map { $0 }
        presets = loaded
    }

    @discardableResult
    func savePreset(name raw: String, params: ImageWatermarkParams) -> Preset? {
        ensurePresetsLoaded()
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 40 else { return nil }
        guard ImageWatermarkValidation.code(params) == nil else { return nil }
        let clamped = ImageWatermarkParams.clamped(params)
        if let idx = presets.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
            presets[idx].params = clamped
            presets[idx].updatedAt = Date()
            let saved = presets[idx]
            DiskStore.save(presets, key: Self.presetsKey)
            return saved
        }
        guard presets.count < 30 else { return nil }
        let preset = Preset(name: name, params: clamped)
        presets.insert(preset, at: 0)
        DiskStore.save(presets, key: Self.presetsKey)
        return preset
    }

    func removePreset(id: UUID) {
        ensurePresetsLoaded()
        presets.removeAll { $0.id == id }
        DiskStore.save(presets, key: Self.presetsKey)
    }

    /// 预设包导入应用（v0.9.49 I-20）：整批替换并留 `.bak`，由服务层负责容量/回读/撤销。
    func replacePresetsForPackApply(_ next: [Preset]) {
        ensurePresetsLoaded()
        presets = next
        DiskStore.saveWithBackup(presets, key: Self.presetsKey)
    }

    // MARK: - Jobs

    static func manifestURL(outputDir: URL) -> URL {
        outputDir.appendingPathComponent("manifest.json")
    }

    static func loadManifest(outputDir: URL) -> Result<ImageBatchWatermarkManifestCore.Manifest, Failure> {
        let url = manifestURL(outputDir: outputDir)
        guard let data = try? Data(contentsOf: url) else { return .failure(.manifestMissing) }
        guard let manifest = ImageBatchWatermarkManifestCore.decode(data) else {
            return .failure(.manifestInvalid("manifest-invalid"))
        }
        return .success(manifest)
    }

    private static func saveManifest(_ manifest: ImageBatchWatermarkManifestCore.Manifest, outputDir: URL) -> Bool {
        let fm = FileManager.default
        guard let data = ImageBatchWatermarkManifestCore.encode(manifest) else { return false }
        let url = manifestURL(outputDir: outputDir)
        do {
            try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
            if let old = try? Data(contentsOf: url) {
                try old.write(to: url.appendingPathExtension("bak"), options: .atomic)
            }
            let temp = outputDir.appendingPathComponent(".manifest-\(UUID().uuidString).tmp")
            try data.write(to: temp, options: .atomic)
            guard (try? Data(contentsOf: temp)) == data else {
                try? fm.removeItem(at: temp)
                return false
            }
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: temp) }
            else { try fm.moveItem(at: temp, to: url) }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func start(folder: URL, params: ImageWatermarkParams,
               conversationID: UUID?, traceID: UUID? = nil) -> Result<UUID, Failure> {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir),
              isDir.boolValue else { return .failure(.invalidFolder) }
        if let code = ImageWatermarkValidation.code(params) {
            return .failure(.invalidParams(code))
        }
        let resolved = folder.standardizedFileURL
        let outDir = ImageBatchWatermarkCore.outputDir(for: resolved)
        let sourceFiles = ImageBatchEditCore.inputFiles(in: resolved, recursive: true)
        guard !sourceFiles.isEmpty else { return .failure(.noImageFiles) }
        guard sourceFiles.count <= ImageBatchWatermarkManifestCore.maxItems else {
            return .failure(.invalidParams("too-many-files"))
        }
        guard let jobID = Self.startJob(folder: resolved, params: params,
                                        conversationID: conversationID, traceID: traceID) else {
            return .failure(.invalidJob)
        }
        // 运行中也能从任务详情/桥读取 manifest（否则要等 finish 才有 artifactURL）。
        JobStore.shared.update(jobID, artifactURL: outDir.path)
        let manifest = ImageBatchWatermarkManifestCore.makeManifest(
            folder: resolved, outputDir: outDir,
            operation: params, jobID: jobID, sourceFiles: sourceFiles, folderRoot: resolved)
        guard Self.saveManifest(manifest, outputDir: outDir) else {
            JobStore.shared.finish(jobID, state: .failed,
                                   detail: String(localized: "Could not write the manifest."),
                                   error: Failure.writeFailed.localizedDescription)
            return .failure(.writeFailed)
        }
        launch(jobID: jobID, manifest: manifest, indices: Array(manifest.items.indices),
               conversationID: conversationID)
        return .success(jobID)
    }

    private static func startJob(folder: URL, params: ImageWatermarkParams,
                                 conversationID: UUID?, traceID: UUID?) -> UUID? {
        let jobID = JobStore.shared.start(
            title: String(localized: "Batch watermark \(folder.lastPathComponent)"),
            kind: .office,
            detail: String(localized: "Starting…"),
            source: "image-batch-watermark",
            conversationID: conversationID, traceID: traceID)
        return jobID
    }

    private func launch(jobID: UUID, manifest: ImageBatchWatermarkManifestCore.Manifest,
                        indices: [Int], conversationID: UUID?) {
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            var current = manifest
            let folder = URL(fileURLWithPath: current.folder)
            let outDir = ImageBatchWatermarkCore.outputDir(for: folder)
            let total = max(1, indices.count)
            for (offset, index) in indices.enumerated() {
                guard current.items.indices.contains(index) else { continue }
                if Task.isCancelled { break }
                if Task.isCancelled || cancelledJobs.contains(jobID)
                    || JobStore.shared.job(id: jobID)?.state != .running {
                    if current.items.indices.contains(index), current.items[index].state == .pending {
                        current.items[index].state = .cancelled
                    }
                    break
                }
                let item = current.items[index]
                let srcURL = folder.appendingPathComponent(item.sourceRelativePath)
                JobStore.shared.update(
                    jobID,
                    detail: "\(offset + 1)/\(indices.count) · \(srcURL.lastPathComponent)",
                    progress: Double(offset) / Double(total))
                current.items[index].attempts += 1
                current.items[index].lastAttemptAt = Date()
                if ImageBatchWatermarkManifestCore.overrideValidationCode(for: current.items[index]) != nil {
                    current.items[index].state = .failed
                    current.items[index].errorCode = "invalid-override"
                } else {
                    let effective = ImageBatchWatermarkManifestCore.effectiveParams(for: current.items[index],
                                                                                    manifest: current)
                    let outcome = Self.processOne(source: srcURL, outDir: outDir, params: effective,
                                                  attempt: current.items[index].attempts)
                    if let rel = outcome.output {
                        current.items[index].state = .done
                        current.items[index].outputRelativePath = rel
                        current.items[index].errorCode = nil
                    } else {
                        current.items[index].state = .failed
                        current.items[index].errorCode = outcome.error ?? "write-failed"
                        if current.items[index].attempts >= ImageBatchWatermarkManifestCore.maxAttempts {
                            current.items[index].errorCode = "attempt-limit"
                        }
                    }
                }
                ImageBatchWatermarkManifestCore.updatedSummary(&current)
                _ = Self.saveManifest(current, outputDir: outDir)
                await waitIfHeld(jobID)
            }
            let wasCancelled = Task.isCancelled || cancelledJobs.contains(jobID)
            if wasCancelled {
                for idx in current.items.indices where current.items[idx].state == .pending {
                    current.items[idx].state = .cancelled
                }
            }
            ImageBatchWatermarkManifestCore.updatedSummary(&current)
            _ = Self.saveManifest(current, outputDir: outDir)
            let summary = current.summary
            let state: JobRecord.State = wasCancelled ? .cancelled : (summary.done == 0 ? .failed : .done)
            JobStore.shared.finish(
                jobID, state: state,
                detail: String(localized: "\(summary.done)/\(summary.total) watermarked") + (summary.failed > 0 ? String(localized: " · \(summary.failed) failed") : ""),
                receipt: String(localized: "Batch watermark: \(summary.done) done, \(summary.failed) failed, \(summary.cancelled) cancelled"),
                artifactURL: outDir.path,
                error: state == .failed ? String(localized: "All watermarks failed") : nil)
            cancelledJobs.remove(jobID)
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            await MainActor.run { _ = self.tasks.removeValue(forKey: jobID) }
        }
        tasks[jobID] = task
    }

    private static func processOne(source: URL, outDir: URL,
                                   params: ImageWatermarkParams,
                                   attempt: Int) -> (output: String?, error: String?) {
        guard let original = ImageTransforms.load(from: source) else { return (nil, "load-failed") }
        guard let output = ImageWatermarkRenderer.render(original, params: params) else {
            return (nil, "watermark-render-failed")
        }
        let dest = ImageBatchWatermarkCore.outputURL(for: source, in: outDir)
        do {
            try ImageTransforms.save(output, to: dest)
            let rel = ImageBatchWatermarkManifestCore.relativePath(of: dest, in: outDir)
            return (rel, nil)
        } catch {
            return (nil, "write-failed")
        }
    }

    @discardableResult
    func cancel(jobID: UUID) -> Bool {
        guard tasks[jobID] != nil else { return false }
        cancelledJobs.insert(jobID)
        ImageBatchWatermarkHold.shared.release(jobID)
        return true
    }

    private func waitIfHeld(_ jobID: UUID) async {
        while ImageBatchWatermarkHold.shared.isHeld(jobID) {
            if Task.isCancelled || cancelledJobs.contains(jobID) { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// 逐图参数覆盖（v0.9.51 I-22）：仅作业非运行态可编辑；done 项只读。
    private func editableManifestView(jobID: UUID) -> Result<ManifestView, Failure> {
        guard let job = JobStore.shared.job(id: jobID),
              job.source == "image-batch-watermark",
              let artifact = job.artifactURL, !artifact.isEmpty else {
            return .failure(.invalidJob)
        }
        guard !job.state.isActive, tasks[jobID] == nil else { return .failure(.jobActive) }
        let outDir = URL(fileURLWithPath: artifact)
        switch Self.loadManifest(outputDir: outDir) {
        case .failure(let error): return .failure(error)
        case .success(let manifest): return .success(ManifestView(manifest: manifest, outputDir: outDir))
        }
    }

    private static func mapOverrideFailure(_ failure: ImageBatchWatermarkManifestCore.OverrideFailure)
        -> Failure {
        switch failure {
        case .itemNotFound: return .itemNotFound
        case .itemDone: return .itemDone
        case .jobActive: return .jobActive
        case .invalidOverride(let code): return .invalidOverride(code)
        case .invalidParams(let code): return .invalidParams(code)
        }
    }

    @discardableResult
    func setOverride(jobID: UUID, itemID: UUID, params: ImageWatermarkParams?) -> Result<Void, Failure> {
        let view: ManifestView
        switch editableManifestView(jobID: jobID) {
        case .failure(let error): return .failure(error)
        case .success(let value): view = value
        }
        var manifest = view.manifest
        switch ImageBatchWatermarkManifestCore.setOverride(itemID: itemID, params: params, in: &manifest) {
        case .failure(let error): return .failure(Self.mapOverrideFailure(error))
        case .success:
            guard Self.saveManifest(manifest, outputDir: view.outputDir) else {
                return .failure(.writeFailed)
            }
            return .success(())
        }
    }

    @discardableResult
    func clearOverride(jobID: UUID, itemID: UUID) -> Result<Void, Failure> {
        let view: ManifestView
        switch editableManifestView(jobID: jobID) {
        case .failure(let error): return .failure(error)
        case .success(let value): view = value
        }
        var manifest = view.manifest
        switch ImageBatchWatermarkManifestCore.clearOverride(itemID: itemID, in: &manifest) {
        case .failure(let error): return .failure(Self.mapOverrideFailure(error))
        case .success:
            guard Self.saveManifest(manifest, outputDir: view.outputDir) else {
                return .failure(.writeFailed)
            }
            return .success(())
        }
    }

    @discardableResult
    func clearAllOverrides(jobID: UUID) -> Result<Int, Failure> {
        let view: ManifestView
        switch editableManifestView(jobID: jobID) {
        case .failure(let error): return .failure(error)
        case .success(let value): view = value
        }
        var manifest = view.manifest
        let count = ImageBatchWatermarkManifestCore.clearAllOverrides(in: &manifest)
        guard count > 0 else { return .success(0) }
        guard Self.saveManifest(manifest, outputDir: view.outputDir) else {
            return .failure(.writeFailed)
        }
        return .success(count)
    }

    @discardableResult
    func updateBaseOperation(jobID: UUID, params: ImageWatermarkParams) -> Result<Int, Failure> {
        let view: ManifestView
        switch editableManifestView(jobID: jobID) {
        case .failure(let error): return .failure(error)
        case .success(let value): view = value
        }
        var manifest = view.manifest
        switch ImageBatchWatermarkManifestCore.setBaseOperation(params, in: &manifest) {
        case .failure(let error): return .failure(Self.mapOverrideFailure(error))
        case .success(let affected):
            guard Self.saveManifest(manifest, outputDir: view.outputDir) else {
                return .failure(.writeFailed)
            }
            return .success(affected)
        }
    }

    @discardableResult
    func retryFailed(jobID: UUID) -> Result<RetryOutcome, Failure> {
        guard let job = JobStore.shared.job(id: jobID), job.source == "image-batch-watermark" else {
            return .failure(.invalidJob)
        }
        guard !job.state.isActive else { return .failure(.jobActive) }
        guard let outputPath = job.artifactURL, !outputPath.isEmpty else {
            return .failure(.manifestMissing)
        }
        let outDir = URL(fileURLWithPath: outputPath)
        let manifest: ImageBatchWatermarkManifestCore.Manifest
        switch Self.loadManifest(outputDir: outDir) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        let indices = ImageBatchWatermarkManifestCore.failedIndices(manifest)
        guard !indices.isEmpty else { return .failure(.noFailedItems) }
        var next = manifest
        for idx in indices where next.items[idx].attempts >= ImageBatchWatermarkManifestCore.maxAttempts {
            return .failure(.manifestInvalid("attempt-limit"))
        }
        guard let newJobID = Self.startJob(folder: URL(fileURLWithPath: manifest.folder),
                                           params: manifest.operation,
                                           conversationID: job.conversationID,
                                           traceID: job.traceID ?? jobID) else {
            return .failure(.invalidJob)
        }
        JobStore.shared.update(newJobID, artifactURL: outDir.path)
        for idx in indices { next.items[idx].state = .pending }
        next.jobID = newJobID
        ImageBatchWatermarkManifestCore.updatedSummary(&next)
        guard Self.saveManifest(next, outputDir: outDir) else { return .failure(.writeFailed) }
        launch(jobID: newJobID, manifest: next, indices: indices,
               conversationID: job.conversationID)
        return .success(RetryOutcome(jobID: newJobID, retried: indices.count))
    }
}

/// DEBUG/E2E 批量水印暂停门闩（处理下一项前挂起；10s 自动放行，v0.9.48 I-19）。
final class ImageBatchWatermarkHold: @unchecked Sendable {
    static let shared = ImageBatchWatermarkHold()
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
