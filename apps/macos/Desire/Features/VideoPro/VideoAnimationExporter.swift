import AVFoundation
import CoreGraphics
import Foundation

/// 视频时间线片段 → GIF / APNG（v0.9.25 ⑤-1）：复用 `VideoEditorStore.composed(for:)`
/// 的同一条合成（调色/去闪烁/字幕/文字/转场都在），用 AVAssetImageGenerator 带自定义
/// videoComposition 在计划时间点取帧。GIF 交 `GIFEncoder`（ffmpeg 可选调色、ImageIO
/// 管时间）；APNG 用共享 `AnimationAPNGWriter` 边渲染边写（避免整批帧常驻内存）。
/// 无音频；不修改工程/片段。
nonisolated enum VideoAnimationExporter {
    struct Result: Equatable, Sendable {
        let url: URL
        let format: VideoAnimationExportCore.Format
        let frames: Int
        let width: Int
        let height: Int
        let start: Double
        let end: Double
        let fps: Double
        let loop: Int
        let usedFFmpeg: Bool
    }

    enum Failure: LocalizedError {
        case noVideo
        case renderFailed(Int)
        case encodeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noVideo:
                String(localized: "The timeline has no video to export as an animation.")
            case .renderFailed(let index):
                String(format: String(localized: "Frame %lld could not be rendered."), index)
            case .encodeFailed(let message):
                message
            }
        }
    }

    static func export(project: TimelineCore.Project,
                       plan: VideoAnimationExportCore.Plan,
                       destination: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        try Task.checkCancellation()
        let times = VideoAnimationExportCore.frameIndices(plan: plan)
        guard !times.isEmpty else { throw Failure.noVideo }
        let sampler: TimelineFrameSampler.Session
        do {
            sampler = try await TimelineFrameSampler.prepare(
                project: project, times: times, maxWidth: plan.maxWidth, fps: plan.fps)
        } catch TimelineFrameSampler.Failure.noVideo {
            throw Failure.noVideo
        } catch let failure as TimelineFrameSampler.Failure {
            if case .renderFailed(let index) = failure {
                throw Failure.renderFailed(index)
            }
            throw Failure.noVideo
        }
        let output = sampler.output
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)

        switch plan.format {
        case .gif:
            return try await exportGIF(sampler: sampler, plan: plan,
                                       output: output, destination: destination, progress: progress)
        case .apng:
            return try await exportAPNG(sampler: sampler, plan: plan,
                                        output: output, destination: destination, progress: progress)
        }
    }

    private static func image(from sampler: TimelineFrameSampler.Session, at seconds: Double,
                              index: Int) async throws -> CGImage {
        do {
            return try await TimelineFrameSampler.image(from: sampler, at: seconds, index: index)
        } catch TimelineFrameSampler.Failure.renderFailed(let failed) {
            throw Failure.renderFailed(failed)
        } catch {
            throw error
        }
    }

    private static func exportGIF(sampler: TimelineFrameSampler.Session,
                                  plan: VideoAnimationExportCore.Plan,
                                  output: VideoAnimationExportCore.Size,
                                  destination: URL,
                                  progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-video-animation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var frames: [URL] = []
        let times = sampler.times
        for (index, time) in times.enumerated() {
            let image = try await image(from: sampler, at: time, index: index)
            // GIFEncoder 的 ffmpeg 调色按 frame_%05d.png（从 0 连续）找帧。
            let frameURL = directory.appendingPathComponent(
                String(format: "frame_%05lld.png", index))
            do {
                try AnimationImageWriter.writePNG(image, to: frameURL)
            } catch {
                throw Failure.encodeFailed(error.localizedDescription)
            }
            frames.append(frameURL)
            progress(Double(index + 1) / Double(times.count))
        }
        let delay = VideoAnimationExportCore.delayCentiseconds(plan.frameDelay)
        do {
            let encoded = try GIFEncoder.encode(frames: frames,
                                                delays: frames.map { _ in delay },
                                                to: destination,
                                                ffmpeg: FFmpegExporter.locate(),
                                                loop: plan.loop)
            return Result(url: encoded.url, format: .gif, frames: encoded.frames,
                          width: encoded.width, height: encoded.height,
                          start: plan.start, end: plan.end, fps: plan.fps,
                          loop: plan.loop, usedFFmpeg: encoded.usedFFmpeg)
        } catch {
            throw Failure.encodeFailed(error.localizedDescription)
        }
    }

    private static func exportAPNG(sampler: TimelineFrameSampler.Session,
                                   plan: VideoAnimationExportCore.Plan,
                                   output: VideoAnimationExportCore.Size,
                                   destination: URL,
                                   progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        let times = sampler.times
        let writer: AnimationAPNGWriter
        do {
            writer = try AnimationAPNGWriter(url: destination, loop: plan.loop,
                                             frameCount: times.count)
        } catch {
            throw Failure.encodeFailed(error.localizedDescription)
        }
        do {
            for (index, time) in times.enumerated() {
                let image = try await image(from: sampler, at: time, index: index)
                writer.add(image, delay: plan.frameDelay)
                progress(Double(index + 1) / Double(times.count))
            }
            try writer.finish()
        } catch {
            writer.cancel()
            throw error
        }
        return Result(url: destination, format: .apng, frames: times.count,
                      width: output.width, height: output.height,
                      start: plan.start, end: plan.end, fps: plan.fps,
                      loop: plan.loop, usedFFmpeg: false)
    }
}
