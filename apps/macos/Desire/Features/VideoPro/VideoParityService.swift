import AVFoundation
import CoreGraphics
import Foundation
import ImageIO

/// 导出对齐证据的媒体采样服务（v0.9.34 V-01）：只读当前工程/导出文件，
/// 逐帧解码对比 + 响度对照；不修改输出/工程，不自动阻断导出。
@MainActor
enum VideoParityService {
    struct PreviewInfo {
        var usedProxy: Bool = false
        var width: Int = 0
        var height: Int = 0
        var frameRate: Double = 30
    }

    static func run(project: TimelineCore.Project, destination: URL,
                    preset: VideoExportPreset?, targetHeight: Double?,
                    forceAudioOnly: Bool,
                    range: (start: Double, end: Double)? = nil,
                    times: [Double],
                    thresholds: VideoParityCore.Thresholds,
                    includeAudio: Bool, preview: PreviewInfo,
                    context: String, stale: Bool) async throws -> VideoParityCore.Report {
        guard FileManager.default.fileExists(atPath: destination.path) else {
            throw VideoParityCore.VideoParityError.outputUnreadable
        }
        var referenceProject = project
        let codec = preset?.codec ?? .h264
        if codec != .prores4444,
           referenceProject.canvas?.backgroundIsTransparent == true {
            referenceProject.canvas?.background = nil
        }
        let composed = await VideoEditorStore.composed(for: referenceProject)
        let composition = composed.composition
        guard !composition.tracks(withMediaType: .video).isEmpty else {
            throw VideoParityCore.VideoParityError.noVideoTrack
        }
        let expected = VideoExportVerification.expected(
            project: referenceProject, preset: preset, targetHeight: targetHeight,
            forceAudioOnly: forceAudioOnly, range: range)
        let rangeStart = range.map { max(0, $0.start) } ?? 0
        let fps = Double(preset?.frameRate ?? 0) > 0
            ? Double(preset?.frameRate ?? 30)
            : Double(referenceProject.canvas?.frameRate ?? 30)
        let natural = composition.tracks(withMediaType: .video).first?.naturalSize
            ?? CGSize(width: 1280, height: 720)
        var renderSize: CGSize
        if let size = expected.renderSize, size.width > 0, size.height > 0 {
            renderSize = CGSize(width: size.width, height: size.height)
        } else if let targetHeight, targetHeight > 0, natural.height > 0 {
            let ratio = targetHeight / Double(natural.height)
            renderSize = CGSize(width: (Double(natural.width) * ratio).rounded(), height: targetHeight)
        } else {
            renderSize = natural
        }
        renderSize = CGSize(width: max(2, renderSize.width.rounded()),
                            height: max(2, renderSize.height.rounded()))

        let referenceGenerator = AVAssetImageGenerator(asset: composition)
        referenceGenerator.appliesPreferredTrackTransform = false
        referenceGenerator.requestedTimeToleranceBefore = .zero
        referenceGenerator.requestedTimeToleranceAfter = .zero
        if let builder = composed.videoConfig {
            var config = builder(renderSize)
            config.renderSize = renderSize
            config.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, Int(fps.rounded()))))
            referenceGenerator.videoComposition = AVVideoComposition(configuration: config)
        } else {
            var config = AVVideoComposition.Configuration()
            config.renderSize = renderSize
            config.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, Int(fps.rounded()))))
            referenceGenerator.videoComposition = AVVideoComposition(configuration: config)
        }

        let exportAsset = AVURLAsset(url: destination)
        let exportGenerator = AVAssetImageGenerator(asset: exportAsset)
        exportGenerator.appliesPreferredTrackTransform = true
        exportGenerator.requestedTimeToleranceBefore = .zero
        exportGenerator.requestedTimeToleranceAfter = .zero

        var frameSamples: [VideoParityCore.FrameSample] = []
        for time in times {
            let refCM = CMTime(seconds: rangeStart + time, preferredTimescale: 600)
            let exportCM = CMTime(seconds: time, preferredTimescale: 600)
            guard let refImage = try? await referenceGenerator.image(at: refCM).image,
                  let refPixels = rgbaBytes(from: refImage) else {
                frameSamples.append(VideoParityCore.failedFrame(
                    timestamp: time, code: .frameDecodeFailed))
                continue
            }
            guard let exportImage = try? await exportGenerator.image(at: exportCM).image,
                  let exportPixels = rgbaBytes(from: exportImage) else {
                frameSamples.append(VideoParityCore.failedFrame(
                    timestamp: time, code: .frameDecodeFailed))
                continue
            }
            frameSamples.append(VideoParityCore.compareFrame(
                reference: refPixels.bytes, export: exportPixels.bytes,
                referenceWidth: refPixels.width, referenceHeight: refPixels.height,
                exportWidth: exportPixels.width, exportHeight: exportPixels.height,
                channels: 4, timestamp: time, thresholds: thresholds))
        }

        var audioSample: VideoParityCore.AudioSample? = nil
        if includeAudio {
            let audioRange: CMTimeRange? = range.map {
                CMTimeRange(start: CMTime(seconds: max(0, $0.start), preferredTimescale: 600),
                            duration: CMTime(seconds: max(0.001, $0.end - $0.start),
                                             preferredTimescale: 600))
            }
            let refLoudness = await AudioLoudness.measureMix(
                composition: composition, audioMix: composed.audioMix, range: audioRange)
            let exportLoudness = await AudioLoudness.measure(
                url: destination, start: 0, length: 0, maxSeconds: 900)
            if expected.hasAudio || refLoudness != nil || exportLoudness != nil {
                audioSample = VideoParityCore.compareAudio(
                    reference: refLoudness, export: exportLoudness, thresholds: thresholds)
            } else {
                audioSample = VideoParityCore.AudioSample(
                    skipped: true, skipReason: "no-audio", passed: true)
            }
        }
        let transparent = referenceProject.canvas?.backgroundIsTransparent == true
        let preservesAlpha = codec == .prores4444
        let loudness = TimelineCore.clampLoudnessTarget(project.loudnessTarget) != nil
        let differences = VideoParityCore.declaredPreviewDifferences(
            previewUsedProxy: preview.usedProxy,
            previewWidth: preview.width, previewHeight: preview.height,
            exportWidth: Int(renderSize.width), exportHeight: Int(renderSize.height),
            previewFrameRate: preview.frameRate, exportFrameRate: fps,
            hasLoudnessTarget: loudness,
            transparentCanvas: transparent, preservesAlpha: preservesAlpha)
        let report = VideoParityCore.makeReport(
            destination: destination, context: context, stale: stale,
            thresholds: thresholds, frames: frameSamples, audio: audioSample,
            declaredDifferences: differences)
        return report
    }

    /// CGImage → 8-bit sRGB RGBA（premultipliedLast）连续字节。
    static func rgbaBytes(from image: CGImage) -> (bytes: [UInt8], width: Int, height: Int)? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (bytes, width, height)
    }
}
