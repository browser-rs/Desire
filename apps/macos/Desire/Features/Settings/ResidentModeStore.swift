import AppKit
import Combine
import Foundation
import ServiceManagement
import os

/// 常驻模式（v0.9.8 件 ④-1）：登录项 + 菜单栏后台驻留 + 补跑汇总。
///
/// **边界**：Desire 必须运行才能执行定时任务/页面监视/长任务；关窗不退出，
/// 退出/睡眠期间不执行网页任务，下次启动补跑。这里不启动独立 helper。
@MainActor
final class ResidentModeStore: ObservableObject {
    static let shared = ResidentModeStore()

    @Published private(set) var startInMenuBar: Bool
    @Published private(set) var notifyMissedRuns: Bool
    @Published private(set) var startedHidden = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastCatchUpSummary: String?

    private enum Key {
        static let startInMenuBar = "resident.startInMenuBar"
        static let notifyMissedRuns = "resident.notifyMissedRuns"
        static let lastSummaryAt = "resident.lastCatchUpAt"
    }

    private init() {
        let defaults = AppPrefs.defaults
        startInMenuBar = defaults.bool(forKey: Key.startInMenuBar)
        notifyMissedRuns = defaults.object(forKey: Key.notifyMissedRuns) as? Bool ?? true
    }

    // MARK: - 登录项

    var canUseLoginItem: Bool {
        ResidentModeCore.canUseLoginItem(
            bundlePath: Bundle.main.bundleURL.path,
            dataDirOverridden: StorageRoot.isOverridden)
    }

    var loginItemStatus: String {
        guard canUseLoginItem else { return "unavailable" }
        switch SMAppService.mainApp.status {
        case .enabled: return "enabled"
        case .requiresApproval: return "requiresApproval"
        case .notRegistered: return "notRegistered"
        case .notFound: return "notFound"
        @unknown default: return "unknown"
        }
    }

    var openAtLogin: Bool { loginItemStatus == "enabled" }

    func setOpenAtLogin(_ enabled: Bool) {
        guard canUseLoginItem else {
            lastError = String(localized: "Open at Login is available only for the app in /Applications.")
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        objectWillChange.send()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: - 设置

    func update(startInMenuBar: Bool? = nil, notifyMissedRuns: Bool? = nil) {
        let defaults = AppPrefs.defaults
        if let startInMenuBar, startInMenuBar != self.startInMenuBar {
            self.startInMenuBar = startInMenuBar
            defaults.set(startInMenuBar, forKey: Key.startInMenuBar)
        }
        if let notifyMissedRuns, notifyMissedRuns != self.notifyMissedRuns {
            self.notifyMissedRuns = notifyMissedRuns
            defaults.set(notifyMissedRuns, forKey: Key.notifyMissedRuns)
        }
    }

    // MARK: - 启动呈现

    /// 应用装配完成后调用：符合条件时藏主窗、切 accessory（菜单栏图标常驻）。
    func applyStartupPresentation(automation: Bool) {
        let explicitBackground = CommandLine.arguments.contains("--background")
        let onboardingDone = AppPrefs.defaults.bool(forKey: "desire.onboardingDone")
        guard ResidentModeCore.shouldStartHidden(
            setting: startInMenuBar,
            explicitBackground: explicitBackground,
            automation: automation,
            dataDirOverridden: StorageRoot.isOverridden,
            onboardingDone: onboardingDone) else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            NSApp.setActivationPolicy(.accessory)
            for window in NSApp.windows where window.isVisible && window.styleMask.contains(.titled) {
                window.orderOut(nil)
            }
            self?.startedHidden = true
            Self.log.info("resident: started in menu bar (main windows hidden)")
        }
    }

    /// 从菜单栏回主窗/Agent 面板前调用：恢复普通 app 呈现。
    func restoreRegularPresentation() {
        guard startedHidden else { return }
        startedHidden = false
        NSApp.setActivationPolicy(.regular)
    }

    // MARK: - 补跑汇总

    /// 启动后调用一次：把最近一次补跑的定时任务汇总成通知（不重复提示）。
    func postCatchUpSummaryIfNeeded(force: Bool = false) {
        guard notifyMissedRuns || force else { return }
        let now = Date()
        let defaults = AppPrefs.defaults
        let last = defaults.object(forKey: Key.lastSummaryAt) as? Date
        let since = max(last ?? .distantPast, now.addingTimeInterval(-3_600))
        let catchUps = AgentScheduler.shared.runs.filter {
            $0.catchUp == true && $0.firedAt > since
        }
        guard !catchUps.isEmpty else { return }
        let failed = catchUps.filter { $0.success == false }.count
        guard let summary = ResidentModeCore.catchUpSummary(
            taskRuns: catchUps.count, failed: failed) else { return }
        lastCatchUpSummary = summary
        defaults.set(now, forKey: Key.lastSummaryAt)
        if notifyMissedRuns {
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Desire caught up"),
                body: summary,
                tier: .routine)
        }
    }

    func bridgeState() -> [String: Any] {
        [
            "openAtLogin": openAtLogin,
            "loginItemStatus": loginItemStatus,
            "canUseLoginItem": canUseLoginItem,
            "startInMenuBar": startInMenuBar,
            "notifyMissedRuns": notifyMissedRuns,
            "startedHidden": startedHidden,
            "pausedWhileQuit": true,
            "lastError": lastError ?? "",
            "lastCatchUpSummary": lastCatchUpSummary ?? "",
        ]
    }

    private static let log = Log.app
}
