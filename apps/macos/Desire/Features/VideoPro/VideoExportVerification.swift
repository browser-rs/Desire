import AVFoundation
import Foundation
import CoreGraphics

/// 导出尝试错误：把诊断 Failure 当 Error 传递给 Store/Queue/命令层。
struct VideoExportAttemptError: LocalizedError {
    let failure: VideoExportDiagnosisCore.Failure

    var errorDescription: String? {
        failure.detail ?? VideoExportDiagnosisText.message(for: failure)
    }
}

/// 类型化错误 → 诊断（不解析本地化文案）。
nonisolated enum VideoExportDiagnosis {
    static func classify(_ error: Error, stage: VideoExportDiagnosisCore.Stage = .encode)
        -> VideoExportDiagnosisCore.Failure {
        if let attempt = error as? VideoExportAttemptError { return attempt.failure }
        if error is CancellationError {
            return VideoExportDiagnosisCore.failure(for: .cancelled, stage: stage,
                                                    detail: String(localized: "Export cancelled."))
        }
        if let edit = error as? MediaEditError {
            switch edit {
            case .compositionEmpty:
                return VideoExportDiagnosisCore.failure(for: .compositionEmpty)
            case .engineUnavailable:
                return VideoExportDiagnosisCore.failure(for: .encoderUnavailable)
            case .noInputs:
                return VideoExportDiagnosisCore.failure(for: .sourceUnreadable)
            case .ffmpegMissing, .ffmpegFailed:
                return VideoExportDiagnosisCore.failure(for: .encoderUnavailable)
            }
        }
        if let engine = error as? VideoExportEngine.Failure {
            switch engine {
            case .setup(let message):
                return VideoExportDiagnosisCore.failure(
                    for: .setupFailed, stage: .write,
                    detail: message.isEmpty ? nil : message)
            case .unsupported(let message):
                return VideoExportDiagnosisCore.failure(
                    for: .encoderUnavailable, stage: .prepare,
                    detail: message.isEmpty ? nil : message)
            case .write(let message):
                return VideoExportDiagnosisCore.failure(
                    for: .writeFailed, stage: .write,
                    detail: message.isEmpty ? nil : message)
            }
        }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileWriteOutOfSpaceError, NSFileWriteNoPermissionError,
                 NSFileWriteVolumeReadOnlyError, NSFileWriteUnknownError:
                return VideoExportDiagnosisCore.failure(
                    for: .writeFailed, stage: .write, detail: ns.localizedDescription)
            default: break
            }
        }
        if ns.domain == AVFoundationErrorDomain {
            return VideoExportDiagnosisCore.failure(
                for: .writeFailed, stage: .write, detail: ns.localizedDescription)
        }
        return VideoExportDiagnosisCore.failure(
            for: .unknown, stage: stage, detail: error.localizedDescription)
    }
}

/// 诊断文案（View 与错误描述共用；不把本地化文案反向用于分类）。
nonisolated enum VideoExportDiagnosisText {
    static func failureTitle(_ failure: VideoExportDiagnosisCore.Failure) -> String {
        switch failure.code {
        case .sourceUnreadable: return String(localized: "Source media is unreadable")
        case .compositionEmpty: return String(localized: "Timeline has no renderable media")
        case .encoderUnavailable: return String(localized: "Encoder unavailable")
        case .setupFailed: return String(localized: "Export setup failed")
        case .outputConflict: return String(localized: "Output already exists")
        case .writeFailed: return String(localized: "Writing output failed")
        case .stalled: return String(localized: "Export stalled")
        case .verificationFailed: return String(localized: "Output failed verification")
        case .cancelled: return String(localized: "Export cancelled")
        case .unknown: return String(localized: "Export failed")
        }
    }

    static func stageLabel(_ stage: VideoExportDiagnosisCore.Stage) -> String {
        switch stage {
        case .prepare: return String(localized: "Preparing")
        case .compose: return String(localized: "Composing")
        case .encode: return String(localized: "Encoding")
        case .write: return String(localized: "Writing")
        case .verify: return String(localized: "Verifying")
        }
    }

    static func guidance(_ guidance: VideoExportDiagnosisCore.Guidance) -> String {
        switch guidance {
        case .fixSource: return String(localized: "Restore the source file, then retry the export.")
        case .addMedia: return String(localized: "Add media or text to the timeline, then export again.")
        case .freeEncoder: return String(localized: "Close other exports or free encoder resources, then retry.")
        case .chooseNewPath: return String(localized: "Choose a new output path; existing files are never overwritten.")
        case .checkDiskSpace: return String(localized: "Check disk space and folder permissions, then retry.")
        case .retryExport: return String(localized: "Retry the export.")
        case .inspectOutput: return String(localized: "Inspect the output file or export settings, then retry.")
        case .retryLater: return String(localized: "Try again later with a new export.")
        }
    }

    static func issueLabel(_ issue: VideoExportDiagnosisCore.Verification.IssueCode) -> String {
        switch issue {
        case .outputUnreadable: return String(localized: "Output is unreadable")
        case .emptyOutput: return String(localized: "Output is empty")
        case .durationMismatch: return String(localized: "Duration does not match the timeline")
        case .missingVideoTrack: return String(localized: "Video track is missing")
        case .missingAudioTrack: return String(localized: "Audio track is missing")
        case .dimensionsMismatch: return String(localized: "Video dimensions do not match")
        }
    }

    static func message(for failure: VideoExportDiagnosisCore.Failure) -> String {
        let title = "\(failureTitle(failure)) (\(stageLabel(failure.stage)))"
        let hint = guidance(failure.guidance)
        if let detail = failure.detail, !detail.isEmpty {
            return "\(title): \(detail). \(hint)"
        }
        return "\(title). \(hint)"
    }
}

