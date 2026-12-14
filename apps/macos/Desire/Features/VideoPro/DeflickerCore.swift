import Foundation

/// 视频去闪烁的纯逻辑（v0.9.24 ⑤-1，Foundation-only，进 harness）：
/// 从采样亮度求逐帧增益（中位数目标、钳制到 ±20%×强度、3 点平滑、插值）。
/// 采样与分析在 `DeflickerAnalyzer`；渲染在 `GradedVideoCompositor`。
nonisolated struct DeflickerSettings: Codable, Equatable, Sendable {
    /// 0…1（100% 时增益上限 ±20%）。
    var strength: Double
    /// 分析结果（每采样间隔一个增益；nil = 尚未分析/需重新分析）。
    var gains: [Double]? = nil
    /// 分析采样间隔（秒）。
    var sampleInterval: Double = 0.25

    static func normalized(strength: Double, sampleInterval: Double = 0.25) -> DeflickerSettings? {
        guard strength.isFinite, strength > 0.001 else { return nil }
        return DeflickerSettings(
            strength: min(1, max(0, strength)),
            gains: nil,
            sampleInterval: min(2, max(0.1, sampleInterval)))
    }

    func clampedGains() -> [Double]? {
        guard let gains, !gains.isEmpty else { return nil }
        return Array(gains.prefix(DeflickerCore.maxSamples)).map {
            min(1.2, max(0.8, $0))
        }
    }
}

nonisolated enum DeflickerCore {
    static let maxSamples = 240
    static let minSamples = 4
    static let maxGainDelta = 0.2
    /// 静态画面不分析（灰度 0…1 的方差阈值）。
    static let minVariance = 0.0004

    static func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    static func variance(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let m = mean(values)
        return values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count)
    }

    static func shouldSkip(samples: [Double]) -> Bool {
        guard samples.count >= minSamples else { return true }
        let valid = samples.filter { $0.isFinite }
        guard valid.count >= minSamples else { return true }
        return variance(valid) < minVariance
    }

    /// 逐采样增益：目标 = 有效样本的中位数；raw = target / mean；钳到 1±maxDelta×strength；
    /// 再做 3 点移动平均（端点复制）。无效样本（非有限/≤0.01）记 1.0。
    static func gains(samples: [Double], strength: Double) -> [Double] {
        guard !samples.isEmpty else { return [] }
        let s = min(1, max(0, strength))
        guard s > 0.001 else { return samples.map { _ in 1.0 } }
        let valid = samples.filter { $0.isFinite && $0 > 0.01 }.sorted()
        guard valid.count >= 2 else { return samples.map { _ in 1.0 } }
        let target = valid[valid.count / 2]
        let limit = maxGainDelta * s
        let raw = samples.map { sample -> Double in
            guard sample.isFinite, sample > 0.01 else { return 1.0 }
            let wanted = target / sample
            return min(1 + limit, max(1 - limit, wanted))
        }
        var smoothed = raw
        for i in raw.indices {
            let a = raw[max(0, i - 1)]
            let b = raw[i]
            let c = raw[min(raw.count - 1, i + 1)]
            // 3 点加权（0.25/0.5/0.25）：抑制逐帧抖动，同时别把闪烁补偿本身抹平。
            smoothed[i] = a * 0.25 + b * 0.5 + c * 0.25
        }
        return smoothed
    }

    /// 按源内时间插值增益；越界取首尾；空 = 1。
    static func gain(at gains: [Double], sampleInterval: Double, sourceTime: Double) -> Double {
        guard !gains.isEmpty else { return 1.0 }
        let interval = min(2, max(0.1, sampleInterval))
        let position = max(0, sourceTime) / interval
        let lower = Int(position.rounded(.down))
        let upper = min(gains.count - 1, lower + 1)
        guard lower < gains.count else { return gains[gains.count - 1] }
        let fraction = position - Double(lower)
        return gains[lower] + (gains[upper] - gains[lower]) * fraction
    }

    struct Summary: Equatable, Sendable {
        var minGain: Double
        var maxGain: Double
        var meanGain: Double
    }

    static func summarize(_ gains: [Double]) -> Summary {
        guard let lo = gains.min(), let hi = gains.max() else {
            return Summary(minGain: 1, maxGain: 1, meanGain: 1)
        }
        return Summary(minGain: lo, maxGain: hi, meanGain: mean(gains))
    }
}
