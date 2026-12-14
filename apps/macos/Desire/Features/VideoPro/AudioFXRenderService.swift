import AVFoundation
import CryptoKit
import Foundation

/// 把片段源音频的指定区间过一遍 `AudioDSPCore`，落成临时 CAF（v0.9.19 ⑤-1）。
/// 结果按（源路径 + 区间 + 设置）哈希缓存：预览与导出复用同一份产物。
///
/// **actor + 同键合并**：预览重建与导出会同时为同一片段触发渲染（提交 FX 后
/// 立刻导出是 E2E 的常规路径）——两个 writer 写同一个目标文件，后一个的
/// `removeItem` 会把前一个的结果截断，读方 `loadTracks` 得到 0 轨，导出报
/// "timeline has no audio track"（v0.9.19 实测）。同键第二次调用等第一次的
/// 结果；缓存命中也要先验证可读，坏产物删掉重渲。
actor AudioFXRenderService {
    static let shared = AudioFXRenderService()
    private var inFlight: [String: Task<URL?, Never>] = [:]

    static func renderedURL(source: URL, start: Double, duration: Double,
                            settings: AudioFXSettings) async -> URL? {
        await shared.rendered(source: source, start: start, duration: duration,
                              settings: settings)
    }

    private func rendered(source: URL, start: Double, duration: Double,
                          settings: AudioFXSettings) async -> URL? {
        guard duration > 0.01, settings.isActive else { return nil }
        let directory = Self.cacheDirectory()
        let key = Self.cacheKey(source: source, start: start, duration: duration,
                                settings: settings)
        let destination = directory.appendingPathComponent("\(key).caf")
        if let existing = inFlight[key] { return await existing.value }
        if FileManager.default.fileExists(atPath: destination.path) {
            if let tracks = try? await AVURLAsset(url: destination)
                .loadTracks(withMediaType: .audio), !tracks.isEmpty {
                return destination
            }
            try? FileManager.default.removeItem(at: destination)
        }
        let task = Task.detached(priority: .userInitiated) { () -> URL? in
            await Self.render(source: source, start: start, duration: duration,
                              settings: settings, to: destination)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private static func cacheDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-audiofx", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // 顺手清两天前的产物（源改了/设置改了会产生新键）。
        if let files = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.contentModificationDateKey]) {
            let cutoff = Date().addingTimeInterval(-2 * 86_400)
            for file in files {
                let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                if let date, date < cutoff { try? FileManager.default.removeItem(at: file) }
            }
        }
        return url
    }

    private static func cacheKey(source: URL, start: Double, duration: Double,
                                 settings: AudioFXSettings) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let settingsJSON = (try? encoder.encode(settings))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let material = "\(source.path)|\(start)|\(duration)|\(settingsJSON)"
        return SHA256.hash(data: Data(material.utf8))
            .map { String(format: "%02x", $0) }.joined().prefix(24).description
    }

    /// 噪声谱估计（v0.9.21 ⑤-1）：预读区间开头最多 10 秒（3.8 MB 上限），
    /// 取最安静的若干帧当噪声样本。降噪关着时不会走到这里。
    private static func noiseSpectrum(asset: AVURLAsset, track: AVAssetTrack,
                                      range: CMTimeRange) async -> [[Double]] {
        guard let reader = try? AVAssetReader(asset: asset) else {
            return [[Double]](repeating: [Double](repeating: 0, count: AudioDSPCore.fftSize / 2 + 1),
                              count: 2)
        }
        let window = min(range.duration.seconds, 10)
        reader.timeRange = CMTimeRange(start: range.start,
                                       duration: CMTime(seconds: window, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
        ])
        guard reader.canAdd(output) else { return [[Double]](repeating: [], count: 2) }
        reader.add(output)
        guard reader.startReading() else { return [[Double]](repeating: [], count: 2) }
        var samples: [Float] = []
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var lengthAtOffset = 0
            var totalLength = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(block, atOffset: 0,
                                                     lengthAtOffsetOut: &lengthAtOffset,
                                                     totalLengthOut: &totalLength,
                                                     dataPointerOut: &dataPointer)
            if status == kCMBlockBufferNoErr, let dataPointer, totalLength > 0 {
                dataPointer.withMemoryRebound(to: Float.self, capacity: totalLength / 4) { floats in
                    samples.append(contentsOf: UnsafeBufferPointer(start: floats,
                                                                   count: totalLength / 4))
                }
            }
        }
        reader.cancelReading()
        return AudioDSPCore.noiseSpectrum(samples: samples, channels: 2)
    }

    private static func render(source: URL, start: Double, duration: Double,
                               settings: AudioFXSettings, to destination: URL) async -> URL? {
        let asset = AVURLAsset(url: source)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else {
            return nil
        }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            return nil
        }
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: max(0, start), preferredTimescale: 600),
            duration: CMTime(seconds: duration, preferredTimescale: 600))
        let format48k: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: format48k)
        guard reader.canAdd(output) else { return nil }
        reader.add(output)

        // 降噪（v0.9.21 ⑤-1）：渲染按 CMSampleBuffer 分块（640–8192 帧不等），谱减必须
        // 跨块保留重叠，所以噪声谱先预读一小段估计，主体走流式降噪器；EQ/压缩/限制仍
        // 逐块走 DSP。输出缓冲重排成固定 4096 帧、自己算时间戳——解码块大小不该决定
        // 处理块大小。
        var denoiser: AudioDSPCore.StreamingDenoise?
        var chain = settings
        // 噪声门（v0.9.22 ⑤-2）：状态跨块，不能塞进按块的 AudioDSPCore.process。
        var gateProcessor: AudioDSPCore.GateProcessor?
        if let gate = settings.gate {
            chain.gate = nil
            gateProcessor = AudioDSPCore.GateProcessor(settings: gate, channels: 2,
                                                       sampleRate: 48_000)
        }
        if let denoise = settings.denoise, denoise.amount > 0 {
            chain.denoise = nil
            let noise = await Self.noiseSpectrum(asset: asset, track: track,
                                                 range: reader.timeRange)
            denoiser = AudioDSPCore.StreamingDenoise(channels: 2, amount: denoise.amount,
                                                     noise: noise)
        }

        try? FileManager.default.removeItem(at: destination)
        guard let writer = try? AVAssetWriter(outputURL: destination, fileType: .caf) else {
            return nil
        }
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: format48k)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var formatDescription: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &formatDescription) == noErr,
            let formatDescription else { return nil }
        guard reader.startReading(), writer.startWriting() else {
            reader.cancelReading()
            return nil
        }
        writer.startSession(atSourceTime: reader.timeRange.start)

        var queue: [Float] = []
        var writtenFrames = 0

        func flushQueue(frames requested: Int) -> Bool {
            let frames = min(requested, queue.count / 2)
            guard frames > 0 else { return true }
            var chunk = Array(queue.prefix(frames * 2))
            queue.removeFirst(frames * 2)
            if var gate = gateProcessor {
                chunk = gate.process(chunk)
                gateProcessor = gate
            }
            chunk = AudioDSPCore.process(samples: chunk, channels: 2, sampleRate: 48_000,
                                         settings: chain)
            let bytes = chunk.count * MemoryLayout<Float>.size
            var block: CMBlockBuffer?
            guard CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
                blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                offsetToData: 0, dataLength: bytes, flags: 0,
                blockBufferOut: &block) == noErr, let block else { return false }
            let copied = chunk.withUnsafeBytes { buffer in
                CMBlockBufferReplaceDataBytes(with: buffer.baseAddress!, blockBuffer: block,
                                              offsetIntoDestination: 0, dataLength: bytes)
            }
            guard copied == noErr else { return false }
            var sampleBuffer: CMSampleBuffer?
            guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: kCFAllocatorDefault, dataBuffer: block,
                formatDescription: formatDescription, sampleCount: CMItemCount(frames),
                presentationTimeStamp: CMTime(value: CMTimeValue(writtenFrames),
                                              timescale: 48_000),
                packetDescriptions: nil, sampleBufferOut: &sampleBuffer) == noErr,
                let sampleBuffer else { return false }
            while !input.isReadyForMoreMediaData {
                usleep(2_000)
            }
            guard input.append(sampleBuffer) else { return false }
            writtenFrames += frames
            return true
        }

        while let sample = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(sample) {
                var lengthAtOffset = 0
                var totalLength = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                let status = CMBlockBufferGetDataPointer(
                    block, atOffset: 0, lengthAtOffsetOut: &lengthAtOffset,
                    totalLengthOut: &totalLength, dataPointerOut: &dataPointer)
                if status == kCMBlockBufferNoErr, let dataPointer, totalLength > 0 {
                    dataPointer.withMemoryRebound(to: Float.self, capacity: totalLength / 4) {
                        floats in
                        let input = Array(UnsafeBufferPointer(start: floats,
                                                              count: totalLength / 4))
                        if var stage = denoiser {
                            queue.append(contentsOf: stage.process(input))
                            denoiser = stage
                        } else {
                            queue.append(contentsOf: input)
                        }
                    }
                }
            }
            while queue.count / 2 >= 4_096 {
                guard flushQueue(frames: 4_096) else {
                    reader.cancelReading()
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: destination)
                    return nil
                }
            }
        }
        if var stage = denoiser {
            queue.append(contentsOf: stage.flush())
            _ = stage
        }
        guard flushQueue(frames: queue.count / 2), queue.isEmpty else {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            return nil
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed,
              FileManager.default.fileExists(atPath: destination.path) else {
            try? FileManager.default.removeItem(at: destination)
            return nil
        }
        // finishWriting 回调返回的瞬间，新建 AVURLAsset 偶尔还读不到刚写完的
        // CAF（大块 LPCM 尚未对 AVFoundation 的解析可见，v0.9.19 E2E 实测
        // loadTracks 返回 0 轨 → 导出报"timeline has no audio track"）。
        // 轮询到可读为止，读不到就删产物返回 nil（调用方回退原音轨）。
        for _ in 0..<20 {
            if let tracks = try? await AVURLAsset(url: destination)
                .loadTracks(withMediaType: .audio), !tracks.isEmpty {
                return destination
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        try? FileManager.default.removeItem(at: destination)
        return nil
    }
}
