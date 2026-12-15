import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 动图写出的共享落盘层（v0.9.25 ⑤-1 从 ImagePro 的 `FrameAnimationExport` 抽出）：
/// APNG 用 ImageIO 多帧 PNG 容器；先写 `<名字>.partial.png`，成功才改名，中断不留半成品。
/// GIF 仍走 `GIFEncoder`（ffmpeg 只管调色、ImageIO 管时间）。
nonisolated enum AnimationImageError: LocalizedError {
    case cannotCreate
    case cannotFinalize

    var errorDescription: String? {
        switch self {
        case .cannotCreate: String(localized: "The APNG file could not be created.")
        case .cannotFinalize: String(localized: "The APNG file could not be finalized.")
        }
    }
}

/// 可逐帧写入的 APNG writer（视频导出边渲染边写，避免 360 帧同时驻留内存）。
nonisolated final class AnimationAPNGWriter {
    let url: URL
    private let partial: URL
    private let destination: CGImageDestination

    init(url: URL, loop: Int, frameCount: Int) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        partial = url.deletingPathExtension().appendingPathExtension("partial")
            .appendingPathExtension("png")
        try? FileManager.default.removeItem(at: partial)
        guard let destination = CGImageDestinationCreateWithURL(
            partial as CFURL, UTType.png.identifier as CFString, frameCount, nil) else {
            throw AnimationImageError.cannotCreate
        }
        self.destination = destination
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: max(0, loop)],
        ] as CFDictionary)
    }

    func add(_ image: CGImage, delay: Double) {
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyPNGDictionary: [
                kCGImagePropertyAPNGDelayTime: max(0.001, delay),
            ],
        ] as CFDictionary)
    }

    func finish() throws {
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: partial)
            throw AnimationImageError.cannotFinalize
        }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: partial, to: url)
    }

    func cancel() {
        try? FileManager.default.removeItem(at: partial)
    }
}

nonisolated enum AnimationImageWriter {
    /// 写一张 PNG（临时帧 / 抽帧）。
    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw AnimationImageError.cannotCreate
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw AnimationImageError.cannotFinalize
        }
    }

    /// 整批帧写 APNG（ImagePro 帧动画用）。`delays` 与 images 一一对应。
    static func writeAPNG(images: [CGImage], delays: [Double], loop: Int, to url: URL) throws {
        let writer = try AnimationAPNGWriter(url: url, loop: loop, frameCount: images.count)
        for (index, image) in images.enumerated() {
            let delay = delays.indices.contains(index) ? delays[index] : 0.1
            writer.add(image, delay: delay)
        }
        do {
            try writer.finish()
        } catch {
            writer.cancel()
            throw error
        }
    }
}
