import AVFoundation
import Foundation

/// 多机位自动同步的音频包络读取（v0.9.12 ⑤-1）。只读前 60 秒、单声道 downmix，
/// 不落盘；实际互相关在 Foundation-only 的 `MulticamSyncCore`。
nonisolated enum MulticamAudioSync {
    static let sampleRate: Double = 50

    /// `tmcd` 轨起始时间码（无时间码返回 nil）。
    static func timecode(url: URL) async -> MulticamTimecodeCore.Info? {
        await Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .timecode).first,
                  let reader = try? AVAssetReader(asset: asset) else { return nil }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { return nil }
            reader.add(output)
            guard reader.startReading() else { return nil }
            defer { if reader.status == .reading { reader.cancelReading() } }
            guard let sample = output.copyNextSampleBuffer() else { return nil }
            defer { CMSampleBufferInvalidate(sample) }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { return nil }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0,
                                              lengthAtOffsetOut: nil,
                                              totalLengthOut: &length,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr,
                  let pointer, length >= 18 else { return nil }
            return MulticamTimecodeCore.parse(
                sample: Data(bytes: pointer, count: min(length, 64)))
        }.value
    }

    static func envelope(url: URL, maxSeconds: Double = 60) async -> MulticamSyncCore.Envelope? {
        await Task.detached(priority: .userInitiated) {
            await readEnvelope(url: url, maxSeconds: maxSeconds)
        }.value
    }

    private static func readEnvelope(url: URL, maxSeconds: Double) async -> MulticamSyncCore.Envelope? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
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
        defer { if reader.status == .reading { reader.cancelReading() } }

        var channels = 1
        var sourceRate: Double = 48_000
        let descriptions = (try? await track.load(.formatDescriptions)) ?? []
        if let format = descriptions.first,
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
            channels = max(1, Int(asbd.mChannelsPerFrame))
            sourceRate = max(1, asbd.mSampleRate)
        }
        let framesPerWindow = max(1, Int(sourceRate / sampleRate))
        let windowCount = max(1, Int(maxSeconds * sampleRate))
        var samples: [Float] = []
        samples.reserveCapacity(windowCount)
        var sumSquares: Double = 0
        var framesInWindow = 0

        while let sample = output.copyNextSampleBuffer() {
            defer { CMSampleBufferInvalidate(sample) }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0,
                                              lengthAtOffsetOut: nil,
                                              totalLengthOut: &length,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr,
                  let pointer else { continue }
            let floatCount = length / MemoryLayout<Float>.size
            guard floatCount > 0 else { continue }
            pointer.withMemoryRebound(to: Float.self, capacity: floatCount) { floats in
                var index = 0
                while index + channels <= floatCount && samples.count < windowCount {
                    var sum: Float = 0
                    for channel in 0..<channels {
                        sum += floats[index + channel]
                    }
                    let mono = sum / Float(channels)
                    sumSquares += Double(mono * mono)
                    framesInWindow += 1
                    index += channels
                    if framesInWindow >= framesPerWindow {
                        samples.append(Float(sqrt(sumSquares / Double(framesInWindow))))
                        sumSquares = 0
                        framesInWindow = 0
                    }
                }
            }
            if samples.count >= windowCount { break }
        }
        if framesInWindow > 0, samples.count < windowCount {
            samples.append(Float(sqrt(sumSquares / Double(framesInWindow))))
        }
        guard samples.count >= 8 else { return nil }
        return MulticamSyncCore.Envelope(samples: samples, sampleRate: sampleRate)
    }
}

extension MulticamAudioSync {
    struct Outcome: Sendable, Equatable {
        var angleID: UUID
        var offset: Double?
        var confidence: Double
        var reason: String?
        var overLimit: Bool = false
        /// "timecode" | "audio"（UI 用它说明对齐依据）。
        var method: String = "audio"
    }

