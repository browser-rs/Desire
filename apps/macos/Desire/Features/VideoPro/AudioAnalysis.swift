import AVFoundation
import Foundation

/// 音频峰值分析（v0.8.89，归一化用）：AVAssetReader 读 PCM 浮点，取样本绝对值
/// 峰值（dBFS，满刻度 = 1.0）。按「URL + 修改时间」缓存——同一素材反复归一化
/// 只分析一次。只读前 `maxSeconds`（默认 10 分钟），长素材按头部峰值归一。
nonisolated enum AudioAnalysis {
    struct Result: Sendable {
        var peakDBFS: Double
        var duration: Double
    }

    private struct Entry {
        let modified: Date
        let result: Result?
    }
    nonisolated(unsafe) private static var cache: [String: Entry] = [:]
    private static let lock = NSLock()

    private static func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// 分析峰值；无音轨/读失败返回 nil。
    static func analyze(url: URL, maxSeconds: Double = 600) async -> Result? {
        let path = url.path
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
        if let cached = withLock({ cache[path] }), cached.modified == modified {
            return cached.result
        }
        let result = await readPeak(url: url, maxSeconds: maxSeconds)
        withLock { cache[path] = Entry(modified: modified, result: result) }
        return result
    }

    /// 归一化增益倍数（目标 dBFS / 源峰值）。
    static func gain(peakDBFS: Double, targetDBFS: Double) -> Double {
        let delta = targetDBFS - peakDBFS
        return min(16, max(0.05, pow(10, delta / 20)))
    }

    private static func readPeak(url: URL, maxSeconds: Double) async -> Result? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        guard let reader = try? AVAssetReader(asset: asset) else { return nil }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        defer {
            if reader.status == .reading { reader.cancelReading() }
        }
        let limit = CMTime(seconds: max(0.5, maxSeconds), preferredTimescale: 600)
        var peak: Float = 0
        var framesSeen = 0
        while let sample = output.copyNextSampleBuffer() {
            defer { CMSampleBufferInvalidate(sample) }
            if CMSampleBufferGetPresentationTimeStamp(sample) > limit { break }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                              totalLengthOut: &length,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr,
                  let pointer else { continue }
            let count = length / MemoryLayout<Float>.size
            pointer.withMemoryRebound(to: Float.self, capacity: count) { floats in
                for index in 0..<count {
                    let value = abs(floats[index])
                    if value > peak { peak = value }
                }
            }
            framesSeen += count
        }
        guard framesSeen > 0 else { return nil }
        let clamped = max(peak, 1e-7)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        return Result(peakDBFS: 20 * log10(Double(clamped)), duration: duration)
    }
}
