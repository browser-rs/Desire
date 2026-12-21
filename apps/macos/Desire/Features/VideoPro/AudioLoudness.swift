import AVFoundation
import Foundation

/// 片段响度测量（v0.8.90，LUFS 归一化用）：AVAssetReader 读 PCM 浮点 → 拆通道 →
/// `LoudnessCore.measure`。按「路径 + 源区间 + 修改时间」缓存；只读片段实际用到的
/// 源区间（速度按平均速度折算）。
nonisolated enum AudioLoudness {
    private struct Entry {
        let key: String
        let modified: Date
        let result: LoudnessCore.Result?
    }

    nonisolated(unsafe) private static var cache: [String: Entry] = [:]
    private static let lock = NSLock()

    private static func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// 测一个源区间（秒）；无音轨/读失败 → nil。`length` ≤ 0 = 到结尾。
    static func measure(url: URL, start: Double, length: Double,
                        maxSeconds: Double = 600) async -> LoudnessCore.Result? {
        let path = url.path
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
        let key = "\(path)|\(String(format: "%.3f", start))|\(String(format: "%.3f", length))"
        if let cached = withLock({ cache[key] }), cached.modified == modified {
            return cached.result
        }
        let range = length > 0
            ? CMTimeRange(start: CMTime(seconds: max(0, start), preferredTimescale: 600),
                          duration: CMTime(seconds: length, preferredTimescale: 600))
            : CMTimeRange(start: CMTime(seconds: max(0, start), preferredTimescale: 600),
                          duration: CMTime(seconds: maxSeconds, preferredTimescale: 600))
        let result = await read(asset: AVURLAsset(url: url), range: range, mix: nil)
        withLock { cache[key] = Entry(key: key, modified: modified, result: result) }
        return result
    }

    /// 测整条混音（导出的两遍法用）：读合成里全部音轨经 audioMix 之后的信号。
    /// `range` 非 nil 时只测该区间（v0.9.46 V-18：范围导出的 parity）。
    static func measureMix(composition: AVComposition, audioMix: AVAudioMix?,
                           range: CMTimeRange? = nil) async -> LoudnessCore.Result? {
        await read(asset: composition,
                   range: range ?? CMTimeRange(start: .zero, duration: composition.duration),
                   mix: audioMix)
    }

    private static func read(asset: AVAsset, range: CMTimeRange, mix: AVAudioMix?) async -> LoudnessCore.Result? {
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        guard !audioTracks.isEmpty, let reader = try? AVAssetReader(asset: asset) else { return nil }
        reader.timeRange = range
        // **与导出同一口径：48 kHz 立体声**。导出引擎把单声道混成立体声（BS.1770 下
        // 两个全幅通道比单声道多 3.01 LU）；测量若按源的单声道读，归一化就会偏 3 dB
        // （E2E 实测 −14 目标导出 −10.9）。
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
        ]
        let output: AVAssetReaderOutput
        if let mix {
            let mixed = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: settings)
            mixed.audioMix = mix
            output = mixed
        } else if let track = audioTracks.first {
            output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        } else {
            return nil
        }
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        defer {
            if reader.status == .reading { reader.cancelReading() }
        }
        var channels: [[Float]] = []
        var channelCount = 0
        var sampleRate = 0.0
        while let sample = output.copyNextSampleBuffer() {
            defer { CMSampleBufferInvalidate(sample) }
            if channelCount == 0,
               let description = CMSampleBufferGetFormatDescription(sample) {
                let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)
                channelCount = Int(asbd?.pointee.mChannelsPerFrame ?? 0)
                sampleRate = Double(asbd?.pointee.mSampleRate ?? 0)
                guard channelCount > 0 else { return nil }
                channels = Array(repeating: [], count: channelCount)
            }
            guard channelCount > 0, let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                              totalLengthOut: &length,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr,
                  let pointer else { continue }
            let count = length / MemoryLayout<Float>.size
            let frames = count / channelCount
            for channel in channels.indices {
                channels[channel].reserveCapacity(channels[channel].count + frames)
            }
            pointer.withMemoryRebound(to: Float.self, capacity: count) { floats in
                for frame in 0..<frames {
                    for channel in 0..<channelCount {
                        channels[channel].append(floats[frame * channelCount + channel])
                    }
                }
            }
        }
        guard sampleRate > 0, channels.contains(where: { !$0.isEmpty }) else { return nil }
        return LoudnessCore.measure(channels: channels, sampleRate: sampleRate)
    }
}
