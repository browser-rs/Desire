import AppKit
import CoreServices
import CoreSpotlight
import os
import SwiftUI

extension Notification.Name {
    /// 退出前让 SwiftUI 宿主主动把本地 sheet 的 isPresented 置 false，
    /// 避免 AppKit 收窗后 SwiftUI 状态又把 sheet 重新挂回来。
    static let desireDismissPanelsForTermination = Notification.Name("me.siwi.Desire.dismissPanelsForTermination")
}
import WebKit

/// Cold-start instrumentation. `launchedAt` is captured at first type touch
/// (the earliest deterministic app-code moment); `markFirstWindowInteractive`
/// closes the os_signpost interval and logs elapsed wall time against the
/// 400 ms budget (warning when over).
enum StartupMetric {
    static let launchedAt = Date()
    /// 首窗可交互耗时（ms）——桥 `/state` 的 startup 字段读它做回归断言
    ///（v0.7.26；此前只有日志，没有程序化指标）。
    private(set) static var firstWindowMs: Int?
    static let budgetMs = 400
    private static var marked = false
    private static let signposter = OSSignposter(subsystem: "me.siwi.Desire", category: "app")
    private static var interval: OSSignpostIntervalState?

    /// Call as the FIRST thing in app init — anchors t0. Swift statics are
    /// lazily initialized, so `launchedAt` without this anchor would only be
    /// created at the first `mark` call, reporting a meaningless 0ms.
    static func anchorLaunch() {
        _ = launchedAt // force initialization NOW — laziness would zero the measurement
        interval = signposter.beginInterval("coldStart")
    }

    static func markFirstWindowInteractive() {
        guard !marked else { return }
        marked = true
        if let interval {
            signposter.endInterval("coldStart", interval)
        }
        let ms = Int(Date().timeIntervalSince(launchedAt) * 1000)
        firstWindowMs = ms
        if ms > budgetMs {
            Log.app.warning("startup: first window interactive in \(ms, privacy: .public)ms — OVER the 400ms budget")
        } else {
            Log.app.info("startup: first window interactive in \(ms, privacy: .public)ms (budget 400ms)")
        }
    }
}

