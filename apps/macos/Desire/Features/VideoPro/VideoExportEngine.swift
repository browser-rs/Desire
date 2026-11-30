import AVFoundation
import Foundation
import os

/// 自定义编码导出（v0.8.89）：AVAssetReader（合成 + videoComposition + audioMix）→
/// AVAssetWriter（H.264/HEVC 可设码率、ProRes 422、或纯音频）。预览用的同一条
/// 合成代码，导出侧换编码器而已。纯音频仍走 AVAssetExportSession（AppleM4A）。
nonisolated enum VideoExportEngine {

    enum Failure: LocalizedError {
        case unsupported(String)
        case setup(String)
        case write(String)

        var errorDescription: String? {
            switch self {
            case .unsupported(let message): return message
            case .setup(let message): return "Export setup failed: \(message)"
            case .write(let message): return "Export failed: \(message)"
            }
        }
    }

    /// 导出。`progress` 按视频采样时间戳折算（音频-only 走会话进度）。
    nonisolated static func export(project: TimelineCore.Project,
                                   preset rawPreset: VideoExportPreset,
                                   destination: URL,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let preset = rawPreset.clamped()
        let composed = await VideoEditorStore.composed(for: project)
        let composition = composed.composition
        try? FileManager.default.removeItem(at: destination)

        if preset.codec == .audio {
            // 纯音频：AppleM4A 会话（audioMix 生效）。
            guard let session = AVAssetExportSession(asset: composition,
                                                     presetName: AVAssetExportPresetAppleM4A) else {
                throw Failure.unsupported("M4A export is unavailable")
            }
            session.audioMix = composed.audioMix
            session.audioTimePitchAlgorithm = .spectral
            try await session.export(to: destination, as: .m4a)
            progress(1)
            return
        }

        guard let videoTrack = composition.tracks(withMediaType: .video).first else {
            throw Failure.setup("timeline has no video track")
        }
        let natural = videoTrack.naturalSize.width > 0 && videoTrack.naturalSize.height > 0
            ? videoTrack.naturalSize : CGSize(width: 1280, height: 720)
        // 渲染尺寸（v0.8.90）：画布工程以画布为准——预设 height 是**短边**目标、
        // 只缩不放；自动画布沿用"按预设高度缩放"的旧行为。
        let renderSize: CGSize
        if let canvas = project.canvas {
            let size = canvas.exportSize(presetHeight: preset.height)
            renderSize = CGSize(width: size.width, height: size.height)
        } else {
            renderSize = targetSize(natural: natural, height: preset.height)
        }
        // 帧率：预设显式帧率优先；否则画布帧率；自动画布 30（旧行为）。
        let frameDuration: CMTime = preset.frameRate > 0
            ? CMTime(value: 1, timescale: CMTimeScale(preset.frameRate))
            : CMTime(value: 1, timescale: CMTimeScale(project.canvas?.frameRate ?? 30))

        let reader: AVAssetReader
        let videoOutput: AVAssetReaderVideoCompositionOutput
        let audioOutput: AVAssetReaderAudioMixOutput?
        do {
            reader = try AVAssetReader(asset: composition)
            let videoSettings: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ]
            videoOutput = AVAssetReaderVideoCompositionOutput(
                videoTracks: composition.tracks(withMediaType: .video),
                videoSettings: videoSettings)
            if let configBuilder = composed.videoConfig {
                var config = configBuilder(renderSize)
                config.frameDuration = frameDuration
                videoOutput.videoComposition = AVVideoComposition(configuration: config)
            } else {
                var config = AVVideoComposition.Configuration()
                config.renderSize = renderSize
                config.frameDuration = frameDuration
                videoOutput.videoComposition = AVVideoComposition(configuration: config)
            }
            videoOutput.alwaysCopiesSampleData = false
            guard reader.canAdd(videoOutput) else {
                throw Failure.setup("cannot add video output")
            }
            reader.add(videoOutput)
            let audioTracks = composition.tracks(withMediaType: .audio)
            if audioTracks.isEmpty {
                audioOutput = nil
            } else {
                let output = AVAssetReaderAudioMixOutput(
                    audioTracks: audioTracks,
                    audioSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVLinearPCMBitDepthKey: 32,
                        AVLinearPCMIsFloatKey: true,
                        AVLinearPCMIsNonInterleaved: false,
                        AVLinearPCMIsBigEndianKey: false,
                    ])
                output.audioMix = composed.audioMix
                guard reader.canAdd(output) else { throw Failure.setup("cannot add audio output") }
                reader.add(output)
                audioOutput = output
            }
        }

        let fileType: AVFileType = preset.codec == .prores422 ? .mov : .mp4
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: destination, fileType: fileType)
        } catch {
            throw Failure.setup(error.localizedDescription)
        }
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: codecType(preset.codec),
            AVVideoWidthKey: Int(renderSize.width),
            AVVideoHeightKey: Int(renderSize.height),
        ]
        var compression: [String: Any] = [:]
        // ProRes 不支持 AverageBitRate（传了会抛异常），只有 H.264/HEVC 设码率。
        if preset.videoBitrateKbps > 0, preset.codec != .prores422 {
            compression[AVVideoAverageBitRateKey] = preset.videoBitrateKbps * 1000
        }
        if preset.frameRate > 0 {
            compression[AVVideoExpectedSourceFrameRateKey] = preset.frameRate
            compression[AVVideoMaxKeyFrameIntervalKey] = preset.frameRate * 2
        }
        if !compression.isEmpty {
            videoSettings[AVVideoCompressionPropertiesKey] = compression
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw Failure.setup("cannot add video input") }
        writer.add(videoInput)
        // Reader 采样直接 append 到压缩输出输入会让 finalize 永久挂起（本 OS 实测：
        // 48 帧全部 append 成功、writer 停在 .writing）。走官方 AVReaderWriter 路径：
        // 取像素缓冲经 adaptor 追加。
        let videoAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(renderSize.width),
                kCVPixelBufferHeightKey as String: Int(renderSize.height),
            ])
        var audioInput: AVAssetWriterInput?
        if audioOutput != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: preset.audioBitrateKbps * 1000,
            ])
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        guard writer.startWriting(), reader.startReading() else {
            try? FileManager.default.removeItem(at: destination)
            throw Failure.setup(writer.error?.localizedDescription
                                ?? reader.error?.localizedDescription ?? "start failed")
        }
        writer.startSession(atSourceTime: .zero)
        let duration = max(0.01, composition.duration.seconds)

        await withTaskCancellationHandler {
            await pumpAll(videoInput: videoInput, videoAdaptor: videoAdaptor,
                          videoOutput: videoOutput,
                          audioInput: audioInput, audioOutput: audioOutput,
                          duration: duration, progress: progress)
        } onCancel: {
            reader.cancelReading()
            writer.cancelWriting()
        }

        let log = Logger(subsystem: "me.siwi.Desire", category: "video")
        log.info("videopro export engine: pumps done reader=\(reader.status.rawValue) writer=\(writer.status.rawValue)")
        if Task.isCancelled {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw CancellationError()
        }
        guard reader.status == .completed || reader.status == .reading else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw Failure.write(reader.error?.localizedDescription ?? "reader status \(reader.status.rawValue)")
        }
        // **finishWriting 必须离开泵线程、落到主队列**（AVReaderWriter 官方样例的
        // 做法）：在 requestMediaDataWhenReady 的队列上直接收尾会死锁——实测
        // "pumps done reader=completed writer=writing" 后停在这里。
        nonisolated(unsafe) let writerRef = writer
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                writerRef.finishWriting {
                    continuation.resume()
                }
            }
        }
        log.info("videopro export engine: finishWriting returned status=\(writer.status.rawValue) err=\(writer.error?.localizedDescription ?? "nil", privacy: .public)")
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destination)
            throw Failure.write(writer.error?.localizedDescription ?? "writer status \(writer.status.rawValue)")
        }
        progress(1)
    }

    /// 轮询泵：后台线程逐个 append Reader 采样到 Writer（**不用**
    /// requestMediaDataWhenReady——回调里 resume 续体再收尾会在本 OS 上死锁，
    /// 实测 finishWriting 永不返回）。
    private nonisolated static func pumpAll(videoInput: AVAssetWriterInput,
                                            videoAdaptor: AVAssetWriterInputPixelBufferAdaptor,
                                            videoOutput: AVAssetReaderOutput,
                                            audioInput: AVAssetWriterInput?,
                                            audioOutput: AVAssetReaderOutput?,
                                            duration: Double,
                                            progress: (@Sendable (Double) -> Void)?) async {
        nonisolated(unsafe) let vIn = videoInput
        nonisolated(unsafe) let vAdaptor = videoAdaptor
        nonisolated(unsafe) let vOut = videoOutput
        nonisolated(unsafe) let aIn = audioInput
        nonisolated(unsafe) let aOut = audioOutput
        await Task.detached(priority: .userInitiated) {
            var videoDone = false
            var audioDone = (aOut == nil)
            var copied = 0
            var appended = 0
            var failed = 0
            while !videoDone || !audioDone {
                if Task.isCancelled { break }
                var progressed = false
                if !videoDone, vIn.isReadyForMoreMediaData {
                    if let sample = vOut.copyNextSampleBuffer() {
                        let time = CMSampleBufferGetPresentationTimeStamp(sample)
                        if let progress, duration > 0 {
                            progress(min(1, max(0, time.seconds / duration)))
                        }
                        copied += 1
                        let appendedOK: Bool
                        if let pixelBuffer = CMSampleBufferGetImageBuffer(sample) {
                            appendedOK = vAdaptor.append(pixelBuffer, withPresentationTime: time)
                        } else {
                            appendedOK = false
                        }
                        if appendedOK {
                            appended += 1
                            progressed = true
                        } else {
                            failed += 1
                            videoDone = true
                            vIn.markAsFinished()
                        }
                        CMSampleBufferInvalidate(sample)
                    } else {
                        videoDone = true
                        vIn.markAsFinished()
                    }
                }
                if !audioDone, let aIn, let aOut, aIn.isReadyForMoreMediaData {
                    if let sample = aOut.copyNextSampleBuffer() {
                        if aIn.append(sample) {
                            progressed = true
                        } else {
                            audioDone = true
                            aIn.markAsFinished()
                        }
                        CMSampleBufferInvalidate(sample)
                    } else {
                        audioDone = true
                        aIn.markAsFinished()
                    }
                }
                if !progressed {
                    try? await Task.sleep(nanoseconds: 2_000_000)
                }
            }
            Logger(subsystem: "me.siwi.Desire", category: "video").info(
                "videopro export engine: pump copied=\(copied) appended=\(appended) failed=\(failed)")
        }.value
    }

    private nonisolated static func codecType(_ codec: VideoExportPreset.Codec) -> AVVideoCodecType {
        switch codec {
        case .hevc: return .hevc
        case .prores422: return .proRes422
        default: return .h264
        }
    }

    /// 目标尺寸：height=0 用源；否则按高缩放、宽取偶数。
    nonisolated static func targetSize(natural: CGSize, height: Int) -> CGSize {
        guard height > 0, natural.height > 0 else {
            let w = (natural.width / 2).rounded() * 2
            let h = (natural.height / 2).rounded() * 2
            return CGSize(width: max(2, w), height: max(2, h))
        }
        let scale = Double(height) / Double(natural.height)
        let width = max(2, (Double(natural.width) * scale / 2).rounded() * 2)
        return CGSize(width: width, height: Double(height))
    }
}

/// 只放行一次的续体门（防多回调重复 resume）。
nonisolated final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func fire(_ action: () -> Void) {
        let shouldRun = withLock { () -> Bool in
            if fired { return false }
            fired = true
            return true
        }
        if shouldRun { action() }
    }
}
