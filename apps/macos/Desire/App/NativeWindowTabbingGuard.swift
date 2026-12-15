import AppKit

/// Desire 自行管理页面标签，不暴露 AppKit 的另一套窗口标签入口。
@MainActor
enum NativeWindowTabbingGuard {
    private static var observers: [NSObjectProtocol] = []

    static func install() {
        NSWindow.allowsAutomaticWindowTabbing = false
        guard observers.isEmpty else { return }
        // SwiftUI 会在启动及更新 Commands 时重建菜单，新增条目后再清理。
        for name in [NSMenu.didAddItemNotification, NSMenu.didBeginTrackingNotification,
                     NSApplication.didFinishLaunchingNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { _ in
                Task { @MainActor in removeNativeTabItems(from: NSApp?.mainMenu) }
            })
        }
        removeNativeTabItems(from: NSApp?.mainMenu)
    }

    static func removeNativeTabItems(from menu: NSMenu?) {
        guard let menu else { return }
        let actions = [#selector(NSWindow.toggleTabBar(_:)), #selector(NSWindow.mergeAllWindows(_:))]
        for item in menu.items {
            if let action = item.action, actions.contains(action) {
                menu.removeItem(item)
            } else {
                removeNativeTabItems(from: item.submenu)
            }
        }
    }
}
