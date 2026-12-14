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

        // 0) 降噪（v0.9.21 ⑤-1）：谱减法，接在 EQ 之前——先把底噪拿掉再谈音色。
        if let stage = settings.denoise {
            out = denoise(samples: out, channels: ch, sampleRate: sampleRate, settings: stage)
        }

        // 0.5) 噪声门（v0.9.22 ⑤-2）：阈值以下压到 range，hold 防抖。
        if let gate = settings.gate {
            out = Self.gate(samples: out, channels: ch, sampleRate: sampleRate, settings: gate)
        }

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

    // MARK: - 噪声门（v0.9.22 ⑤-2）

    /// 流式噪声门：逐采样包络 + attack/release 平滑 + hold。状态跨块保留（渲染
    /// 管线一次喂 640–8192 帧不等，不能每块重置）。
    struct GateProcessor {
        let channels: Int
        let threshold: Double
        let rangeGain: Double
        let attackCoeff: Double
        let releaseCoeff: Double
        let holdSamples: Int
        private var gain: [Double]
        private var hold: [Int]

        init(settings: AudioFXSettings.Gate, channels: Int, sampleRate: Double) {
            let ch = max(1, channels)
            self.channels = ch
            self.threshold = pow(10, settings.thresholdDB / 20)
            self.rangeGain = pow(10, settings.rangeDB / 20)
            let attackSamples = max(1.0, settings.attackMs / 1000 * sampleRate)
            let releaseSamples = max(1.0, settings.releaseMs / 1000 * sampleRate)
            self.attackCoeff = exp(-1 / attackSamples)
            self.releaseCoeff = exp(-1 / releaseSamples)
            self.holdSamples = max(0, Int(settings.holdMs / 1000 * sampleRate))
            self.gain = [Double](repeating: 1, count: ch)
            self.hold = [Int](repeating: 0, count: ch)
        }

        mutating func process(_ input: [Float]) -> [Float] {
            guard !input.isEmpty else { return input }
            var out = input
            let frames = input.count / channels
            for frame in 0..<frames {
                for channel in 0..<channels {
                    let index = frame * channels + channel
                    let level = abs(Double(input[index]))
                    var target = rangeGain
                    if level >= threshold {
                        hold[channel] = holdSamples
                        target = 1
                    } else if hold[channel] > 0 {
                        hold[channel] -= 1
                        target = 1
                    }
                    // 开门用 attack、关门用 release（与压缩器同一口径）。
                    let coeff = target > gain[channel] ? attackCoeff : releaseCoeff
                    gain[channel] = coeff * gain[channel] + (1 - coeff) * target
                    out[index] = Float(Double(input[index]) * gain[channel])
                }
            }
            return out
        }
    }

    /// 整段门限（harness / 非流式调用）。
    static func gate(samples: [Float], channels: Int, sampleRate: Double,
                     settings: AudioFXSettings.Gate) -> [Float] {
        var processor = GateProcessor(settings: settings, channels: channels,
                                      sampleRate: sampleRate)
        return processor.process(samples)
    }

    // MARK: - 降噪（v0.9.21 ⑤-1）

    /// 整段降噪：一次性版本（harness / 非流式调用）。渲染管线按 CMSampleBuffer 分块，
    /// 走 `StreamingDenoise`——把整段先攒起来长视频会吃光内存。
    static func denoise(samples: [Float], channels: Int, sampleRate: Double,
                        settings: AudioFXSettings.Denoise) -> [Float] {
        let ch = max(1, channels)
        let frameCount = samples.count / ch
        let amount = min(max(settings.amount, 0), 1)
        guard amount > 0, frameCount >= fftSize else { return samples }
        var stream = StreamingDenoise(channels: ch, amount: amount,
                                      noise: noiseSpectrum(samples: samples, channels: ch))
        var out = stream.process(samples)
        out.append(contentsOf: stream.flush())
        return out
    }

    /// STFT 参数：Hann 窗、2048 点、50% 重叠。
    static let fftSize = 2_048
    static var hop: Int { fftSize / 2 }

    /// 噪声幅度谱：取**最安静的若干帧**（最安静 10%，1–8 帧）的平均幅度。
    /// 不用"开头 0.5 秒"：一上来就说话的录音会把语音当噪声减掉（谱减法最典型的翻车）。
    static func noiseSpectrum(samples: [Float], channels: Int) -> [[Double]] {
        let ch = max(1, channels)
        let frameCount = samples.count / ch
        let binCount = fftSize / 2 + 1
        var result = [[Double]](repeating: [Double](repeating: 0, count: binCount), count: ch)
        guard frameCount >= fftSize else { return result }
        var window = [Double](repeating: 0, count: fftSize)
        for index in 0..<fftSize {
            window[index] = 0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(fftSize))
        }
        var real = [Double](repeating: 0, count: fftSize)
        var imag = [Double](repeating: 0, count: fftSize)
        var energies = [(offset: Int, energy: Double)]()
        let offsets = Array(stride(from: 0, through: frameCount - fftSize, by: hop))
        for channel in 0..<ch {
            energies.removeAll(keepingCapacity: true)
            for offset in offsets {
                var sum = 0.0
                for index in 0..<fftSize {
                    let value = Double(samples[(offset + index) * ch + channel])
                    sum += value * value
                }
                energies.append((offset, sum))
            }
            let quiet = energies.sorted { $0.energy < $1.energy }
                .prefix(max(1, min(energies.count / 10, 8)))
            for entry in quiet {
                fillFrame(samples, channel: channel, channels: ch, offset: entry.offset,
                          window: window, real: &real, imag: &imag)
                fft(real: &real, imag: &imag, inverse: false)
                for bin in 0..<binCount {
                    result[channel][bin] += sqrt(real[bin] * real[bin] + imag[bin] * imag[bin])
                }
            }
            let count = Double(max(quiet.count, 1))
            for bin in 0..<binCount {
                result[channel][bin] /= count
            }
        }
        return result
    }

    /// 流式谱减：以固定的噪声幅度谱逐块处理，跨块保留输入尾巴与输出重叠。
    /// 块大小任意（渲染器一次给 640–8192 帧不等）：内部按"绝对位置"记帧与输出，
    /// 只输出**已定稿**的采样（窗口重叠已经叠满的），不足的部分留到下一次。
    struct StreamingDenoise {
        let channels: Int
        let over: Double
        let floorRatio: Double
        let window: [Double]
        let noise: [[Double]]
        /// 每个声道的最近 hop 个输入样本（拼帧用）。
        private var tail: [[Double]]
        /// 待输出与已叠权重：下标 0 = 绝对位置 `emitted`。
        private var pending: [[Double]]
        private var pendingWeight: [[Double]]
        /// 已喂入的帧数 / 下一帧的绝对起点 / 已输出的帧数。
        private var fed = 0
        private var nextFrame = 0
        private var emitted = 0

        init(channels: Int, amount: Double, noise: [[Double]]) {
            let ch = max(1, channels)
            self.channels = ch
            let strength = min(max(amount, 0), 1)
            self.over = 1 + 2.5 * strength
            self.floorRatio = 0.02 + 0.05 * strength
            self.noise = noise
            var window = [Double](repeating: 0, count: AudioDSPCore.fftSize)
            for index in 0..<AudioDSPCore.fftSize {
                window[index] = 0.5 - 0.5 * cos(
                    2 * Double.pi * Double(index) / Double(AudioDSPCore.fftSize))
            }
            self.window = window
            let hopSize = AudioDSPCore.hop
            self.tail = [[Double]](repeating: [Double](repeating: 0, count: hopSize),
                                   count: ch)
            self.pending = [[Double]](repeating: [], count: ch)
            self.pendingWeight = [[Double]](repeating: [], count: ch)
        }

        /// 吃一块交错样本，返回已经定稿的交错输出（可能比输入短；尾巴留在内部）。
        mutating func process(_ input: [Float]) -> [Float] {
            pump(input, addsFrames: true)
        }

        /// 收尾：补一帧的零，把最后不足一帧的位置补满并输出到 `fed` 为止。
        mutating func flush() -> [Float] {
            pump([Float](repeating: 0, count: AudioDSPCore.fftSize * channels), addsFrames: false)
        }

        private mutating func pump(_ input: [Float], addsFrames: Bool) -> [Float] {
            let size = AudioDSPCore.fftSize
            let hopSize = AudioDSPCore.hop
            let frames = input.count / channels
            guard frames > 0 else { return [] }
            let base = fed - hopSize
            // 帧起点对所有声道是同一份（声道循环共用，别在声道之间推进）。
            var starts: [Int] = []
            var start = max(nextFrame, base)
            while start + size <= base + hopSize + frames {
                starts.append(start)
                start += hopSize
            }
            nextFrame = max(nextFrame, start)
            var real = [Double](repeating: 0, count: size)
            var imag = [Double](repeating: 0, count: size)
            for channel in 0..<channels {
                var combined = tail[channel]
                combined.reserveCapacity(hopSize + frames)
                for frame in 0..<frames {
                    combined.append(Double(input[frame * channels + channel]))
                }
                for frameStart in starts {
                    let offset = frameStart - base
                    for index in 0..<size {
                        real[index] = combined[offset + index] * window[index]
                        imag[index] = 0
                    }
                    fft(real: &real, imag: &imag, inverse: false)
                    for bin in 0..<noise[channel].count {
                        let magnitude = sqrt(real[bin] * real[bin] + imag[bin] * imag[bin])
                        let target = max(magnitude - over * noise[channel][bin],
                                         floorRatio * noise[channel][bin])
                        let scale = magnitude > 1e-12 ? target / magnitude : 0
                        real[bin] *= scale
                        imag[bin] *= scale
                        if bin > 0 && bin < size - bin {
                            real[size - bin] = real[bin]
                            imag[size - bin] = -imag[bin]
                        }
                    }
                    fft(real: &real, imag: &imag, inverse: true)
                    let begin = frameStart - emitted
                    guard begin >= 0 else { continue }
                    let needed = begin + size - pending[channel].count
                    if needed > 0 {
                        pending[channel].append(contentsOf: [Double](repeating: 0, count: needed))
                        pendingWeight[channel].append(
                            contentsOf: [Double](repeating: 0, count: needed))
                    }
                    for index in 0..<size {
                        pending[channel][begin + index] += real[index] * window[index]
                        pendingWeight[channel][begin + index] += window[index] * window[index]
                    }
                }
                var newTail = [Double](repeating: 0, count: hopSize)
                for index in 0..<hopSize {
                    newTail[index] = combined[combined.count - hopSize + index]
                }
                tail[channel] = newTail
            }
            if addsFrames { fed += frames }
            // 位置 p 的窗口叠加要等"从 p 开始的那一帧"也算过（它给 p 的权重是 0，但那一帧
            // 还要给更远处累加）——所以只能输出到下一帧起点为止。多输出一个 hop 就会把
            // 下一帧要累加的位置提前定稿，并让那次累加落到已输出的负下标上。
            let emitUpTo = min(nextFrame, fed)
            guard emitUpTo > emitted else { return [] }
            let count = emitUpTo - emitted
            for channel in 0..<channels where pending[channel].count < count {
                pending[channel].append(contentsOf: [Double](repeating: 0, count: count - pending[channel].count))
                pendingWeight[channel].append(
                    contentsOf: [Double](repeating: 0, count: count - pendingWeight[channel].count))
            }
            var out = [Float](repeating: 0, count: count * channels)
            for frame in 0..<count {
                for channel in 0..<channels {
                    let weight = pendingWeight[channel][frame]
                    out[frame * channels + channel] = Float(
                        weight > 1e-9 ? pending[channel][frame] / weight : 0)
                }
            }
            for channel in 0..<channels {
                let drop = min(count, pending[channel].count)
                pending[channel].removeFirst(drop)
                pendingWeight[channel].removeFirst(drop)
            }
            emitted = emitUpTo
            return out
        }
    }

    private static func fillFrame(_ samples: [Float], channel: Int, channels: Int,
                                  offset: Int, window: [Double],
                                  real: inout [Double], imag: inout [Double]) {
        for index in 0..<real.count {
            real[index] = Double(samples[(offset + index) * channels + channel]) * window[index]
            imag[index] = 0
        }
    }

    /// 迭代 radix-2 FFT（原地、共轭对称的实信号可以整谱跑）。逆变换不缩放，
    /// 调用方在归一化里一起算（这里逆变换按 1/N 缩放，保持"正逆互逆"）。
    static func fft(real: inout [Double], imag: inout [Double], inverse: Bool) {
        let n = real.count
        guard n >= 2, n & (n - 1) == 0 else { return }
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 {
                j ^= bit
                bit >>= 1
            }
            j |= bit
            if i < j {
                real.swapAt(i, j)
                imag.swapAt(i, j)
            }
        }
        var length = 2
        while length <= n {
            let angle = (inverse ? 2 : -2) * Double.pi / Double(length)
            let wReal = cos(angle)
            let wImag = sin(angle)
            var start = 0
            while start < n {
                var uReal = 1.0
                var uImag = 0.0
                for offset in 0..<(length / 2) {
                    let even = start + offset
                    let odd = even + length / 2
                    let tReal = real[odd] * uReal - imag[odd] * uImag
                    let tImag = real[odd] * uImag + imag[odd] * uReal
                    real[odd] = real[even] - tReal
                    imag[odd] = imag[even] - tImag
                    real[even] += tReal
                    imag[even] += tImag
                    let nextReal = uReal * wReal - uImag * wImag
                    uImag = uReal * wImag + uImag * wReal
                    uReal = nextReal
                }
                start += length
            }
            length <<= 1
        }
        if inverse {
            let scale = 1 / Double(n)
            for index in 0..<n {
                real[index] *= scale
                imag[index] *= scale
            }
        }
    }
}
