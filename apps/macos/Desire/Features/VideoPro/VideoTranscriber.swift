import AVFoundation
import Combine
import Foundation
import Speech

/// 端上语音转写（v0.8.95 件 4）：视频音轨 → 字幕条，零 token。
///
/// 语言包缺失时**不替你下载**：`requestLanguagePack` 只能由用户点击触发
/// （系统弹窗）。TCC（语音识别）同样懒请求，第一次转写才弹。
@MainActor
final class VideoTranscriber: ObservableObject {
    enum State: Equatable {
        case idle
        case preparing
        case transcribing
        case done(Int)
        case failed(String)
    }

    enum TranscribeError: LocalizedError {
        case unsupported
        case languagePackMissing(String)
        case notAuthorized
        case noSpeech

        var errorDescription: String? {
            switch self {
            case .unsupported:
                String(localized: "On-device transcription is not available on this system.")
            case .languagePackMissing(let language):
                String(localized: "The speech language pack for \(language) is not installed yet — click again and allow the download in the system prompt.")
            case .notAuthorized:
                String(localized: "Speech recognition permission was denied. Enable it in System Settings → Privacy & Security → Speech Recognition.")
            case .noSpeech:
                String(localized: "No speech was detected in the video's audio track.")
            }
        }
    }

    static let shared = VideoTranscriber()

    @Published private(set) var state: State = .idle

    private init() {}

    /// 语言：显式传入（zh-CN / en-US…）优先，否则跟随系统首选语言。
    static func preferredLocale(_ raw: String?) -> Locale {
        if let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            return Locale(identifier: raw.replacingOccurrences(of: "-", with: "_"))
        }
        return Locale(identifier: Locale.preferredLanguages.first ?? "en_US")
    }

    /// 语言包状态：.installed = 可离线转写；.supported = 需要下载；.unsupported。
    static func languageStatus(for locale: Locale) async -> AssetInventory.Status? {
        guard SpeechTranscriber.isAvailable else { return nil }
        let transcriber = SpeechTranscriber(locale: locale,
                                            preset: .timeIndexedTranscriptionWithAlternatives)
        return await AssetInventory.status(forModules: [transcriber])
    }

    /// 触发系统语言包下载（一次性、离线可用）。**只能由用户动作调用。**
    static func requestLanguagePack(for locale: Locale) async throws {
        let transcriber = SpeechTranscriber(locale: locale,
                                            preset: .timeIndexedTranscriptionWithAlternatives)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) else {
            return
        }
        try await request.downloadAndInstall()
    }

    /// 语音识别授权（TCC）：懒请求，第一次转写才弹。
    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// 转写一个视频；`srtURL` 非空时同时写出 SRT。
    func transcribe(videoURL: URL, locale: Locale,
                    srtURL: URL?) async throws -> [SubtitleCore.Cue] {
        state = .preparing
        do {
            guard SpeechTranscriber.isAvailable else { throw TranscribeError.unsupported }
            // 先查语言包再要 TCC：没装包时不该弹语音识别授权（无人值守会挂住）。
            if await Self.languageStatus(for: locale) != .installed {
                throw TranscribeError.languagePackMissing(locale.identifier)
            }
            guard await Self.requestAuthorization() else { throw TranscribeError.notAuthorized }
            let audioURL = try await MediaEditEngine.extractAudio(source: videoURL, progress: { _ in })
            defer { try? FileManager.default.removeItem(at: audioURL) }
            state = .transcribing

            let transcriber = SpeechTranscriber(locale: locale,
                                                preset: .timeIndexedTranscriptionWithAlternatives)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let file = try AVAudioFile(forReading: audioURL)
            let collector = Task { () -> [TranscriptionSegment] in
                var out: [TranscriptionSegment] = []
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    let start = result.range.start.seconds
                    let end = result.range.end.seconds
                    guard start.isFinite, end.isFinite, end > start else { continue }
                    out.append(TranscriptionSegment(start: start, end: end, text: text))
                }
                return out
            }
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            }
            let segments = try await collector.value
            let cues = SubtitleCueBuilder.cues(from: segments)
            guard !cues.isEmpty else { throw TranscribeError.noSpeech }
            if let srtURL {
                try SubtitleCore.encode(cues, as: .srt)
                    .write(to: srtURL, atomically: true, encoding: .utf8)
            }
            state = .done(cues.count)
            return cues
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }
}
