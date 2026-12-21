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

    /// 已合成的元组（分段导出复用：合成只构建一次）。
    typealias Composed = (composition: AVMutableComposition, audioMix: AVMutableAudioMix?,
                          videoConfig: ((CGSize) -> AVVideoComposition.Configuration)?)

    /// 导出。`progress` 按视频采样时间戳折算（音频-only 走会话进度）。
    /// `range`（v0.8.90）：只导出时间线的 [start, end] 区间；`precomposed`：复用调用方
    /// 已构建的合成（分段导出）。
    nonisolated static func export(project: TimelineCore.Project,
                                   preset rawPreset: VideoExportPreset,
                                   destination: URL,
                                   range: (start: Double, end: Double)? = nil,
                                   precomposed: Composed? = nil,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let preset = rawPreset.clamped()
        // 透明画布仅由 ProRes 4444 保留 alpha；其它编码（H.264/HEVC/ProRes 422）
        // 无 alpha 通道，按黑底合成（不报错，也不留下半透明假象）。
        var exportProject = project
        var mustRecompose = false
        if preset.codec != .prores4444, exportProject.canvas?.backgroundIsTransparent == true {
            exportProject.canvas?.background = nil
            mustRecompose = true
        }
        let composed: Composed
        if let precomposed, !mustRecompose {
            composed = precomposed
        } else {
            composed = await VideoEditorStore.composed(for: exportProject)
        }
        let composition = composed.composition
        try? FileManager.default.removeItem(at: destination)
        let timeRange = range.map {
            CMTimeRange(start: CMTime(seconds: max(0, $0.start), preferredTimescale: 600),
                        end: CMTime(seconds: max(0.01, $0.end), preferredTimescale: 600))
        }

        // 纯音频（v0.8.90 起走写入引擎，与视频导出同一口径：48 kHz 立体声 AAC——
        // AVAssetExportSession 会保留源的单声道，响度归一化在两条路径上差 3 dB）。
        if preset.codec == .audio || composition.tracks(withMediaType: .video).isEmpty {
            try await exportAudioOnly(composition: composition, audioMix: composed.audioMix,
                                      destination: destination, range: timeRange,
                                      bitrate: max(64, preset.audioBitrateKbps) * 1000)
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
            if let timeRange { reader.timeRange = timeRange }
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
                // **读取格式必须与写入格式一致**（48 kHz 立体声）：此前视频片段的伴音
                // 从没进过合成，这条音频泵第一次真正跑到 44.1k 单声道的缓冲时，
                // AAC 48k/2ch 的写入输入永远不就绪——泵在"无进展"分支里空转到天亮
                // （2026-12-01 sample 实证）。Reader 的 settings 能重采样/混声道。
                let output = AVAssetReaderAudioMixOutput(
                    audioTracks: audioTracks,
                    audioSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVLinearPCMBitDepthKey: 32,
                        AVLinearPCMIsFloatKey: true,
                        AVLinearPCMIsNonInterleaved: false,
                        AVLinearPCMIsBigEndianKey: false,
                        AVSampleRateKey: 48_000,
                        AVNumberOfChannelsKey: 2,
                    ])
                output.audioMix = composed.audioMix
                guard reader.canAdd(output) else { throw Failure.setup("cannot add audio output") }
                reader.add(output)
                audioOutput = output
            }
        }

        let fileType: AVFileType = (preset.codec == .prores422 || preset.codec == .prores4444)
            ? .mov : .mp4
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
        if preset.videoBitrateKbps > 0, preset.codec != .prores422,
           preset.codec != .prores4444 {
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
        // 范围导出：reader.timeRange 从 range.start 开始，采样 PTS 保留时间线绝对时刻，
        // 因此 writer 会话必须从同一时刻起算（否则输出会带前导空段、时长多出 range.start）。
        writer.startSession(atSourceTime: CMTime(seconds: range?.start ?? 0,
                                                 preferredTimescale: 600))
        let duration = max(0.01, range.map { $0.end - $0.start } ?? composition.duration.seconds)
        let rangeStart = range?.start ?? 0

        await withTaskCancellationHandler {
            await pumpAll(videoInput: videoInput, videoAdaptor: videoAdaptor,
                          videoOutput: videoOutput,
                          audioInput: audioInput, audioOutput: audioOutput,
                          duration: duration, rangeStart: rangeStart, progress: progress)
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
                                            rangeStart: Double = 0,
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
            // 停滞保险：连续 30s 无进展就收尾（别让导出挂死；日志里能看到 stalled）。
            var stalledSince = Date()
            while !videoDone || !audioDone {
                if Task.isCancelled { break }
                var progressed = false
                if !videoDone, vIn.isReadyForMoreMediaData {
                    if let sample = vOut.copyNextSampleBuffer() {
                        let time = CMSampleBufferGetPresentationTimeStamp(sample)
                        if let progress, duration > 0 {
                            progress(min(1, max(0, (time.seconds - rangeStart) / duration)))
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
                        // **不要 Invalidate**：append 之后立刻作废采样缓冲，会让仍被编码器
                        // 使用的像素缓冲内存被回收——写入器从此不再就绪、两个输入一起停摆
                        // （有音频输入时才复现：最小宿主 61/72 帧卡死，去掉即 72/73 全部
                        // 完成，2026-12-01 实证）。交给 ARC 释放即可。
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
                    } else {
                        audioDone = true
                        aIn.markAsFinished()
                    }
                }
                if progressed {
                    stalledSince = Date()
                } else {
                    if Date().timeIntervalSince(stalledSince) > 30 {
                        Logger(subsystem: "me.siwi.Desire", category: "video").fault(
                            "videopro export pump stalled: videoDone=\(videoDone) audioDone=\(audioDone) copied=\(copied) appended=\(appended) failed=\(failed)")
                        if !videoDone { vIn.markAsFinished() }
                        if !audioDone, let aIn { aIn.markAsFinished() }
                        break
                    }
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
        case .prores4444: return .proRes4444
        default: return .h264
        }
    }

    /// 目标尺寸：height=0 用源；否则按高缩放、宽取偶数。
    /// 纯音频导出：Reader（mix 输出，48k/2ch）→ Writer（AAC .m4a），轮询泵。
    private nonisolated static func exportAudioOnly(composition: AVComposition, audioMix: AVAudioMix?,
                                                    destination: URL, range: CMTimeRange?,
                                                    bitrate: Int) async throws {
        let audioTracks = composition.tracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else { throw Failure.setup("timeline has no audio track") }
        let reader = try AVAssetReader(asset: composition)
        if let range { reader.timeRange = range }
        let output = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
        ])
        output.audioMix = audioMix
        guard reader.canAdd(output) else { throw Failure.setup("cannot add audio output") }
        reader.add(output)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .m4a)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: bitrate,
        ])
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw Failure.setup("cannot add audio input") }
        writer.add(input)
        guard writer.startWriting(), reader.startReading() else {
            try? FileManager.default.removeItem(at: destination)
            throw Failure.setup(writer.error?.localizedDescription
                                ?? reader.error?.localizedDescription ?? "start failed")
        }
        writer.startSession(atSourceTime: range?.start ?? .zero)
        nonisolated(unsafe) let inputRef = input
        nonisolated(unsafe) let outputRef = output
        // **循环必须以"读到末尾"为退出条件**：写入器背压时 isReadyForMoreMediaData 会
        // 暂时为 false，若据此收尾就把音频截断了（E2E 实测 6s 混音只导出 2s）。
        let appended = await Task.detached(priority: .userInitiated) { () -> Bool in
            var stalledSince = Date()
            while true {
                if !inputRef.isReadyForMoreMediaData {
                    if Date().timeIntervalSince(stalledSince) > 30 { return false }
                    usleep(1_000)
                    continue
                }
                stalledSince = Date()
                guard let sample = outputRef.copyNextSampleBuffer() else { break }
                if !inputRef.append(sample) { return false }
            }
            return true
        }.value
        input.markAsFinished()
        // 读到末尾时 reader 的 status 可能还停在 .reading（收尾是异步的）——只以追加是否
        // 成功与 writer 能否完成为准，别拿 reader.status 当判据。
        guard appended, reader.status != .failed else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw Failure.write(reader.error?.localizedDescription ?? "audio pump failed")
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destination)
            throw Failure.write(writer.error?.localizedDescription ?? "audio writer did not finish")
        }
    }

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

