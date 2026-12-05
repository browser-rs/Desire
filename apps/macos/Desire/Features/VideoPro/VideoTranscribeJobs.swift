import Combine
import Foundation

/// 转写任务（v0.8.95 件 4）：长任务模式——工具/桥立刻拿任务 id，完成时往
/// 会话追加备注并发通知（与 `MediaExportStore` 同一套约定）。
///
/// v0.8.96 件 5：进度与取消（取消落在 `SpeechAnalyzer.cancelAndFinishNow()`）。
@MainActor
final class VideoTranscribeJobs: ObservableObject {
    struct Job: Identifiable {
        let id: UUID
        let path: String
        var state: String          // running / done / failed / cancelled
        var progress: Double
        var cueCount: Int
        var srtPath: String?
        var error: String?
    }

    static let shared = VideoTranscribeJobs()

    @Published private(set) var jobs: [UUID: Job] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private init() {}

    func status(id: UUID) -> Job? { jobs[id] }

    var activeJob: Job? { jobs.values.first { $0.state == "running" } }

    @discardableResult
    func start(path: String, language: String?) -> UUID? {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let id = UUID()
        jobs[id] = Job(id: id, path: path, state: "running", progress: 0,
                       cueCount: 0, srtPath: nil, error: nil)
        let locale = VideoTranscriber.preferredLocale(language)
        let srt = url.deletingPathExtension().appendingPathExtension("srt")
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let cues = try await VideoTranscriber.shared.transcribe(
                    videoURL: url, locale: locale, srtURL: srt,
                    progress: { [weak self] ratio in self?.jobs[id]?.progress = ratio })
                self.jobs[id]?.state = "done"
                self.jobs[id]?.cueCount = cues.count
                self.jobs[id]?.srtPath = srt.path
                AgentScheduler.shared.deliveryTarget?.appendExternalNote(
                    "Transcribed \(url.lastPathComponent): \(cues.count) subtitle cues → \(srt.lastPathComponent)")
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Subtitles ready"),
                    body: "\(url.lastPathComponent) — \(cues.count) cues",
                    tier: .routine)
            } catch is CancellationError {
                self.jobs[id]?.state = "cancelled"
            } catch {
                self.jobs[id]?.state = "failed"
                self.jobs[id]?.error = error.localizedDescription
                AgentScheduler.shared.deliveryTarget?.appendExternalNote(
                    "Transcription failed for \(url.lastPathComponent): \(error.localizedDescription)")
            }
            self.tasks[id] = nil
        }
        tasks[id] = task
        return id
    }

    func cancel(id: UUID) {
        tasks[id]?.cancel()
        if jobs[id]?.state == "running" { jobs[id]?.state = "cancelled" }
    }

    #if DEBUG
    /// E2E：假进度任务（不起 Speech）——验证进度 / 取消的状态机。
    @discardableResult
    func startMock(steps: Int = 10, delayMs: Int = 120) -> UUID {
        let id = UUID()
        let total = max(1, steps)
        jobs[id] = Job(id: id, path: "mock", state: "running", progress: 0,
                       cueCount: 0, srtPath: nil, error: nil)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            for step in 0..<total {
                if Task.isCancelled {
                    self.jobs[id]?.state = "cancelled"
                    self.tasks[id] = nil
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(max(0, delayMs)) * 1_000_000)
                self.jobs[id]?.progress = Double(step + 1) / Double(total)
            }
            self.jobs[id]?.state = Task.isCancelled ? "cancelled" : "done"
            self.tasks[id] = nil
        }
        tasks[id] = task
        return id
    }
    #endif
}
