import AppKit
import AVFoundation
import Foundation

/// **产物预览的 IO**（v0.8.92 件 4）：跑 ffmpeg / textutil、截视频首帧、列文件夹。
/// 全部离开主线程；分类与参数在 `RemoteArtifactPreview`（纯逻辑，进 harness）。
nonisolated enum RemoteArtifactPreviewBuilder {

    struct Clip {
        let data: Data
        let mime: String
        let name: String
    }

    struct Entry {
        let path: String
        let name: String
        let kind: String
        let sizeBytes: Int?
    }

    /// ffmpeg 切片段；没有 ffmpeg、转码失败或输出为空都返回 nil。
    static func makeClip(source: String) async -> Clip? {
        guard let ffmpeg = FFmpegExporter.locate() else { return nil }
        let isVideo = RemoteArtifactPreview.isVideo(path: source)
        let output = NSTemporaryDirectory() + "desire-remote-preview-"
            + UUID().uuidString + (isVideo ? ".mp4" : ".m4a")
        defer { try? FileManager.default.removeItem(atPath: output) }
        guard let result = await run(
            ffmpeg.path, RemoteArtifactPreview.clipArguments(
                source: source, output: output, isVideo: isVideo), timeout: 180),
            result.status == 0,
            let data = FileManager.default.contents(atPath: output), !data.isEmpty else { return nil }
        return Clip(data: data, mime: RemoteArtifactPreview.clipMIME(isVideo: isVideo),
                    name: RemoteArtifactPreview.clipFileName(for: source))
    }

    /// 视频截一帧（没有 ffmpeg 时的兜底）：第 1 秒处，最长边 ≤1280 的 JPEG。
    static func makeThumbnail(source: String) async -> Data? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: source)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        guard let shot = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)),
              let jpeg = NSBitmapImageRep(cgImage: shot.image)
                .representation(using: .jpeg, properties: [.compressionFactor: 0.7]),
              !jpeg.isEmpty else { return nil }
        return jpeg
    }

    /// Office 抽文：xlsx 走表格读取器（Markdown 表），其余交给系统 textutil。
    static func officeText(path: String) async -> String? {
        if RemoteArtifactPreview.officeSheetExtensions.contains(
            RemoteArtifactPreview.extensionOf(path)) {
            return await MainActor.run {
                guard let sheet = SpreadsheetReader.readXLSX(
                    from: URL(fileURLWithPath: path), maxRows: 200, maxCols: 30) else { return nil }
                return SpreadsheetReader.markdown(from: sheet, maxChars: 20_000)
            }
        }
        guard let result = await run("/usr/bin/textutil", ["-convert", "txt", "-stdout", path], timeout: 30),
              result.status == 0,
              let text = String(data: result.output, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    /// 文件夹的直接子项（名称排序），裁到一帧装得下的条数。
    static func folderEntries(path: String) -> (entries: [Entry], truncated: Bool)? {
        let manager = FileManager.default
        guard let names: [String] = try? manager.contentsOfDirectory(atPath: path) else { return nil }
        let sorted = names.sorted(by: { (lhs: String, rhs: String) -> Bool in
            lhs.localizedStandardCompare(rhs) == .orderedAscending
        })
        let entries = sorted.prefix(RemoteArtifactPreview.maxFolderEntries).map { name -> Entry in
            let child = (path as NSString).appendingPathComponent(name)
            var directoryFlag: ObjCBool = false
            let isDirectory = manager.fileExists(atPath: child, isDirectory: &directoryFlag)
                && directoryFlag.boolValue
            let size = isDirectory
                ? nil
                : ((try? manager.attributesOfItem(atPath: child))?[.size] as? NSNumber)?.intValue
            // 子目录按实际判定：名字里带点的目录不能按扩展名分类
            return Entry(path: child, name: name,
                         kind: isDirectory ? ArtifactIndex.Kind.folder.rawValue
                            : ArtifactIndex.classify(path: child).rawValue,
                         sizeBytes: size)
        }
        return (Array(entries), sorted.count > entries.count)
    }

    /// 跑一个外部命令并收集标准输出；超时即终止。在分离的任务里跑：
    /// Process / Pipe 不是 Sendable，不跨任务传递。
    private static func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval
    ) async -> (status: Int32, output: Data)? {
        await Task.detached(priority: .utility) { () -> (status: Int32, output: Data)? in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            watchdog.cancel()
            return (process.terminationStatus, output)
        }.value
    }
}
