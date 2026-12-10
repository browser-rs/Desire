import Foundation

/// A download entity tracked by `DownloadStore`.
///
/// Not `Codable` directly because it carries a runtime `cancel` closure;
/// `DownloadStore` persists a `HistoryItem` mirror instead.
struct DownloadItem: Identifiable {
    let id: UUID
    var filename: String
    var fileURL: URL?
    var totalBytes: Int64
    var downloadedBytes: Int64
    var state: State
    var error: String?
    var cancel: (() -> Void)?
    var sourceURL: URL?
    var priority: Priority = .normal
    var isPaused: Bool = false
    var startTime: Date = Date()
    var lastUpdateTime: Date = Date()
    var speed: Int64 = 0 // bytes per second
    /// 下载引擎算出的 SHA-256（Rust 引擎路径；URLSession/WebKit 行为空）。
    var sha256: String? = nil
    /// Rust 引擎的续传检查点（暂停时落盘、启动时恢复；内存字段不持久化）。
    var rustCheckpoint: RustDownloadCheckpoint? = nil
    /// Rust 引擎本次使用的分段连接数（续传必须与分片边界一致）。
    var rustConnections: Int = 4
    /// 自身限速（字节/秒；0 = 不限；v0.8.99）。只有 Rust 引擎真能限速；
    /// `usesRustEngine` 用来在 UI 上避免对 WebKit/URLSession 行显示假控制。
    var speedLimit: Int = 0
    /// 该行由 Rust 下载引擎承载（v0.9.2 件 1）：内存态，创建/恢复检查点时置位。
    var usesRustEngine: Bool = false
    /// 承载引擎（v0.9.13 ①-1）：用于退出后判断哪些行可自动续、哪些必须
    /// 重新打开页面。旧存档缺键 = nil。
    var engine: DownloadResidencyCore.Kind? = nil
    /// 并发上限排队中（v0.7.19）：有意**不动 State 枚举**——排队不是新生命周期
    /// 态（不进 HistoryItem/同步面），只是一个等待标记；传输名额空出即开始。
    var isQueued: Bool = false
    /// 排队原因：true = 在等下载时段窗口（v0.8.81 批 5），false/nil = 等并发名额。
    /// Optional：旧持久化行没有这个键，非可选 Bool 会让整份历史解码失败。
    var isWaitingForWindow: Bool? = nil
    /// Download originated in an incognito tab — never persisted to the
    /// shared download history (in-memory only, like resumeData).
    var isPrivate: Bool = false

    /// Partial-transfer data for pause/retry. In-memory only — resume data
    /// is meaningless after a relaunch, so `HistoryItem` never persists it.
    var resumeData: Data? = nil
    /// URLSession 的 resumeData 可以跨重启续传（引用系统临时文件）；WebKit 的
    /// 不行（没有用 resumeData 新建 WKDownload 的 API）。只有前者落盘（v0.8.80）。
    var portableResume: Bool = false
    /// WebKit reported this transfer cannot produce usable resume data
    /// (e.g. the server ignores Range requests) — resume restarts from the
    /// source URL instead of checkpointing. In-memory only.
    var resumeUnavailable: Bool = false
    /// Pauses the underlying transfer: `suspend()` for URLSession tasks,
    /// `cancel(byProducingResumeData:)` for webview downloads (whose pause
    /// is a resume-data checkpoint — WKDownload cannot be suspended).
    var pauseAction: (() -> Void)? = nil
    /// Resumes the underlying transfer; receives `resumeData` when set.
    var resumeAction: ((Data?) -> Void)? = nil

    enum State: String, Codable { case inProgress, completed, failed, paused }
    enum Priority: Int, Codable { case low = 0, normal = 1, high = 2 }

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(downloadedBytes) / Double(totalBytes))
    }

    var isIndeterminate: Bool { totalBytes <= 0 && state == .inProgress }

    var estimatedTimeRemaining: TimeInterval? {
        guard totalBytes > 0, downloadedBytes > 0, speed > 0 else { return nil }
        let remaining = totalBytes - downloadedBytes
        return TimeInterval(remaining) / TimeInterval(speed)
    }

    var fileType: FileType {
        guard !filename.isEmpty else { return .other }
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg", "png", "gif", "bmp", "tiff", "heic", "webp": return .image
        case "mp4", "mov", "avi", "mkv", "wmv", "flv", "webm": return .video
        case "mp3", "aac", "wav", "flac", "m4a", "ogg": return .audio
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "rtf": return .document
        case "zip", "rar", "tar", "gz", "7z", "dmg", "iso": return .archive
        case "app", "exe", "sh", "bash": return .application
        default: return .other
        }
    }

    enum FileType: String, CaseIterable {
        case image, video, audio, document, archive, application, other
        var icon: String {
            switch self {
            case .image: return "photo"
            case .video: return "video"
            case .audio: return "music.note"
            case .document: return "doc.text"
            case .archive: return "archivebox"
            case .application: return "app"
            case .other: return "doc"
            }
        }
    }
}
