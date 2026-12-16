import AppKit
import SwiftUI

/// The app's menu commands. Observes the shared `KeyboardShortcutStore`, so
/// every mapping-backed menu item's `.keyboardShortcut` is rebuilt the moment
/// a binding is re-recorded in Settings — that is what makes the shortcuts
/// settings page REAL: no hardcoded key here survives a customization.
///
/// Items WITHOUT a mapping stay hardcoded (⌘1-9 tab switching, Esc, Reader,
/// Clear History, Plugins/Extensions, import/export — fixed conventions).
/// （savePage 已接线：菜单项 + 快捷键绑定见下方 File 菜单。）
///
/// Re-recorded bindings are persisted by the store and land here on the next
/// launch. Live re-binding was investigated and is NOT achievable: on
/// macOS 26 the Commands body DOES re-evaluate on store changes (verified via
/// logging), but SwiftUI never pushes the new key equivalents into the
/// installed NSMenu items — neither value diffs nor `.id()` structural
/// rebuilds update them. The Settings page says so in its subtitle.
struct AppCommands: Commands {
    @ObservedObject var shortcuts: KeyboardShortcutStore
    /// Observed so toggle-style menu titles ("Show/Hide Bookmarks Bar")
    /// track state. (Commands body re-evaluates on observed store changes —
    /// see the live-rebinding note above.)
    @ObservedObject var settings: Settings
    /// 书签栏/全部书签进菜单（Bookmarks 菜单动态区）。
    @ObservedObject var bookmarks: BookmarkStore
    /// File ▸ New Container Tab 子菜单。
    @ObservedObject var containers: ContainerStore
    /// Agent ▸ AI 动作复查开关（标题随状态切换）。
    @ObservedObject var aiPreference: AgentPreferenceStore
    /// 使用模式菜单的单选对勾（v0.8.23）。
    @ObservedObject var usageMode: AppModeStore
    /// Tools ▸ 免打扰时段开关（标题随状态切换）。
    @ObservedObject var notifications: ProactiveNotificationStore

    var body: some Commands {
        // Replace the default .appSettings command. MUST be a Button through
        // the command bus — SettingsLink only opens SwiftUI's built-in
        // Settings scene, which this app does not have (the settings window
        // is a custom `WindowGroup(id: "settings")` opened via openSettings).
        // The SettingsLink variant left ⌘, dead.
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { postCommand(.showSettings) }
                .keyboardShortcut(binding("settings", ",", .command))
        }
        // 退出也走 AppDelegate.requestTerminate()：标准的 Quit 菜单项直接调 terminate:，
        // 有 sheet 挂着时会被 AppKit 拦下（见 requestTerminate 的注释）。
        CommandGroup(replacing: .appTermination) {
            Button("Quit Desire") { AppDelegate.requestTerminate() }
                .keyboardShortcut("q", modifiers: .command)
        }

        // MARK: - File

        CommandGroup(replacing: .newItem) {
            Button("New Window") { postCommand(.newWindow) }
                .keyboardShortcut(binding("newWindow", "n", .command))
            Button("New Guest Window") { postCommand(.newGuestWindow) }
            Button("New Tab") { postCommand(.newTab) }
                .keyboardShortcut(binding("newTab", "t", .command))
            Button("New Incognito Tab") { postCommand(.newIncognitoTab) }
                .keyboardShortcut(binding("newIncognitoTab", "n", [.command, .shift]))
            if !containers.containers.isEmpty {
                Menu("New Container Tab") {
                    ForEach(containers.containers) { container in
                        Button(container.name) { postCommand(.newContainerTab(container.id)) }
                    }
                }
            }
            Divider()
            Button("Open Location…") { postCommand(.openLocation) }
                .keyboardShortcut(binding("focusAddressBar", "l", .command))
            Button("Open File…") { postCommand(.openFile) }
                .keyboardShortcut(binding("openFile", "o", .command))
            Divider()
            Button("Close Window") { postCommand(.closeWindow) }
                .keyboardShortcut(binding("closeWindow", "w", [.command, .shift]))
            Button("Close Tab") { postCommand(.closeTab) }
                .keyboardShortcut(binding("closeTab", "w", .command))
            Button("Reopen Closed Tab") { postCommand(.reopenClosedTab) }
                .keyboardShortcut(binding("reopenClosedTab", "t", [.command, .shift]))
            Button("Reopen Closed Window") { postCommand(.reopenClosedWindow) }
            Divider()
            Button("Save Page…") { postCommand(.savePage) }
                .keyboardShortcut(binding("savePage", "s", .command))
            Button("Hand Off Tabs") { postCommand(.handoffTabs) }
            Button("Send Page to Phone") { postCommand(.sendPageToPhone) }
        }

