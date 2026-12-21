import Combine
import Foundation

/// 导出队列（v0.8.89；v0.9.33 V-04 增失败诊断与局部重试）：
/// 多个导出任务**串行**执行（AVAssetWriter 并跑会互相抢编码器），每个任务一条
/// JobStore 台账；统一走 `VideoExportAttempt` 临时文件→回读校验→原子落盘。
/// 队列与重试负载只在内存（重启不保留），已成功的段不重跑。
@MainActor
final class VideoExportQueue: ObservableObject {
    static let shared = VideoExportQueue()

    struct Entry: Identifiable {
        let id: UUID          // JobStore job id
        let title: String
        let destination: URL
        var state: String     // queued | running | done | failed | cancelled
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

        var message: String {
            switch self {
            case .invalidJob: return String(localized: "Retry needs a valid job id.")
            case .jobNotFound: return String(localized: "No export queue entry with that job id.")
            case .retryUnavailable:
                return String(localized: "Only a failed export with saved parameters can be retried.")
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
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var payloads: [UUID: Payload] = [:]
    private let gate = AsyncGate()

    private init() {}

    /// 入队，立刻返回 job id（JobStore 台账同步建立）。
    @discardableResult
    func enqueue(project: TimelineCore.Project, preset: VideoExportPreset,
                 destination: URL, range: (start: Double, end: Double)? = nil) -> UUID {
        let job = JobStore.shared.start(
            title: String(localized: "Export: \(destination.lastPathComponent)"),
            kind: .media, detail: preset.name, source: "videopro")
        entries.append(Entry(id: job, title: destination.lastPathComponent,
                             destination: destination, state: "queued",
                             rangeStart: range?.start, rangeEnd: range?.end))
        let payload = Payload(project: project, preset: preset,
                              destination: destination, range: range)
        payloads[job] = payload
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
                         rangeStart: payload.range?.start, rangeEnd: payload.range?.end)
        next.retryOf = jobID
        entries.append(next)
        payloads[newJob] = payload
        startTask(job: newJob, payload: payload)
        return .success(newJob)
    }

    /// 取消（排队中 / 运行中都行；运行中的管线会清理临时文件，目标不产生/不覆盖）。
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
                return
            }
            self.update(job) {
                $0.state = "running"
                $0.progress = 0
            }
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
        if state == "cancelled" { payloads.removeValue(forKey: job) }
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
