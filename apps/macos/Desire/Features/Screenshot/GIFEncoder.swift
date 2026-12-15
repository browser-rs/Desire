//
//  GIFEncoder.swift
//  Desire
//
//  PNG 帧序列 → GIF（v0.8.91 件 4）。与采集解耦：ScreenCaptureKit 要屏幕录制权限，
//  编码不要——这一层单独进 harness 验证（帧数/延时/循环次数从产物字节里读回来）。
//  帧数与延时永远由 ImageIO 落盘；有 ffmpeg 时先做两遍调色（palettegen/paletteuse
//  → 已量化的 PNG 序列）再交给 ImageIO，颜色更好。**别让 ffmpeg 直接出 GIF**：试过
//  concat 清单 + duration，它按自己的时间基重排帧（3 帧 10/7/5 厘秒进去出来 4 帧
//  12/4/8/4，2026-12-04 实测）——所以 ffmpeg 只管颜色、不管时间。
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum GIFEncoder {

    struct Result: Equatable {
        let url: URL
        let frames: Int
        let width: Int
        let height: Int
        let usedFFmpeg: Bool
    }

    enum EncodeError: Error, LocalizedError {
        case noFrames
        case cannotCreateGIF
        case cannotRead(String)
        case cannotFinalize
        /// ffmpeg 调色失败（退出码 + stderr）。只影响颜色——调用方回落到不调色的路径。
        case ffmpegFailed(Int, String)

        var errorDescription: String? {
            switch self {
            case .noFrames: String(localized: "Nothing was captured.")
            case .cannotCreateGIF: String(localized: "The GIF file could not be created.")
            case .cannotRead(let name): String(format: String(localized: "Frame %@ could not be read."), name)
            case .cannotFinalize: String(localized: "The GIF file could not be finalized.")
            case .ffmpegFailed(let code, let message):
                String(format: String(localized: "ffmpeg exited with status %ld: %@"), code, message)
            }
        }
    }

    /// - Parameters:
    ///   - frames: PNG 文件，按播放顺序。
    ///   - delays: 逐帧延时（厘秒），与 frames 一一对应。
    ///   - ffmpeg: ffmpeg 可执行文件；nil = 不调色。调色失败只是少了这一步
    ///     （`usedFFmpeg == false`），不影响出片。
    ///   - loop: 循环次数（v0.9.25 ⑤-1；0 = 无限，默认保持旧行为）。
    /// 先写 `<名字>.partial.gif`，成功才改名——中断不会留下半成品冒充成品。
    static func encode(frames: [URL], delays: [Int], to url: URL, ffmpeg: URL?,
                       loop: Int = 0) throws -> Result {
        guard !frames.isEmpty else { throw EncodeError.noFrames }
        let delays = Array((delays + frames.map { _ in GIFPolicy.nominalDelay(fps: GIFPolicy.defaultFrameRate) })
            .prefix(frames.count))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = url.deletingPathExtension().appendingPathExtension("partial.gif")
        try? FileManager.default.removeItem(at: partial)

        var usedFFmpeg = false
        var source = frames
        var paletteDirectory: URL?
        if let ffmpeg, let quantized = try? quantized(frames: frames, ffmpeg: ffmpeg) {
            usedFFmpeg = true
            source = quantized
            paletteDirectory = quantized[0].deletingLastPathComponent()
        }
        defer {
            if let paletteDirectory { try? FileManager.default.removeItem(at: paletteDirectory) }
        }
        do {
            try encodeWithImageIO(frames: source, delays: delays, to: partial, loop: loop)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: partial, to: url)
        let size = pngSize(frames[0]) ?? (0, 0)
        return Result(url: url, frames: frames.count, width: size.width, height: size.height, usedFFmpeg: usedFFmpeg)
    }

    private static func pngSize(_ url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    /// 两遍调色：palettegen 从全片取一张调色板，paletteuse 套回每一帧，输出一套
    /// 已量化的 PNG（索引色，8-bit colormap）。输入帧必须按 `frame_%05d.png` 从 0 连续
    /// 编号（GIFFrameSink 的命名），不满足就让 ffmpeg 自己报错 → 调用方跳过调色。
    private static func quantized(frames: [URL], ffmpeg: URL) throws -> [URL] {
        let input = frames[0].deletingLastPathComponent()
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-gif-palette-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = [
            "-v", "error", "-y",
            "-start_number", "0", "-i", input.appendingPathComponent("frame_%05d.png").path,
            "-vf", "split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a",
            "-start_number", "0", output.appendingPathComponent("q_%05d.png").path,
        ]
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let quantized = (0..<frames.count).map { output.appendingPathComponent(String(format: "q_%05d.png", $0)) }
        guard process.terminationStatus == 0, quantized.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
            // 调色失败这条路上调用方拿不到目录句柄（encode 的 defer 只在赋值之后生效）——
            // 在这里清掉，别在临时目录里漏空目录（2026-12-14 harness 抓到 8 个）。
            try? FileManager.default.removeItem(at: output)
            throw EncodeError.ffmpegFailed(Int(process.terminationStatus),
                                           message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return quantized
    }

    /// ImageIO 落盘（自带量化；输入已经是索引色 PNG 时沿用它的调色板）。
    private static func encodeWithImageIO(frames: [URL], delays: [Int], to url: URL, loop: Int) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString,
                                                                frames.count, nil) else {
            throw EncodeError.cannotCreateGIF
        }
        // 循环次数写在目的整体属性和首帧上两处（ImageIO 对哪一处生效随版本变过）。
        let loopCount = max(0, loop)
        let loopProps: CFDictionary = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: loopCount]] as CFDictionary
        CGImageDestinationSetProperties(destination, loopProps)
        for (index, frame) in frames.enumerated() {
            guard let source = CGImageSourceCreateWithURL(frame as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw EncodeError.cannotRead(frame.lastPathComponent)
            }
            var properties: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: Double(delays[index]) / 100],
            ]
            if index == 0 { properties[kCGImagePropertyGIFLoopCount] = loopCount }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw EncodeError.cannotFinalize }
    }
}
