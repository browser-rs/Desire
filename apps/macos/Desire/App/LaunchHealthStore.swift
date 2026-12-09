import Combine
import Foundation

/// 启动健康计数 + 「恢复上一版」提示状态（v0.9.8 R1）。
///
/// 每次启动读 `app.cleanExit`：false = 上次异常退出 → 计数 +1；true = 正常
/// 退出清零。只**提示**，恢复仍由用户点按钮走 UpdateChecker 的验签回滚。
@MainActor
final class LaunchHealthStore: ObservableObject {
    static let shared = LaunchHealthStore()

    private let countKey = "app.launchHealth.consecutiveUnclean"
    private let dismissedKey = "app.launchHealth.dismissedCount"

    @Published private(set) var consecutiveUnclean: Int = 0
    @Published private(set) var dismissedCount: Int = 0
    @Published private(set) var offerRestore: Bool = false
    @Published private(set) var hasBackup: Bool = false

    private init() {
        consecutiveUnclean = AppPrefs.defaults.integer(forKey: countKey)
        dismissedCount = AppPrefs.defaults.integer(forKey: dismissedKey)
    }

    /// 在 `applicationDidFinishLaunching` 调用一次：消费上次退出标记并判定提示。
    func recordLaunch(hasBackup: Bool) {
        let previous = AppPrefs.defaults.object(forKey: "app.cleanExit") as? Bool
        consecutiveUnclean = LaunchHealthCore.nextCount(
            previousCleanExit: previous, current: consecutiveUnclean)
        AppPrefs.defaults.set(consecutiveUnclean, forKey: countKey)
        AppPrefs.defaults.set(false, forKey: "app.cleanExit")
        dismissedCount = AppPrefs.defaults.integer(forKey: dismissedKey)
        self.hasBackup = hasBackup
        offerRestore = LaunchHealthCore.shouldOffer(
            count: consecutiveUnclean, hasBackup: hasBackup,
            isAutomation: Self.isAutomation, dismissedCount: dismissedCount)
    }

    func dismiss() {
        dismissedCount = consecutiveUnclean
        AppPrefs.defaults.set(dismissedCount, forKey: dismissedKey)
        offerRestore = false
    }

    /// 桥 E2E：写入计数并用实际/指定的备份可用性重算提示。
    func simulate(count: Int, hasBackup: Bool?) {
        consecutiveUnclean = max(0, count)
        AppPrefs.defaults.set(consecutiveUnclean, forKey: countKey)
        if let hasBackup {
            self.hasBackup = hasBackup
        } else {
            self.hasBackup = UpdateChecker.shared.previousVersion != nil
        }
        offerRestore = LaunchHealthCore.shouldOffer(
            count: consecutiveUnclean, hasBackup: self.hasBackup,
            isAutomation: Self.isAutomation, dismissedCount: dismissedCount)
    }

    /// 正常退出路径由 DesireApp 写 `app.cleanExit=true`；这里同步清零，
    /// 让同一进程里的设置行/桥立即反映（下次启动也会读 0）。
    func noteCleanExit() {
        consecutiveUnclean = 0
        offerRestore = false
        AppPrefs.defaults.set(0, forKey: countKey)
    }

    func bridgeState() -> [String: Any] {
        [
            "consecutiveUnclean": consecutiveUnclean,
            "threshold": LaunchHealthCore.offerThreshold,
            "dismissedCount": dismissedCount,
            "hasBackup": hasBackup,
            "offerRestore": offerRestore,
            "wouldOffer": LaunchHealthCore.shouldOffer(
                count: consecutiveUnclean, hasBackup: hasBackup,
                isAutomation: false, dismissedCount: dismissedCount),
            "automation": Self.isAutomation,
            "summary": LaunchHealthCore.summary(
                count: consecutiveUnclean,
                previousVersion: UpdateChecker.shared.previousVersion?.version),
        ]
    }

    static var isAutomation: Bool {
        CommandLine.arguments.contains("--automation") || StorageRoot.isOverridden
    }
}
