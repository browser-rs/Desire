//
//  SpeechFileWriter.swift
//  Desire
//
//  讲解视频的旁白落盘（v0.8.91 件 12a）：系统语音（AVSpeechSynthesizer 缓冲写出）→ AAC。
//  最小宿主探针的结论（2026-12-04，结论同步在 AGENTS.md）：
//  - `write(_:toBufferCallback:)` 的结束信号是**一个空缓冲**；缓冲是 22050 Hz 单声道
//    Float32 的小块（一句 170–270 块）；回调要主 run loop 在转——所以这里全是 async，
//    **绝不阻塞主线程**（CLI 里用信号量死等就永远等不到）。
//  - 经典 AVAssetWriter API 在 macOS 27 SDK 全部标弃用，但部署目标 26.5 下零警告；
//    替代 API（inputReceiver/appendImmediately/start）在 CI 的 Xcode 26 里不存在 → 只用经典 API。
//  - `AVAssetWriterInput.append` 前必须查 `isReadyForMoreMediaData`：非实时输入也不是
//    立刻就绪，连着 append 小块直接 NSException → abort。
//  诚实边界：这是**系统语音**，不是神经网络配音。
//

import AVFoundation
import Foundation

/// 一句旁白与它的 PCM（合成时的原始格式）。时长按采样数实测，不靠字数估。
/// 只在主 actor 上流转（不跨线程），所以不做 Sendable——跨线程搬运的是下面的 SpeechTrack。
struct SpeechLine {
    let text: String
    let buffers: [AVAudioPCMBuffer]

    var sampleRate: Double { buffers.first?.format.sampleRate ?? 0 }
    var duration: TimeInterval {
        Double(buffers.reduce(0) { $0 + Int($1.frameLength) }) / max(1, sampleRate)
    }
}

nonisolated enum SpeechFileWriterError: Error, LocalizedError {
    case noVoice(String)
    case synthesisFailed(String)
    case timedOut(String)
    case writerFailed(String)

    /// 英文直出：这条链路的错误只进任务备注与工具回执（给模型和测试看），不上界面 toast。
    var errorDescription: String? {
        switch self {
        case .noVoice(let language):
            "No system voice for \"\(language)\". Install one in System Settings → Accessibility → Spoken Content → System Voice, or write the narration in another language."
        case .synthesisFailed(let text):
            "Speech synthesis returned no audio for: \(String(text.prefix(40)))"
        case .timedOut(let text):
            "Speech synthesis timed out for: \(String(text.prefix(40)))"
        case .writerFailed(let reason):
            "Narration encoding failed: \(reason)"
        }
    }
}

/// 待落盘的整条旁白（每段一组 PCM）。AVAudioPCMBuffer 不是 Sendable，跨线程搬运用这层包裹。
nonisolated struct SpeechTrack: @unchecked Sendable {
    let segments: [[AVAudioPCMBuffer]]
}

/// 结束信号恰好处理一次的收集器：空缓冲（正常结束）与看门狗（超时）可能同时到。
private nonisolated final class SpeechBufferCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffers: [AVAudioPCMBuffer] = []
    private var continuation: CheckedContinuation<[AVAudioPCMBuffer], any Error>?
    private var result: Result<[AVAudioPCMBuffer], any Error>?
    /// 在任何回调到来之前就设置好（只写一次），finish 里在锁外调用。
    var onFinish: (() -> Void)?
    /// 合成器要活到回调结束——由收集器强引用。
    var retained: AnyObject?

    func take() -> [AVAudioPCMBuffer] {
        lock.lock()
        defer { lock.unlock() }
        return buffers
    }

    func setContinuation(_ continuation: CheckedContinuation<[AVAudioPCMBuffer], any Error>) {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(with: result)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        buffers.append(buffer)
        lock.unlock()
    }

    func finish(_ outcome: Result<[AVAudioPCMBuffer], any Error>) {
        var handler: (() -> Void)?
        var pending: CheckedContinuation<[AVAudioPCMBuffer], any Error>?
        lock.lock()
        if result == nil {
            result = outcome
            handler = onFinish
            onFinish = nil
            pending = continuation
            continuation = nil
        }
        lock.unlock()
        handler?()
        pending?.resume(with: outcome)
    }
}

@MainActor
enum SpeechFileWriter {

