import Foundation

/// 音频处理链的纯 DSP（v0.9.19 ⑤-1，进 harness）。
///
/// 为什么自己写：`AVAudioUnitDynamicsProcessor` 只在 iOS SDK 的公开头里，
/// macOS 没有（本机 SDK 实测）；EQ 虽然有 `AVAudioUnitEQ`，但导出链路是
/// AVAssetReader 的 PCM 泵——统一在这条泵里做，预览与导出同一口径。
nonisolated enum AudioDSPCore {
    /// RBJ cookbook 双二阶（直 I 型），系数按采样率归一。
    struct Biquad: Equatable {
        var b0: Double
        var b1: Double
        var b2: Double
        var a1: Double
        var a2: Double
    }

    static func biquad(for band: AudioFXSettings.EQBand, sampleRate: Double) -> Biquad? {
        let fs = max(8_000, sampleRate)
        let f = min(max(band.frequency, 20), fs * 0.45)
        let w0 = 2 * Double.pi * f / fs
        let cosw = cos(w0)
        let sinw = sin(w0)
        let A = pow(10, band.gainDB / 40)
        switch band.kind {
        case .peak:
            let alpha = sinw / (2 * max(0.1, band.q))
            let a0 = 1 + alpha / A
            return Biquad(b0: (1 + alpha * A) / a0, b1: (-2 * cosw) / a0,
                          b2: (1 - alpha * A) / a0, a1: (-2 * cosw) / a0,
                          a2: (1 - alpha / A) / a0)
        case .lowShelf:
            let alpha = sinw / 2 * sqrt((A + 1 / A) * (1 / 1 - 1) + 2)
            let sqrtA = sqrt(A)
            let a0 = (A + 1) + (A - 1) * cosw + 2 * sqrtA * alpha
            return Biquad(
                b0: A * ((A + 1) - (A - 1) * cosw + 2 * sqrtA * alpha) / a0,
                b1: 2 * A * ((A - 1) - (A + 1) * cosw) / a0,
                b2: A * ((A + 1) - (A - 1) * cosw - 2 * sqrtA * alpha) / a0,
                a1: -2 * ((A - 1) + (A + 1) * cosw) / a0,
                a2: ((A + 1) + (A - 1) * cosw - 2 * sqrtA * alpha) / a0)
        case .highShelf:
            let alpha = sinw / 2 * sqrt((A + 1 / A) * (1 / 1 - 1) + 2)
            let sqrtA = sqrt(A)
            let a0 = (A + 1) - (A - 1) * cosw + 2 * sqrtA * alpha
            return Biquad(
                b0: A * ((A + 1) + (A - 1) * cosw + 2 * sqrtA * alpha) / a0,
                b1: -2 * A * ((A - 1) + (A + 1) * cosw) / a0,
                b2: A * ((A + 1) + (A - 1) * cosw - 2 * sqrtA * alpha) / a0,
                a1: 2 * ((A - 1) - (A + 1) * cosw) / a0,
                a2: ((A + 1) - (A - 1) * cosw - 2 * sqrtA * alpha) / a0)
        }
    }

    /// 交错浮点样本 → 处理 → 交错浮点样本（原地语义由调用方保证）。
    static func process(samples: [Float], channels: Int,
                        sampleRate: Double,
                        settings rawSettings: AudioFXSettings) -> [Float] {
        let ch = max(1, channels)
        let settings = rawSettings.normalized()
        guard settings.isActive, !samples.isEmpty else { return samples }
        var out = samples
        let frameCount = samples.count / ch

        // 1) EQ：串联所有带。
        let biquads = settings.eq.compactMap { biquad(for: $0, sampleRate: sampleRate) }
        if !biquads.isEmpty {
            var states = [(Double, Double)](repeating: (0, 0), count: ch * biquads.count)
            for frame in 0..<frameCount {
                for channel in 0..<ch {
                    var value = Double(out[frame * ch + channel])
                    for (index, coeffs) in biquads.enumerated() {
                        var state = states[channel * biquads.count + index]
                        let y = coeffs.b0 * value + state.0
                        state.0 = coeffs.b1 * value - coeffs.a1 * y + state.1
                        state.1 = coeffs.b2 * value - coeffs.a2 * y
                        states[channel * biquads.count + index] = state
                        value = y
                    }
                    out[frame * ch + channel] = Float(value)
                }
            }
        }

        // 2) 压缩器：立体声联动（同一增益作用到所有声道），dB 域软拐点。
        if let comp = settings.compressor {
            let attack = exp(-1 / (max(0.1, comp.attackMs) / 1000 * sampleRate))
            let release = exp(-1 / (max(1, comp.releaseMs) / 1000 * sampleRate))
            let ratio = max(1, comp.ratio)
            let threshold = comp.thresholdDB
            let knee = max(0.1, comp.kneeDB)
            var smoothedReduction = 0.0
            for frame in 0..<frameCount {
                var peak = 0.0
                for channel in 0..<ch {
                    peak = max(peak, abs(Double(out[frame * ch + channel])))
                }
                let levelDB = 20 * log10(max(peak, 1e-9))
                let over = levelDB - threshold
                var targetReduction = 0.0
                if over >= knee / 2 {
                    targetReduction = (1 / ratio - 1) * over
                } else if over > -knee / 2 {
                    let t = over + knee / 2
                    targetReduction = (1 / ratio - 1) * t * t / (2 * knee)
                }
                let coeff = targetReduction < smoothedReduction ? attack : release
                smoothedReduction = coeff * smoothedReduction + (1 - coeff) * targetReduction
                let gain = pow(10, (smoothedReduction + comp.makeupDB) / 20)
                for channel in 0..<ch {
                    out[frame * ch + channel] = Float(Double(out[frame * ch + channel]) * gain)
                }
            }
        }

        // 3) 限制器：峰值天花板（快攻慢放 + 硬钳底），保证不越界。
        if let ceilingDB = settings.limiterCeilingDB {
            let ceiling = pow(10, ceilingDB / 20)
            let attack = exp(-1 / (0.001 * sampleRate))
            let release = exp(-1 / (0.050 * sampleRate))
            var gain = 1.0
            for frame in 0..<frameCount {
                var peak = 0.0
                for channel in 0..<ch {
                    peak = max(peak, abs(Double(out[frame * ch + channel])) * gain)
                }
                let target = peak > ceiling ? ceiling / peak : 1.0
                let coeff = target < gain ? attack : release
                gain = coeff * gain + (1 - coeff) * target
                for channel in 0..<ch {
                    let value = Double(out[frame * ch + channel]) * gain
                    out[frame * ch + channel] = Float(min(ceiling, max(-ceiling, value)))
                }
            }
        }
        return out
    }
}
