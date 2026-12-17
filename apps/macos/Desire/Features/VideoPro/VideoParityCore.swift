import Foundation

/// 预览/导出对齐证据的纯逻辑（v0.9.34 V-01，Foundation-only 进 harness）。
/// 不在 Core 解码媒体；帧/音频采样由 VideoParityService 提供后在这里算指标与阈值。
nonisolated enum VideoParityCore {
    struct Thresholds: Codable, Equatable, Sendable {
        var maxMeanAbsDiff: Double = 6.0
        var maxAudioDeltaDB: Double = 1.0

        static let frameRange: ClosedRange<Double> = 0.5...32.0
        static let audioRange: ClosedRange<Double> = 0.1...6.0

        func validated() throws -> Thresholds {
            guard Self.frameRange.contains(maxMeanAbsDiff),
                  Self.audioRange.contains(maxAudioDeltaDB) else {
                throw VideoParityError.invalidQuery
            }
            return self
        }
    }

    enum FailureCode: String, Codable, CaseIterable, Sendable {
        case frameDiffExceeds = "frame-diff-exceeds-threshold"
        case sizeMismatch = "size-mismatch"
        case frameDecodeFailed = "frame-decode-failed"
        case audioDiffExceeds = "audio-diff-exceeds-threshold"
        case audioTrackMismatch = "audio-track-mismatch"
        case noVideoTrack = "no-video-track"
    }

    struct FrameSample: Codable, Equatable, Sendable {
        var timestamp: Double
        var referenceWidth: Int
        var referenceHeight: Int
        var exportWidth: Int
        var exportHeight: Int
        var meanAbsDiff: Double?
        var p99AbsDiff: Double?
        var maxAbsDiff: Double?
        var failureCode: String?
        var passed: Bool
    }

    struct AudioSample: Codable, Equatable, Sendable {
        var skipped: Bool
        var skipReason: String?
        var referenceIntegratedLUFS: Double?
        var exportIntegratedLUFS: Double?
        var deltaLU: Double?
        var referenceTruePeak: Double?
        var exportTruePeak: Double?
        var deltaTruePeakDB: Double?
        var passed: Bool
        var failureCode: String?
    }

    struct Report: Codable, Equatable, Sendable {
        var kind: String = "export-equivalent"
        var checkedAt: Date
        var destination: String
        var context: String
        var stale: Bool
        var thresholds: Thresholds
        var frames: [FrameSample]
        var audio: AudioSample?
        var passed: Bool
        var failureCodes: [String]
        var declaredPreviewDifferences: [String]
        var semanticNote: String
    }

    enum VideoParityError: String, Error, Equatable, Sendable {
        case noExport = "no-export"
        case staleExport = "stale-export"
        case outputUnreadable = "output-unreadable"
        case referenceFailed = "reference-failed"
        case invalidTime = "invalid-time"
        case invalidQuery = "invalid-query"
        case noVideoTrack = "no-video-track"

        var code: String { rawValue }

        var message: String {
            switch self {
            case .noExport: String(localized: "No verified export is available to compare.")
            case .staleExport: String(localized: "The project changed since the last export. Export again before checking parity.")
            case .outputUnreadable: String(localized: "The exported file could not be read.")
            case .referenceFailed: String(localized: "Could not build the export-equivalent reference.")
            case .invalidTime: String(localized: "Sample times must be within the exported duration (at most 8).")
            case .invalidQuery: String(localized: "Invalid parity check options.")
            case .noVideoTrack: String(localized: "The export has no video track to compare.")
            }
        }
    }

    // MARK: - 帧比较

    /// 逐像素各通道绝对差的最大值作为该像素差；返回 mean/p99/max（0...255）。
    static func frameDiff(reference: [UInt8], export: [UInt8],
                          channels: Int = 4) -> (mean: Double, p99: Double, max: Int)? {
        guard channels > 0, reference.count == export.count,
              reference.count % channels == 0, !reference.isEmpty else { return nil }
        let pixels = reference.count / channels
        var histogram = [Int](repeating: 0, count: 256)
        var sum = 0
        var maxDiff = 0
        for pixel in 0..<pixels {
            var pixelMax = 0
            let base = pixel * channels
            for c in 0..<channels {
                let diff = abs(Int(reference[base + c]) - Int(export[base + c]))
                if diff > pixelMax { pixelMax = diff }
            }
            histogram[pixelMax] += 1
            sum += pixelMax
            if pixelMax > maxDiff { maxDiff = pixelMax }
        }
        let mean = Double(sum) / Double(pixels)
        let rank = Int((Double(pixels - 1) * 0.99).rounded(.up))
        var cumulative = 0
        var p99 = 0
        for value in 0..<256 {
            cumulative += histogram[value]
            if cumulative > rank { p99 = value; break }
        }
        return (mean, Double(p99), maxDiff)
    }

    static func compareFrame(reference: [UInt8], export: [UInt8],
                             referenceWidth: Int, referenceHeight: Int,
                             exportWidth: Int, exportHeight: Int,
                             channels: Int = 4, timestamp: Double,
                             thresholds: Thresholds) -> FrameSample {
        guard referenceWidth == exportWidth, referenceHeight == exportHeight,
              referenceWidth > 0, referenceHeight > 0 else {
            return FrameSample(timestamp: timestamp,
                               referenceWidth: referenceWidth, referenceHeight: referenceHeight,
                               exportWidth: exportWidth, exportHeight: exportHeight,
                               meanAbsDiff: nil, p99AbsDiff: nil, maxAbsDiff: nil,
                               failureCode: FailureCode.sizeMismatch.rawValue, passed: false)
        }
        guard let diff = frameDiff(reference: reference, export: export, channels: channels) else {
            return FrameSample(timestamp: timestamp,
                               referenceWidth: referenceWidth, referenceHeight: referenceHeight,
                               exportWidth: exportWidth, exportHeight: exportHeight,
                               meanAbsDiff: nil, p99AbsDiff: nil, maxAbsDiff: nil,
                               failureCode: FailureCode.frameDecodeFailed.rawValue, passed: false)
        }
        let passed = diff.mean <= thresholds.maxMeanAbsDiff
        return FrameSample(timestamp: timestamp,
                           referenceWidth: referenceWidth, referenceHeight: referenceHeight,
                           exportWidth: exportWidth, exportHeight: exportHeight,
                           meanAbsDiff: diff.mean, p99AbsDiff: diff.p99, maxAbsDiff: Double(diff.max),
                           failureCode: passed ? nil : FailureCode.frameDiffExceeds.rawValue,
                           passed: passed)
    }

    static func failedFrame(timestamp: Double, code: FailureCode) -> FrameSample {
        FrameSample(timestamp: timestamp, referenceWidth: 0, referenceHeight: 0,
                    exportWidth: 0, exportHeight: 0, meanAbsDiff: nil, p99AbsDiff: nil,
                    maxAbsDiff: nil, failureCode: code.rawValue, passed: false)
    }

    // MARK: - 音频比较

    static func compareAudio(reference: LoudnessCore.Result?, export: LoudnessCore.Result?,
                             thresholds: Thresholds) -> AudioSample {
        switch (reference, export) {
        case (nil, nil):
            return AudioSample(skipped: true, skipReason: "no-audio", passed: true)
        case (nil, _), (_, nil):
            return AudioSample(skipped: true, skipReason: nil,
                               passed: false,
                               failureCode: FailureCode.audioTrackMismatch.rawValue)
        case (let r?, let e?):
            let delta = abs(e.integrated - r.integrated)
            let peakDelta = abs(e.truePeak - r.truePeak)
            let passed = delta <= thresholds.maxAudioDeltaDB
            return AudioSample(
                skipped: false, skipReason: nil,
                referenceIntegratedLUFS: r.integrated, exportIntegratedLUFS: e.integrated,
                deltaLU: delta, referenceTruePeak: r.truePeak, exportTruePeak: e.truePeak,
                deltaTruePeakDB: peakDelta, passed: passed,
                failureCode: passed ? nil : FailureCode.audioDiffExceeds.rawValue)
        }
    }

    // MARK: - 默认采样时刻与时长

    static func defaultTimes(duration: Double) -> [Double] {
        guard duration > 0 else { return [] }
        let inset = min(0.05, duration * 0.05)
        return [
            min(max(inset, duration * 0.15), max(0, duration - inset)),
            duration * 0.5,
            min(max(inset, duration * 0.85), max(0, duration - inset)),
        ]
    }

    static func validatedTimes(_ requested: [Double]?, duration: Double) throws -> [Double] {
        guard duration > 0 else { throw VideoParityError.invalidTime }
        guard let requested else { return defaultTimes(duration: duration) }
        guard !requested.isEmpty, requested.count <= 8 else { throw VideoParityError.invalidTime }
        for value in requested {
            guard value.isFinite, value >= 0, value < duration else {
                throw VideoParityError.invalidTime
            }
        }
        return requested
    }

    // MARK: - 声明差异

    /// 明确列出“预览看起来会不一样”的声明原因；这些不是 parity 失败。
    static func declaredPreviewDifferences(previewUsedProxy: Bool,
                                          previewWidth: Int, previewHeight: Int,
                                          exportWidth: Int, exportHeight: Int,
                                          previewFrameRate: Double, exportFrameRate: Double,
                                          hasLoudnessTarget: Bool,
                                          transparentCanvas: Bool,
                                          preservesAlpha: Bool) -> [String] {
        var keys: [String] = []
        if previewUsedProxy { keys.append("proxy") }
        if previewWidth != exportWidth || previewHeight != exportHeight {
            keys.append("preview-resolution-cap")
        }
        if abs(previewFrameRate - exportFrameRate) > 0.01 {
            keys.append("preview-frame-rate")
        }
        if hasLoudnessTarget { keys.append("preview-skips-loudness") }
        if transparentCanvas && !preservesAlpha { keys.append("preview-alpha-flatten") }
        return keys
    }

    static func differenceDescription(_ key: String) -> String {
        switch key {
        case "proxy":
            String(localized: "Preview used proxy media for some clips")
        case "preview-resolution-cap":
            String(localized: "Preview caps the preview render size (export uses full resolution)")
        case "preview-frame-rate":
            String(localized: "Preview frame rate differs from the export frame rate")
        case "preview-skips-loudness":
            String(localized: "Preview skips the project loudness target")
        case "preview-alpha-flatten":
            String(localized: "Preview does not flatten the transparent canvas like the export")
        default:
            key
        }
    }

    // MARK: - 报告

    static func makeReport(destination: URL, context: String, stale: Bool,
                           thresholds: Thresholds, frames: [FrameSample],
                           audio: AudioSample?,
                           declaredDifferences: [String],
                           checkedAt: Date = Date()) -> Report {
        var codes: [String] = []
        for frame in frames {
            if let code = frame.failureCode, !codes.contains(code) { codes.append(code) }
        }
        if let audio, let code = audio.failureCode, !codes.contains(code) { codes.append(code) }
        let passed = codes.isEmpty
        return Report(
            checkedAt: checkedAt, destination: destination.path, context: context,
            stale: stale, thresholds: thresholds, frames: frames, audio: audio,
            passed: passed, failureCodes: codes,
            declaredPreviewDifferences: declaredDifferences,
            semanticNote: String(localized: "Compares export-equivalent frames and loudness only; preview differences listed separately are expected."))
    }

    static func bridgeJSON(_ report: Report) -> [String: Any] {
        func frameJSON(_ frame: FrameSample) -> [String: Any] {
            var json: [String: Any] = [
                "timestamp": frame.timestamp,
                "referenceWidth": frame.referenceWidth,
                "referenceHeight": frame.referenceHeight,
                "exportWidth": frame.exportWidth,
                "exportHeight": frame.exportHeight,
                "passed": frame.passed,
            ]
            if let mean = frame.meanAbsDiff { json["meanAbsDiff"] = mean }
            if let p99 = frame.p99AbsDiff { json["p99AbsDiff"] = p99 }
            if let max = frame.maxAbsDiff { json["maxAbsDiff"] = max }
            if let code = frame.failureCode { json["failureCode"] = code }
            return json
        }
        var json: [String: Any] = [
            "kind": report.kind,
            "checkedAt": report.checkedAt.timeIntervalSince1970,
            "destination": report.destination,
            "context": report.context,
            "stale": report.stale,
            "thresholds": ["maxMeanAbsDiff": report.thresholds.maxMeanAbsDiff,
                           "maxAudioDeltaDB": report.thresholds.maxAudioDeltaDB],
            "frames": report.frames.map(frameJSON),
            "passed": report.passed,
            "failureCodes": report.failureCodes,
            "declaredPreviewDifferences": report.declaredPreviewDifferences,
            "semanticNote": report.semanticNote,
        ]
        if let audio = report.audio {
            var a: [String: Any] = ["skipped": audio.skipped, "passed": audio.passed]
            if let reason = audio.skipReason { a["skipReason"] = reason }
            if let v = audio.referenceIntegratedLUFS { a["referenceIntegratedLUFS"] = v }
            if let v = audio.exportIntegratedLUFS { a["exportIntegratedLUFS"] = v }
            if let v = audio.deltaLU { a["deltaLU"] = v }
            if let v = audio.referenceTruePeak { a["referenceTruePeak"] = v }
            if let v = audio.exportTruePeak { a["exportTruePeak"] = v }
            if let v = audio.deltaTruePeakDB { a["deltaTruePeakDB"] = v }
            if let code = audio.failureCode { a["failureCode"] = code }
            json["audio"] = a
        } else {
            json["audio"] = NSNull()
        }
        return json
    }
}