    struct Narration: Sendable {
        let url: URL
        let voice: String
        /// 每段各句的实测时长（秒），与传入的 `segments` 同序。
        let lineDurations: [[Double]]
        /// 整条旁白的总长（含段间与结尾留白）。
        let totalDuration: Double
    }

    nonisolated static let outputSampleRate = 48_000.0

    /// 选系统声音：优先增强音质，其次默认音质；跳过 eloquence 系列趣味音。没有 → nil。
    static func pickVoice(language: String) -> AVSpeechSynthesisVoice? {
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        let serious = candidates.filter { !$0.identifier.lowercased().contains("eloquence") }
        return serious.first { $0.quality == .enhanced }
            ?? serious.first { $0.quality == .default }
            ?? serious.first
            ?? AVSpeechSynthesisVoice(language: language)
    }

    /// 逐句合成（句级时间戳由此而来）→ 段间插入 `gap` 秒静音 → 写成一个 48k 立体声 AAC。
    /// 先写 `<名字>.partial.m4a`，成功才改名——取消/失败不留冒充成品的文件。
    static func narrate(segments: [[String]], language: String, gap: Double, output url: URL,
                        rate: Float = AVSpeechUtteranceDefaultSpeechRate,
                        isCancelled: @escaping @Sendable () -> Bool = { false }) async throws -> Narration {
        guard let voice = pickVoice(language: language) else { throw SpeechFileWriterError.noVoice(language) }
        var lines: [[SpeechLine]] = []
        for segment in segments {
            var spoken: [SpeechLine] = []
            for sentence in segment {
                if isCancelled() { throw CancellationError() }
                let buffers = try await synthesize(sentence, voice: voice, rate: rate)
                spoken.append(SpeechLine(text: sentence, buffers: buffers))
            }
            lines.append(spoken)
        }
        // 显式循环 + 带类型的局部量：`lines.map { $0.map(\.buffers) }` 在这套工具链上
        // 触发 "failed to produce diagnostic" 的求解器内错（2026-12-04 实测，最简改写即过）。
        var collected: [[AVAudioPCMBuffer]] = []
        for line in lines {
            var spoken: [AVAudioPCMBuffer] = []
            for item in line {
                let buffers: [AVAudioPCMBuffer] = item.buffers
                spoken.append(contentsOf: buffers)
            }
            collected.append(spoken)
        }
        let track = SpeechTrack(segments: collected)
        try await encode(track: track, gap: gap, to: url, isCancelled: isCancelled)
        let durations = lines.map { $0.map(\.duration) }
        let total = durations.reduce(0.0) { $0 + $1.reduce(0, +) + gap }
        return Narration(url: url, voice: voice.identifier, lineDurations: durations, totalDuration: total)
    }

