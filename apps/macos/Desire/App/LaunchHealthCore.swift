import Foundation

/// 启动健康纯逻辑（v0.9.8 R1，Foundation-only）：连续异常退出计数、
/// 恢复上一版的阈值/资格判定。只做判定，不执行回滚。
nonisolated enum LaunchHealthCore {
    static let offerThreshold = 2

    /// 上一次退出标记 + 当前计数 → 下一次计数。`cleanExit == nil` = 首次启动。
    static func nextCount(previousCleanExit: Bool?, current: Int) -> Int {
        guard let previousCleanExit else { return 0 }
        if previousCleanExit { return 0 }
        return max(0, current) + 1
    }

    /// 是否值得提示「恢复上一版」：连续 ≥2 次异常、有备份、非开发/自动化、
    /// 且本次计数还没被用户忽略。
    static func shouldOffer(count: Int, hasBackup: Bool,
                            isAutomation: Bool, dismissedCount: Int = 0) -> Bool {
        guard !isAutomation, hasBackup else { return false }
        return count >= offerThreshold && count > dismissedCount
    }

    static func summary(count: Int, previousVersion: String?) -> String {
        guard count >= offerThreshold else {
            return "Startup history is healthy."
        }
        let version = previousVersion.map { "v\($0)" } ?? "the previous version"
        return "Desire did not exit cleanly \(count) times in a row. "
            + "You can restore \(version) from its verified backup."
    }
}
