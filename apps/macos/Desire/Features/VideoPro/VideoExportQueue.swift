import Combine
import Foundation

/// 导出队列（v0.8.89）：多个导出任务**串行**执行（AVAssetWriter 并跑会互相抢编码器），
/// 每个任务一条 JobStore 台账；可取消（不产生残件）。任务按入队顺序执行。
@MainActor
final class VideoExportQueue: ObservableObject {
    static let shared = VideoExportQueue()

    struct Entry: Identifiable {
        let id: UUID          // JobStore job id
        let title: String
        let destination: URL
        var state: String     // queued | running | done | failed | cancelled
    }

    @Published private(set) var entries: [Entry] = []
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private let gate = AsyncGate()

    private init() {}

    /// 入队，立刻返回 job id（JobStore 台账同步建立）。
    @discardableResult
    func enqueue(project: TimelineCore.Project, preset: VideoExportPreset,
                 destination: URL, range: (start: Double, end: Double)? = nil) -> UUID {
        let job = JobStore.shared.start(
            title: String(localized: "Export: \(destination.lastPathComponent)"),
            kind: .media, detail: preset.name, source: "videopro")
        let entry = Entry(id: job, title: destination.lastPathComponent,
                          destination: destination, state: "queued")
        entries.append(entry)
        let task = Task { [weak self] in
            await self?.gate.acquire()
            defer { self?.gate.release() }
            guard let self else { return }
            if Task.isCancelled {
                JobStore.shared.finish(job, state: .cancelled)
                self.update(job) { $0.state = "cancelled" }
                return
            }
            self.update(job) { $0.state = "running" }
            do {
                // 进度按 5% 步进节流（逐帧 Task 会淹没主队列）。
                let throttle = ProgressThrottle()
                try await VideoExportEngine.export(
                    project: project, preset: preset, destination: destination,
                    range: range,
                    progress: { fraction in
                        guard throttle.shouldEmit(fraction) else { return }
                        Task { @MainActor in
                            JobStore.shared.update(job, detail: String(format: "%.0f%%", fraction * 100))
                        }
                    })
                JobStore.shared.finish(job, state: .done,
                                       detail: destination.lastPathComponent,
                                       artifactURL: destination.path)
                self.update(job) { $0.state = "done" }
            } catch {
                let cancelled = error is CancellationError
                JobStore.shared.finish(job, state: cancelled ? .cancelled : .failed,
                                       error: cancelled ? nil : error.localizedDescription)
                self.update(job) { $0.state = cancelled ? "cancelled" : "failed" }
            }
            self.tasks[job] = nil
        }
        tasks[job] = task
        return job
    }

    /// 取消（排队中 / 运行中都行；运行中的引擎会清理残件）。
    func cancel(_ job: UUID) {
        tasks[job]?.cancel()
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
