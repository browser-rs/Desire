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
        let settings48k: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings48k)
        guard reader.canAdd(output) else { return nil }
        reader.add(output)

        try? FileManager.default.removeItem(at: destination)
        guard let writer = try? AVAssetWriter(outputURL: destination, fileType: .caf) else {
            return nil
        }
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings48k)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard reader.startReading(), writer.startWriting() else {
            reader.cancelReading()
            return nil
        }
        writer.startSession(atSourceTime: reader.timeRange.start)

        while let sample = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(sample) {
                var lengthAtOffset = 0
                var totalLength = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                let status = CMBlockBufferGetDataPointer(
                    block, atOffset: 0, lengthAtOffsetOut: &lengthAtOffset,
                    totalLengthOut: &totalLength, dataPointerOut: &dataPointer)
                if status == kCMBlockBufferNoErr, let dataPointer,
                   totalLength > 0, lengthAtOffset == totalLength {
                    let count = totalLength / MemoryLayout<Float>.size
                    dataPointer.withMemoryRebound(to: Float.self, capacity: count) { floats in
                        let input = Array(UnsafeBufferPointer(start: floats, count: count))
                        let processed = AudioDSPCore.process(
                            samples: input, channels: 2, sampleRate: 48_000,
                            settings: settings)
                        for index in 0..<count { floats[index] = processed[index] }
                    }
                }
            }
            while !input.isReadyForMoreMediaData {
                usleep(2_000)
            }
            input.append(sample)
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed, FileManager.default.fileExists(atPath: destination.path) else {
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