        // MARK: - Edit (Find submenu after pasteboard)

        CommandGroup(after: .pasteboard) {
            Divider()
            Menu("Find") {
                Button("Find in Page…") { postCommand(.toggleFind) }
                    .keyboardShortcut(binding("findInPage", "f", .command))
                Divider()
                Button("Find Next") { postCommand(.findNext) }
                    .keyboardShortcut(binding("findNext", "g", .command))
                Button("Find Previous") { postCommand(.findPrevious) }
                    .keyboardShortcut(binding("findPrevious", "g", [.command, .shift]))
            }
            Button("Check Spelling…") { postCommand(.checkSpelling) }
                .keyboardShortcut(";", modifiers: .command)
        }

        // MARK: - View

        // Safari 式分组：缩放 → 窗口布局（概览/分屏/全屏）→ 页面刷新 →
        // 页面工具（阅读器/源码）→ 命令面板 → 开发者。阅读列表归
        // Bookmarks、下载归 Tools、Agent 面板归 Agent 菜单——避免同一
        // 命令出现在两个菜单（d9355d7 同类教训）。
        //
        // 用替换 `.sidebar` 组而非 `CommandMenu("View")`：后者会与
        // SwiftUI 自动生成的默认 View 菜单并存，菜单栏出现两个"显示"。
        // 替换后系统默认的 Enter Full Screen（⌃⌘F）保留，标题随全屏
        // 状态自动切换（Enter/Exit），无需自维护。
        CommandGroup(replacing: .sidebar) {
            Button("Actual Size") { postCommand(.actualSize) }
                .keyboardShortcut(binding("resetZoom", "0", .command))
            Button("Zoom In") { postCommand(.zoomIn) }
                .keyboardShortcut(binding("zoomIn", "=", .command))
            Button("Zoom Out") { postCommand(.zoomOut) }
                .keyboardShortcut(binding("zoomOut", "-", .command))
            Divider()
            Button("Tab Overview") { postCommand(.toggleTabOverview) }
                .keyboardShortcut(binding("tabOverview", "\\", [.command, .shift]))
            Button("Tab Lifecycle…") { postCommand(.showTabLifecycle) }
            Button("Split View") { postCommand(.toggleSplitView) }
                .keyboardShortcut(binding("toggleSplitView", "\\", [.option, .command]))
            Divider()
            Button("Reload Page") { postCommand(.reload) }
                .keyboardShortcut(binding("reload", "r", .command))
            Button("Force Reload Page") { postCommand(.forceReload) }
                .keyboardShortcut(binding("forceReload", "r", [.command, .shift]))
            Button("Stop Loading") { postCommand(.stopLoading) }
                .keyboardShortcut(binding("stopLoading", ".", .command))
            Divider()
            Button("Reader View") { postCommand(.toggleReader) }
            Button("View Source") { postCommand(.viewSource) }
                .keyboardShortcut(binding("viewSource", "u", [.option, .command]))
            Button("Command Palette…") { postCommand(.toggleCommandPalette) }
                .keyboardShortcut(binding("commandPalette", "k", .command))
            Divider()
            Button("Safari Web Inspector") { postCommand(.inspectElement) }
                .keyboardShortcut(binding("inspectElement", "i", [.command, .shift]))
            Button("Developer Tools") { postCommand(.toggleDevTools) }
                .keyboardShortcut(binding("toggleDevTools", "i", [.option, .command]))
            Button("Responsive Design Mode") { postCommand(.toggleResponsiveMode) }
                .keyboardShortcut(binding("responsiveMode", "m", [.command, .shift]))
        }

        // MARK: - Agent

        // MARK: - 使用模式（v0.8.23）

        CommandMenu("Mode") {
            Toggle("Agent Workspace", isOn: Binding(
                get: { usageMode.mode == .agentFocus },
                set: { if $0 { AppModeCoordinator.apply(.agentFocus) } }))
                .keyboardShortcut("1", modifiers: [.command, .control])
            Toggle("Browser", isOn: Binding(
                get: { usageMode.mode == .browser },
                set: { if $0 { AppModeCoordinator.apply(.browser) } }))
                .keyboardShortcut("2", modifiers: [.command, .control])
            Toggle("Hybrid", isOn: Binding(
                get: { usageMode.mode == .hybrid },
                set: { if $0 { AppModeCoordinator.apply(.hybrid) } }))
                .keyboardShortcut("3", modifiers: [.command, .control])
            Divider()
            Button("Open Agent Window") { AppModeCoordinator.ensureAgentWindow() }
            Button("Arrange Side by Side") { AppModeCoordinator.arrangeSideBySide() }
        }

