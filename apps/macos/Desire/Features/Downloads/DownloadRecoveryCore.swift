import Foundation

/// 下载恢复状态推导（v0.9.31 B-02，Foundation-only，进 harness）。
///
/// 只根据 DownloadItem/引擎事实给出用户可理解的阶段与"是否保留已下字节/
/// 重启后能否续传"；不启动/停止真实传输。
nonisolated enum DownloadRecoveryCore {
    struct Facts: Equatable, Sendable {
        var state: String
        var isPaused: Bool
        var isQueued: Bool
        var waitingForWindow: Bool
        var hasResumeData: Bool
        var resumeUnavailable: Bool
        var hasRustCheckpoint: Bool
        var portableResume: Bool
        var engine: String?
        var downloadedBytes: Int64
        var totalBytes: Int64
        var hasPendingResumeRequest: Bool
        var hasResumeAction: Bool
        var hasActiveTask: Bool
    }

    enum Phase: String, Codable, CaseIterable, Equatable, Sendable {
        case queued
        case waitingWindow = "waiting-window"
        case transferring
        case checkpointPending = "checkpoint-pending"
        case pausedResumable = "paused-resumable"
        case pausedSessionOnly = "paused-session-only"
        case pausedRestartRequired = "paused-restart-required"
        case resumeRequested = "resume-requested"
        case completed
        case failed
    }

    struct RecoveryState: Equatable, Sendable {
        var phase: Phase
        var keepsPartialBytes: Bool
        var resumableAfterRestart: Bool
        var canResume: Bool

        var bridgeRow: [String: Any] {
            ["phase": phase.rawValue,
             "keepsPartialBytes": keepsPartialBytes,
             "resumableAfterRestart": resumableAfterRestart,
             "canResume": canResume]
        }
    }

    static func evaluate(_ f: Facts) -> RecoveryState {
        if f.state == "completed" {
            return RecoveryState(phase: .completed, keepsPartialBytes: false,
                                 resumableAfterRestart: false, canResume: false)
        }
        if f.state == "failed" {
            return RecoveryState(phase: .failed,
                                 keepsPartialBytes: f.downloadedBytes > 0,
                                 resumableAfterRestart: false, canResume: false)
        }
        if f.isQueued {
            let phase: Phase = f.waitingForWindow ? .waitingWindow : .queued
            return RecoveryState(phase: phase,
                                 keepsPartialBytes: hasSavedCheckpoint(f),
                                 resumableAfterRestart: canResumeAfterRestart(f),
                                 canResume: false)
        }
        if f.isPaused || f.state == "paused" || f.hasPendingResumeRequest {
            if f.hasPendingResumeRequest {
                return RecoveryState(phase: .resumeRequested,
                                     keepsPartialBytes: hasSavedCheckpoint(f) || f.downloadedBytes > 0,
                                     resumableAfterRestart: canResumeAfterRestart(f),
                                     canResume: true)
            }
            if f.resumeUnavailable {
                return RecoveryState(phase: .pausedRestartRequired,
                                     keepsPartialBytes: false,
                                     resumableAfterRestart: false, canResume: true)
            }
            if f.hasRustCheckpoint {
                return RecoveryState(phase: .pausedResumable,
                                     keepsPartialBytes: true,
                                     resumableAfterRestart: true, canResume: true)
            }
            if f.hasResumeData {
                let portable = f.portableResume
                return RecoveryState(phase: portable ? .pausedResumable : .pausedSessionOnly,
                                     keepsPartialBytes: true,
                                     resumableAfterRestart: portable, canResume: true)
            }
            if f.hasResumeAction {
                // 暂停已触发、resumeData 回调尚未到：等待断点，不冒充正在传输。
                return RecoveryState(phase: .checkpointPending,
                                     keepsPartialBytes: f.downloadedBytes > 0,
                                     resumableAfterRestart: false, canResume: true)
            }
            if f.hasActiveTask {
                // 进程内 suspend 的传输：本会话能续，重启后没有断点。
                return RecoveryState(phase: .pausedSessionOnly,
                                     keepsPartialBytes: f.downloadedBytes > 0,
                                     resumableAfterRestart: false, canResume: true)
            }
            // 只有持久化元数据、没有活动传输/断点：恢复只能从头开始。
            return RecoveryState(phase: .pausedRestartRequired,
                                 keepsPartialBytes: false,
                                 resumableAfterRestart: false, canResume: true)
        }
        if f.hasPendingResumeRequest {
            return RecoveryState(phase: .resumeRequested,
                                 keepsPartialBytes: hasSavedCheckpoint(f) || f.downloadedBytes > 0,
                                 resumableAfterRestart: canResumeAfterRestart(f),
                                 canResume: true)
        }
        // WebKit (WKDownload) 没有放进 activeTasks，但在 `hasResumeAction`
        // 为真时存在活的传输控制器；静默/恢复后的元数据行才没有 resumeAction。
        if f.hasActiveTask || f.hasResumeAction {
            return RecoveryState(phase: .transferring,
                                 keepsPartialBytes: f.downloadedBytes > 0,
                                 resumableAfterRestart: canResumeAfterRestart(f),
                                 canResume: false)
        }
        // state=inProgress 但没有任何活动传输：不冒充 transferring。
        return RecoveryState(phase: .pausedRestartRequired,
                             keepsPartialBytes: hasSavedCheckpoint(f),
                             resumableAfterRestart: canResumeAfterRestart(f),
                             canResume: true)
    }

    private static func hasSavedCheckpoint(_ f: Facts) -> Bool {
        f.hasRustCheckpoint || f.hasResumeData
    }

    private static func canResumeAfterRestart(_ f: Facts) -> Bool {
        f.hasRustCheckpoint || (f.portableResume && f.hasResumeData)
    }
}

/// 下载恢复阶段的本地化文案（v0.9.31 B-02）。
nonisolated enum DownloadRecoveryText {
    nonisolated static func label(_ phase: DownloadRecoveryCore.Phase) -> String {
        switch phase {
        case .queued: return String(localized: "Waiting for a download slot…")
        case .waitingWindow: return String(localized: "Waiting for the download window…")
        case .transferring: return String(localized: "Downloading")
        case .checkpointPending: return String(localized: "Pausing — saving resume point…")
        case .pausedResumable: return String(localized: "Paused — will continue from saved bytes")
        case .pausedSessionOnly: return String(localized: "Paused — can resume this session; after restart starts over")
        case .pausedRestartRequired: return String(localized: "Paused — no resume point; resuming starts over")
        case .resumeRequested: return String(localized: "Resume requested — waiting for resume point…")
        case .completed: return String(localized: "Completed")
        case .failed: return String(localized: "Failed")
        }
    }

    nonisolated static func restartDetail(_ phase: DownloadRecoveryCore.Phase) -> String {
        switch phase {
        case .pausedRestartRequired:
            return String(localized: "Downloaded bytes will not be kept; the transfer restarts from the beginning.")
        case .pausedSessionOnly:
            return String(localized: "This transfer can only resume until Desire quits.")
        case .pausedResumable:
            return String(localized: "Saved bytes will be reused after restart.")
        default:
            return ""
        }
    }
}
