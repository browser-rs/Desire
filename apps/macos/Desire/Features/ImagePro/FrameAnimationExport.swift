import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 逐帧动画导出（v0.9.21 ⑥-1）：把可见图层逐帧渲染出来，写成 GIF（复用 `GIFEncoder`）
/// 或 APNG（ImageIO 的多帧 PNG）。计划与边界在 `FrameAnimationCore`；这里只管渲染、编码、
/// 落盘（先写 `.partial`，成功才改名——中断不留半成品）。动图 WebP 本机 ImageIO 写不了
/// （目标类型里根本没有），不提供。
@MainActor
enum FrameAnimationExport {
    struct Result: Equatable {
        let url: URL
        let format: FrameAnimationCore.Format
        let frames: Int
        let width: Int
        let height: Int
        let frameDuration: Double
        let loop: Int
        let usedFFmpeg: Bool
        /// 逐帧延时（v0.9.25 ⑥-2）；nil = 统一帧时长。
        let frameDelays: [Double]?
    }

    enum Failure: LocalizedError {
        case plan(FrameAnimationCore.Failure)
        case renderFailed(Int)
        case encodeFailed(String)

        var errorDescription: String? {
            switch self {
            case .plan(.noVisibleLayers):
                String(localized: "There are no visible layers to animate — show at least one layer.")
            case .plan(.tooManyFrames):
                String(localized: "A frame animation has at most 120 frames — hide some layers or split the document.")
            case .plan(.invalidDuration):
                String(localized: "Frame duration must be between 0.02 and 10 seconds.")
            case .plan(.invalidLoop):
                String(localized: "Loop count must be 0 (forever) or up to 1000.")
            case .plan:
                String(localized: "The frame animation could not be planned.")
            case .renderFailed(let index):
                String(format: String(localized: "Frame %lld could not be rendered."), index)
            case .encodeFailed(let message):
                message
            }
        }
    }

    static func export(document: ImageEditorDocument,
                       format: FrameAnimationCore.Format,
                       order: FrameAnimationCore.FrameOrder,
                       frameDuration: Double,
                       loop: Int,
                       frameDelays: [Double]? = nil,
                       to url: URL) throws -> Result {
        let plan: FrameAnimationCore.Plan
        // 动图导入的帧序列优先（v0.9.24 ⑥-1）：只保留仍存在的图层，不依赖可见性。
        let existing = Set(document.layers.map(\.id))
        let sequence = (document.frameSequence ?? []).filter { existing.contains($0) }
        if sequence.count >= 2 {
            switch FrameAnimationCore.planExplicit(
                frameIDs: sequence, order: order, frameDuration: frameDuration,
                loop: loop, format: format, frameDelays: frameDelays) {
            case .failure(let failure): throw Failure.plan(failure)
            case .success(let success): plan = success
            }
        } else {
            switch FrameAnimationCore.plan(
                layers: document.layers.map { ($0.id, $0.isVisible) },
                order: order, frameDuration: frameDuration, loop: loop, format: format,
                frameDelays: frameDelays) {
            case .failure(let failure): throw Failure.plan(failure)
            case .success(let success): plan = success
            }
        }
        var images: [CGImage] = []
        for (index, layerID) in plan.layerIDs.enumerated() {
            guard let image = document.frameComposite(layerID: layerID) else {
                throw Failure.renderFailed(index + 1)
            }
            // 非破坏裁剪（v0.9.23 ⑧-2）：每帧合成后按文档 cropRect 裁。
            images.append(document.croppedForExport(image))
        }
        switch format {
        case .gif:
            return try writeGIF(images: images, plan: plan, to: url)
        case .apng:
            return try writeAPNG(images: images, plan: plan, to: url)
        }
    }

    // MARK: - 编码

    private static func writeGIF(images: [CGImage], plan: FrameAnimationCore.Plan,
                                 to url: URL) throws -> Result {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-frame-animation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var frames: [URL] = []
        for (index, image) in images.enumerated() {
            // 名字要匹配 GIFEncoder 里 ffmpeg 的图案输入（frame_%05d.png），
            // 否则调色那一步找不到输入、静默回落成不调色。
            let frameURL = directory.appendingPathComponent(String(format: "frame_%05lld.png", index))
            try writePNG(image, to: frameURL)
            frames.append(frameURL)
        }
        let uniformDelay = FrameAnimationCore.delayCentiseconds(plan.frameDuration)
        let delays = plan.frameDelays.map { FrameAnimationCore.delayCentiseconds($0) }
            ?? frames.map { _ in uniformDelay }
        do {
            let result = try GIFEncoder.encode(frames: frames, delays: delays,
                                               to: url, ffmpeg: FFmpegExporter.locate(),
                                               loop: plan.loop)
            return Result(url: result.url, format: .gif, frames: result.frames,
                          width: result.width, height: result.height,
                          frameDuration: plan.frameDuration, loop: plan.loop,
                          usedFFmpeg: result.usedFFmpeg,
                          frameDelays: plan.frameDelays)
        } catch {
            throw Failure.encodeFailed(error.localizedDescription)
        }
    }

    private static func writeAPNG(images: [CGImage], plan: FrameAnimationCore.Plan,
                                  to url: URL) throws -> Result {
        guard let first = images.first else { throw Failure.plan(.noVisibleLayers) }
        do {
            // 共享 writer（v0.9.25 ⑤-1 抽出）：行为与原来完全一致（.partial.png → 改名）。
            let delays = plan.frameDelays
                ?? Array(repeating: plan.frameDuration, count: images.count)
            try AnimationImageWriter.writeAPNG(images: images, delays: delays,
                                               loop: plan.loop, to: url)
        } catch {
            throw Failure.encodeFailed(error.localizedDescription)
        }
        return Result(url: url, format: .apng, frames: images.count,
                      width: first.width, height: first.height,
                      frameDuration: plan.frameDuration, loop: plan.loop, usedFFmpeg: false,
                      frameDelays: plan.frameDelays)
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.encodeFailed(String(localized: "The frame file could not be created."))
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw Failure.encodeFailed(String(localized: "The frame file could not be finalized."))
        }
    }
}