        CommandMenu("Agent") {
            Button("Show Agent Panel") { postCommand(.toggleAgentPanel) }
                .keyboardShortcut(binding("toggleAgentPanel", "'", .command))
            Button("Show Whiteboard") { postCommand(.toggleWhiteboard) }
            Button("Toggle Agent Ball") { postCommand(.toggleAgentBall) }
            Button("Add Selection to Whiteboard") { postCommand(.addSelectionToWhiteboard) }
            Button("Ask Agent About This Page") { postCommand(.askAgentAboutPage) }
                .keyboardShortcut(binding("askAgentAboutPage", "a", [.command, .shift]))
            Divider()
            // AI 动作复查（guard pass）：与设置页同一偏好。纯偏好开关不经
            // CommandBus——它不需要窗口上下文，直接改 store 即可（Commands
            // body 随 observed store 变化重算，标题保持同步）。
            Button(aiPreference.guardReview ? "Disable AI Action Review" : "Enable AI Action Review") {
                aiPreference.guardReview.toggle()
            }
        }

        // MARK: - History

        CommandMenu("History") {
            Button("Back") { postCommand(.goBack) }
                .keyboardShortcut(binding("goBack", "[", .command))
            Button("Forward") { postCommand(.goForward) }
                .keyboardShortcut(binding("goForward", "]", .command))
            Divider()
            Button("Show History") { postCommand(.showHistory) }
                .keyboardShortcut(binding("showHistory", "y", .command))
            Divider()
            Button("Clear History…") { postCommand(.clearHistory) }
        }

        // MARK: - Bookmarks

        CommandMenu("Bookmarks") {
            Button(settings.showBookmarksBar ? "Hide Bookmarks Bar" : "Show Bookmarks Bar") {
                postCommand(.toggleBookmarksBar)
            }
            .keyboardShortcut(binding("toggleBookmarksBar", "b", [.command, .shift]))
            Button("Bookmarks Panel") { postCommand(.showBookmarks) }
                .keyboardShortcut(binding("showBookmarks", "b", .command))
            Button("Add Bookmark") { postCommand(.bookmarkPage) }
                .keyboardShortcut(binding("bookmarkPage", "d", .command))
            Divider()
            Button("Add to Reading List") { postCommand(.addToReadingList) }
            Button("Reading List") { postCommand(.showReadingList) }
                .keyboardShortcut(binding("showReadingList", "r", [.control, .command]))
            Divider()
            Button("Export Bookmarks…") { postCommand(.exportBookmarks) }
            Button("Export Backup Now") { postCommand(.exportBackup) }
            Menu("Import Bookmarks") {
                Button("From Safari…") { postCommand(.importBookmarksFrom(.safari)) }
                Button("From Chrome…") { postCommand(.importBookmarksFrom(.chrome)) }
                Button("From Firefox…") { postCommand(.importBookmarksFrom(.firefox)) }
                Button("From HTML File…") { postCommand(.importBookmarksFrom(.html)) }
            }
            if !bookmarks.bookmarks.isEmpty {
                Divider()
                // 全部书签（树结构：文件夹进子菜单，叶子直达）。
                bookmarkTreeSection(bookmarks.bookmarks)
            }
        }

        // MARK: - Tabs

        CommandMenu("Tabs") {
            Button("Search Everywhere") { postCommand(.searchEverywhere) }
                .keyboardShortcut(binding("searchEverywhere", "f", [.command, .shift]))
            Divider()
            Button("Search Tabs") { postCommand(.tabSearch) }
                .keyboardShortcut(binding("tabSearch", "\\", .command))
            Button("Sidebar") { postCommand(.toggleSidebar) }
                .keyboardShortcut(binding("toggleSidebar", "b", [.control, .command]))
            Divider()
            Button("Previous Tab") { postCommand(.previousTab) }
                .keyboardShortcut(binding("previousTab", "[", [.command, .shift]))
            Button("Next Tab") { postCommand(.nextTab) }
                .keyboardShortcut(binding("nextTab", "]", [.command, .shift]))
            Divider()
            ForEach(1...9, id: \.self) { n in
                Button("Switch to Tab \(n)") { postCommand(.selectTab(n - 1)) }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
            }
        }

        // MARK: - Media

        CommandMenu("Media") {
            Button("Mute All Tabs") { postCommand(.muteAllTabs) }
            Button("Unmute All Tabs") { postCommand(.unmuteAllTabs) }
            Button("Pause All Tabs") { postCommand(.pauseAllTabs) }
            Divider()
            Button("Go to Playing Tab") { postCommand(.goToPlayingTab) }
        }

        // MARK: - Tools

