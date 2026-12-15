import AVFoundation
import CoreGraphics
import Foundation

/// VideoPro 时间线取帧采样器（v0.9.26 ⑤-1）：从 `VideoAnimationExporter` 抽出的
/// 共用部分——同一条 `VideoEditorStore.composed(for:)` 合成、同一套 renderSize 与
/// AVAssetImageGenerator/videoComposition 配置。GIF/APNG 与 PNG/JPEG 帧序列共用。
nonisolated enum TimelineFrameSampler {
    struct Session {
        let generator: AVAssetImageGenerator
        let output: VideoAnimationExportCore.Size
        let times: [Double]
    }

    enum Failure: LocalizedError {
        case noVideo
        case renderFailed(Int)

        var errorDescription: String? {
            switch self {
            case .noVideo:
                String(localized: "The timeline has no video to export as an animation.")
            case .renderFailed(let index):
                String(format: String(localized: "Frame %lld could not be rendered."), index)
            }
        }
    }

    /// maxWidth = nil/0 表示 source 原尺寸；否则按宽等比只缩不放（复用动画导出口径）。
    static func prepare(project: TimelineCore.Project, times: [Double],
                        maxWidth: Int?, fps: Double) async throws -> Session {
        try Task.checkCancellation()
        let composed = await VideoEditorStore.composed(for: project)
        let composition = composed.composition
        let tracks = composition.tracks(withMediaType: .video)
        guard !tracks.isEmpty else { throw Failure.noVideo }
        let natural = tracks.first(where: {
            $0.naturalSize.width > 0 && $0.naturalSize.height > 0
        })?.naturalSize ?? CGSize(width: 1280, height: 720)
        let base = VideoEditorStore.baseRenderSize(project: project, natural: natural)
        let output = VideoAnimationExportCore.scaledSize(
            width: Int(base.width.rounded()),
            height: Int(base.height.rounded()),
            maxWidth: maxWidth ?? Int.max)
        guard !times.isEmpty else { throw Failure.noVideo }
        let renderSize = CGSize(width: output.width, height: output.height)

        let generator = AVAssetImageGenerator(asset: composition)
        generator.appliesPreferredTrackTransform = false
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.01, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.01, preferredTimescale: 600)
        generator.maximumSize = renderSize
        if let builder = composed.videoConfig {
            var config = builder(renderSize)
            config.renderSize = renderSize
            generator.videoComposition = AVVideoComposition(configuration: config)
        } else {
            var config = AVVideoComposition.Configuration()
            config.renderSize = renderSize
            config.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, Int(fps))))
            generator.videoComposition = AVVideoComposition(configuration: config)
        }
        return Session(generator: generator, output: output, times: times)
    }

    static func image(from session: Session, at seconds: Double, index: Int) async throws -> CGImage {
        try Task.checkCancellation()
        do {
            let (image, _) = try await session.generator.image(
                at: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
            if Task.isCancelled { throw CancellationError() }
            return image
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw Failure.renderFailed(index + 1)
        }
    }
}
