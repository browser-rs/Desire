import os

/// Central OSLog facade. All diagnostics go through here — `print` output
/// is invisible in production builds and unfilterable in Console.app, while
/// these logs are queryable via:
///
///     log stream --predicate 'subsystem == "me.siwi.Desire"'
///
/// Interpolated strings default to `.private` redaction in non-debugger
/// capture; pass `privacy: .public` only for non-sensitive content
/// (error codes, resource names, status codes).
enum Log {
    private static let subsystem = "me.siwi.Desire"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let tabs = Logger(subsystem: subsystem, category: "tabs")
    /// 自动化桥的前台借用 / 归还（v0.8.92 件 7）：每次借了多久、还给了谁。
    static let focus = Logger(subsystem: subsystem, category: "focus")
    static let ai = Logger(subsystem: subsystem, category: "ai")
    nonisolated static let agent = Logger(subsystem: subsystem, category: "agent")
    static let contentBlocking = Logger(subsystem: subsystem, category: "content-blocking")
    static let privacy = Logger(subsystem: subsystem, category: "privacy")
    static let extensions = Logger(subsystem: subsystem, category: "extensions")
    nonisolated static let storage = Logger(subsystem: subsystem, category: "storage")
    static let userScripts = Logger(subsystem: subsystem, category: "user-scripts")
    static let pdf = Logger(subsystem: subsystem, category: "pdf")
    // nonisolated：下载代理回调（nonisolated 上下文）也要用 Logger 是 Sendable 的。
    nonisolated static let downloads = Logger(subsystem: subsystem, category: "downloads")
    /// 自动播放全链路（v0.8.32 专项）：策略烙定/起播补刀/暂停 oracle/
    /// consent 拦截——一条 category 读完整链路。
    static let autoplay = Logger(subsystem: subsystem, category: "autoplay")
    /// 消息附件缩略图缓存命中/解码（v0.9.1 件 3）。
    static let ui = Logger(subsystem: subsystem, category: "ui")
}
