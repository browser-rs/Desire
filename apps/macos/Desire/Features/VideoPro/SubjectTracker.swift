import AVFoundation
import CoreGraphics
import Foundation
import Vision

/// 人物主体跟踪（v0.9.17 ⑤-1）：4 fps 采样 + `VNDetectHumanRectanglesRequest`，
/// 生成归一化矩形关键帧（`ClipMaskCore.Mask.keyframes`）。≤60 秒/≤240 帧；
/// 无人/失败返回空数组，调用方明确报 “No subject found”，不写假帧。
@MainActor
enum SubjectTracker {
    nonisolated static let sampleFPS = 4.0
    nonisolated static let maxSeconds = 60.0
    nonisolated static let maxSamples = 260

    static func track(url: URL, sourceStart: Double, duration: Double,
                      maxSeconds: Double = SubjectTracker.maxSeconds)
        async -> [ClipMaskCore.Keyframe] {
        guard duration > 0, maxSeconds > 0 else { return [] }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let step = 1.0 / sampleFPS
        let end = min(duration, maxSeconds)
        var observations: [SubjectTrackCore.Observation] = []
        var time = 0.0
        while time < end && observations.count < maxSamples {
            let cm = CMTime(seconds: sourceStart + time, preferredTimescale: 600)
            if let image = try? await generator.image(at: cm).image,
               let box = humanBox(in: image) {
                observations.append(SubjectTrackCore.Observation(
                    time: time, rect: box.rect, confidence: box.confidence))
            }
            time += step
        }
        return SubjectTrackCore.keyframes(from: observations)
    }

    private static func humanBox(in image: CGImage) -> (rect: CGRect, confidence: Double)? {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }
        let rect = SubjectTrackCore.clampRect(observation.boundingBox)
        return (rect, Double(observation.confidence))
    }
}