        CommandMenu("Tools") {
            Button("Plugins") { postCommand(.showPlugins) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Agent Capabilities") { postCommand(.openURL("desire://capabilities")) }
            Button("Element Blocker") { postCommand(.showElementBlock) }
            Button("Password Manager") { postCommand(.showPasswordManager) }
            Button("Web Workflows…") { postCommand(.showWorkflows) }
            Button("Activity…") { postCommand(.showActivity) }
            Button("Utility Toolbox") { postCommand(.openToolbox) }
            Button("Clipboard History") { postCommand(.showClipboardHistory) }
                .keyboardShortcut(binding("clipboardHistory", "v", [.command, .shift]))
            Button("Ad Blocking Stats") { postCommand(.showAdBlockStats) }
            Divider()
            // 免打扰时段（主动通知分级）：routine 通知扣下合并成摘要。
            Button(notifications.policy.quietHoursEnabled ? "Disable Quiet Hours" : "Enable Quiet Hours") {
                notifications.policy.quietHoursEnabled.toggle()
            }
            Divider()
            Button("Show Downloads") { postCommand(.showDownloads) }
                .keyboardShortcut(binding("showDownloads", "j", .command))
            Button("Print…") { postCommand(.printPage) }
                .keyboardShortcut(binding("print", "p", .command))
            Button("Screenshot Region…") { postCommand(.screenshot) }
                .keyboardShortcut(binding("screenshot", "5", [.control, .shift]))
            Button("Screenshot Window…") { postCommand(.screenshotWindow) }
                .keyboardShortcut(binding("screenshotWindow", "6", [.control, .command, .shift]))
            Button("Pin Clipboard Image") { postCommand(.pinClipboardImage) }
                .keyboardShortcut(binding("pinClipboardImage", "v", [.control, .option, .command]))
            Menu("Record GIF") {
                Button("Window or Area · 10 fps") { postCommand(.recordGIF(10)) }
                    .keyboardShortcut(binding("recordGIF", "7", [.control, .command, .shift]))
                Button("Window or Area · 15 fps") { postCommand(.recordGIF(15)) }
                Button("Window or Area · 20 fps") { postCommand(.recordGIF(20)) }
            }
            Button("Make Explainer Video…") { postCommand(.makeExplainerVideo) }
            Button("Full-Page Screenshot (PNG)") { postCommand(.fullPageScreenshotPNG) }
                .keyboardShortcut(binding("fullPageScreenshot", "5", [.control, .command, .shift]))
            Button("Full Page PDF…") { postCommand(.fullPageScreenshot) }
            Divider()
            Button("Restore Archived Session…") { postCommand(.restoreArchivedSession) }
        }

        // MARK: - Help

        CommandGroup(replacing: .help) {
            Button("What's New") {
                WhatsNewStore.shared.show()
            }
            Button("Share Desire…") {
                PromotionShareCenter.shared.present()
            }
            Button("Desire on GitHub") {
                NSWorkspace.shared.open(URL(string: "https://github.com/browser-rs/Desire")!)
            }
            Button("Release Notes") {
                NSWorkspace.shared.open(URL(string: "https://github.com/browser-rs/Desire/releases")!)
            }
            Button("Automation Bridge Docs") {
                NSWorkspace.shared.open(URL(string: "https://github.com/browser-rs/Desire/blob/main/docs/BRIDGE.md")!)
            }
        }

        // MARK: - Window

        // 系统的窗口平铺/排列命令（.windowArrangement）保持原样——
        // 此前这里被替换成一个重复的 Settings 项，顺带禁用了 macOS
        // 的窗口平铺菜单。Settings 已在 App 菜单（⌘,）。
    }

    /// Store-driven shortcut for `id`, falling back to the built-in default
    /// when the mapping is missing (unknown ids must not silently unbind a
    /// menu item).
    private func binding(_ id: String, _ fallbackKey: Character, _ fallbackModifiers: EventModifiers) -> KeyboardShortcut {
        shortcuts.keyboardShortcut(for: id)
            ?? KeyboardShortcut(KeyEquivalent(fallbackKey), modifiers: fallbackModifiers)
    }

    private func postCommand(_ command: BrowserCommand) {
        CommandBus.shared.send(command)
    }

    /// Bookmarks 菜单的书签树：文件夹递归成子菜单，叶子直接导航。
    /// 递归视图必须 AnyView 擦除（opaque type 无法自引用）。
    private func bookmarkTreeSection(_ items: [Bookmark]) -> AnyView {
        AnyView(ForEach(items) { bookmark in
            if bookmark.isFolder, !bookmark.children.isEmpty {
                AnyView(Menu(bookmark.title.isEmpty ? "Untitled Folder" : bookmark.title) {
                    bookmarkTreeSection(bookmark.children)
                })
            } else if let url = bookmark.url {
                AnyView(Button(bookmark.title.isEmpty ? url : bookmark.title) {
                    postCommand(.openURL(url))
                })
            } else {
                AnyView(EmptyView())
            }
        })
    }
}
