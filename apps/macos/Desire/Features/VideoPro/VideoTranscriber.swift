import AVFoundation
import Combine
import Foundation
import Speech

/// 端上语音转写（v0.8.95 件 4）：视频音轨 → 字幕条，零 token。
///
/// 语言包缺失时**不替你下载**：`requestLanguagePack` 只能由用户点击触发
/// （系统弹窗）。TCC（语音识别）同样懒请求，第一次转写才弹。
///
/// v0.8.96 件 5：进度（已出结果的音频位置 ÷ 总时长）与取消
/// （`SpeechAnalyzer.cancelAndFinishNow()`）；音频可以直接给（时间线逐片段转写
/// 不再二次导出）。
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
    /// 已出结果的音频位置 ÷ 总时长（0…1；界面进度条用）。
    @Published private(set) var progress: Double = 0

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
                    srtURL: URL?,
                    progress: (@MainActor (Double) -> Void)? = nil) async throws -> [SubtitleCore.Cue] {
        state = .preparing
        self.progress = 0
        do {
            guard SpeechTranscriber.isAvailable else { throw TranscribeError.unsupported }
            // 先查语言包再取音频：没装包时不该先白跑一次导出（也保持"明确失败"的契约）。
            if await Self.languageStatus(for: locale) != .installed {
                throw TranscribeError.languagePackMissing(locale.identifier)
            }
            let audioURL = try await MediaEditEngine.extractAudio(source: videoURL, progress: { _ in })
            defer { try? FileManager.default.removeItem(at: audioURL) }
            return try await transcribe(audioURL: audioURL, locale: locale,
                                        srtURL: srtURL, progress: progress)
        } catch is CancellationError {
            state = .idle
            self.progress = 0
            throw CancellationError()
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    /// 转写一个音频文件（时间线逐片段转写用：音频已按片段切好）。
    func transcribe(audioURL: URL, locale: Locale,
                    srtURL: URL?,
                    progress: (@MainActor (Double) -> Void)? = nil) async throws -> [SubtitleCore.Cue] {
        state = .preparing
        self.progress = 0
        do {
            guard SpeechTranscriber.isAvailable else { throw TranscribeError.unsupported }
            // 先查语言包再要 TCC：没装包时不该弹语音识别授权（无人值守会挂住）。
            if await Self.languageStatus(for: locale) != .installed {
                throw TranscribeError.languagePackMissing(locale.identifier)
            }
            guard await Self.requestAuthorization() else { throw TranscribeError.notAuthorized }
            state = .transcribing

            let transcriber = SpeechTranscriber(locale: locale,
                                                preset: .timeIndexedTranscriptionWithAlternatives)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let file = try AVAudioFile(forReading: audioURL)
            let duration = file.processingFormat.sampleRate > 0
                ? Double(file.length) / file.processingFormat.sampleRate : 0
            var lastReported = -1.0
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
                    if duration > 0 {
                        let ratio = min(1, max(0, end / duration))
                        if ratio - lastReported >= 0.02 {
                            lastReported = ratio
                            self.progress = ratio
                            progress?(ratio)
                        }
                    }                }
                return out
            }
            try await withTaskCancellationHandler {
                if let last = try await analyzer.analyzeSequence(from: file) {
                    try await analyzer.finalizeAndFinish(through: last)
                } else {
                    try await analyzer.finalizeAndFinishThroughEndOfInput()
                }
            } onCancel: {
                // 取消要落到引擎上，否则 analyzeSequence 会一直跑到结尾。
                Task { await analyzer.cancelAndFinishNow() }
            }
            let segments = try await collector.value
            if Task.isCancelled { throw CancellationError() }
            let cues = SubtitleCueBuilder.cues(from: segments)
            guard !cues.isEmpty else { throw TranscribeError.noSpeech }
            if let srtURL {
                try SubtitleCore.encode(cues, as: .srt)
                    .write(to: srtURL, atomically: true, encoding: .utf8)
            }
            progress?(1)
            self.progress = 1
            state = .done(cues.count)
            return cues
        } catch is CancellationError {
            state = .idle
            self.progress = 0
            throw CancellationError()
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }
}
