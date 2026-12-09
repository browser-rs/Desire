import AppKit
import Foundation

/// A keyboard-shortcut binding persisted by `KeyboardShortcutStore`.
///
/// `modifierFlags` stores `NSEvent.ModifierFlags.rawValue`, so this Model
/// imports AppKit (the rest of the type is pure data).
struct ShortcutMapping: Codable, Identifiable, Equatable {
    let id: String
    var commandName: String
    var keyEquivalent: String
    var modifierFlags: UInt
    var isCustomized: Bool
    var category: Category
    /// 云同步 LWW 戳（optional + 合成 Codable：旧文件缺键解码为 nil，不清数据）。
    /// 只有用户动了映射（自定义/重置）才变化，加载归一化时补盖。
    var updatedAt: Date? = nil

    enum Category: String, Codable, CaseIterable {
        case tabs = "Tabs"
        case navigation = "Navigation"
        case view = "View"
        case tools = "Tools"
        case panels = "Panels"
        case other = "Other"

        var icon: String {
            switch self {
            case .tabs: return "rectangle.stack"
            case .navigation: return "arrow.left.arrow.right"
            case .view: return "eye"
            case .tools: return "wrench.and.screwdriver"
            case .panels: return "sidebar.left"
            case .other: return "gearshape"
            }
        }
    }

