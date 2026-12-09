import Foundation

/// 常驻模式纯逻辑（v0.9.8 件 ④-1，Foundation-only）。
///
/// 只回答三个可测问题：登录项是否允许、启动时是否藏窗、补跑汇总文案。
/// 真正的 SMAppService/窗口操作在 `ResidentModeStore`。
nonisolated enum ResidentModeCore {
    /// 只有装在 /Applications 的正式包才注册登录项；封闭实例/开发包不写系统登录项。
    static func canUseLoginItem(bundlePath: String, dataDirOverridden: Bool) -> Bool {
        !dataDirOverridden && bundlePath.hasPrefix("/Applications/")
    }

    /// 普通启动：设置开启且引导已完成才藏窗；显式 `--background` 优先，automation
    /// 默认不藏（自动化测试要有窗）。
    static func shouldStartHidden(setting: Bool, explicitBackground: Bool,
                                  automation: Bool, dataDirOverridden: Bool,
                                  onboardingDone: Bool) -> Bool {
        if explicitBackground { return true }
        guard setting, !automation, !dataDirOverridden, onboardingDone else { return false }
        return true
    }

    /// 启动补跑汇总；无补跑返回 nil。
    static func catchUpSummary(taskRuns: Int, failed: Int) -> String? {
        guard taskRuns > 0 else { return nil }
        if failed > 0 {
            return String(localized: "Desire caught up \(taskRuns) missed task run(s) — \(failed) failed. Open the Jobs panel for details.")
        }
        return String(localized: "Desire caught up \(taskRuns) missed task run(s) while it was closed.")
    }
}