/// 真实输出回读 + 统一尝试管线（临时文件 → 回读校验 → 原子落盘 → 取消清理）。
nonisolated enum VideoExportVerification {
    static func expected(project: TimelineCore.Project,
                         preset: VideoExportPreset?,
                         targetHeight: Double?,
                         forceAudioOnly: Bool,
                         range: (start: Double, end: Double)?) -> VideoExportDiagnosisCore.Verification.Expectation {
        let timelineDuration = TimelineCore.projectDuration(project)
        let duration = range.map { max(0, $0.end - $0.start) } ?? timelineDuration
        let wantsVideo = !(preset?.codec == .audio) && !forceAudioOnly
        let hasVideo = wantsVideo && project.tracks.contains {
            ($0.kind == .video || $0.kind == .text) && !$0.clips.isEmpty
        }
        let hasAudio = project.tracks.contains {
            $0.kind == .audio && !$0.clips.isEmpty
        }
        var renderSize: VideoExportDiagnosisCore.Verification.Size?
        if hasVideo, let canvas = project.canvas {
            let height = preset?.height ?? Int(targetHeight ?? 0)
            let size = canvas.exportSize(presetHeight: height)
            if size.width > 0, size.height > 0 {
                renderSize = .init(width: Double(size.width), height: Double(size.height))
            }
        }
        return .init(durationSeconds: duration, hasVideo: hasVideo,
                     hasAudio: hasAudio, renderSize: renderSize)
    }

    static func tolerance(project: TimelineCore.Project,
                          preset: VideoExportPreset?) -> Double {
        let fps = Double(preset?.frameRate ?? project.canvas?.frameRate ?? 30)
        return VideoExportDiagnosisCore.Verification.defaultTolerance(frameRate: fps)
    }

    static func inspect(url: URL) async -> VideoExportDiagnosisCore.Verification.Observation {
        let manager = FileManager.default
        let exists = manager.fileExists(atPath: url.path)
        let attrs = try? manager.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard exists else {
            return .init(readable: false, fileSize: 0, durationSeconds: nil,
                         hasVideo: false, hasAudio: false)
        }
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration))?.seconds
        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        var videoSize: VideoExportDiagnosisCore.Verification.Size?
        if let track = videoTracks.first {
            let natural = (try? await track.load(.naturalSize)) ?? .zero
            let transform = (try? await track.load(.preferredTransform)) ?? .identity
            let rect = CGRect(origin: .zero, size: natural).applying(transform)
            let width = abs(rect.width), height = abs(rect.height)
            if width > 0, height > 0 {
                videoSize = .init(width: Double(width), height: Double(height))
            }
        }
        let numericDuration = duration.map { $0.isFinite && $0 >= 0 }
        return .init(readable: fileSize > 0 && (numericDuration == true || !videoTracks.isEmpty || !audioTracks.isEmpty),
                     fileSize: fileSize,
                     durationSeconds: numericDuration == true ? duration : nil,
                     hasVideo: !videoTracks.isEmpty, hasAudio: !audioTracks.isEmpty,
                     videoSize: videoSize)
    }
}

/// DEBUG/E2E 导出暂停门闩：写入临时文件后等待释放或取消（10s 自动放行）。
final class VideoExportHold: @unchecked Sendable {
    static let shared = VideoExportHold()
    private let lock = NSLock()
    private var held: [UUID: Date] = [:]
    private static let timeout: TimeInterval = 10

    private init() {}

    func hold(_ job: UUID) {
        lock.lock()
        held[job] = Date()
        lock.unlock()
    }

    func release(_ job: UUID) {
        lock.lock()
        held.removeValue(forKey: job)
        lock.unlock()
    }

    func clear() {
        lock.lock()
        held.removeAll()
        lock.unlock()
    }

    func isHeld(_ job: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let since = held[job] else { return false }
        if Date().timeIntervalSince(since) >= Self.timeout {
            held.removeValue(forKey: job)
            return false
        }
        return true
    }

