import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Routes `BrowserCommand` values (broadcast on the `CommandBus` by the
/// menu commands in `DesireApp` and by AI tools) to the right store action
/// or UI flag.
///
/// Extracted from `ContentView`'s command handler —
/// see `docs/ARCHITECTURE.md` (L1-1). This is a value type so it captures
/// its dependencies by construction; `ContentView` rebuilds it each render
/// from current state, which is cheap.
///
/// Design notes:
/// - **`show*` flags stay on `ContentView`** as `@State`; they're passed in
///   as `Binding` so this type can flip them without owning them. A future
///   `UIState` object (roadmap Group G) will replace the binding bag.
/// - **Leaf actions** (`toggleBookmark`, `newWindow`, `navigateToURL`, …)
///   are injected as closures via `Actions` rather than moved here, because
///   they are deeply coupled to `ContentView`'s other state and stores.
///   `newWindow` in particular needs the shared `AppState`, which the
///   dispatcher deliberately doesn't retain. This keeps the extraction
///   mechanical and reversible.
@MainActor
struct CommandDispatcher {
    let tabManager: TabManager
    let settings: Settings
    let contentBlocker: ContentBlockerStore
    let videoAdBlocker: VideoAdBlocker
    let bookmarkStore: BookmarkStore
    let siteSettingsStore: SiteSettingsStore
    let historyStore: HistoryStore
    let openSettings: () -> Void
    let toggleWhiteboard: () -> Void
    let toggleAgentBall: () -> Void
    var bindings: Bindings
    var actions: Actions

    struct Bindings {
        var showHistory: Binding<Bool>
        var showWorkflows: Binding<Bool>
        var showActivity: Binding<Bool>
        var showBookmarks: Binding<Bool>
        var showPlugins: Binding<Bool>
        var showElementBlock: Binding<Bool>
        var showPasswordManager: Binding<Bool>
        var showAdBlockStats: Binding<Bool>
        var showTabSwitcher: Binding<Bool>
        var showSidebar: Binding<Bool>
        var isFindBarVisible: Binding<Bool>
        var showWorkspaces: Binding<Bool>
        var showSearchEverywhere: Binding<Bool>
        var showClipboardHistory: Binding<Bool>
        var showReadingList: Binding<Bool>
        var showCommandPalette: Binding<Bool>
        var showAgentPanel: Binding<Bool>
        var showTabOverview: Binding<Bool>
        var showTabLifecycle: Binding<Bool>
    }

    struct Actions {
        var newGuestWindow: () -> Void
        var newWindow: () -> Void
        var toggleBookmark: () -> Void
        var toggleFullScreen: () -> Void
        var showFindBar: () -> Void
        var hideFindBar: () -> Void
        var printPage: () -> Void
        var savePage: () -> Void
        var startScreenshot: () -> Void
        var startScreenshotWindow: () -> Void
        var pinClipboardImage: () -> Void
        var recordGIF: (Int) -> Void
        var makeExplainerVideo: () -> Void
        var toggleDevTools: () -> Void
        var captureFullPage: () -> Void
        var captureFullPagePNG: () -> Void
        var focusUrlBar: () -> Void
        var openFile: () -> Void
        var closeWindow: () -> Void
        /// 整窗重开（v0.8.52）：从 ClosedWindowStore 取最近关闭的窗口，开新窗。
        var reopenClosedWindow: () -> Void
        var findNext: () -> Void
        var findPrevious: () -> Void
        var addToReadingList: () -> Void
        var askAgentAboutPage: () -> Void
        /// Resign address-bar focus. Backed by a `@FocusState`, which exposes
        /// a `FocusState<Bool>.Binding` that isn't convertible to
        /// `Binding<Bool>`, so it rides along as a closure.
        var clearUrlFocus: () -> Void
    }

    func handle(_ command: BrowserCommand) {
        switch command {
        case .newWindow:
            actions.newWindow()

        case .newGuestWindow:
            actions.newGuestWindow()

        case .newTab:
            tabManager.addTab(
                javaScriptEnabled: settings.isJavaScriptEnabled,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                autoPlayPolicy: settings.autoPlayPolicy,
                newTabPosition: settings.newTabPosition
            )
            bindings.showTabSwitcher.wrappedValue = false

        case .newIncognitoTab:
            tabManager.addTab(
                incognito: true,
                javaScriptEnabled: settings.isJavaScriptEnabled,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                autoPlayPolicy: settings.autoPlayPolicy,
                newTabPosition: settings.newTabPosition
            )
            bindings.showTabSwitcher.wrappedValue = false

        case .closeTab:
            let count = tabManager.tabs.count
            if settings.confirmCloseMultipleTabs && count > 1 {
                let alert = NSAlert()
                alert.messageText = String(localized: "Close Tab")
                alert.informativeText = String(localized: "Are you sure you want to close this tab?")
                alert.addButton(withTitle: String(localized: "Close"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    tabManager.closeTab(at: tabManager.selectedIndex)
                }
            } else {
                tabManager.closeTab(at: tabManager.selectedIndex)
            }

        case .reopenClosedTab:
            let restored = tabManager.reopenLastClosedTab(
                javaScriptEnabled: settings.isJavaScriptEnabled,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                autoPlayPolicy: settings.autoPlayPolicy
            )
            // Chrome 语义（v0.8.52）：本窗没有可恢复的标签时，⌘⇧T 回退到
            // 最近关闭的**窗口**。
            if !restored { actions.reopenClosedWindow() }

        case .reopenClosedWindow:
            actions.reopenClosedWindow()

        case .selectTab(let index):
            actions.clearUrlFocus()
            tabManager.selectTab(at: index)

        case .showHistory:
            bindings.showHistory.wrappedValue = true

        case .showWorkflows:
            bindings.showWorkflows.wrappedValue = true

        case .showActivity:
            bindings.showActivity.wrappedValue = true

        case .previousTab:
            guard tabManager.selectedIndex > 0 else { return }
            actions.clearUrlFocus()
            tabManager.selectTab(at: tabManager.selectedIndex - 1)

        case .nextTab:
            guard tabManager.selectedIndex < tabManager.tabs.count - 1 else { return }
            actions.clearUrlFocus()
            tabManager.selectTab(at: tabManager.selectedIndex + 1)

        case .bookmarkPage:
            actions.toggleBookmark()

        case .toggleFullScreen:
            actions.toggleFullScreen()

        case .toggleFind:
            if bindings.isFindBarVisible.wrappedValue {
                actions.hideFindBar()
            } else {
                actions.showFindBar()
            }

        case .checkSpelling:
            NotificationCenter.default.post(name: .desireCheckSpelling, object: nil)

        case .tabSearch:
            bindings.showTabSwitcher.wrappedValue.toggle()
            if bindings.showTabSwitcher.wrappedValue {
                actions.clearUrlFocus()
            }

        case .toggleSidebar:
            bindings.showSidebar.wrappedValue.toggle()

        case .muteAllTabs:
            for tab in tabManager.tabs { tab.audioMuted = true }

        case .unmuteAllTabs:
            for tab in tabManager.tabs { tab.audioMuted = false }

        case .goToPlayingTab:
            if let index = tabManager.tabs.firstIndex(where: { $0.browser.isPlayingAudio }) {
                actions.clearUrlFocus()
                tabManager.selectTab(at: index)
            }

        case .pauseAllTabs:
            for tab in tabManager.tabs where tab.browser.isPlayingAudio { tab.pausePlayingMedia() }

        case .toggleResponsiveMode:
            if let tab = tabManager.selectedTab {
                tab.responsiveConfig.isEnabled.toggle()
            }

        case .showBookmarks:
            bindings.showBookmarks.wrappedValue = true

        case .showPlugins:
            bindings.showPlugins.wrappedValue = true

        case .showElementBlock:
            bindings.showElementBlock.wrappedValue = true
        case .showAdBlockStats:
            bindings.showAdBlockStats.wrappedValue = true
        case .showPasswordManager:
            bindings.showPasswordManager.wrappedValue = true

        case .showSettings:
            openSettings()

        case .showSettingsSection(let raw):
            if let section = SettingsView.Section(rawValue: raw) {
                SettingsView.SettingsSectionNavigator.shared.selected = section
            }
            openSettings()

        case .toggleWhiteboard:
            toggleWhiteboard()

        case .toggleAgentBall:
            Log.agent.info("AgentBall command dispatched (dispatcher closure)")
            toggleAgentBall()

        case .addSelectionToWhiteboard:
            Task { [tabManager] in
                guard let webView = tabManager.selectedTab?.browser.webView else { return }
                let selection = (try? await webView.evaluateJavaScript("(window.getSelection() || '').toString()")) as? String
                guard let selection, !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                let source = "— 来自 \(tabManager.selectedTab?.browser.webView.url?.host ?? "网页")"
                WhiteboardStore.shared.append(
                    [WhiteboardBlock(type: WhiteboardBlock.Kind.note,
                                     title: String(localized: "网页选区"),
                                     content: String((selection + "\n\n" + source).prefix(2200)))],
                    title: nil,
                    conversationID: AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString)
                WhiteboardPanel.shared.show()
            }

        case .reload:
            if let tab = tabManager.selectedTab { tab.browser.webView.reload() }

        case .forceReload:
            if let tab = tabManager.selectedTab { tab.browser.webView.reloadFromOrigin() }

        case .showDownloads:
            DownloadsPresentation.shared.isPresented = true

        case .showWorkspaces:
            bindings.showWorkspaces.wrappedValue = true

        case .handoffTabs:
            _ = WorkspaceStore.shared.saveHandoff(tabManager: tabManager)
            bindings.showWorkspaces.wrappedValue = true

        case .sendPageToPhone:
            guard let tab = tabManager.selectedTab,
                  let url = tab.browser.webView.url?.absoluteString ?? Optional(tab.urlString),
                  !url.isEmpty else { return }
            let title = tab.browser.webView.title ?? url
            let sent = AppState.live?.remoteControlStore.sendToPhone(
                title: title, url: url, text: nil, kind: "page") ?? false
            if !sent {
                AgentBallPanel.shared.flashToast(
                    String(localized: "Remote app is not connected"))
            }

        case .searchEverywhere:
            bindings.showSearchEverywhere.wrappedValue = true

        case .showClipboardHistory:
            bindings.showClipboardHistory.wrappedValue = true

        case .inspectElement:
            if let tab = tabManager.selectedTab, !tab.isOnNewTabPage {
                tab.browser.webView.requestInspector()
            }

        case .printPage:
            actions.printPage()
        case .savePage:
            actions.savePage()

        case .zoomIn:
            guard let tab = tabManager.selectedTab else { return }
            tab.applyPageZoom(tab.browser.pageZoom + 0.1, rememberIn: siteSettingsStore)

        case .zoomOut:
            guard let tab = tabManager.selectedTab else { return }
            tab.applyPageZoom(tab.browser.pageZoom - 0.1, rememberIn: siteSettingsStore)

        case .actualSize:
            guard let tab = tabManager.selectedTab else { return }
            tab.applyPageZoom(1.0, rememberIn: siteSettingsStore)

        case .clearHistory:
            historyStore.clearAll()

        case .toggleReader:
            guard let tab = tabManager.selectedTab else { return }
            if tab.browser.isReadingMode {
                tab.browser.isReadingMode = false
                tab.browser.isReaderLoading = false
            } else {
                // Extract FIRST, swap the view in on completion. Setting
                // isReadingMode before evaluating removed the WKWebView from
                // the hierarchy — WebKit then suspends the page, the
                // extraction JS never runs and the spinner stuck forever.
                tab.browser.isReaderLoading = true
                tab.browser.webView.evaluateJavaScript("window._desireReader()") { [weak tab] _, _ in
                    Task { @MainActor [weak tab] in
                        guard let tab else { return }
                        tab.browser.isReadingMode = true
                    }
                }
            }

        case .exportBookmarks:
            bookmarkStore.exportToHTML()

        case .exportBackup:
            do {
                let result = try BackupService.export(toDirectory: BackupService.defaultDirectory)
                NSWorkspace.shared.activateFileViewerSelecting([result.url])
            } catch {
                Log.app.error("backup export failed: \(error.localizedDescription, privacy: .public)")
            }

        case .exportDiagnostics:
            if let url = MetricsManager.shared.exportDiagnosticsArchive() {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                Log.app.error("diagnostics export failed")
            }

        case .importBookmarksFrom(let source):
            if let bookmarks = BookmarkImportService.importBookmarks(from: source), !bookmarks.isEmpty {
                bookmarkStore.saveImported(bookmarks)
            }

        case .screenshot:
            actions.startScreenshot()
        case .screenshotWindow:
            actions.startScreenshotWindow()
        case .pinClipboardImage:
            actions.pinClipboardImage()
        case .recordGIF(let fps):
            actions.recordGIF(fps)
        case .makeExplainerVideo:
            actions.makeExplainerVideo()
        case .restoreArchivedSession:
            restoreArchivedSession()

        // MARK: 菜单补全（0.2.13）

        case .toggleBookmarksBar:
            settings.showBookmarksBar.toggle()

        case .toggleCommandPalette:
            withAnimation(.transitionNormal) {
                bindings.showCommandPalette.wrappedValue.toggle()
            }

        case .toggleAgentPanel:
            bindings.showAgentPanel.wrappedValue.toggle()
            // 显隐登记：通知深链据此判断"面板已开则只激活、不重复 toggle"。
            AgentPanelVisibilityStore.shared.record(
                key: TabSessionCoordinator.shared.activeTabManager?.sessionKey,
                shown: bindings.showAgentPanel.wrappedValue)

        case .toggleDevTools:
            actions.toggleDevTools()

        case .toggleSplitView:
            // 已分屏 → 解除；未分屏 → 取相邻标签（优先右侧）为分屏对象。
            if tabManager.splitPartnerID != nil {
                tabManager.setSplitPartner(at: nil)
            } else {
                let next = tabManager.selectedIndex + 1
                let other = tabManager.tabs.indices.contains(next)
                    ? next
                    : tabManager.selectedIndex - 1
                tabManager.setSplitPartner(at: tabManager.tabs.indices.contains(other) ? other : nil)
            }

        case .showReadingList:
            bindings.showReadingList.wrappedValue = true

        case .fullPageScreenshot:
            actions.captureFullPage()

        case .fullPageScreenshotPNG:
            actions.captureFullPagePNG()

        case .openLocation:
            actions.focusUrlBar()

        case .openFile:
            actions.openFile()

        case .closeWindow:
            actions.closeWindow()

        case .findNext:
            actions.findNext()

        case .findPrevious:
            actions.findPrevious()

        case .addToReadingList:
            actions.addToReadingList()

        case .askAgentAboutPage:
            actions.askAgentAboutPage()

        case .toggleTabOverview:
            bindings.showTabOverview.wrappedValue.toggle()

        case .showTabLifecycle:
            bindings.showTabLifecycle.wrappedValue = true

        case .goBack:
            if let tab = tabManager.selectedTab {
                if tab.isOnToolsPage || tab.browser.internalPage != nil { InternalPages.close(in: tab) }
                else { tab.browser.webView.goBack() }
            }

        case .goForward:
            if let tab = tabManager.selectedTab {
                if tab.isOnToolsPage || tab.browser.internalPage != nil { InternalPages.close(in: tab) }
                else { tab.browser.webView.goForward() }
            }

        case .stopLoading:
            if let tab = tabManager.selectedTab { tab.stopUserLoad() }

        case .viewSource:
            viewSource()

        case .openToolbox:
            if let tab = tabManager.selectedTab {
                InternalPages.open(InternalDestination.tools(), in: tab)
            }

        case .openURL(let url):
            if let destination = InternalPages.parse(url) {
                if let tab = tabManager.selectedTab {
                    InternalPages.open(destination, in: tab)
                }
                break
            }
            if let tab = tabManager.selectedTab, !tab.isOnNewTabPage {
                tab.isOnToolsPage = false
                tab.browser.internalPage = nil
                tab.browser.webView.load(URLRequest(url: URL(string: url)!))
                tab.urlString = url
            } else {
                // 没有可导航的选中标签（新标签页）→ 后台开新标签加载。
                tabManager.addTab(
                    url: url,
                    javaScriptEnabled: settings.isJavaScriptEnabled,
                    contentBlocker: contentBlocker,
                    videoAdBlocker: videoAdBlocker,
                    autoPlayPolicy: settings.autoPlayPolicy,
                    newTabPosition: settings.newTabPosition
                )
            }

        case .newContainerTab(let containerID):
            tabManager.addTab(
                javaScriptEnabled: settings.isJavaScriptEnabled,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                autoPlayPolicy: settings.autoPlayPolicy,
                newTabPosition: settings.newTabPosition,
                containerID: containerID
            )
            bindings.showTabSwitcher.wrappedValue = false
        }
    }

    /// View ▸ View Source (⌥⌘U)：WebKit 不支持 view-source:// scheme
    /// （实测照常渲染页面）。退而求其次：抓取当前 DOM 的 outerHTML，
    /// 在新标签用 <pre> 渲染纯文本源码。
    private func viewSource() {
        guard let tab = tabManager.selectedTab,
              tab.browser.webView.url != nil, !tab.isOnNewTabPage else { return }
        tab.browser.webView.evaluateJavaScript("document.documentElement.outerHTML") { value, _ in
            guard let html = value as? String else { return }
            Task { @MainActor in
                // 转义后塞进 <pre>——等宽折行，跟随系统深浅色。
                let escaped = html
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                let doc = """
                <!doctype html><html><head><meta charset="utf-8"><style>
                body { margin: 0; padding: 16px; }
                pre { font: 11px ui-monospace, Menlo, monospace;
                      white-space: pre-wrap; word-break: break-all; }
                </style></head><body><pre>\(escaped)</pre></body></html>
                """
                let host = tab.browser.webView.url?.host ?? "source"
                self.tabManager.addTab(
                    javaScriptEnabled: self.settings.isJavaScriptEnabled,
                    contentBlocker: self.contentBlocker,
                    videoAdBlocker: self.videoAdBlocker,
                    autoPlayPolicy: self.settings.autoPlayPolicy,
                    newTabPosition: .end
                )
                // addTab 选中了新标签——源码渲染进它。
                if let sourceTab = self.tabManager.selectedTab {
                    sourceTab.browser.webView.loadHTMLString(doc, baseURL: nil)
                    sourceTab.urlString = "view-source of \(host)"
                }
            }
        }
    }

    /// Tools ▸ Restore Archived Session… — picks a session file from
    /// `session-archives/` and replaces the ACTIVE window's tabs with it
    /// (double confirmation: file picker + alert).
    private func restoreArchivedSession() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Restore Archived Session")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = DiskStore.directory.appendingPathComponent("session-archives", isDirectory: true)
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let session = try? JSONDecoder().decode(SavedSession.self, from: Data(contentsOf: url)) else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Couldn't read this session file")
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Restore this session?")
        alert.informativeText = String(localized: "The current window's tabs will be replaced by the archived session.")
        alert.addButton(withTitle: String(localized: "Restore"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        tabManager.apply(
            session: session,
            javaScriptEnabled: settings.isJavaScriptEnabled,
            contentBlocker: contentBlocker,
            videoAdBlocker: videoAdBlocker
        )
    }
}
