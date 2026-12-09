import Foundation

/// 站点通知总开关（v0.9.8 件 ①-1）：关闭 = 一律拒绝并回注 denied。
/// 与 `GeneralSettingsSection` 的“Website Notifications”开关同一键。
nonisolated enum WebNotificationSettings {
    static let enabledKey = "webNotificationsEnabled"

    static var isEnabled: Bool {
        AppPrefs.defaults.object(forKey: enabledKey) as? Bool ?? true
    }
}
