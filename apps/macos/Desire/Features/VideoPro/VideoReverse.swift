import AVFoundation
import Foundation

/// 倒放（v0.8.90）：两遍、终稿不重编码。
/// ① `AVAssetExportSession` 把源转成**全帧内**中间文件（ProRes 422 LT——每帧独立
///   可解，这是能倒序直通的前提；H.264 的 P/B 帧依赖前帧，倒着写必花屏）；
/// ② `AVAssetReader` 顺序读出压缩采样，倒序、按各自时长重排时间戳后**直通**
///   （`outputSettings: nil`）写进新 .mov——画质零损失、速度只受磁盘限制。
/// 限制 ≤30s：中间文件与内存里的采样量都随时长线性增长（1080p 30s ≈ 150MB）。
/// 音频不倒放（成片静音，命令层回执说明）。
nonisolated enum VideoReverse {
    static let maxSeconds: Double = 30

    enum Failure: LocalizedError {
        case tooLong(Double)
        case setup(String)
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .tooLong(let seconds):
                return "clips longer than \(Int(seconds))s cannot be reversed (split first)"
            case .setup(let message): return "reverse setup failed: \(message)"
            case .failed(let message): return "reverse failed: \(message)"
            }
        }
    }

    static func reverse(url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        guard duration > 0 else { throw Failure.setup("empty source") }
        guard duration <= maxSeconds else { throw Failure.tooLong(maxSeconds) }
        let directory = StorageRoot.directory
            .appendingPathComponent("VideoProReversed", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let intra = directory.appendingPathComponent("intra-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: intra) }

        // ① 全帧内中间文件
        guard let session = AVAssetExportSession(asset: asset,
                                                 presetName: AVAssetExportPresetAppleProRes422LPCM) else {
            throw Failure.setup("ProRes export is unavailable")
        }
        do {
            try await session.export(to: intra, as: .mov)
        } catch {
            throw Failure.setup(error.localizedDescription)
        }

        // ② 顺序读压缩采样
        let intraAsset = AVURLAsset(url: intra)
        guard let track = try? await intraAsset.loadTracks(withMediaType: .video).first,
              let format = try? await track.load(.formatDescriptions).first else {
            throw Failure.setup("intra file has no video track")
        }
        let reader = try AVAssetReader(asset: intraAsset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { throw Failure.setup("cannot add reader output") }
        reader.add(output)
        guard reader.startReading() else {
            throw Failure.setup(reader.error?.localizedDescription ?? "reader did not start")
        }
        var samples: [CMSampleBuffer] = []
        while let sample = output.copyNextSampleBuffer() {
            samples.append(sample)
        }
        guard reader.status == .completed, !samples.isEmpty else {
            throw Failure.failed(reader.error?.localizedDescription ?? "no frames")
        }
        let total = samples.reduce(0.0) { $0 + CMSampleBufferGetDuration($1).seconds }

        // ③ 倒序直通写（时间倒排：t' = total − t − d）
        let destination = directory.appendingPathComponent("reversed-\(UUID().uuidString).mov")
        try? FileManager.default.removeItem(at: destination)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil,
                                       sourceFormatHint: format)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw Failure.setup("cannot add writer input") }
        writer.add(input)
        guard writer.startWriting(), writer.status == .writing else {
            throw Failure.setup(writer.error?.localizedDescription ?? "writer did not start")
        }
        writer.startSession(atSourceTime: .zero)
        // 轮询泵（与文字/图片小视频同一套纪律）：采样数组与 writer 输入都不是
        // Sendable，用 nonisolated(unsafe) 引用进 detached 任务。
        nonisolated(unsafe) let inputRef = input
        nonisolated(unsafe) let pending = samples
        let appended = await Task.detached(priority: .userInitiated) { () -> Bool in
            var count = 0
            for sample in pending.reversed() {
                while !inputRef.isReadyForMoreMediaData {
                    usleep(500)
                }
                let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                let length = CMSampleBufferGetDuration(sample).seconds
                var timing = CMSampleTimingInfo(
                    duration: CMSampleBufferGetDuration(sample),
                    presentationTimeStamp: CMTime(seconds: max(0, total - start - length),
                                                  preferredTimescale: 600),
                    decodeTimeStamp: .invalid)
                var timed: CMSampleBuffer?
                let status = CMSampleBufferCreateCopyWithNewTiming(
                    allocator: kCFAllocatorDefault, sampleBuffer: sample,
                    sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                    sampleBufferOut: &timed)
                guard status == noErr, let timed, inputRef.append(timed) else { return false }
                count += 1
            }
            return count == pending.count
        }.value
        input.markAsFinished()
        guard appended else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw Failure.failed("writer rejected a frame")
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destination)
            throw Failure.failed(writer.error?.localizedDescription ?? "writer did not finish")
        }
        return destination
    }
}