@main
struct DesireApp: App {
    /// 启动分段基准（0.6.4 性能深化）：init/didFinishLaunching/首窗 onAppear
    /// 三个相位各打一条 unified log（category app），与 632ms 基线对账用。
    /// 跨类型同文件可见（AppDelegate/ContentView 都要读）。
    static let launchStart = Date()
    @StateObject private var appState = AppState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // **封闭启动守卫**（v0.8.76）必须是第一行。实测时序：本 init → SwiftUI 构造
        // `@StateObject` 的 AppState（+17ms，模型档案的装配/迁移就在这里）→ … →
        // `applicationWillFinishLaunching`（+296ms）。守卫此前放在那个委托回调里，
        // 偏好早已被写——带 --data-dir 却没隔离偏好的实例反而照样污染了用户设置。
        HermeticLaunchGuard.enforce(keychainIsolated: KeychainService.isIsolated)
        // 封闭实例的第二道：窗口位置自动保存绕过 AppPrefs 直写真实偏好，在任何窗口
        // 出现之前掐断入口（HermeticWindowAutosave）。
        HermeticWindowAutosave.installIfNeeded()
        // 页面标签由 TabManager 管理，禁止 AppKit 再生成一排窗口标签。
        NativeWindowTabbingGuard.install()
        // 退出时自动清除的补清（v0.9.22 ①-2）：正常退出应已清完，这里兜底
        // （上次退出被强杀/超时才会留下标记）。
        Task { await ClearOnQuitStore.shared.performPendingClearIfNeeded() }
        Log.app.info("launch phase: app init +\(Int(Date().timeIntervalSince(DesireApp.launchStart) * 1000), privacy: .public)ms")
        LaunchAudit.mark("app init")
        StartupMetric.anchorLaunch()
        ExceptionTrap.install()
        // 系统通知统一路由（深链：agent 通知点击开面板、更新通知开 release 页）。
        // 必须先装委托再发任何通知。
        NotificationRouter.shared.install()
        // Localhost-only test automation bridge — inert unless the app is
        // launched with --automation (external drivers: curl / CI).
        AutomationServer.shared.startIfRequested()
        // Explicit opt-in local CLI control socket (v0.9.47 B-21); inert unless enabled.
        CLIControlService.shared.startIfEnabled()
        // Desire as an MCP server (external AI clients drive the browser) —
        // gated behind --mcp-server like the bridge's --automation.
        MCPService.shared.startIfRequested()
        // Production observability baseline: file MetricKit crash/hang
        // diagnostics on every launch (crashes arrive the launch AFTER).
        MetricsManager.shared.start()
        // GitHub Releases update check (silent when current; notification
        // click opens the release page).
        UpdateChecker.shared.checkIfNeeded()
        // DPP 适配包每日自动检查（v0.9.10 ③-1）：默认关，开启后只提示不安装。
        DPPAdapterUpdateMonitor.shared.startIfNeeded()
        BookmarkHealthMonitor.shared.startIfNeeded()
        PromotionReminderStore.shared.startIfNeeded()
        // 启动台启动器（v0.8.95 件 2）：重写已存在的启动器（应用搬家 / 构建路径变化）。
        Task { @MainActor in await WebAppStore.shared.refreshLaunchers() }
        // 应用内代理（v0.8.95 件 9）：默认 store 在启动时就套上设置。
        ProxyWebStores.register(.default())
        // 本地代理（批 3a）：设置里开着就起服务；起不来也不影响直连。
        if LocalProxyStore.load().isActive {
            Task { @MainActor in await LocalProxy.shared.reload() }
        }
    }

    var body: some Scene {
        mainWindow
        settingsWindow
        onboardingWindow
        webAppWindow
    }

    /// App Mode 窗口（v0.8.0）：无浏览器 chrome 的独立站点窗口，值 = WebApp id。
    private var webAppWindow: some Scene {
        WindowGroup(id: "webapp", for: UUID.self) { $appID in
            if let appID {
                WebAppWindowView(appID: appID)
            } else {
                EmptyView()
            }
        }
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
    }

    private var mainWindow: some Scene {
        // Value-based WindowGroup: every window carries a persistent session
        // UUID that SwiftUI restores across launches, so each window reloads
        // ITS OWN tabs (per-window session files — see
        // TabSessionCoordinator). Windows opened via `openWindow(id: "main")`
        // (⌘N) arrive with a nil value and mint a fresh UUID in onAppear.
        WindowGroup(id: "main", for: UUID.self) { $sessionID in
            ContentView(appState: appState, sessionID: $sessionID)
                .frame(minWidth: 800, minHeight: 600)
                .environmentObject(appState)
        }
        .windowResizability(.contentMinSize)
        // 0.7.0 发版 CI 实测：新 runner 镜像上 `open` 启动多 Scene 应用时
        // 主窗可能不被创建（只剩引导窗，无标签页 → 桥的浏览器端点全废）。
        // 显式声明主窗**必在启动时呈现**，不依赖镜像的隐式行为。
        .defaultLaunchBehavior(.presented)
        // 无主窗缓解（v0.7.26）：冻结/强杀后首启偶发"只剩引导窗/无主窗"
        // （2026-10-20 实测：桥活着 tabs=0）。应用有**自己的**会话恢复
        //（SessionRestore 采纳 index 最近会话），SwiftUI 的窗口恢复是冗余的
        // ——关掉它，主窗每次都由 `.presented` 重新呈现。
        .restorationBehavior(.disabled)
        .commands { AppCommands(
            shortcuts: appState.system.keyboardShortcutStore,
            settings: appState.settings,
            bookmarks: appState.bookmarkStore,
            containers: ContainerStore.shared,
            aiPreference: appState.aiPreference,
            usageMode: AppModeStore.shared,
            notifications: ProactiveNotificationStore.shared
        ) }
    }

    // MARK: - Settings Window
    // Uses `WindowGroup` with a stable id so we can open it via
    // `@Environment(\.openWindow)` and get a real macOS window with the
    // standard traffic-light buttons in the title bar — same as Xcode's
    // 首启动引导（0.3.8）：只在 desire.onboardingDone 缺席时打开。
    private var onboardingWindow: some Scene {
        WindowGroup(id: "onboarding") {
            OnboardingView(onFinish: {
                NSApp.keyWindow?.close()
            })
            .appAccent(appState.settings.accentColor.color)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
    }

    // Settings window.
    private var settingsWindow: some Scene {
        WindowGroup("Settings", id: "settings") {
            SettingsView(
                settings: appState.settings,
                aiPreference: appState.aiPreference,
                syncStore: appState.syncStore,
                remoteControlStore: appState.remoteControlStore,
                contentBlocker: appState.contentBlocker,
                videoAdBlocker: appState.videoAdBlocker,
                downloadStore: appState.downloadStore,
                formAutofillStore: appState.formAutofillStore,
                permissionStore: appState.permissionStore,
                historyStore: appState.historyStore,
                privacyModeStore: appState.privacyModeStore,
                siteSettingsStore: appState.siteSettingsStore,
                shortcutStore: appState.system.keyboardShortcutStore
            )
            .frame(minWidth: 700, idealWidth: 900, minHeight: 480, idealHeight: 600)
        }
        .defaultSize(width: 900, height: 600)
        .windowResizability(.contentMinSize)
    }

    private func postCommand(_ command: BrowserCommand) {
        CommandBus.shared.send(command)
    }
}