    func waitIfHeld(jobID: UUID?) async throws {
        guard let jobID else { return }
        let deadline = Date().addingTimeInterval(Self.timeout)
        while isHeld(jobID) {
            if Task.isCancelled { throw CancellationError() }
            if Date() >= deadline { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if Task.isCancelled { throw CancellationError() }
    }
}

/// 统一导出尝试：直接导出/预设导出/队列/分段共用。
nonisolated enum VideoExportAttempt {
    struct Result: Sendable {
        let destination: URL
        let observation: VideoExportDiagnosisCore.Verification.Observation
    }

    private static func partialURL(for destination: URL, jobID: UUID) -> URL {
        let ext = destination.pathExtension
        let suffix = ext.isEmpty ? "partial" : "partial.\(ext)"
        return destination.deletingLastPathComponent().appendingPathComponent(
            ".\(destination.lastPathComponent).\(jobID.uuidString.prefix(8)).\(suffix)")
    }

    static func run(project: TimelineCore.Project,
                    preset: VideoExportPreset?,
                    destination: URL,
                    targetHeight: Double?,
                    forceAudioOnly: Bool,
                    range: (start: Double, end: Double)?,
                    precomposed: VideoExportEngine.Composed? = nil,
                    jobID: UUID,
                    hold: Bool = true,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        // 1) 预检：空时间线 / 缺失源 / 已存在目标（不删除既有文件）。
        guard TimelineCore.projectDuration(project) > 0.05 else {
            throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                for: .compositionEmpty))
        }
        for track in project.tracks {
            for clip in track.clips {
                guard let url = clip.sourceURL, url.isFileURL else { continue }
                let isText = track.kind == .text
                if isText { continue }
                if !FileManager.default.fileExists(atPath: url.path) {
                    throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                        for: .sourceUnreadable, stage: .prepare,
                        detail: String(localized: "Missing source: \(url.lastPathComponent)")))
                }
            }
        }
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) {
            throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                for: .outputConflict, stage: .prepare,
                detail: String(localized: "Output already exists: \(destination.lastPathComponent)")))
        }

        // 2) 临时尝试文件（同目录隐藏；失败/取消只清理本次临时文件）。
        let temp = partialURL(for: destination, jobID: jobID)
        try? manager.removeItem(at: temp)
        var moved = false
        defer {
            if !moved { try? manager.removeItem(at: temp) }
        }
        do {
            if let preset {
                try await VideoExportEngine.export(
                    project: project, preset: preset, destination: temp,
                    range: range, precomposed: precomposed, progress: progress)
            } else {
                _ = try await VideoEditorStore.exportRaw(
                    project: project, destination: temp, progress: progress,
                    targetHeight: targetHeight, forceAudioOnly: forceAudioOnly,
                    range: range)
            }
        } catch let error as VideoExportAttemptError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw VideoExportAttemptError(failure: VideoExportDiagnosis.classify(error))
        }
        if Task.isCancelled { throw CancellationError() }

        // 3) DEBUG 门闩：写入临时文件后、校验/落盘前等待（可取消清理）。
        if hold {
            do {
                try await VideoExportHold.shared.waitIfHeld(jobID: jobID)
            } catch is CancellationError {
                throw CancellationError()
            }
        }

        // 4) 回读校验（AVURLAsset）：不通过则清理临时文件、不产生目标。
        let expected = VideoExportVerification.expected(
            project: project, preset: preset, targetHeight: targetHeight,
            forceAudioOnly: forceAudioOnly, range: range)
        let observation = await VideoExportVerification.inspect(url: temp)
        let issues = VideoExportDiagnosisCore.Verification.verify(
            expected: expected, observed: observation,
            toleranceSeconds: VideoExportVerification.tolerance(project: project, preset: preset))
        guard issues.isEmpty else {
            throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                for: .verificationFailed, stage: .verify, issues: issues,
                detail: issues.map { VideoExportDiagnosisText.issueLabel($0) }.joined(separator: ", ")))
        }

        // 5) 原子落盘：目标必须仍不存在（不覆盖）。
        do {
            try Task.checkCancellation()
            if manager.fileExists(atPath: destination.path) {
                throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                    for: .outputConflict, stage: .prepare,
                    detail: String(localized: "Output already exists: \(destination.lastPathComponent)")))
            }
            try manager.moveItem(at: temp, to: destination)
            moved = true
        } catch let error as VideoExportAttemptError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if manager.fileExists(atPath: destination.path) {
                throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                    for: .outputConflict, stage: .prepare,
                    detail: String(localized: "Output already exists: \(destination.lastPathComponent)")))
            }
            throw VideoExportAttemptError(failure: VideoExportDiagnosisCore.failure(
                for: .writeFailed, stage: .write, detail: error.localizedDescription))
        }
        return Result(destination: destination, observation: observation)
    }
}
