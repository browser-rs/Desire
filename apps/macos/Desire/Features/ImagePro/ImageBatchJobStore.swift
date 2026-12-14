import Combine
import Foundation

/// 图片批处理后台 Job（v0.8.88 批 3 件 5）：文件夹动作回放不再卡 UI——
/// 逐张建文档、依序回放、导出，进度/取消/失败清单/manifest/完成通知齐备。
/// 与 `JobStore` 双写（统一作业视图），自己保存 ImagePro 专属明细。
@MainActor
final class ImageBatchJobStore: ObservableObject {
    static let shared = ImageBatchJobStore()

    struct Job: Identifiable {
        let id: UUID
        let jobID: UUID
        let folder: String
        let output: String
        var status: String = "running"   // running|done|cancelled|failed
        var total: Int = 0
        var processed: Int = 0
        var failures: [String] = []
        var skippedSteps: Int = 0
        var startedAt = Date()
        var manifestPath: String?
        var cancelRequested = false
    }

    struct Manifest: Codable {
        var version = 1
        var folder: String
        var output: String
        var processed: Int
        var total: Int
        var failures: [String]
        var skippedSteps: Int
        var files: [String]
    }

    @Published private(set) var jobs: [Job] = []
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private init() {}

    func job(id: String) -> Job? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        return jobs.first { $0.id == uuid }
    }

    /// 启动；立刻返回 job id。steps 为空时拒绝（避免空跑）。
    @discardableResult
    func start(folder: URL, output: URL, steps: [[String: Any]],
               format: String = "png", limit: Int = 500) -> String? {
        guard steps.isEmpty == false else { return nil }
        let id = UUID()
        let jobID = JobStore.shared.start(
            title: String(localized: "Image Actions"),
            kind: .other,
            detail: folder.lastPathComponent,
            source: "ImagePro")
        var job = Job(id: id, jobID: jobID,
                      folder: folder.path, output: output.path)
        job.manifestPath = output.appendingPathComponent("manifest.json").path
        jobs.insert(job, at: 0)
        tasks[id] = Task { @MainActor [weak self] in
            await self?.run(jobID: id, folder: folder, output: output,
                             steps: steps, format: format, limit: limit)
        }
        return id.uuidString
    }

    func cancel(id: String) {
        guard let jobID = UUID(uuidString: id),
              let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[index].cancelRequested = true
        tasks[jobID]?.cancel()
    }

    private func run(jobID: UUID, folder: URL, output: URL,
                     steps: [[String: Any]], format: String, limit: Int) async {
        let extensions: Set<String> = ["png", "jpg", "jpeg", "tif", "tiff",
                                       "heic", "psd"]
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)) ?? []
        let files = entries
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .prefix(max(1, min(limit, 500)))
        guard files.isEmpty == false else {
            finish(jobID: jobID, status: "failed",
                   error: String(localized: "No image files in folder"))
            return
        }
        try? FileManager.default.createDirectory(at: output,
                                                 withIntermediateDirectories: true)
        update(jobID: jobID) { $0.total = files.count }
        var failures: [String] = []
        var outputs: [String] = []
        var skipped = 0
        for (index, file) in files.enumerated() {
            if let job = job(id: jobID.uuidString), job.cancelRequested {
                writeManifest(jobID: jobID, folder: folder, output: output,
                              processed: outputs.count, total: files.count,
                              failures: failures, skipped: skipped, files: outputs)
                finish(jobID: jobID, status: "cancelled")
                return
            }
            guard let image = ImageTransforms.load(from: file) else {
                failures.append(file.lastPathComponent)
                continue
            }
            let document = ImageEditorDocument(image: image,
                                               name: file.lastPathComponent)
            for step in steps where ImageActionReplay.apply(step, to: document) == false {
                skipped += 1
            }
            guard let composite = document.composite() else {
                failures.append(file.lastPathComponent)
                continue
            }
            let exported = document.croppedForExport(composite)
            let outURL = output.appendingPathComponent(
                file.deletingPathExtension().lastPathComponent + "." + format)
            do {
                try ImageTransforms.save(exported, to: outURL,
                                         options: .default, sourceProperties: nil)
                outputs.append(outURL.path)
            } catch {
                failures.append(file.lastPathComponent)
            }
            update(jobID: jobID) {
                $0.processed = outputs.count
                $0.failures = failures
                $0.skippedSteps = skipped
            }
            JobStore.shared.update(
                (job(id: jobID.uuidString)?.jobID) ?? jobID,
                progress: Double(index + 1) / Double(files.count))
            await Task.yield()
        }
        writeManifest(jobID: jobID, folder: folder, output: output,
                      processed: outputs.count, total: files.count,
                      failures: failures, skipped: skipped, files: outputs)
        finish(jobID: jobID,
               status: failures.isEmpty ? "done" : "failed",
               error: failures.isEmpty
                   ? nil
                   : String(localized: "\(failures.count) file(s) failed"))
    }

    private func update(jobID: UUID, _ change: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        change(&jobs[index])
    }

    private func writeManifest(jobID: UUID, folder: URL, output: URL,
                               processed: Int, total: Int,
                               failures: [String], skipped: Int, files: [String]) {
        let manifest = Manifest(folder: folder.path, output: output.path,
                                processed: processed, total: total,
                                failures: failures, skippedSteps: skipped,
                                files: files)
        if let data = try? JSONEncoder().encode(manifest) {
            try? data.write(to: output.appendingPathComponent("manifest.json"))
        }
    }

    private func finish(jobID: UUID, status: String, error: String? = nil) {
        update(jobID: jobID) { $0.status = status }
        tasks[jobID] = nil
        let job = job(id: jobID.uuidString)
        JobStore.shared.finish(
            job?.jobID ?? jobID,
            state: status == "done" ? .done : (status == "cancelled" ? .cancelled : .failed),
            detail: "\(job?.processed ?? 0)/\(job?.total ?? 0)",
            artifactURL: job?.output,
            error: error)
        if status == "done" || status == "failed" {
            ProactiveNotificationStore.shared.deliverJob(
                title: String(localized: "Image Actions"),
                body: status == "done"
                    ? String(localized: "Processed \(job?.processed ?? 0) image(s)")
                    : String(localized: "\(job?.failures.count ?? 0) file(s) failed"),
                tier: status == "done" ? .routine : .urgent,
                jobID: job?.jobID ?? jobID,
                artifact: job?.output)
        }
    }
}