    /// 合成一句。空缓冲 = 结束；60 秒没动静按超时处理（语音服务卡住时任务不能陪它挂死）。
    private static func synthesize(_ text: String, voice: AVSpeechSynthesisVoice,
                                   rate: Float) async throws -> [AVAudioPCMBuffer] {
        let collector = SpeechBufferCollector()
        let watchdog = Task { @Sendable in
            try? await Task.sleep(for: .seconds(60))
            collector.finish(.failure(SpeechFileWriterError.timedOut(text)))
        }
        collector.onFinish = { watchdog.cancel() }
        let buffers: [AVAudioPCMBuffer] = try await withCheckedThrowingContinuation { continuation in
            let synthesizer = AVSpeechSynthesizer()
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = rate
            collector.retained = synthesizer
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    let collected = collector.take()
                    collector.finish(.success(collected))
                    return
                }
                collector.append(pcm)
            }
            collector.setContinuation(continuation)
        }
        guard !buffers.isEmpty else { throw SpeechFileWriterError.synthesisFailed(text) }
        return buffers
    }

    private static func encode(track: SpeechTrack, gap: Double, to url: URL,
                               isCancelled: @escaping @Sendable () -> Bool) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try encodeSync(track: track, gap: gap, to: url, isCancelled: isCancelled)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 落盘（后台线程）：每段单独一个转换器并在段尾冲刷——段界不因重采样的延迟而漂移。
    nonisolated private static func encodeSync(track: SpeechTrack, gap: Double, to url: URL,
                                               isCancelled: @Sendable () -> Bool) throws {
        guard let first = track.segments.first?.first else {
            throw SpeechFileWriterError.writerFailed("no audio")
        }
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: outputSampleRate,
                                         channels: 2, interleaved: false) else {
            throw SpeechFileWriterError.writerFailed("output format")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = url.deletingPathExtension().appendingPathExtension("partial.m4a")
        try? FileManager.default.removeItem(at: partial)
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: partial, fileType: .m4a)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: outputSampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128_000,
            AVEncoderBitRateStrategyKey: AVAudioBitRateStrategy_Constant,
        ]
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings,
                                       sourceFormatHint: target.formatDescription)
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        guard writer.startWriting() else {
            throw SpeechFileWriterError.writerFailed(writer.error?.localizedDescription ?? "startWriting")
        }
        writer.startSession(atSourceTime: .zero)

        let timescale = Int32(outputSampleRate)
        var cursor: Int64 = 0
        func append(_ buffer: AVAudioPCMBuffer) throws {
            if isCancelled() { throw CancellationError() }
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: timescale),
                                            presentationTimeStamp: CMTime(value: cursor, timescale: timescale),
                                            decodeTimeStamp: .invalid)
            var sample: CMSampleBuffer?
            let created = CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: nil,
                                                    formatDescription: target.formatDescription,
                                                    sampleCount: Int(buffer.frameLength),
                                                    sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                                    sampleSizeEntryCount: 0, sampleSizeArray: nil,
                                                    sampleBufferOut: &sample)
            guard created == noErr, let ready = sample else {
                throw SpeechFileWriterError.writerFailed("sample buffer")
            }
            guard CMSampleBufferSetDataBufferFromAudioBufferList(
                ready, blockBufferAllocator: kCFAllocatorDefault,
                blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0,
                bufferList: buffer.audioBufferList) == noErr else {
                throw SpeechFileWriterError.writerFailed("audio buffer list")
            }
            let deadline = Date().addingTimeInterval(30)
            while !input.isReadyForMoreMediaData, Date() < deadline {
                usleep(5_000)
            }
            guard input.isReadyForMoreMediaData else { throw SpeechFileWriterError.writerFailed("encoder stalled") }
            input.append(ready)
            cursor += Int64(buffer.frameLength)
        }

        do {
            for segment in track.segments {
                guard let converter = AVAudioConverter(from: first.format, to: target) else {
                    throw SpeechFileWriterError.writerFailed("converter")
                }
                let ratio = outputSampleRate / first.format.sampleRate
                func pump(_ source: AVAudioPCMBuffer?, endOfStream: Bool) throws -> Bool {
                    let capacity = AVAudioFrameCount(Double(source?.frameLength ?? 8192) * ratio) + 8192
                    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
                        throw SpeechFileWriterError.writerFailed("output buffer")
                    }
                    var consumed = source
                    var conversionError: NSError?
                    let status = converter.convert(to: out, error: &conversionError) { _, inputStatus in
                        if let buffer = consumed {
                            consumed = nil
                            inputStatus.pointee = .haveData
                            return buffer
                        }
                        inputStatus.pointee = endOfStream ? .endOfStream : .noDataNow
                        return nil
                    }
                    if status == .error {
                        throw SpeechFileWriterError.writerFailed(conversionError?.localizedDescription ?? "convert")
                    }
                    if out.frameLength > 0 { try append(out) }
                    return status == .endOfStream
                }
                for buffer in segment {
                    _ = try pump(buffer, endOfStream: false)
                }
                while try pump(nil, endOfStream: true) == false {}
                // 段后留白（最后一段也留：片尾不戛然而止，且音轨覆盖到片长）。
                try append(silence(seconds: gap, format: target))
            }
            input.markAsFinished()
            let semaphore = DispatchSemaphore(value: 0)
            writer.finishWriting { semaphore.signal() }
            semaphore.wait()
            guard writer.status == .completed else {
                throw SpeechFileWriterError.writerFailed(writer.error?.localizedDescription ?? "finishWriting")
            }
            try FileManager.default.moveItem(at: partial, to: url)
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }

    nonisolated private static func silence(seconds: Double, format: AVAudioFormat) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount((seconds * format.sampleRate).rounded())
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(1, frames))!
        buffer.frameLength = frames
        for channel in 0..<Int(format.channelCount) {
            memset(buffer.floatChannelData![channel], 0, Int(frames) * MemoryLayout<Float>.size)
        }
        return buffer
    }
}
