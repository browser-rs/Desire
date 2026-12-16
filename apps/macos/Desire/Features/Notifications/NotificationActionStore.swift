import Combine
import Foundation

/// 通知动作自定义（v0.9.29 ④-1）：持久化隐藏动作，并在变更后重建
/// UNNotificationCategory（`ProactiveNotificationStore.refreshCategories`）。
@MainActor
final class NotificationActionStore: ObservableObject {
    static let shared = NotificationActionStore()

    @Published private(set) var config: NotificationActionCore.Config

    private static let key = "notificationActions.hidden"

    private init() {
        config = NotificationActionCore.decode(AppPrefs.defaults.data(forKey: Self.key))
    }

    func isEnabled(_ category: NotificationActionCore.Category,
                   _ action: NotificationActionCore.Action) -> Bool {
        NotificationActionCore.isEnabled(category: category, action: action, config: config)
    }

    func enabledActionIDs(for category: NotificationActionCore.Category) -> [String] {
        NotificationActionCore.enabledActionIDs(category: category, config: config)
    }

    @discardableResult
    func set(category: NotificationActionCore.Category,
             action: NotificationActionCore.Action,
             enabled: Bool) -> Bool {
        guard let next = NotificationActionCore.setting(
            config: config, category: category, action: action, enabled: enabled),
              next != config else { return false }
        config = next
        AppPrefs.defaults.set(NotificationActionCore.encode(next), forKey: Self.key)
        ProactiveNotificationStore.shared.refreshCategories()
        return true
    }

    @discardableResult
    func reset() -> Bool {
        let hadStored = AppPrefs.defaults.object(forKey: Self.key) != nil
        let changed = config != NotificationActionCore.reset()
        config = NotificationActionCore.reset()
        AppPrefs.defaults.removeObject(forKey: Self.key)
        ProactiveNotificationStore.shared.refreshCategories()
        return hadStored || changed
    }
}
