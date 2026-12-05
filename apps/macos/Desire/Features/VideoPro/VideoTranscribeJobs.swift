import Combine
import Foundation

/// 转写任务（v0.8.95 件 4）：长任务模式——工具/桥立刻拿任务 id，完成时往
/// 会话追加备注并发通知（与 `MediaExportStore` 同一套约定）。
@MainActor
final class VideoTranscribeJobs: ObservableObject {
    struct Job: Identifiable {
        let id: UUID
        let path: String
        var state: String          // running / done / failed
        var cueCount: Int
        var srtPath: String?
        var error: String?
    }

    static let shared = VideoTranscribeJobs()

    @Published private(set) var jobs: [UUID: Job] = [:]

    private init() {}

    func status(id: UUID) -> Job? { jobs[id] }

    @discardableResult
    func start(path: String, language: String?) -> UUID? {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let id = UUID()
        jobs[id] = Job(id: id, path: path, state: "running", cueCount: 0, srtPath: nil, error: nil)
        let locale = VideoTranscriber.preferredLocale(language)
        let srt = url.deletingPathExtension().appendingPathExtension("srt")
        Task { @MainActor in
            do {
                let cues = try await VideoTranscriber.shared.transcribe(
                    videoURL: url, locale: locale, srtURL: srt)
                jobs[id]?.state = "done"
                jobs[id]?.cueCount = cues.count
                jobs[id]?.srtPath = srt.path
                AgentScheduler.shared.deliveryTarget?.appendExternalNote(
                    "Transcribed \(url.lastPathComponent): \(cues.count) subtitle cues → \(srt.lastPathComponent)")
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Subtitles ready"),
                    body: "\(url.lastPathComponent) — \(cues.count) cues",
                    tier: .routine)
            } catch {
                jobs[id]?.state = "failed"
                jobs[id]?.error = error.localizedDescription
                AgentScheduler.shared.deliveryTarget?.appendExternalNote(
                    "Transcription failed for \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return id
    }
}
