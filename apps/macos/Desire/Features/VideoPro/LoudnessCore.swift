import Foundation

/// ITU-R BS.1770-4 综合响度（K 加权 → 400ms 块 75% 重叠 → 绝对/相对门限）与
/// 4× 插值真峰值（v0.8.90）。纯 Foundation（harness 可测），输入按通道的 Float 数组。
/// 增益归一用，**不做限幅**：真峰值超过 −1 dBTP 就少提增益（宁可响度不到）。
nonisolated enum LoudnessCore {
    struct Result: Equatable, Sendable {
        /// 综合响度（LUFS）；没有过门限的块时 = absoluteGate。
        var integrated: Double
        /// 真峰值（dBTP，4× 线性插值估计；不低于采样峰值）。
        var truePeak: Double
        /// 采样峰值（dBFS）。
        var samplePeak: Double
        /// 块响度最大值（短时最响处，LUFS）。
        var blockMax: Double
        /// 过门限的块数。
        var gatedBlocks: Int
    }

    static let absoluteGate: Double = -70
    static let relativeGate: Double = -10
    /// 通道权重：L/R = 1.0，C/Ls/Rs = 1.41（BS.1770 表里 LFE 不计）。
    static func channelWeight(_ index: Int) -> Double {
        index < 2 ? 1.0 : 1.41
    }

    // MARK: - K 加权滤波器

    /// 两级双二阶（高搁架 + 高通）的系数；48 kHz 与标准表格一致（harness 校验），
    /// 其他采样率按同一模拟原型（f0/G/Q）双线性变换得到。
    static func kFilterCoefficients(sampleRate: Double) -> [(b: [Double], a: [Double])] {
        // 48 kHz：直接用标准表格（BS.1770-4 表 1/2）——最常见的采样率必须精确；
        // 设计公式在 997 Hz 处与标准差 0.26 dB（探针实测），只给其他采样率兜底。
        if abs(sampleRate - 48000) < 1 {
            return [(b: [1.53512485958697, -2.69169618940638, 1.19839281085285],
                     a: [1, -1.69065929318241, 0.73248077421585]),
                    (b: [1.0, -2.0, 1.0],
                     a: [1, -1.99004745483398, 0.99007225036621])]
        }
        // 级 1：高搁架 f0 = 1681.97 Hz，G = +3.99984 dB，Q = 0.7071752
        let shelf = bilinearTransform(kind: .shelf, f0: 1681.974450955533, gainDB: 3.99984385397,
                                      q: 0.7071752369554196, sampleRate: sampleRate)
        // 级 2：高通 f0 = 38.13547087602444 Hz，Q = 0.5003270373238773
        let highPass = bilinearTransform(kind: .highPass, f0: 38.13547087602444, gainDB: 0,
                                         q: 0.5003270373238773, sampleRate: sampleRate)
        return [shelf, highPass]
    }

    private enum FilterKind { case shelf, highPass }

    /// RBJ 音频配方（Audio EQ Cookbook）——BS.1770 的系数就是由它得出的。
    private static func bilinearTransform(kind: FilterKind, f0: Double, gainDB: Double,
                                          q: Double, sampleRate: Double) -> (b: [Double], a: [Double]) {
        let a0 = 2 * Double.pi * f0 / sampleRate
        let alpha = sin(a0) / (2 * q)
        let cosw = cos(a0)
        switch kind {
        case .highPass:
            let b0 = (1 + cosw) / 2, b1 = -(1 + cosw), b2 = (1 + cosw) / 2
            let a0d = 1 + alpha, a1 = -2 * cosw, a2 = 1 - alpha
            return ([b0 / a0d, b1 / a0d, b2 / a0d], [1, a1 / a0d, a2 / a0d])
        case .shelf:
            let bigA = pow(10, gainDB / 40)
            let sqrtA = sqrt(bigA)
            let twoSqrtAAlpha = 2 * sqrtA * alpha
            let b0 = bigA * ((bigA + 1) + (bigA - 1) * cosw + twoSqrtAAlpha)
            let b1 = -2 * bigA * ((bigA - 1) + (bigA + 1) * cosw)
            let b2 = bigA * ((bigA + 1) + (bigA - 1) * cosw - twoSqrtAAlpha)
            let a0d = (bigA + 1) - (bigA - 1) * cosw + twoSqrtAAlpha
            let a1 = 2 * ((bigA - 1) - (bigA + 1) * cosw)
            let a2 = (bigA + 1) - (bigA - 1) * cosw - twoSqrtAAlpha
            return ([b0 / a0d, b1 / a0d, b2 / a0d], [1, a1 / a0d, a2 / a0d])
        }
    }

    /// 直接 II 型双二阶。
    static func biquad(_ input: [Double], b: [Double], a: [Double]) -> [Double] {
        var output = [Double](repeating: 0, count: input.count)
        var z1 = 0.0, z2 = 0.0
        for (index, x) in input.enumerated() {
            let y = b[0] * x + z1
            z1 = b[1] * x - a[1] * y + z2
            z2 = b[2] * x - a[2] * y
            output[index] = y
        }
        return output
    }

    // MARK: - 测量

    /// `channels`：各通道样本（长度可不同）。`sampleRate` > 0。
    static func measure(channels: [[Float]], sampleRate: Double) -> Result {
        guard sampleRate > 0, !channels.isEmpty else {
            return Result(integrated: absoluteGate, truePeak: -120, samplePeak: -120, blockMax: -120, gatedBlocks: 0)
        }
        let block = Int((0.4 * sampleRate).rounded())
        let hop = Int((0.1 * sampleRate).rounded())
        let shortest = channels.map(\.count).min() ?? 0
        let samplePeakRaw = channels.flatMap { $0 }.map { abs(Double($0)) }.max() ?? 0
        let samplePeak = db(samplePeakRaw)
        let truePeak = db(truePeakRaw(channels, oversample: 4))
        guard block > 0, shortest >= block else {
            return Result(integrated: absoluteGate, truePeak: truePeak, samplePeak: samplePeak,
                          blockMax: -120, gatedBlocks: 0)
        }
        let stages = kFilterCoefficients(sampleRate: sampleRate)
        let filtered = channels.map { samples -> [Double] in
            var signal = samples.map(Double.init)
            for stage in stages {
                signal = biquad(signal, b: stage.b, a: stage.a)
            }
            return signal
        }
        // 各块的加权功率和
        var powers: [Double] = []
        var start = 0
        while start + block <= shortest {
            var sum = 0.0
            for (index, channel) in filtered.enumerated() {
                var acc = 0.0
                for i in start..<(start + block) {
                    acc += channel[i] * channel[i]
                }
                sum += channelWeight(index) * acc / Double(block)
            }
            powers.append(sum)
            start += hop
        }
        func loudness(_ power: Double) -> Double {
            power > 0 ? -0.691 + 10 * log10(power) : -120
        }
        let blockLoudness = powers.map(loudness)
        let blockMax = blockLoudness.max() ?? -120
        // 绝对门限
        let absolute = zip(powers, blockLoudness).filter { $0.1 > absoluteGate }.map(\.0)
        guard !absolute.isEmpty else {
            return Result(integrated: absoluteGate, truePeak: truePeak, samplePeak: samplePeak,
                          blockMax: blockMax, gatedBlocks: 0)
        }
        let absoluteMean = absolute.reduce(0, +) / Double(absolute.count)
        let relativeThreshold = loudness(absoluteMean) + relativeGate
        let gated = zip(powers, blockLoudness).filter { $0.1 > relativeThreshold }.map(\.0)
        let gatedMean = gated.isEmpty ? absoluteMean : gated.reduce(0, +) / Double(gated.count)
        return Result(integrated: loudness(gatedMean), truePeak: truePeak, samplePeak: samplePeak,
                      blockMax: blockMax, gatedBlocks: gated.count)
    }

    /// 增益（dB）：把 `integrated` 推到 `target`，再受真峰值约束（≤ `truePeakCeiling`）。
    static func normalizationGain(integrated: Double, truePeak: Double, target: Double,
                                  truePeakCeiling: Double = -1) -> Double {
        guard integrated.isFinite, integrated > absoluteGate else { return 0 }
        let wanted = target - integrated
        let allowed = truePeakCeiling - truePeak
        return min(wanted, allowed)
    }

    /// 4× 过采样真峰值：windowed-sinc（Kaiser β=8，每相位 16 抽头，直流增益归一）。
    /// 样本间的峰靠**带限重构**才能估出来——Catmull-Rom 对 3 样本/周期的正弦只能回到
    /// 采样峰值（探针实测 0.866），标准意义上的真峰值必须是过采样滤波。
    static let oversampleTaps: [[Double]] = {
        let beta = 8.0, half = 8.0, taps = 16
        func i0(_ x: Double) -> Double {
            var sum = 1.0, term = 1.0
            for k in 1...30 {
                term *= (x / 2) / Double(k)
                sum += term * term
            }
            return sum
        }
        let denom = i0(beta)
        func kernel(_ t: Double) -> Double {
            guard abs(t) < half else { return 0 }
            let x = t / half
            let window = i0(beta * sqrt(max(0, 1 - x * x))) / denom
            let sinc = abs(t) < 1e-12 ? 1 : sin(Double.pi * t) / (Double.pi * t)
            return sinc * window
        }
        var phases: [[Double]] = []
        for phase in 0..<4 {
            var coefficients: [Double] = []
            for j in 0..<taps {
                coefficients.append(kernel(Double(phase) / 4 - Double(j - taps / 2)))
            }
            let sum = coefficients.reduce(0, +)
            phases.append(coefficients.map { $0 / sum })
        }
        return phases
    }()

    /// 4× 过采样后的峰值（不低于采样峰值）。
    static func truePeakRaw(_ channels: [[Float]], oversample: Int) -> Double {
        var peak: Double = 0
        let taps = oversampleTaps
        let half = taps[0].count / 2
        for channel in channels {
            let count = channel.count
            guard count > 0 else { continue }
            // 边缘用端点样本延拓（半带滤波器在 0/末端才有定义）。
            func sample(_ index: Int) -> Double {
                Double(channel[min(count - 1, max(0, index))])
            }
            for i in 0..<count {
                peak = max(peak, abs(sample(i)))
                for (phase, coefficients) in taps.enumerated() where phase > 0 {
                    var value = 0.0
                    for (j, c) in coefficients.enumerated() {
                        value += c * sample(i - half + j + 1)
                    }
                    peak = max(peak, abs(value))
                }
            }
        }
        return peak
    }

    static func db(_ amplitude: Double) -> Double {
        amplitude > 1e-9 ? 20 * log10(amplitude) : -120
    }
}
