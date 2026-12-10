import Foundation

/// 下载跨退出的纯逻辑（v0.9.13 ①-1，Foundation-only）。
///
/// 只回答“这一行在启动时该自动续、等用户、还是明确不支持”；
/// 真正的 URLSession/凭据/文件系统操作在 `DownloadStore`。
nonisolated enum DownloadResidencyCore {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case directHTTP
        case webKit
        case rust
    }

    enum Intent: String, Codable, CaseIterable, Sendable {
        case queued
        case active
        case paused
        case interrupted
    }

    struct Item: Equatable, Sendable {
        var id: UUID
        var kind: Kind
        var intent: Intent
        var hasResumeData: Bool

        init(id: UUID = UUID(), kind: Kind, intent: Intent,
             hasResumeData: Bool = false) {
            self.id = id
            self.kind = kind
            self.intent = intent
            self.hasResumeData = hasResumeData
        }
    }

    enum Action: Equatable, Sendable {
        case startBackground
        case resumeBackground
        case waitForUser
        case markInterrupted
        case unsupported
    }

    /// 启动时恢复动作；`atLaunch` 为 false 时只用于新入队。
    static func action(for item: Item, atLaunch: Bool = true) -> Action {
        if item.intent == .paused {
            // 用户主动暂停的意图优先，任何来源都不自动恢复。
            return .waitForUser
        }
        switch item.kind {
        case .webKit:
            return atLaunch ? .markInterrupted : .unsupported
        case .directHTTP:
            if !atLaunch { return .startBackground }
            return item.intent == .active || item.intent == .interrupted
                ? .resumeBackground : .startBackground
        case .rust:
            if !atLaunch { return .startBackground }
            guard item.hasResumeData else { return .waitForUser }
            return item.intent == .active || item.intent == .interrupted
                ? .resumeBackground : .startBackground
        }
    }

    /// 活动行是否需要立即落盘（v0.9.13 之前只落暂停/排队行，崩溃丢在跑行）。
    static func shouldPersistActive(_ kind: Kind) -> Bool {
        kind == .directHTTP || kind == .rust
    }

    static func supportsCrossLaunch(_ kind: Kind) -> Bool {
        kind == .directHTTP || kind == .rust
    }

    /// 同一目标路径 + URL 只允许一行，避免重启后重复下载。
    static func dedupeKey(url: String, destination: String) -> String {
        "\(url)\u{1F}\(destination)"
    }
}
