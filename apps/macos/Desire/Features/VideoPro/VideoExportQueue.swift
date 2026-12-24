import Combine
import Foundation

/// 导出队列（v0.8.89；v0.9.33 V-04 增失败诊断与局部重试；v0.9.53 V-25 增持久化与重启中断标记）：
/// 多个导出任务**串行**执行（AVAssetWriter 并跑会互相抢编码器），每个任务一条
/// JobStore 台账；统一走 `VideoExportAttempt` 临时文件→回读校验→原子落盘。
/// 队列与重试负载持久化到 `storage/video.exportQueue.json`（上限 20 条/单负载 1.5MB）；
/// 重启时 `queued`/`running` 标 `interrupted`（**不自动重跑**），可显式 `requeue`；已成功的段不重跑。
@MainActor
final class VideoExportQueue: ObservableObject {
    static let shared = VideoExportQueue()
    static let storageKey = "video.exportQueue"

    struct Entry: Identifiable {
        let id: UUID          // JobStore job id
        let title: String
        let destination: URL
        var state: String     // queued | running | done | failed | cancelled | interrupted
        var progress: Double? = nil
        var errorCode: String? = nil
        var stage: String? = nil
        var guidance: String? = nil
        var retryable: Bool? = nil
        var issues: [String]? = nil
        var attempts: Int = 1
        var retryOf: UUID? = nil
        var retriedBy: UUID? = nil
        var verified: Bool = false
        var rangeStart: Double? = nil
        var rangeEnd: Double? = nil
        var presetName: String = ""
        var payloadOmitted: Bool = false

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "job": id.uuidString,
                "name": title,
                "state": state,
                "path": destination.path,
                "attempts": attempts,
                "verified": verified,
                "progress": progress ?? 0,
                "errorCode": errorCode ?? "",
                "stage": stage ?? "",
                "guidance": guidance ?? "",
                "retryable": retryable ?? false,
                "presetName": presetName,
                "payloadOmitted": payloadOmitted,
            ]
            out["retryOf"] = retryOf?.uuidString ?? NSNull()
            out["retriedBy"] = retriedBy?.uuidString ?? NSNull()
            if let issues, !issues.isEmpty { out["issues"] = issues }
            if let rangeStart, let rangeEnd {
                out["range"] = ["start": rangeStart, "end": rangeEnd]
            } else {
                out["range"] = NSNull()
            }
            return out
        }
    }

    enum RetryError: String, Error {
        case invalidJob = "invalid-job"
        case jobNotFound = "job-not-found"
        case retryUnavailable = "retry-unavailable"
        case requeueUnavailable = "requeue-unavailable"

        var message: String {
            switch self {
            case .invalidJob: return String(localized: "Retry needs a valid job id.")
            case .jobNotFound: return String(localized: "No export queue entry with that job id.")
            case .retryUnavailable:
                return String(localized: "Only a failed export with saved parameters can be retried.")
            case .requeueUnavailable:
                return String(localized: "This export cannot be requeued (it was interrupted or cancelled without saved parameters).")
            }
        }
    }

    private struct Payload {
        let project: TimelineCore.Project
        let preset: VideoExportPreset
        let destination: URL
        let range: (start: Double, end: Double)?
    }

    @Published private(set) var entries: [Entry] = []
    /// v0.9.53 V-25：启动加载时持久化文件损坏的提示（`corrupt-export-queue`）。
    @Published private(set) var loadWarning: String?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var payloads: [UUID: Payload] = [:]
    private let gate = AsyncGate()

    private init() {
        loadPersisted()
    }

    /// 测试夹具：清空内存并移除持久化文件。
    func resetForTesting() {
        for (_, task) in tasks { task.cancel() }
        tasks.removeAll()
        entries.removeAll()
        payloads.removeAll()
        loadWarning = nil
        DiskStore.remove(key: Self.storageKey)
    }

    // MARK: - Persistence (v0.9.53 V-25)

    private static func persistedPreset(_ preset: VideoExportPreset) -> VideoExportQueueCore.PersistedPreset {
        VideoExportQueueCore.PersistedPreset(
            name: preset.name, codec: preset.codec.rawValue, height: preset.height,
            frameRate: preset.frameRate, videoBitrateKbps: preset.videoBitrateKbps,
            audioBitrateKbps: preset.audioBitrateKbps)
    }

    private static func preset(from persisted: VideoExportQueueCore.PersistedPreset) -> VideoExportPreset {
        VideoExportPreset(
            name: persisted.name,
            codec: VideoExportPreset.Codec(rawValue: persisted.codec) ?? .h264,
            height: persisted.height,
            frameRate: persisted.frameRate,
            videoBitrateKbps: persisted.videoBitrateKbps,
            audioBitrateKbps: persisted.audioBitrateKbps)
    }

    private func loadPersisted() {
        // 主文件损坏时回退 .json.bak；都坏才标 corrupt-export-queue（文件不存在则静默）。
        let mainData = DiskStore.loadRawData(key: Self.storageKey)
        var decoded: VideoExportQueueCore.PersistedFile? = nil
        if let mainData {
            if case .success(let file) = VideoExportQueueCore.decode(mainData) {
                decoded = file
            }
        }
        if decoded == nil, let backupData = DiskStore.loadRawDataBackup(key: Self.storageKey) {
            if case .success(let file) = VideoExportQueueCore.decode(backupData) {
                decoded = file
                loadWarning = nil
            }
        }
        guard let file = decoded else {
            if mainData != nil {
                loadWarning = "corrupt-export-queue"
            }
            return
        }
        let loaded = VideoExportQueueCore.applyLoad(file)
            let decoder = JSONDecoder()
            var restoredEntries: [Entry] = []
            var restoredPayloads: [UUID: Payload] = [:]
            for raw in loaded.entries {
                let dest = URL(fileURLWithPath: raw.destination)
                var entry = Entry(id: raw.id, title: raw.title, destination: dest,
                                  state: raw.state, progress: raw.progress,
                                  errorCode: raw.errorCode, stage: raw.stage,
                                  guidance: raw.guidance, retryable: raw.retryable,
                                  issues: raw.issues, attempts: raw.attempts,
                                  retryOf: raw.retryOf, retriedBy: raw.retriedBy,
                                  verified: raw.verified, rangeStart: raw.rangeStart,
                                  rangeEnd: raw.rangeEnd, presetName: raw.presetName,
                                  payloadOmitted: raw.payloadOmitted)
                if let persisted = loaded.payloads[raw.id.uuidString] {
                    if let json = persisted.projectJSON,
                       let projectData = json.data(using: .utf8),
                       let project = try? decoder.decode(TimelineCore.Project.self, from: projectData) {
                        let preset = Self.preset(from: persisted.preset)
                        let range: (start: Double, end: Double)? = {
                            if let s = persisted.rangeStart, let e = persisted.rangeEnd { return (s, e) }
                            return nil
                        }()
                        restoredPayloads[raw.id] = Payload(
                            project: project, preset: preset,
                            destination: URL(fileURLWithPath: persisted.destination),
                            range: range)
                    } else if raw.state != "done" {
                        entry.payloadOmitted = true
                    }
                } else if raw.state != "done" {
                    entry.payloadOmitted = true
                }
                restoredEntries.append(entry)
            }
            // Best-effort cleanup of this job's hidden partial file for interrupted entries.
            let fm = FileManager.default
            for entry in restoredEntries where entry.state == "interrupted" {
                let dest = entry.destination
                let ext = dest.pathExtension
                let suffix = ext.isEmpty ? "partial" : "partial.\(ext)"
                let jobPrefix = String(entry.id.uuidString.prefix(8))
                let hidden = ".\(dest.lastPathComponent).\(jobPrefix).\(suffix)"
                let partial = dest.deletingLastPathComponent().appendingPathComponent(hidden)
                if fm.fileExists(atPath: partial.path) {
                    try? fm.removeItem(at: partial)
                }
            }
        entries = restoredEntries
        payloads = restoredPayloads
        if loaded.changed || !loaded.warnings.isEmpty {
            persist()
        }
    }

    private func persistedEntry(_ entry: Entry, omitted: Bool) -> VideoExportQueueCore.PersistedEntry {
        VideoExportQueueCore.PersistedEntry(
            id: entry.id, title: entry.title, destination: entry.destination.path,
            state: entry.state, progress: entry.progress, errorCode: entry.errorCode,
            stage: entry.stage, guidance: entry.guidance, retryable: entry.retryable,
            issues: entry.issues, attempts: entry.attempts, retryOf: entry.retryOf,
            retriedBy: entry.retriedBy, verified: entry.verified,
            rangeStart: entry.rangeStart, rangeEnd: entry.rangeEnd,
            presetName: entry.presetName, payloadOmitted: omitted)
    }

    private func persist() {
        let encoder = JSONEncoder()
        var persistedPayloads: [String: VideoExportQueueCore.PersistedPayload] = [:]
        var omittedIDs = Set<UUID>()
        for (id, payload) in payloads {
            var projectJSON: String? = nil
            if let data = try? encoder.encode(payload.project),
               let text = String(data: data, encoding: .utf8),
               text.utf8.count <= VideoExportQueueCore.maxPayloadBytes {
                projectJSON = text
            }
            let sanitized = VideoExportQueueCore.sanitizePayload(
                projectJSON: projectJSON, preset: Self.persistedPreset(payload.preset),
                destination: payload.destination.path,
                rangeStart: payload.range?.start, rangeEnd: payload.range?.end)
            persistedPayloads[id.uuidString] = sanitized.payload
            if sanitized.omitted {
                omittedIDs.insert(id)
            }
        }
        var persistedEntries: [VideoExportQueueCore.PersistedEntry] = []
        for entry in entries {
            let omitted = omittedIDs.contains(entry.id)
                || (entry.state != "done" && payloads[entry.id] == nil)
                || entry.payloadOmitted
            persistedEntries.append(persistedEntry(entry, omitted: omitted))
        }
        let file = VideoExportQueueCore.buildFile(entries: persistedEntries,
                                                  payloads: persistedPayloads, now: Date())
        guard let data = VideoExportQueueCore.encode(file) else { return }
        DiskStore.saveRawDataWithBackup(data, key: Self.storageKey)
    }

    // MARK: - Enqueue / Retry / Requeue / Clear

    /// 入队，立刻返回 job id（JobStore 台账同步建立）。
    @discardableResult
    func enqueue(project: TimelineCore.Project, preset: VideoExportPreset,
                 destination: URL, range: (start: Double, end: Double)? = nil) -> UUID {
        let job = JobStore.shared.start(
            title: String(localized: "Export: \(destination.lastPathComponent)"),
            kind: .media, detail: preset.name, source: "videopro")
        entries.append(Entry(id: job, title: destination.lastPathComponent,
                             destination: destination, state: "queued",
                             rangeStart: range?.start, rangeEnd: range?.end,
                             presetName: preset.name))
        let payload = Payload(project: project, preset: preset,
                              destination: destination, range: range)
        payloads[job] = payload
        persist()
        startTask(job: job, payload: payload)
        return job
    }

    /// 只重试失败的导出项：创建新 Job（retryOf 原 job + 复制 traceID），同目标/区间
    /// 串行重跑；已完成/运行中/取消/已重试/无负载一律返回稳定错误，不重跑已成功段。
    func retry(jobID: UUID) -> Result<UUID, RetryError> {
        guard let index = entries.firstIndex(where: { $0.id == jobID }) else {
            return .failure(.jobNotFound)
        }
        let entry = entries[index]
        guard entry.state == "failed" else { return .failure(.retryUnavailable) }
        guard entry.retriedBy == nil, let payload = payloads[jobID] else {
            return .failure(.retryUnavailable)
        }
        let original = JobStore.shared.job(id: jobID)
        let newJob = JobStore.shared.start(
            title: String(localized: "Export: \(payload.destination.lastPathComponent)"),
            kind: .media, detail: payload.preset.name, source: "videopro",
            retryOf: jobID, traceID: original?.traceID ?? jobID)
        entries[index].retriedBy = newJob
        payloads.removeValue(forKey: jobID)
        var next = Entry(id: newJob, title: entry.title,
                         destination: payload.destination, state: "queued",
                         rangeStart: payload.range?.start, rangeEnd: payload.range?.end,
                         presetName: payload.preset.name)
        next.retryOf = jobID
        entries.append(next)
        payloads[newJob] = payload
        persist()
        startTask(job: newJob, payload: payload)
        return .success(newJob)
    }

    /// 重排一个被中断或取消的导出（v0.9.53 V-25）：新 Job（retryOf 原 job），需有
    /// 持久化负载。`failed` 仍走 `retry`（语义不同）；已重排/已成功拒绝。
    func requeue(jobID: UUID) -> Result<UUID, RetryError> {
        guard let index = entries.firstIndex(where: { $0.id == jobID }) else {
            return .failure(.jobNotFound)
        }
        let entry = entries[index]
        guard entry.state == "interrupted" || entry.state == "cancelled" else {
            return .failure(.requeueUnavailable)
        }
        guard entry.retriedBy == nil, let payload = payloads[jobID] else {
            return .failure(.requeueUnavailable)
        }
        let original = JobStore.shared.job(id: jobID)
        let newJob = JobStore.shared.start(
            title: String(localized: "Export: \(payload.destination.lastPathComponent)"),
            kind: .media, detail: payload.preset.name, source: "videopro",
            retryOf: jobID, traceID: original?.traceID ?? jobID)
        entries[index].retriedBy = newJob
        payloads.removeValue(forKey: jobID)
        var next = Entry(id: newJob, title: entry.title,
                         destination: payload.destination, state: "queued",
                         rangeStart: payload.range?.start, rangeEnd: payload.range?.end,
                         presetName: payload.preset.name)
        next.retryOf = jobID
        entries.append(next)
        payloads[newJob] = payload
        persist()
        startTask(job: newJob, payload: payload)
        return .success(newJob)
    }

    /// 移除已完成/已取消的记录（不删产物文件与 JobStore 台账）。返回移除条数。
    @discardableResult
    func clearFinished() -> Int {
        let removedIDs = entries.filter { $0.state == "done" || $0.state == "cancelled" }.map(\.id)
        guard !removedIDs.isEmpty else { return 0 }
        for id in removedIDs { payloads.removeValue(forKey: id) }
        entries.removeAll { $0.state == "done" || $0.state == "cancelled" }
        persist()
        return removedIDs.count
    }

    func payloadAvailable(for jobID: UUID) -> Bool {
        payloads[jobID] != nil
            && !(entries.first(where: { $0.id == jobID })?.payloadOmitted ?? false)
    }

    /// 取消（排队中 / 运行中都行；运行中的管线会清理临时文件，目标不产生/不覆盖）。
    /// v0.9.53 V-25：取消后保留内存 payload 以支持 `requeue`（未完成重试不丢参数）。
    func cancel(_ job: UUID) {
        tasks[job]?.cancel()
    }

    private func startTask(job: UUID, payload: Payload) {
        let task = Task { [weak self] in
            await self?.gate.acquire()
            defer { self?.gate.release() }
            guard let self else { return }
            if Task.isCancelled {
                JobStore.shared.finish(job, state: .cancelled)
                let failure = VideoExportDiagnosis.classify(CancellationError())
                self.finishFailure(job, state: "cancelled", failure: failure)
                self.tasks[job] = nil
                self.persist()
                return
            }
            self.update(job) {
                $0.state = "running"
                $0.progress = 0
            }
            self.persist()
            do {
                // 进度按 5% 步进节流（逐帧 Task 会淹没主队列）。
                let throttle = ProgressThrottle()
                _ = try await VideoExportAttempt.run(
                    project: payload.project, preset: payload.preset,
                    destination: payload.destination, targetHeight: nil,
                    forceAudioOnly: false, range: payload.range, jobID: job,
                    progress: { fraction in
                        guard throttle.shouldEmit(fraction) else { return }
                        Task { @MainActor in
                            self.update(job) { $0.progress = fraction }
                        }
                    })
                JobStore.shared.finish(job, state: .done,
                                       detail: payload.destination.lastPathComponent,
                                       artifactURL: payload.destination.path)
                self.update(job) {
                    $0.state = "done"
                    $0.progress = 1
                    $0.verified = true
                    $0.errorCode = nil
                    $0.stage = nil
                    $0.guidance = nil
                    $0.retryable = nil
                    $0.issues = nil
                }
                self.payloads.removeValue(forKey: job)
                self.persist()
            } catch {
                if error is CancellationError {
                    JobStore.shared.finish(job, state: .cancelled)
                    let failure = VideoExportDiagnosis.classify(CancellationError())
                    self.finishFailure(job, state: "cancelled", failure: failure)
                } else {
                    let failure = VideoExportDiagnosis.classify(error)
                    JobStore.shared.finish(job, state: .failed,
                                           error: error.localizedDescription)
                    self.finishFailure(job, state: "failed", failure: failure)
                }
                self.persist()
            }
            self.tasks[job] = nil
        }
        tasks[job] = task
    }

    private func finishFailure(_ job: UUID, state: String,
                               failure: VideoExportDiagnosisCore.Failure) {
        update(job) {
            $0.state = state
            $0.verified = false
            $0.errorCode = failure.code.rawValue
            $0.stage = failure.stage.rawValue
            $0.guidance = failure.guidance.rawValue
            $0.retryable = failure.retryable
            $0.issues = failure.issues.isEmpty ? nil : failure.issues.map(\.rawValue)
        }
    }

    private func update(_ job: UUID, _ change: (inout Entry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == job }) else { return }
        change(&entries[index])
    }
}


/// 进度节流（每 5% 一次；Sendable 由锁保护）。
nonisolated final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1

    func shouldEmit(_ fraction: Double) -> Bool {
        let step = Int((min(1, max(0, fraction)) * 20).rounded())
        lock.lock()
        defer { lock.unlock() }
        guard step != last else { return false }
        last = step
        return true
    }
}
