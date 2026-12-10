import Foundation

/// 多机位长素材漂移检测（v0.9.14 ⑤-1，Foundation-only）。
///
/// v0.9.12 只估一个常数偏移；这里把素材切成窗口分别估偏移，报告是否出现
/// 漂移。v1 不自动时间拉伸，只给“分段偏移”建议。
nonisolated enum MulticamDriftCore {
    struct SegmentOffset: Equatable, Sendable {
        var start: Double
        var offset: Double
        var confidence: Double
    }

    enum Recommendation: Equatable, Sendable {
        case stable(offset: Double)
        case segmented([SegmentOffset])
        case insufficient
    }

    static let defaultWindow = 10.0
    static let defaultStep = 5.0

    static func segmentOffsets(reference: MulticamSyncCore.Envelope,
                               candidate: MulticamSyncCore.Envelope,
                               windowSeconds: Double = defaultWindow,
                               stepSeconds: Double = defaultStep,
                               maxLag: Double = 10,
                               minConfidence: Double = 0.45) -> [SegmentOffset] {
        guard reference.sampleRate > 0, candidate.sampleRate > 0,
              windowSeconds > 0, stepSeconds > 0 else { return [] }
        let rate = reference.sampleRate
        let window = max(8, Int(windowSeconds * rate))
        let step = max(1, Int(stepSeconds * rate))
        var result: [SegmentOffset] = []
        var startIndex = 0
        while startIndex + window <= reference.samples.count {
            let refSlice = Array(reference.samples[startIndex..<(startIndex + window)])
            let candEnd = min(candidate.samples.count, startIndex + window)
            guard candEnd - startIndex >= 8 else { break }
            let candSlice = Array(candidate.samples[startIndex..<candEnd])
            let refEnv = MulticamSyncCore.Envelope(samples: refSlice, sampleRate: rate)
            let candEnv = MulticamSyncCore.Envelope(samples: candSlice, sampleRate: rate)
            if let estimate = MulticamSyncCore.estimate(
                reference: refEnv, candidate: candEnv,
                maxLag: maxLag, minConfidence: minConfidence) {
                result.append(SegmentOffset(
                    start: Double(startIndex) / rate,
                    offset: estimate.seconds,
                    confidence: estimate.confidence))
            }
            startIndex += step
        }
        return result
    }

    static func spread(_ offsets: [SegmentOffset]) -> Double {
        guard let low = offsets.map(\.offset).min(),
              let high = offsets.map(\.offset).max() else { return 0 }
        return high - low
    }

    static func exceedsFrameTolerance(_ offsets: [SegmentOffset],
                                      fps: Double = 30) -> Bool {
        guard fps > 0 else { return false }
        return spread(offsets) > 1.0 / fps + 1e-9
    }

    static func recommendation(_ offsets: [SegmentOffset],
                               fps: Double = 30,
                               minConfidence: Double = 0.45) -> Recommendation {
        let reliable = offsets.filter { $0.confidence >= minConfidence }
        guard reliable.count >= 2 else { return .insufficient }
        if !exceedsFrameTolerance(reliable, fps: fps) {
            let average = reliable.map(\.offset).reduce(0, +) / Double(reliable.count)
            return .stable(offset: average)
        }
        return .segmented(reliable)
    }
}
