import AVFoundation
import Foundation

/// 页面朗读导出（v0.8.100）：AVSpeechSynthesizer 逐段写 CAF，再用系统
/// `afconvert` 转 AAC/m4a。不联网、不引入第三方依赖。
nonisolated enum PageAudioExporter {
    enum ExportError: LocalizedError {
        case noText
        case synthesisFailed(String)
        case convertFailed(String)

        var errorDescription: String? {
            switch self {
            case .noText: return "No readable text to read aloud"
            case .synthesisFailed(let message): return "Speech synthesis failed: \(message)"
            case .convertFailed(let message): return "Audio conversion failed: \(message)"
            }
        }
    }

    /// 返回写入的段落数。
    static func export(paragraphs: [String], to output: URL,
                       voiceIdentifier: String? = nil,
                       rate: Float = AVSpeechUtteranceDefaultSpeechRate) async throws -> Int {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-tts-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: temp) }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 22_050,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forWriting: temp, settings: settings)
        } catch {
            throw ExportError.synthesisFailed(error.localizedDescription)
        }
        let voice = voiceIdentifier.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
            ?? AVSpeechSynthesisVoice(language: nil)
        var written = 0
        for paragraph in paragraphs {
            let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            try await synthesize(text, voice: voice, rate: rate, into: file)
            written += 1
        }
        guard written > 0 else { throw ExportError.noText }
        try await convert(temp, to: output)
        return written
    }

    private static func synthesize(_ text: String, voice: AVSpeechSynthesisVoice?,
                                   rate: Float, into file: AVAudioFile) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let box = SynthesisBox(file: file, continuation: continuation)
            let synthesizer = AVSpeechSynthesizer()
            box.retain(synthesizer)
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = rate
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    box.finish()
                    return
                }
                box.append(pcm)
            }
            // 兜底：某些系统版本不给零长度尾包；按文本长度给一个宽松上限。
            let seconds = Double(text.count) / 8.0 + 20
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                box.finish()
            }
        }
    }

    /// `afconvert` 转 AAC。按输入时长给宽松上限（v0.9.21 ⑧-1）：此前
    /// `waitUntilExit()` 没有超时，转换卡住就永久挂住调用方。22.05kHz 单声道
    /// 16bit ≈ 44100 字节/秒；下限 60 秒，超时或失败都不留半成品输出。
    private static func convert(_ input: URL, to output: URL) async throws {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: input.path))?[.size] as? Double ?? 0
        let limit = max(60, (bytes / 44_100) * 4)
        let inputPath = input.path
        let outputPath = output.path
        do {
            let converted = try await Task.detached(priority: .utility) {
                try ProcessTimeout.run(
                    executable: URL(fileURLWithPath: "/usr/bin/afconvert"),
                    arguments: ["-f", "m4af", "-d", "aac", "-b", "32000", inputPath, outputPath],
                    timeout: limit)
            }.value
            guard converted.status == 0 else {
                let detail = converted.stderr.isEmpty
                    ? "afconvert exited \(converted.status)" : converted.stderr
                throw ExportError.convertFailed(String(detail.prefix(300)))
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    /// 写入器：回调在语音合成线程上串行触发；文件不是线程安全的，加锁。
    private final class SynthesisBox: @unchecked Sendable {
        private let file: AVAudioFile
        private var continuation: CheckedContinuation<Void, Error>?
        private let lock = NSLock()
        private var synthesizer: AVSpeechSynthesizer?
        private var converter: AVAudioConverter?

        init(file: AVAudioFile, continuation: CheckedContinuation<Void, Error>) {
            self.file = file
            self.continuation = continuation
        }

        func retain(_ synthesizer: AVSpeechSynthesizer) {
            self.synthesizer = synthesizer
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            guard continuation != nil else { return }
            do {
                if buffer.format == file.processingFormat {
                    try file.write(from: buffer)
                    return
                }
                if converter == nil {
                    converter = AVAudioConverter(from: buffer.format, to: file.processingFormat)
                }
                guard let converter else {
                    throw ExportError.synthesisFailed("unsupported speech buffer format")
                }
                let ratio = file.processingFormat.sampleRate / buffer.format.sampleRate
                let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
                guard let output = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: capacity) else {
                    return
                }
                final class InputState: @unchecked Sendable {
                    var supplied = false
                    let buffer: AVAudioPCMBuffer
                    init(buffer: AVAudioPCMBuffer) { self.buffer = buffer }
                }
                let state = InputState(buffer: buffer)
                var conversionError: NSError?
                let input: AVAudioConverterInputBlock = { _, status in
                    if state.supplied {
                        status.pointee = .noDataNow
                        return nil
                    }
                    state.supplied = true
                    status.pointee = .haveData
                    return state.buffer
                }
                converter.convert(to: output, error: &conversionError, withInputFrom: input)
                if let conversionError { throw conversionError }
                if output.frameLength > 0 {
                    try file.write(from: output)
                }
            } catch {
                failLocked(error)
            }
        }

        func finish() {
            lock.lock()
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume()
        }

        private func failLocked(_ error: Error) {
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(throwing: error)
            lock.lock()
        }

        func fail(_ error: Error) {
            lock.lock()
            failLocked(error)
            lock.unlock()
        }
    }
}