enum BrowserCommand {
    case newWindow, newGuestWindow, newTab, newIncognitoTab, closeTab, previousTab, nextTab
    case reopenClosedTab, selectTab(Int)
    case showHistory, showBookmarks, showSettings, showDownloads, showWorkspaces
    /// v0.7.29：⌘K 直达设置分区（rawValue 来自 SettingsView.Section）。
    case showSettingsSection(String)
    /// v0.7.29：网页工作流面板（录制/回放）。
    case showWorkflows
    /// v0.7.29：活动中心（下载/批量/导出/任务/Agent 聚合）。
    case showActivity
    case searchEverywhere
    /// 剪贴板历史（v0.8.19 ⌘⇧V）。
    case showClipboardHistory
    case showPlugins, showElementBlock, showPasswordManager, showAdBlockStats
    case bookmarkPage, toggleFullScreen, toggleFind, tabSearch, toggleSidebar
    case toggleResponsiveMode, toggleReader
    case reload, forceReload, inspectElement, printPage, savePage
    case zoomIn, zoomOut, actualSize
    case clearHistory, exportBookmarks, importBookmarksFrom(BookmarkImportService.ImportSource)
    /// v0.7.28 可发现性：备份与诊断包的一键导出（菜单/命令面板同源）。
    case exportBackup, exportDiagnostics
    case screenshot
    /// 截取窗口（v0.8.91 件 3）。
    case screenshotWindow
    /// 把剪贴板图片贴到屏幕（v0.8.91 件 2）。
    case pinClipboardImage
    /// 录制 GIF（v0.8.91 件 4）：参数是帧率档。
    case recordGIF(Int)
    /// 把当前页面做成讲解视频（v0.8.91 件 12 入口：交给 Agent）。
    case makeExplainerVideo
    case restoreArchivedSession
    // 菜单补全（0.2.13）：新功能的统一入口。
    case toggleBookmarksBar, toggleCommandPalette, toggleAgentPanel
    case toggleDevTools, toggleSplitView, showReadingList, fullPageScreenshot
    /// 整页截图 PNG 长图（v0.8.91）；`fullPageScreenshot` 保留为整页 PDF。
    case fullPageScreenshotPNG
    case toggleWhiteboard
    case toggleAgentBall
    /// 媒体控制（v0.8.80）：全部静音 / 取消全部静音 / 跳到正在播放的标签。
    case muteAllTabs, unmuteAllTabs, goToPlayingTab
    /// 暂停全部标签里正在播放的媒体（v0.8.91 件 6）——静音只是听不见，暂停才真停。
    case pauseAllTabs
    case addSelectionToWhiteboard
    // 菜单补全二批（0.2.14）：文件/查找/导航/阅读列表/Agent。
    case openLocation, openFile, closeWindow
    /// 整窗重开（v0.8.52）：⌘⇧T 在本窗标签队列空时也回退到这里。
    case reopenClosedWindow
    case findNext, findPrevious, checkSpelling, addToReadingList, askAgentAboutPage
    case goBack, goForward
    case toggleTabOverview
    case showTabLifecycle
    // 菜单补全三批：停止加载/查看源代码/动态菜单导航/容器标签。
    case stopLoading, viewSource
    case openURL(String)
    case openToolbox
    case newContainerTab(UUID)
    /// v0.8.38：把当前窗口标签保存为 Handoff 工作区（跨设备接力）。
    case handoffTabs
    /// v0.8.38：把当前页面发送到手机。
    case sendPageToPhone
}


