import Foundation

/// VideoPro 导出失败诊断与输出校验（v0.9.33 V-04，Foundation-only 进 harness）。
///
/// 失败原因由类型化映射写入，不解析本地化文案；校验只看 AVAsset 回读的
/// 可读性/时长/轨道/尺寸，不重新编码。
nonisolated enum VideoExportDiagnosisCore {
    enum Stage: String, Codable, CaseIterable, Sendable {
        case prepare, compose, encode, write, verify
    }

    enum FailureCode: String, Codable, CaseIterable, Sendable {
        case sourceUnreadable = "source-unreadable"
        case compositionEmpty = "composition-empty"
        case encoderUnavailable = "encoder-unavailable"
        case setupFailed = "setup-failed"
        case outputConflict = "output-conflict"
        case writeFailed = "write-failed"
        case stalled
        case verificationFailed = "verification-failed"
        case cancelled
        case unknown
    }

    enum Guidance: String, Codable, CaseIterable, Sendable {
        case fixSource = "fix-source"
        case addMedia = "add-media"
        case freeEncoder = "free-encoder"
        case chooseNewPath = "choose-new-path"
        case checkDiskSpace = "check-disk-space"
        case retryExport = "retry-export"
        case inspectOutput = "inspect-output"
        case retryLater = "retry-later"
    }

    /// 类型化原因（app 侧从错误类型映射到这里，不读错误文案）。
    enum Reason: Sendable {
        case compositionEmpty
        case encoderUnavailable
        case sourceUnreadable
        case outputConflict
        case setupFailed
        case writeFailed
        case stalled
        case verificationFailed
        case cancelled
        case unknown
    }

    struct Failure: Equatable, Sendable {
        let code: FailureCode
        let stage: Stage
        let guidance: Guidance
        let retryable: Bool
        let issues: [Verification.IssueCode]
        let detail: String?

        init(code: FailureCode, stage: Stage, guidance: Guidance,
             retryable: Bool, issues: [Verification.IssueCode] = [],
             detail: String? = nil) {
            self.code = code
            self.stage = stage
            self.guidance = guidance
            self.retryable = retryable
            self.issues = issues
            self.detail = detail
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "code": code.rawValue,
                "stage": stage.rawValue,
                "guidance": guidance.rawValue,
                "retryable": retryable,
            ]
            if !issues.isEmpty { out["issues"] = issues.map(\.rawValue) }
            if let detail, !detail.isEmpty { out["error"] = detail }
            return out
        }
    }

    static func failure(for reason: Reason, stage: Stage? = nil,
                        issues: [Verification.IssueCode] = [],
                        detail: String? = nil) -> Failure {
        let code: FailureCode
        let guidance: Guidance
        let defaultStage: Stage
        switch reason {
        case .compositionEmpty:
            code = .compositionEmpty; guidance = .addMedia; defaultStage = .compose
        case .encoderUnavailable:
            code = .encoderUnavailable; guidance = .freeEncoder; defaultStage = .prepare
        case .sourceUnreadable:
            code = .sourceUnreadable; guidance = .fixSource; defaultStage = .prepare
        case .outputConflict:
            code = .outputConflict; guidance = .chooseNewPath; defaultStage = .prepare
        case .setupFailed:
            code = .setupFailed; guidance = .retryExport; defaultStage = .prepare
        case .writeFailed:
            code = .writeFailed; guidance = .checkDiskSpace; defaultStage = .write
        case .stalled:
            code = .stalled; guidance = .retryLater; defaultStage = .encode
        case .verificationFailed:
            code = .verificationFailed; guidance = .inspectOutput; defaultStage = .verify
        case .cancelled:
            code = .cancelled; guidance = .retryExport; defaultStage = .encode
        case .unknown:
            code = .unknown; guidance = .retryLater; defaultStage = .write
        }
        return Failure(code: code, stage: stage ?? defaultStage,
                       guidance: guidance, retryable: code != .cancelled,
                       issues: issues, detail: detail)
    }

    enum Verification {
        enum IssueCode: String, Codable, CaseIterable, Sendable {
            case outputUnreadable = "output-unreadable"
            case emptyOutput = "empty-output"
            case durationMismatch = "duration-mismatch"
            case missingVideoTrack = "missing-video-track"
            case missingAudioTrack = "missing-audio-track"
            case dimensionsMismatch = "dimensions-mismatch"
        }

        struct Size: Equatable, Sendable {
            var width: Double
            var height: Double
        }

        struct Expectation: Equatable, Sendable {
            var durationSeconds: Double
            var hasVideo: Bool
            var hasAudio: Bool
            var renderSize: Size?

            init(durationSeconds: Double, hasVideo: Bool, hasAudio: Bool,
                 renderSize: Size? = nil) {
                self.durationSeconds = durationSeconds
                self.hasVideo = hasVideo
                self.hasAudio = hasAudio
                self.renderSize = renderSize
            }
        }

        struct Observation: Equatable, Sendable {
            var readable: Bool
            var fileSize: Int64
            var durationSeconds: Double?
            var hasVideo: Bool
            var hasAudio: Bool
            var videoSize: Size?

            init(readable: Bool, fileSize: Int64, durationSeconds: Double?,
                 hasVideo: Bool, hasAudio: Bool, videoSize: Size? = nil) {
                self.readable = readable
                self.fileSize = fileSize
                self.durationSeconds = durationSeconds
                self.hasVideo = hasVideo
                self.hasAudio = hasAudio
                self.videoSize = videoSize
            }
        }

        static let minimumDurationTolerance = 0.35
        static let dimensionTolerance = 2.0

        static func defaultTolerance(frameRate: Double? = nil) -> Double {
            guard let frameRate, frameRate > 0 else { return minimumDurationTolerance }
            return max(minimumDurationTolerance, 2.0 / frameRate)
        }

        /// 每个问题只报告一次，顺序稳定（可复现）。
        static func verify(expected: Expectation, observed: Observation,
                           toleranceSeconds: Double? = nil) -> [IssueCode] {
            guard observed.readable else { return [.outputUnreadable] }
            var issues: [IssueCode] = []
            if observed.fileSize <= 0 { issues.append(.emptyOutput) }
            if expected.durationSeconds > 0 {
                let tolerance = toleranceSeconds ?? minimumDurationTolerance
                if let got = observed.durationSeconds, got.isFinite,
                   abs(got - expected.durationSeconds) <= tolerance {
                    // ok
                } else {
                    issues.append(.durationMismatch)
                }
            }
            if expected.hasVideo && !observed.hasVideo {
                issues.append(.missingVideoTrack)
            }
            if expected.hasAudio && !observed.hasAudio {
                issues.append(.missingAudioTrack)
            }
            if let want = expected.renderSize, want.width > 0, want.height > 0,
               let got = observed.videoSize, got.width > 0, got.height > 0,
               abs(got.width - want.width) > dimensionTolerance
                || abs(got.height - want.height) > dimensionTolerance {
                issues.append(.dimensionsMismatch)
            }
            return issues
        }
    }
}
