import Foundation

/// 崩溃恢复提示的纯逻辑（v0.9.22 ①-1）：上次异常退出 + 恢复了标签 + 用户没关掉
/// 提示 → 显示。判定与 UI 分开，进 tests/run.sh。
nonisolated enum CrashRecoveryCore {
    static let disabledKey = "crashRecovery.disabled"

    static func shouldPrompt(launchedAfterCrash: Bool, tabCount: Int,
                             disabled: Bool) -> Bool {
        launchedAfterCrash && !disabled && tabCount > 0
    }

    /// 提示文案里报的标签数（负数/异常归零）。
    static func reportedTabCount(_ raw: Int) -> Int { max(0, raw) }
}
