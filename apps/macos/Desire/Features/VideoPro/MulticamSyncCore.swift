import Foundation

/// 多机位音频对齐纯逻辑（v0.9.12 ⑤-1，Foundation-only）。
///
/// 输入：参考/候选机位的单声道 RMS 包络（同一采样率，约 50 Hz）。输出：
/// `sourceTime = timeline + offset` 的常数偏移与归一化置信度。只做常数偏移，
/// 不做时间拉伸/漂移校正；低置信度/静音返回 nil，交给手动偏移。
nonisolated enum MulticamSyncCore {
    struct Envelope: Equatable, Sendable {
        var samples: [Float]
        var sampleRate: Double

        var duration: Double {
            sampleRate > 0 ? Double(samples.count) / sampleRate : 0
        }
    }

    struct Offset: Equatable, Sendable {
        var seconds: Double
        var confidence: Double
    }

    /// 返回使 `candidate[i] ≈ reference[i - lag]` 的 lag（秒）。
    /// 例如候选录音比参考晚 0.5s，返回 +0.5，`sourceStart` 加 0.5。
    static func estimate(reference: Envelope, candidate: Envelope,
                         maxLag: Double = 10,
                         minConfidence: Double = 0.45) -> Offset? {
        guard reference.sampleRate > 0, candidate.sampleRate > 0,
              abs(reference.sampleRate - candidate.sampleRate) < 0.01,
              reference.samples.count >= 8, candidate.samples.count >= 8,
              maxLag > 0 else { return nil }
        let ref = reference.samples
        let cand = candidate.samples
        let maxLagSamples = min(Int(maxLag * reference.sampleRate),
                                min(ref.count - 1, cand.count - 1))
        guard maxLagSamples >= 1 else { return nil }
        let refMean = mean(ref)
        let candMean = mean(cand)
        let refVar = variance(ref, mean: refMean)
        let candVar = variance(cand, mean: candMean)
        // 静音/近乎常量：没有可对齐的结构。
        guard refVar > 1e-8, candVar > 1e-8 else { return nil }
        // 用**整段**能量做归一化，而不是只算重叠段：稀疏脉冲在只重叠 1 个点时
        // 也会得到相关系数 1，会把正确偏移埋掉。
        let refTotalEnergy = refVar * Double(ref.count)
        let candTotalEnergy = candVar * Double(cand.count)
        guard refTotalEnergy > 1e-10, candTotalEnergy > 1e-10 else { return nil }

        var bestLag = 0
        var best = -Double.infinity
        for lag in -maxLagSamples...maxLagSamples {
            // 候选 i 对应参考 i-lag；只在两者都有样本时比较。
            let start = max(0, lag)
            let end = min(cand.count, ref.count + lag)
            guard end - start >= 8 else { continue }
            var numerator = 0.0
            for i in start..<end {
                let a = Double(ref[i - lag]) - refMean
                let b = Double(cand[i]) - candMean
                numerator += a * b
            }
            let score = numerator / sqrt(refTotalEnergy * candTotalEnergy)
            if score > best {
                best = score
                bestLag = lag
            }
        }
        guard best.isFinite, best >= minConfidence else { return nil }
        return Offset(seconds: Double(bestLag) / reference.sampleRate,
                      confidence: max(0, min(1, best)))
    }

    private static func mean(_ values: [Float]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0.0) { $0 + Double($1) } / Double(values.count)
    }

    private static func variance(_ values: [Float], mean: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0.0) { sum, value in
            let delta = Double(value) - mean
            return sum + delta * delta
        } / Double(values.count)
    }
}
