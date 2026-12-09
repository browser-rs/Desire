import Foundation

/// 权限 id → 用户可读文案（v0.9.7 件 ①-2）。集中在这里而不是 Core：
/// Core 保持 Foundation-only 且只产稳定 id，界面文案才能进 xcstrings 三语。
nonisolated enum PluginPermissionText {
    static func title(_ id: String) -> String {
        switch id {
        case "storage": String(localized: "Extension storage")
        case "tabs": String(localized: "Tabs")
        case "cookies": String(localized: "Cookies")
        case "downloads": String(localized: "Downloads")
        case "scripting": String(localized: "Script injection")
        case "declarativeNetRequest": String(localized: "Request filtering")
        case "webRequest": String(localized: "Network requests (read-only)")
        case "notifications": String(localized: "Notifications")
        case "contextMenus": String(localized: "Context menus")
        case "alarms": String(localized: "Timers")
        case "windows": String(localized: "Windows")
        case "i18n": String(localized: "Localization")
        case "activeTab": String(localized: "Active tab")
        case "unlimitedStorage": String(localized: "Unlimited storage")
        case "history": String(localized: "Browsing history")
        case "bookmarks": String(localized: "Bookmarks")
        case "identity": String(localized: "Account identity")
        case "management": String(localized: "Extension management")
        case "nativeMessaging": String(localized: "Native apps")
        case "webRequestBlocking": String(localized: "Block network requests")
        case "sessions": String(localized: "Recently closed tabs")
        case "topSites": String(localized: "Most visited sites")
        case "webNavigation": String(localized: "Navigation events")
        case "clipboardRead": String(localized: "Read clipboard")
        case "clipboardWrite": String(localized: "Write clipboard")
        case "geolocation": String(localized: "Location")
        case "audioCapture": String(localized: "Microphone")
        case "videoCapture": String(localized: "Camera")
        default: id
        }
    }

    static func detail(_ id: String) -> String {
        switch id {
        case "cookies": String(localized: "Read and change cookies for sites it can access.")
        case "scripting": String(localized: "Run scripts inside web pages.")
        case "history": String(localized: "Read your browsing history.")
        case "nativeMessaging": String(localized: "Communicate with apps installed on your Mac.")
        case "webRequestBlocking": String(localized: "Block or modify network requests.")
        case "clipboardRead": String(localized: "Read what you copy.")
        case "geolocation": String(localized: "Read your approximate location.")
        case "audioCapture": String(localized: "Use the microphone.")
        case "videoCapture": String(localized: "Use the camera.")
        case "identity": String(localized: "Use your signed-in accounts.")
        case "management": String(localized: "See and control other extensions.")
        case "tabs": String(localized: "Read tab titles and addresses.")
        default: ""
        }
    }
}