/// Bridges NSApplication termination so per-window sessions are force-
/// persisted while the windows are still open (willTerminate fires after
/// windows begin closing — too late for a clean re-archive).
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []

    /// 默认浏览器点链接 → 系统发 `openURLs` Apple event。**此前从未实现
    /// 接收端**（2026-10-02 用户实测：设为默认后点链接，app 打开但页面不
    /// 加载——URL 被静默丢弃）。冷启动时序：事件可能早于窗口/会话恢复
    /// 就绪，先入缓冲，didFinishLaunching 后多跳重试 flush。
    private var pendingOpenURLs: [URL] = []

    /// Spotlight 结果（v0.8.22）：标识 = "<来源>|<url>"，解析后按外部链接打开。
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let raw = SpotlightIndexer.url(fromIdentifier: identifier),
              let url = URL(string: raw) else { return false }
        Log.app.info("spotlight result opened: \(raw, privacy: .public)")
        NSApp.activate(ignoringOtherApps: true)
        pendingOpenURLs.append(url)
        flushPendingOpenURLs()
        return true
    }

    // MARK: - Services（v0.8.22）：选中文本 → 摘录 / 打开链接

    @objc func captureSelectionToExcerpt(_ pboard: NSPasteboard, userData: String,
                                         error: UnsafeMutablePointer<ObjCBool>) {
        guard let text = pboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            error.pointee = true
            return
        }
        ExcerptStore.shared.add(kind: .webSelection,
                                title: String(localized: "Captured via Services"),
                                source: "services://selection",
                                content: text)
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Saved to Excerpts"),
            body: String(localized: "The selection was added to your excerpts."),
            tier: .routine)
    }

    @objc func openURLInDesire(_ pboard: NSPasteboard, userData: String,
                               error: UnsafeMutablePointer<ObjCBool>) {
        guard let raw = pboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              url.scheme == "http" || url.scheme == "https" else {
            error.pointee = true
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        pendingOpenURLs.append(url)
        flushPendingOpenURLs()
    }

    /// Dock 图标点击 / `open -a` 激活：**有可见窗口时返回 false**——否则
    /// SwiftUI 对 value-based WindowGroup（for: UUID.self）的 reopen 默认
    /// 行为是再 mint 一扇新主窗（实测每次 `open -a` 涨一扇 900x632）。
    ///
    /// 最小化时 `hasVisibleWindows` 为 false 但 SwiftUI 的默认 reopen 不会把
    /// 既有窗口 deminiaturize（2026-12-22 用户反馈：最小化后点 Dock 无反应）。
    /// 这里显式恢复最小化的用户窗口并返回 false，避免同时多建一扇窗。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let userWindows: [NSWindow] = TabSessionCoordinator.shared.liveManagers().compactMap { manager in
            guard let key = manager.sessionKey,
                  !WindowRoleRegistry.shared.isAgentSession(key) else { return nil }
            return WindowSurfaceRegistry.shared.window(for: key)
        }
        if let minimized = userWindows.first(where: { $0.isMiniaturized }) {
            Log.app.info("reopen: deminiaturizing minimized browser window (flag=\(flag, privacy: .public))")
            minimized.deminiaturize(nil)
            minimized.makeKeyAndOrderFront(nil)
            sender.activate(ignoringOtherApps: true)
            return false
        }
        if !userWindows.isEmpty {
            if !flag, let hidden = userWindows.first(where: { !$0.isVisible }) ?? userWindows.first {
                hidden.makeKeyAndOrderFront(nil)
                sender.activate(ignoringOtherApps: true)
            }
            return false
        }
        if let minimized = sender.windows.first(where: {
            $0.isMiniaturized && $0.canBecomeMain && !($0 is NSPanel)
        }) {
            Log.app.info("reopen: deminiaturizing minimized auxiliary window")
            minimized.deminiaturize(nil)
            minimized.makeKeyAndOrderFront(nil)
            sender.activate(ignoringOtherApps: true)
            return false
        }
        return !flag
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Log.app.info("application(open:) \(urls.count, privacy: .public) url(s): \(urls.map { $0.scheme ?? "?" }.joined(separator: ","), privacy: .public)")
        // .board 文件（白板）：导入为当前活跃会话的白板并打开面板。
        // （双击 .board 文件 → 本应用接管。）
        let boardFiles = urls.filter { $0.pathExtension.lowercased() == "board" }
        for file in boardFiles {
            do {
                let data = try Data(contentsOf: file)
                let spec = try JSONDecoder().decode(WhiteboardSpec.self, from: data)
                let conversationID = AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString
                WhiteboardStore.shared.set(spec, conversationID: conversationID)
                WhiteboardPanel.shared.show()
                Log.app.info("whiteboard imported: \(file.lastPathComponent, privacy: .public) (\(spec.blocks.count) blocks)")
            } catch {
                Log.app.error("whiteboard import failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // 办公文件"用 Desire 打开"（v0.8.26）：之前 file URL 被静默丢弃。
        // 路由与拖入/地址栏同一份映射（BrowsingActions.routeLocalFile）。
        let fileURLs = urls.filter {
            $0.isFileURL && $0.pathExtension.lowercased() != "board"
                && SelectedTabContent.isOpenableFile($0)
        }
        if !fileURLs.isEmpty {
            NSApp.activate(ignoringOtherApps: true)
            Self.openViewableFiles(fileURLs)
        }
        // 内置页面深链（v0.8.27）：desire://tools… 由系统注册后从外部点开。
        // 冷启动时窗口可能未就绪，与网页链接共用 pending 缓冲。
        // 网页应用启动器（v0.8.95 件 2）：desire://webapp/<id> 单独处理——它开的是
        // 应用窗，不是标签页；冷启动时主窗还没建，先记 pending 由 ContentView 消费。
        for url in urls where url.scheme?.lowercased() == "desire" {
            handleDesireURL(url)
        }
        let webURLs = urls.filter { $0.scheme == "http" || $0.scheme == "https" }
        guard !webURLs.isEmpty else { return }
        Log.app.info("open urls from system: \(webURLs.count, privacy: .public)")
        NSApp.activate(ignoringOtherApps: true)
        pendingOpenURLs.append(contentsOf: webURLs)
        flushPendingOpenURLs()
    }


    /// 本地办公文件 → 活动窗口的查看器（空标签就地打开，否则新标签）。
    private static func openViewableFiles(_ files: [URL]) {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return }
        for file in files {
            if let selected = manager.selectedTab, selected.isOnNewTabPage,
               BrowsingActions.routeLocalFile(file, to: selected) {
                RecentLocalFiles.record(url: file)
                continue
            }
            let existing = Set(manager.tabs.map(\.id))
            manager.addTab(makeActive: true)
            guard let created = manager.tabs.first(where: { !existing.contains($0.id) }) else { continue }
            RecentLocalFiles.record(url: file)
            if !BrowsingActions.routeLocalFile(file, to: created) {
                created.urlString = file.absoluteString
                created.browser.webView.load(URLRequest(url: file))
            }
        }
    }

    /// 外部链接 = 活动窗口**新标签**打开（Chrome 语义：不顶掉当前页）。
    /// 活动窗口 manager 未就绪（冷启动早期）→ 留在缓冲等重试。
    private func flushPendingOpenURLs() {
        guard !pendingOpenURLs.isEmpty else { return }
        guard let tm = TabSessionCoordinator.shared.activeTabManager else {
            schedulePendingURLRetry()
            return
        }
        let app = AppState.live
        for url in pendingOpenURLs {
            if let destination = InternalPages.parse(url.absoluteString) {
                let existing = Set(tm.tabs.map(\.id))
                tm.addTab(
                    javaScriptEnabled: app?.settings.isJavaScriptEnabled ?? true,
                    contentBlocker: app?.contentBlocker,
                    videoAdBlocker: app?.videoAdBlocker,
                    autoPlayPolicy: app?.settings.autoPlayPolicy ?? .requireUserAction
                )
                if let created = tm.tabs.first(where: { !existing.contains($0.id) }) {
                    InternalPages.open(destination, in: created)
                }
                continue
            }
            // 普通网页链接：仍走 addTab(url:)（自带 isOnNewTabPage/恢复语义）。
            tm.addTab(
                url: url.absoluteString,
                javaScriptEnabled: app?.settings.isJavaScriptEnabled ?? true,
                contentBlocker: app?.contentBlocker,
                videoAdBlocker: app?.videoAdBlocker,
                autoPlayPolicy: app?.settings.autoPlayPolicy ?? .requireUserAction
            )
        }
        Log.app.info("opened \(self.pendingOpenURLs.count, privacy: .public) external url(s) in tabs")
        pendingOpenURLs.removeAll()
    }

    /// 冷启动重试：窗口/会话恢复完成前 manager 可能不存在——0.2/0.6/1.5s
    /// 三跳兜底，缓冲空则 no-op（幂等）。
    private func schedulePendingURLRetry() {
        for delay in [0.2, 0.6, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.flushPendingOpenURLs()
            }
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // 浏览器标准入口：**kAEGetURL（'GURL'/'GURL'）** 是系统发给默认
        // 浏览器的打开链接事件（其他 app 调 NSWorkspace.open(url) 即此路；
        // Chrome/Firefox 都注册它）。kAEOpenURLs 路径由 application(_:open:)
        // 兜底（open 命令的多 URL 形态）。在 willFinish 阶段注册——早于
        // SwiftUI 装配，事件不漏。
        let manager = NSAppleEventManager.shared()
        manager.setEventHandler(
            self, andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kAEGetURL), andEventID: AEEventID(kAEGetURL))
    }

    @objc func handleGetURLEvent(_ event: NSAppleEventDescriptor?, withReplyEvent reply: NSAppleEventDescriptor?) {
        guard let raw = event?.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: raw) else {
            Log.app.error("GURL event without a usable url")
            return
        }
        // 网页应用启动器（v0.8.95 件 2）：desire://webapp/<id> 走深链，
        // 不按浏览器链接处理（旧版只认 http(s)，自定义 scheme 被整条丢弃）。
        if url.scheme?.lowercased() == "desire" {
            Log.app.info("GURL desire: \(raw, privacy: .public)")
            handleDesireURL(url)
            return
        }
        guard url.scheme == "http" || url.scheme == "https" else {
            Log.app.error("GURL event without a usable http(s) url")
            return
        }
        Log.app.info("GURL open: \(raw, privacy: .public)")
        NSApp.activate(ignoringOtherApps: true)
        pendingOpenURLs.append(url)
        flushPendingOpenURLs()
    }

    /// `desire://` 深链的唯一处理点（GURL 事件与 `open` 事件两条入口共用）：
    /// `desire://webapp/<id>` 开应用窗（冷启动先记 pending）；其余是内置页面。
    private func handleDesireURL(_ url: URL) {
        guard url.scheme?.lowercased() == "desire" else { return }
        if url.host?.lowercased() == "webapp" {
            guard let raw = url.pathComponents.dropFirst().first,
                  let id = UUID(uuidString: raw) else { return }
            WebAppLaunchRequest.pending = id
            NotificationCenter.default.post(name: .openWebApp, object: nil,
                                            userInfo: ["id": id.uuidString])
            Log.app.info("open web app from launcher: \(id.uuidString, privacy: .public)")
            return
        }
        // 事件触发（v0.9.19 ④-1）：desire://task/<name> 触发同名深链任务。
        if let taskName = EventTriggerCore.parseDeeplink(url) {
            let fired = TaskTriggerCenter.shared.handleDeeplink(taskName)
            Log.app.info("desire://task/\(taskName, privacy: .public) fired=\(fired, privacy: .public)")
            if fired { return }
        }
        // CLI 搜索深链（v0.9.47 B-21）：用当前搜索引擎在新标签打开。
        if let query = CLIContractCore.searchQuery(from: url) {
            let settings = Settings()
            let destination = URLResolution.resolve(query, settings: settings)
            let finalURL: URL?
            switch destination {
            case .search(let q, let engine):
                finalURL = URLResolution.searchURL(query: q, target: engine)
            case .url(let resolved):
                finalURL = URL(string: resolved)
            case nil:
                finalURL = nil
            }
            if let finalURL {
                NSApp.activate(ignoringOtherApps: true)
                pendingOpenURLs.append(finalURL)
                flushPendingOpenURLs()
            }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        pendingOpenURLs.append(url)
        flushPendingOpenURLs()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("launch phase: didFinishLaunching +\(Int(Date().timeIntervalSince(DesireApp.launchStart) * 1000), privacy: .public)ms")
        LaunchAudit.mark("didFinishLaunching")
        registerDesireURLScheme()
        installSignalHandlers()
        // 媒体键（v0.8.91 件 6）：Desire 在前台时，播放/暂停转发给最近一个出声标签。
        MediaKeyRouter.install()
        // 菜单栏快速入口（v19）：NSStatusItem 宿主。放这里而不是 Scene——
        // SwiftUI MenuBarExtra 的 isInserted 动态绑定会在本应用触发启动
        // 无限循环（见 MenuBarQuickEntryController 头注释）。
        MenuBarQuickEntryController.shared.install()
        // 事件触发器（v0.9.19 ④-1）：文件夹监控在窗口出现前武装。
        TaskTriggerCenter.shared.start()
        // 常驻模式（v0.9.8 件 ④-1）：登录项/后台驻留/补跑汇总。
        ResidentModeStore.shared.applyStartupPresentation(
            automation: CommandLine.arguments.contains("--automation"))
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            ResidentModeStore.shared.postCatchUpSummaryIfNeeded()
        }
        // 系统服务（v0.8.22 批四）：任意应用选中文本 → 收进摘录 / 打开链接。
        NSApp.servicesProvider = self
        noticeAbnormalPreviousExit()
        ScheduledWakeController.shared.applicationDidLaunch()
        ResidentJobCoordinator.shared.applicationDidLaunch()
        ExtensionCommandCenter.shared.install()
        if CommandLine.arguments.contains("--wake-due") {
            ScheduledWakeController.shared.runDueNow(reason: "launchd")
        }
        // 主线程健康监测 + 全局 ObjC 异常探针（v0.8.49 批 2）。
        RuntimeHealthMonitor.shared.start()
        installGlobalExceptionProbe()
        // 无窗自愈（v0.8.49 批 1）：强杀/崩溃后首启偶发没有主窗——探针 +
        // 尝试把已有窗口带回 + 兜底重启一次。见 LaunchWindowHealer。
        LaunchWindowHealer.start()
        // 冷启动带 URL 启动（默认浏览器点链接拉起 app）：窗口装配晚于
        // didFinishLaunching，走重试 flush。
        schedulePendingURLRetry()
        // CLI 控制 socket 已在 init 读过偏好；窗口就绪后确保开启态已监听（幂等）。
        CLIControlService.shared.startIfEnabled()
    }

    /// 注册 desire:// 并设为默认处理程序（v0.8.34）：更新/拷贝后的 App 若还没被
    /// LaunchServices 登记，从其他应用点 `desire://tools/...` 会弹
    /// “未设定用来打开 URL 的应用程序”——启动时自愈，不依赖用户手动选应用。
    private func registerDesireURLScheme() {
        #if DEBUG
        // 调试副本与 /Applications 下的正式包同 bundle id：Debug 启动不抢注册/默认处理程序，
        // 否则 desire:// 可能被指到 DerivedData 里的调试包。
        Log.app.info("desire:// registration skipped in debug build")
        #else
        let registerStatus = LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        // LSCopyDefaultHandlerForURLScheme 在 10.15 已废弃；用 NSWorkspace 的
        // 等价查询（scheme-only URL 的默认处理程序，无则 nil）。
        let probe = URL(string: "desire://") ?? URL(string: "desire:")!
        let currentApp = NSWorkspace.shared.urlForApplication(toOpen: probe)
        let current = currentApp?.path
        var defaultStatus: OSStatus = 0
        if currentApp == nil {
            defaultStatus = LSSetDefaultHandlerForURLScheme(
                "desire" as CFString, (Bundle.main.bundleIdentifier ?? "me.siwi.Desire") as CFString)
        }
        Log.app.info("desire:// registration: register=\(registerStatus, privacy: .public) current=\(current ?? "nil", privacy: .public) defaultSet=\(defaultStatus, privacy: .public)")
        #endif
    }

    /// SIGTERM/SIGINT → ordinary `terminate()` on the main queue. The
    /// default disposition hard-kills the process mid-teardown, which is
    /// the BUG-K hang (WebKit's threads race the exit). Routed through the
    /// same path as Cmd+Q: applicationShouldTerminate → session flush →
    /// clean exit.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN) // the dispatch source owns delivery
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                Log.app.info("signal \(sig, privacy: .public) → graceful terminate")
                Self.requestTerminate()
            }
            source.resume()
            signalSources.append(source)
        }
    }

    /// 崩溃恢复提示（0.6.2）：启动时读上一次的干净退出标志——为 false 且
    /// 存在即上次异常退出（崩溃/强杀）。标签与会话由既有恢复链路还原，这里
    /// 只补一句知情提示；被打断的回合在对应会话顶部有「继续」入口
    /// （turnActive 检查点）。automation 模式跳过弹窗（E2E 友好），只记日志。
    /// 全局 ObjC 异常探针（v0.8.49 批 2）：此前只有 VideoPro 局部装过。
    /// 穿 async 帧的 NSException（KVC 错键 / NSRange 越界 / JSON NaN）会直接
    /// 终止进程且不写崩溃报告——reason + 栈进统一日志，诊断包能带走。
    private func installGlobalExceptionProbe() {
        NSSetUncaughtExceptionHandler { exception in
            Log.app.fault("uncaught ObjC exception: \(exception.name.rawValue, privacy: .public) — \(exception.reason ?? "-", privacy: .public)\n\(exception.callStackSymbols.prefix(28).joined(separator: "\n"), privacy: .public)")
        }
    }

    private func noticeAbnormalPreviousExit() {
        // v0.9.8 R1：消费上次 cleanExit 标记、累计连续异常，并在有备份时
        // 给出「恢复上一版」设置行（不阻塞启动、不自动回滚）。
        LaunchHealthStore.shared.recordLaunch(
            hasBackup: UpdateChecker.shared.previousVersion != nil)
        guard LaunchHealthStore.shared.consecutiveUnclean > 0 else { return }
        Log.app.info("previous run did not exit cleanly (consecutive \(LaunchHealthStore.shared.consecutiveUnclean, privacy: .public)) — sessions restored, interrupted turns offer resume")
        if LaunchHealthStore.shared.offerRestore {
            Log.app.info("launch health: unreliable startup; restore-previous-version offer is visible in Settings")
        }
    }

    /// 从主队列的块里发起退出（桥的 /app/quit、信号源、更新后重启）必须走这里：
    /// 先把待补推的同步域推完，再 terminate。
    ///
    /// 直接 `terminate:` 时若有脏域，`applicationShouldTerminate` 返回 `.terminateLater`
    /// 等主线程上的补推任务——而嵌套在主队列块里的 `terminate:` 事件循环不调度主线程
    /// 任务，回复永远不来，进程挂着不死（2026-12-05 实测：登录后经桥退出必现）。
    /// 从事件循环顶层发起的 ⌘Q / Apple 事件没有这个问题，那条路保持原样。
    static func requestTerminate() {
        dismissBlockingSheets()
        guard let syncStore = AppState.live?.syncStore, syncStore.needsQuitFlush else {
            NSApp.terminate(nil)
            return
        }
        syncStore.flushOnQuit {
            dismissBlockingSheets()
            NSApp.terminate(nil)
        }
    }

    /// 退出前先收掉挂着的 sheet 与模态框。AppKit 在 `terminate:` 里、**问 delegate 之前**
    /// 就以 "App termination blocked by modal sheet" 中止终止流程（2026-12-13 实测：作业
    /// 面板开着超过两三秒，菜单退出 / SIGTERM / 桥退出全部静默失败，日志里只有
    /// "Termination aborted"；开着不到 1.5 秒时 sheet 还没挂完，反而退得掉）——
    /// `applicationShouldTerminate` 里收 sheet 的那段因此从来跑不到。
    ///
    /// 收完要 `close()`：`terminate:` 自己还会转几百毫秒的主循环（状态恢复落盘），只
    /// `endSheet` 不关窗口的话，SwiftUI 那边 `isPresented` 还是 true，会在这几百毫秒里把
    /// sheet **重新挂回来**，照样被拦（作业链 E2E 末尾实踩）。
    private static func dismissBlockingSheets() {
        NotificationCenter.default.post(name: .desireDismissPanelsForTermination, object: nil)
        if NSApp.modalWindow != nil {
            NSApp.abortModal()
        }
        for window in NSApp.windows {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
                sheet.close()
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppPrefs.defaults.set(true, forKey: "app.cleanExit")
        LaunchHealthStore.shared.noteCleanExit()
        DownloadStore.live?.prepareForTermination()
        NativeMessagingHostStore.shared.shutdownAll()
        ResidentJobCoordinator.shared.handoffAtQuit()
        ScheduledWakeController.shared.refresh()
        // **模态 sheet 会阻塞 AppKit 终止**（日志 "App termination blocked by
        // modal sheet"）：表单预览这类全局 sheet 开着时，⌘Q/桥退出会永久挂住
        // （2026-12-09 实测）。退出前先收掉所有 attached sheet；表单预览的
        // SwiftUI 状态同步置 false，避免 terminateLater 回复后它又弹回来。
        FormFillPreviewStore.shared.dismiss()
        if NSApp.modalWindow != nil {
            NSApp.abortModal()
        }
        for window in NSApp.windows {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
            }
        }
        // BUG-K diagnostics: the process occasionally hangs inside exit()
        // after termination is approved. Log everything still alive at the
        // moment we hand control back to AppKit, so a stuck run can be
        // matched against this inventory. Synchronous with a bounded wait —
        // a fire-and-forget Task loses the race against process exit.
        ShutdownDiagnostics.capture(reason: "applicationShouldTerminate")
        TabSessionCoordinator.shared.prepareForTermination()
        ShutdownDiagnostics.capture(reason: "after session flush")
        // 退出时自动清除浏览数据（v0.9.22 ①-2）：先写标记再延后终止，2 秒兜底；
        // 没清完的标记留到下次启动。与云同步补推串行（都走 terminateLater）。
        if ClearOnQuitStore.shared.isEnabled {
            ClearOnQuitStore.shared.writePendingMarker()
            Task { @MainActor in
                _ = await ClearOnQuitStore.shared.performPendingClear()
                if let syncStore = AppState.live?.syncStore, syncStore.needsQuitFlush {
                    syncStore.flushOnQuit { NSApp.reply(toApplicationShouldTerminate: true) }
                } else {
                    NSApp.reply(toApplicationShouldTerminate: true)
                }
            }
            return .terminateLater
        }
        // 云同步退出前补推：有未上推的本地变更时延后终止，SyncStore 保证 5 秒内
        // 回调（期间 .terminateLater 挂起）；无脏域照常立即退出。
        if let syncStore = AppState.live?.syncStore, syncStore.needsQuitFlush {
            syncStore.flushOnQuit { NSApp.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
        return .terminateNow
    }
}

/// Point-in-time inventory of work still in flight (BUG-K investigation).
@MainActor
enum ShutdownDiagnostics {
    static func capture(reason: String) {
        // Snapshot main-actor state FIRST — the getAllTasks completion is
        // nonisolated and cannot touch MainActor properties.
        let session = AgentScheduler.shared.deliveryTarget
        let agentBusy = session?.isProcessing ?? false
        let loopCancelled = session?.isLoopCancelled ?? true
        let downloads = AppState.live?.downloadStore
        let activeDownloads = downloads?.downloads.filter { $0.state == .inProgress }.count ?? 0
        let pausedDownloads = downloads?.pausedCount ?? 0
        let semaphore = DispatchSemaphore(value: 0)
        URLSession.shared.getAllTasks { tasks in
            let summary = Dictionary(grouping: tasks, by: { String(describing: type(of: $0)) })
                .map { "\($0.key): \($0.value.count)" }
                .sorted()
                .joined(separator: ", ")
            Log.app.fault("shutdown[\(reason, privacy: .public)] agentBusy=\(agentBusy) loopCancelled=\(loopCancelled) activeDownloads=\(activeDownloads) pausedDownloads=\(pausedDownloads) urlSessionTasks=[\(summary, privacy: .public)]")
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1.5)
    }
}
