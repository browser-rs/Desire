import AppKit
import Combine
import Foundation

/// 崩溃恢复提示的状态（v0.9.22 ①-1）：只在首窗恢复完成后评估一次；「从新开始」
/// 关掉恢复出来的标签、开一个新标签页；「不再提示」写偏好。
@MainActor
final class CrashRecoveryCenter: ObservableObject {
    static let shared = CrashRecoveryCenter()

    @Published private(set) var visible = false
    @Published private(set) var tabCount = 0
    private var evaluated = false

    private init() {}

    /// 首窗出现后调用一次（重复调用无副作用）。
    func evaluateIfNeeded() {
        guard !evaluated else { return }
        evaluated = true
        let launched = TabSessionCoordinator.shared.launchedAfterCrash
        let disabled = AppPrefs.defaults.bool(forKey: CrashRecoveryCore.disabledKey)
        let count = TabSessionCoordinator.shared.activeTabManager?.tabs.count ?? 0
        tabCount = CrashRecoveryCore.reportedTabCount(count)
        visible = CrashRecoveryCore.shouldPrompt(launchedAfterCrash: launched,
                                                 tabCount: tabCount, disabled: disabled)
    }

    func dismiss() {
        visible = false
    }

    func disable() {
        AppPrefs.defaults.set(true, forKey: CrashRecoveryCore.disabledKey)
        visible = false
    }

    /// 从新开始：开一个新标签页，再关掉恢复出来的那些（保持窗口不关）。
    func freshStart() {
        visible = false
        guard let app = AppState.live, let manager = TabSessionCoordinator.shared.activeTabManager else {
            return
        }
        manager.addTab(javaScriptEnabled: app.settings.isJavaScriptEnabled,
                       contentBlocker: app.contentBlocker,
                       videoAdBlocker: app.videoAdBlocker,
                       autoPlayPolicy: app.settings.autoPlayPolicy,
                       newTabPosition: app.settings.newTabPosition)
        guard let fresh = manager.selectedTab?.id else { return }
        for tab in manager.tabs.reversed() where tab.id != fresh {
            if let index = manager.tabs.firstIndex(where: { $0.id == tab.id }) {
                manager.closeTab(at: index)
            }
        }
    }
}
