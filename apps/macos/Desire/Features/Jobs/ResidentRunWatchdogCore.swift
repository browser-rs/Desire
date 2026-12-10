import Foundation

/// 常驻长任务看门狗（v0.9.15 ④-1，Foundation-only）。
///
/// 不再按总墙钟 600s 杀；只在“长时间没有任何进展”时失败。待批准时暂停
/// 看门狗（用户可能离开几小时），硬上限仍保底。
nonisolated enum ResidentRunWatchdogCore {
    struct Config: Equatable, Sendable {
        var inactivitySeconds: TimeInterval = 300
        var hardMaxSeconds: TimeInterval = 2 * 3600

        static let `default` = Config()
    }

    struct Input: Equatable, Sendable {
        var startedAt: Date
        var lastActivityAt: Date
        var now: Date
        var needsApproval: Bool
    }

    enum Action: Equatable, Sendable {
        case continueRun
        case waitForApproval
        case kill(reason: String)
    }

    static func evaluate(_ input: Input,
                         config: Config = .default) -> Action {
        let elapsed = input.now.timeIntervalSince(input.startedAt)
        if config.hardMaxSeconds > 0, elapsed >= config.hardMaxSeconds {
            return .kill(reason: "hard timeout")
        }
        if input.needsApproval { return .waitForApproval }
        let idle = input.now.timeIntervalSince(input.lastActivityAt)
        if config.inactivitySeconds > 0, idle >= config.inactivitySeconds {
            return .kill(reason: "no progress")
        }
        return .continueRun
    }

    /// 模型流/工具开始/工具结束/心跳都调用它刷新活动时间。
    static func touch(_ lastActivityAt: inout Date, now: Date = Date()) {
        lastActivityAt = now
    }

    static func remainingIdle(_ input: Input,
                              config: Config = .default) -> TimeInterval? {
        guard config.inactivitySeconds > 0, !input.needsApproval else { return nil }
        return max(0, config.inactivitySeconds
                   - input.now.timeIntervalSince(input.lastActivityAt))
    }
}
