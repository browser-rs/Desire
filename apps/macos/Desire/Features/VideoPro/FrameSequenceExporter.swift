import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 时间线片段 → PNG / JPEG 帧序列（v0.9.26 ⑤-1）：与 GIF/APNG 共用
/// `TimelineFrameSampler`（同一套 composed 合成/调色/转场/文字）。逐帧写编号图片到
/// 目标空目录；失败/取消清理本次已写文件；不改工程/片段、无音频。
nonisolated enum FrameSequenceExporter {
    struct Result: Equatable, Sendable {
        let directory: URL
        let prefix: String
        let format: FrameSequenceExportCore.Format
        let frames: Int
        let width: Int
        let height: Int
        let start: Double
        let end: Double
        let fps: Double
        let quality: Double
    }

    enum Failure: LocalizedError {
        case plan(FrameSequenceExportCore.Failure)
        case destination(FrameSequenceExportCore.Failure)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .plan(let failure), .destination(let failure):
                failure.rawValue
            case .writeFailed(let message):
                message
            }
        }
    }

    static func export(project: TimelineCore.Project,
                       plan: FrameSequenceExportCore.Plan,
                       directory: URL,
                       prefix rawPrefix: String,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        try Task.checkCancellation()
        let fm = FileManager.default
        let target = directory.standardizedFileURL
        var isDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: target.path, isDirectory: &isDirectory)
        let entries = exists && isDirectory.boolValue
            ? ((try? fm.contentsOfDirectory(atPath: target.path)) ?? []) : []
        if let issue = FrameSequenceExportCore.validateDestination(
            exists: exists, isDirectory: isDirectory.boolValue, entries: entries.count) {
            throw Failure.destination(issue)
        }
        let prefix = FrameSequenceExportCore.sanitizePrefix(rawPrefix)
        let times = FrameSequenceExportCore.frameTimes(plan: plan)
        guard !times.isEmpty else { throw Failure.plan(.emptyTimeline) }
        let session: TimelineFrameSampler.Session
        do {
            session = try await TimelineFrameSampler.prepare(
                project: project, times: times,
                maxWidth: plan.maxWidth.pixelWidth, fps: plan.fps)
        } catch let failure as TimelineFrameSampler.Failure {
            if case .renderFailed(let index) = failure {
                throw Failure.writeFailed(TimelineFrameSampler.Failure.renderFailed(index).localizedDescription)
            }
            throw Failure.writeFailed(failure.localizedDescription)
        }
        let output = session.output
        var createdDirectory = false
        if !exists {
            do {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                createdDirectory = true
            } catch {
                throw Failure.writeFailed(error.localizedDescription)
            }
        }
        var written: [URL] = []
        do {
            for (offset, time) in times.enumerated() {
                try Task.checkCancellation()
                let image = try await TimelineFrameSampler.image(
                    from: session, at: time, index: offset)
                let name = FrameSequenceExportCore.fileName(
                    prefix: prefix, index: offset + 1, format: plan.format)
                let url = target.appendingPathComponent(name)
                switch plan.format {
                case .png:
                    do {
                        try AnimationImageWriter.writePNG(image, to: url)
                    } catch {
                        throw Failure.writeFailed(error.localizedDescription)
                    }
                case .jpg:
                    try writeJPEG(image, quality: plan.quality, to: url)
                }
                written.append(url)
                progress(Double(offset + 1) / Double(times.count))
            }
            return Result(directory: target, prefix: prefix, format: plan.format,
                          frames: times.count, width: output.width, height: output.height,
                          start: plan.start, end: plan.end, fps: plan.fps,
                          quality: plan.quality)
        } catch {
            for url in written { try? fm.removeItem(at: url) }
            if createdDirectory { try? fm.removeItem(at: target) }
            if error is CancellationError { throw error }
            if let failure = error as? Failure { throw failure }
            throw Failure.writeFailed(error.localizedDescription)
        }
    }

    private static func writeJPEG(_ image: CGImage, quality: Double, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure.writeFailed("Could not create \(url.lastPathComponent)")
        }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: quality,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw Failure.writeFailed("Could not write \(url.lastPathComponent)")
        }
    }
}