    /// 以第一个机位为参考，估每个机位的相对偏移。失败/低置信度返回 reason，
    /// 不写 offset。
    static func offsets(for angles: [MulticamCore.Angle],
                        maxSeconds: Double = 60) async -> [Outcome] {
        guard angles.count >= 2 else {
            return angles.map { Outcome(angleID: $0.id, offset: nil, confidence: 0,
                                        reason: "Need at least two angles") }
        }
        // 逐机位时间码：参考机位有 tmcd 的候选直接用 TC；没有 TC 的候选
        // 回退音频对齐到参考。混合素材不再一刀切全部退回音频。
        var timecodes: [MulticamTimecodeCore.Info?] = []
        for angle in angles {
            timecodes.append(await timecode(url: URL(fileURLWithPath: angle.sourcePath)))
        }
        let referenceTC = timecodes[0]
        var referenceEnvelope: MulticamSyncCore.Envelope?
        var referenceEnvelopeLoaded = false
        var out: [Outcome] = [
            Outcome(angleID: angles[0].id, offset: 0, confidence: 1, reason: nil,
                    method: referenceTC == nil ? "audio" : "timecode"),
        ]
        for (index, angle) in angles.enumerated().dropFirst() {
            if let referenceTC, let candidateTC = timecodes[index] {
                out.append(Outcome(
                    angleID: angle.id,
                    offset: MulticamTimecodeCore.offset(reference: referenceTC,
                                                        candidate: candidateTC),
                    confidence: 1, reason: nil, method: "timecode"))
                continue
            }
            if !referenceEnvelopeLoaded {
                referenceEnvelopeLoaded = true
                referenceEnvelope = await envelope(
                    url: URL(fileURLWithPath: angles[0].sourcePath),
                    maxSeconds: maxSeconds)
            }
            guard let reference = referenceEnvelope else {
                out.append(Outcome(angleID: angle.id, offset: nil, confidence: 0,
                                   reason: "Reference angle has no readable audio",
                                   method: "audio"))
                continue
            }
            guard let candidate = await envelope(url: URL(fileURLWithPath: angle.sourcePath),
                                                 maxSeconds: maxSeconds) else {
                out.append(Outcome(angleID: angle.id, offset: nil, confidence: 0,
                                   reason: "No readable audio track (and no shared timecode)",
                                   method: "audio"))
                continue
            }
            if let result = MulticamSyncCore.estimate(reference: reference,
                                                      candidate: candidate) {
                out.append(Outcome(angleID: angle.id, offset: result.seconds,
                                   confidence: result.confidence, reason: nil,
                                   method: "audio"))
            } else {
                out.append(Outcome(angleID: angle.id, offset: nil, confidence: 0,
                                   reason: "Low confidence or silent/too different audio",
                                   method: "audio"))
            }
        }
        return out
    }

    struct DriftReport: Sendable, Equatable {
        var angleID: UUID
        var label: String
        var summary: String
        var segments: [MulticamCore.OffsetSegment]
    }

    /// 长素材漂移报告（v0.9.15 ⑤-1）：检测 + 生成可应用的分段偏移。
    static func driftReports(for angles: [MulticamCore.Angle],
                             maxSeconds: Double = 180) async -> [DriftReport] {
        guard angles.count >= 2,
              let reference = await envelope(url: URL(fileURLWithPath: angles[0].sourcePath),
                                             maxSeconds: maxSeconds) else { return [] }
        var reports: [DriftReport] = []
        for angle in angles.dropFirst() {
            guard let candidate = await envelope(
                url: URL(fileURLWithPath: angle.sourcePath),
                maxSeconds: maxSeconds) else { continue }
            let segments = MulticamDriftCore.segmentOffsets(
                reference: reference, candidate: candidate)
            guard case .segmented(let reliable) = MulticamDriftCore.recommendation(segments),
                  let first = reliable.first, let last = reliable.last else { continue }
            let spread = MulticamDriftCore.spread(reliable)
            let applied = MulticamDriftCore.appliedSegments(reliable)
            guard applied.count >= 2 else { continue }
            reports.append(DriftReport(
                angleID: angle.id,
                label: angle.label,
                summary: String(format: "%@: ±%.2fs across %d segments (%.0fs–%.0fs)",
                                angle.label, spread, reliable.count,
                                first.start, last.start),
                segments: applied))
        }
        return reports
    }

    /// 兼容旧调用：只要摘要。
    static func driftNotes(for angles: [MulticamCore.Angle],
                           maxSeconds: Double = 180) async -> [String] {
        await driftReports(for: angles, maxSeconds: maxSeconds).map(\.summary)
    }
}