    static let defaults: [ShortcutMapping] = {
        let cmd = NSEvent.ModifierFlags.command.rawValue
        let shift = NSEvent.ModifierFlags.shift.rawValue
        let opt = NSEvent.ModifierFlags.option.rawValue
        let ctrl = NSEvent.ModifierFlags.control.rawValue
        return [
            // Tabs
            ShortcutMapping(id: "newWindow", commandName: "New Window", keyEquivalent: "n", modifierFlags: cmd, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "newTab", commandName: "New Tab", keyEquivalent: "t", modifierFlags: cmd, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "newIncognitoTab", commandName: "New Incognito Tab", keyEquivalent: "n", modifierFlags: cmd | shift, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "closeTab", commandName: "Close Tab", keyEquivalent: "w", modifierFlags: cmd, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "reopenClosedTab", commandName: "Reopen Closed Tab", keyEquivalent: "t", modifierFlags: cmd | shift, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "nextTab", commandName: "Next Tab", keyEquivalent: "]", modifierFlags: cmd | shift, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "previousTab", commandName: "Previous Tab", keyEquivalent: "[", modifierFlags: cmd | shift, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "searchEverywhere", commandName: "Search Everywhere", keyEquivalent: "f", modifierFlags: cmd | shift, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "clipboardHistory", commandName: "Clipboard History", keyEquivalent: "v", modifierFlags: cmd | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "tabSearch", commandName: "Search Tabs", keyEquivalent: "\\", modifierFlags: cmd, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "openFile", commandName: "Open File", keyEquivalent: "o", modifierFlags: cmd, isCustomized: false, category: .tabs),
            ShortcutMapping(id: "closeWindow", commandName: "Close Window", keyEquivalent: "w", modifierFlags: cmd | shift, isCustomized: false, category: .tabs),

            // Navigation
            ShortcutMapping(id: "goBack", commandName: "Go Back", keyEquivalent: "[", modifierFlags: cmd, isCustomized: false, category: .navigation),
            ShortcutMapping(id: "goForward", commandName: "Go Forward", keyEquivalent: "]", modifierFlags: cmd, isCustomized: false, category: .navigation),
            ShortcutMapping(id: "reload", commandName: "Reload", keyEquivalent: "r", modifierFlags: cmd, isCustomized: false, category: .navigation),
            ShortcutMapping(id: "forceReload", commandName: "Force Reload", keyEquivalent: "r", modifierFlags: cmd | shift, isCustomized: false, category: .navigation),
            ShortcutMapping(id: "focusAddressBar", commandName: "Focus Address Bar", keyEquivalent: "l", modifierFlags: cmd, isCustomized: false, category: .navigation),

            // View
            ShortcutMapping(id: "zoomIn", commandName: "Zoom In", keyEquivalent: "=", modifierFlags: cmd, isCustomized: false, category: .view),
            ShortcutMapping(id: "zoomOut", commandName: "Zoom Out", keyEquivalent: "-", modifierFlags: cmd, isCustomized: false, category: .view),
            ShortcutMapping(id: "resetZoom", commandName: "Reset Zoom", keyEquivalent: "0", modifierFlags: cmd, isCustomized: false, category: .view),
            ShortcutMapping(id: "toggleSidebar", commandName: "Toggle Sidebar", keyEquivalent: "b", modifierFlags: ctrl | cmd, isCustomized: false, category: .view),
            // ⇧⌘B 是浏览器通用的书签栏开关（0.2.13 进菜单）；侧栏让位到 ⌃⌘B。
            ShortcutMapping(id: "toggleBookmarksBar", commandName: "Toggle Bookmarks Bar", keyEquivalent: "b", modifierFlags: cmd | shift, isCustomized: false, category: .view),
            // ⇧⌘\ 是 Safari 标签概览的肌肉记忆键——给概览，分屏让位 ⌥⌘\。
            ShortcutMapping(id: "tabOverview", commandName: "Tab Overview", keyEquivalent: "\\", modifierFlags: cmd | shift, isCustomized: false, category: .view),
            ShortcutMapping(id: "toggleSplitView", commandName: "Split View", keyEquivalent: "\\", modifierFlags: opt | cmd, isCustomized: false, category: .view),
            // 这里曾有一条 toggleFullScreen（⌃⌘F）：全屏菜单项有意用系统自带的那一条
            //（见 AppCommands 的 .sidebar 组注释），没有任何菜单项消费这条映射——
            // 设置页里摆着一个"改了不生效"的假开关。v0.8.91 删除；
            // tests/check-capture-actions.py 守着"登记的 id 必须有菜单在用"。
            ShortcutMapping(id: "responsiveMode", commandName: "Responsive Design Mode", keyEquivalent: "m", modifierFlags: cmd | shift, isCustomized: false, category: .view),
            ShortcutMapping(id: "toggleDevTools", commandName: "Developer Tools", keyEquivalent: "i", modifierFlags: opt | cmd, isCustomized: false, category: .view),
            ShortcutMapping(id: "stopLoading", commandName: "Stop Loading", keyEquivalent: ".", modifierFlags: cmd, isCustomized: false, category: .view),
            ShortcutMapping(id: "viewSource", commandName: "View Source", keyEquivalent: "u", modifierFlags: opt | cmd, isCustomized: false, category: .view),

            // Tools
            ShortcutMapping(id: "findInPage", commandName: "Find in Page", keyEquivalent: "f", modifierFlags: cmd, isCustomized: false, category: .tools),
            ShortcutMapping(id: "findNext", commandName: "Find Next", keyEquivalent: "g", modifierFlags: cmd, isCustomized: false, category: .tools),
            ShortcutMapping(id: "findPrevious", commandName: "Find Previous", keyEquivalent: "g", modifierFlags: cmd | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "inspectElement", commandName: "Inspect Element", keyEquivalent: "i", modifierFlags: cmd | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "screenshot", commandName: "Screenshot Region", keyEquivalent: "5", modifierFlags: ctrl | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "screenshotWindow", commandName: "Capture Window", keyEquivalent: "6", modifierFlags: ctrl | cmd | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "pinClipboardImage", commandName: "Pin Clipboard Image", keyEquivalent: "v", modifierFlags: ctrl | opt | cmd, isCustomized: false, category: .tools),
            ShortcutMapping(id: "recordGIF", commandName: "Record GIF", keyEquivalent: "7", modifierFlags: ctrl | cmd | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "fullPageScreenshot", commandName: "Full-Page Screenshot (PNG)", keyEquivalent: "5", modifierFlags: ctrl | cmd | shift, isCustomized: false, category: .tools),
            ShortcutMapping(id: "print", commandName: "Print", keyEquivalent: "p", modifierFlags: cmd, isCustomized: false, category: .tools),
            ShortcutMapping(id: "savePage", commandName: "Save Page", keyEquivalent: "s", modifierFlags: cmd, isCustomized: false, category: .tools),

            // Panels
            ShortcutMapping(id: "showHistory", commandName: "Show History", keyEquivalent: "y", modifierFlags: cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "showDownloads", commandName: "Show Downloads", keyEquivalent: "j", modifierFlags: cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "showBookmarks", commandName: "Show Bookmarks", keyEquivalent: "b", modifierFlags: cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "showReadingList", commandName: "Show Reading List", keyEquivalent: "r", modifierFlags: ctrl | cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "askAgentAboutPage", commandName: "Ask Agent About This Page", keyEquivalent: "a", modifierFlags: cmd | shift, isCustomized: false, category: .panels),
            ShortcutMapping(id: "toggleAgentPanel", commandName: "Toggle AI Panel", keyEquivalent: "'", modifierFlags: cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "bookmarkPage", commandName: "Add Bookmark", keyEquivalent: "d", modifierFlags: cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "settings", commandName: "Settings", keyEquivalent: ",", modifierFlags: cmd, isCustomized: false, category: .panels),
            ShortcutMapping(id: "commandPalette", commandName: "Command Palette", keyEquivalent: "k", modifierFlags: cmd, isCustomized: false, category: .panels),
        ]
    }()

    var modifierDescription: String {
        var parts: [String] = []
        let flags = NSEvent.ModifierFlags(rawValue: modifierFlags)
        if flags.contains(.command) { parts.append("⌘") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.control) { parts.append("⌃") }
        return parts.joined()
    }

    var displayText: String {
        "\(modifierDescription)\(keyEquivalent.uppercased())"
    }
}
