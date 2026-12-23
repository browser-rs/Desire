import AppKit
import Combine
import SwiftUI
import Translation
import os
import UniformTypeIdentifiers
import WebKit

struct ContentView: View {
    let appState: AppState
    /// Persistent per-window session identity — carried by the window via
    /// the value-based WindowGroup and restored across launches. nil for a
    /// brand-new ⌘N window until onAppear mints one.
    @Binding var sessionID: UUID?
    /// B1 激活自愈的补跑计数（v0.8.8；见 didBecomeActive 安全网）。
    @State private var restoreRepairCount = 0

    @StateObject var windowContext: WindowBrowsingContext
    /// 从保留的 windowContext（StateObject）派生——**不能**用 @ObservedObject 绑
    /// init 临时值：SwiftUI 会多次 init 本视图（sessionID 恢复、binding 变化），
    /// 每次 init 新建 context 会造出"渲染的 manager ≠ 恢复标签的 manager"的分裂
    ///（黑屏/初始页空白，2026-10-12）。观察经 windowContext 的 objectWillChange
    /// 转发（manager 变化 → context → 本视图）。
    var tabManager: TabManager { windowContext.tabManager }
    @StateObject var suggestionModel = AddressSuggestionsModel()
    /// The new-tab page's search box gets its OWN suggestion model — sharing
    /// one instance with the toolbar meant typing in either field repopulated
    /// the other's dropdown.
    @StateObject var newTabSuggestionModel = AddressSuggestionsModel()
    @StateObject var translationService = TranslationService()
    /// 端上整页翻译（v0.8.87）：会话宿主必须常驻——翻译条关掉/自动翻译时
    /// 也要能跑，所以 .translationTask 挂在 ContentView 根而不是条上。
    @ObservedObject var systemTranslation = SystemPageTranslationService.shared
    /// 端上文本翻译（Agent/文档共用）：同样需要常驻会话宿主。
    @ObservedObject var textTranslation = SystemTextTranslationService.shared
    @StateObject var responsiveDesignStore = ResponsiveDesignStore()
    @StateObject var thumbnailStore = TabThumbnailStore()
    /// 球的交互状态**全局共享**（回到单例）：设置页/桥/独立 Agent 窗口都写
    /// AgentBallPanel.shared——per-window 实例会状态分裂（isExpanded 卡展开
    /// 态拖不动，2026-10-12）。overlay 每窗口一个挂载，但状态只有一份。
    @ObservedObject var ballPanel = AgentBallPanel.shared
    /// Singleton observed so the TabBar's container menu stays current.
    @ObservedObject var containerStore = ContainerStore.shared
    /// Observed so the hidden shortcut buttons re-bind the moment a key is
    /// re-recorded in Settings (shared instance — see `SystemState`).
    @ObservedObject var shortcutStore: KeyboardShortcutStore
    /// Extracted business-logic coordinator. Replaces the ~25 action methods
    /// that previously lived on ContentView.
    @StateObject var b: BrowsingActions
    /// Per-window AI agent session. Its tool surface is bound to THIS
    /// window's TabManager (see `WindowToolSurface`), so the agent always
    /// acts on the window the chat lives in — not on whichever window was
    /// last key. Preferences and conversation history stay shared.
    @StateObject var aiSession: AgentSessionStore
    /// 地址栏是否正在编辑。**不用 `@FocusState`**：地址栏是 NSViewRepresentable
    /// 自己 becomeFirstResponder，SwiftUI 的 FocusState 不认，值永远停在 false
    /// （见 URLBarField 里的说明）。
    @State var isUrlFocused = false
    /// 地址栏的位置尺寸（Toolbar 实测、候选下拉按它对齐）。
    @State var urlFieldFrame: CGRect = .zero
    @FocusState var isFindFocused: Bool
    @State var showTranslateBar = false
    @Environment(\.scenePhase) var scenePhase
    /// 应用强调色：extension 里的 chrome（toast/通知条等）用它，见 AppAccent.swift。
    /// 不能是 `private`——`ContentView+Overlays.swift` 里的 extension 也要读。
    @Environment(\.appAccent) var appAccent: Color
    @Environment(\.openWindow) var openWindow
    @ObservedObject private var whatsNew = WhatsNewStore.shared
    /// 使用模式（v0.8.23）：专注模式在工作台上覆盖浏览器壳。
    @ObservedObject private var usageMode = AppModeStore.shared
    /// 回合进行中的模式切换要等回合结束再重配工具面。
    @State private var pendingSurfaceMode: AppUsageMode?
    @ObservedObject private var promotionShare = PromotionShareCenter.shared
    /// 启动归因（v0.8.84 批 1A）：多窗恢复会让本 init 在启动期跑 N 次，
    /// 同名标记无法归因——按进程内构造序号编号（`ContentView.init#1..#N`）。
    private static var initOrdinal = 0

    init(appState: AppState, sessionID: Binding<UUID?>) {
        let t0 = Date()
        Self.initOrdinal += 1
        let ordinal = Self.initOrdinal
        defer {
            Log.app.info("launch phase: ContentView.init +\(Int(Date().timeIntervalSince(t0) * 1000), privacy: .public)ms")
            LaunchAudit.mark("ContentView.init#\(ordinal)")
        }
        self.appState = appState
        _sessionID = sessionID
        let context = WindowBrowsingContext(windowID: sessionID.wrappedValue)
        _windowContext = StateObject(wrappedValue: context)
        // OBSERVED：body 直接读 settings.appearanceTheme/accentColor 等发布字段，
        // 普通计算属性不转发 objectWillChange——改主题/强调色的刷新此前靠
        // "恰好有别的重绘"（ARCH-4）。
        _settings = ObservedObject(wrappedValue: appState.settings)
        _siteSettingsStore = ObservedObject(wrappedValue: appState.siteSettingsStore)
        _shortcutStore = ObservedObject(wrappedValue: appState.system.keyboardShortcutStore)
        _bookmarkStore = ObservedObject(wrappedValue: appState.bookmarkStore)
        _passwordStore = ObservedObject(wrappedValue: appState.passwordStore)
        let tm = context.tabManager
        tm.onRequestWindowClose = { NSApp.keyWindow?.close() }
        _suggestionModel = StateObject(wrappedValue: AddressSuggestionsModel())
        _newTabSuggestionModel = StateObject(wrappedValue: AddressSuggestionsModel())
        _translationService = StateObject(wrappedValue: TranslationService())
        _responsiveDesignStore = StateObject(wrappedValue: ResponsiveDesignStore())
        _thumbnailStore = StateObject(wrappedValue: {
            let store = TabThumbnailStore()
            return store
        }())
        _aiSession = StateObject(wrappedValue: AgentSessionStore(
            preference: appState.aiPreference,
            conversationStore: appState.conversationStore
        ))
        _b = StateObject(wrappedValue: BrowsingActions(
            tabManager: tm,
            settings: appState.settings,
            bookmarkStore: appState.bookmarkStore,
            historyStore: appState.historyStore,
            siteSettingsStore: appState.siteSettingsStore,
            searchHistoryStore: appState.searchHistoryStore,
            elementBlockStore: appState.elementBlockStore,
            devToolsStore: appState.devToolsStore,
            contentBlocker: appState.contentBlocker,
            videoAdBlocker: appState.videoAdBlocker,
            downloadStore: appState.downloadStore
        ))
    }

    // Convenience accessors for shared stores
    /// OBSERVED（init 里从 appState 装配）：body 读它的发布字段。
    @ObservedObject var settings: Settings
    var contentBlocker: ContentBlockerStore { appState.contentBlocker }
    /// OBSERVED so the password-save notice bar reacts to pendingSave.
    @ObservedObject var passwordStore: PasswordStore
    /// OBSERVED (unlike the accessors below): the toolbar's bookmark-star
    /// state is derived from this store's contents in `body` — without
    /// observing it, adding/removing a bookmark never re-rendered the
    /// toolbar and the star icon never moved.
    @ObservedObject var bookmarkStore: BookmarkStore
    var historyStore: HistoryStore { appState.historyStore }
    var formAutofillStore: FormAutofillStore { appState.formAutofillStore }
    var downloadStore: DownloadStore { appState.downloadStore }
    var permissionStore: PermissionStore { appState.permissionStore }
    /// OBSERVED（工具栏菜单的"站点自动播放/暗色"勾选态从它派生，切换要
    /// 立即重绘——惰性计算属性不建立依赖，图标会停在旧态直到下次重绘）。
    @ObservedObject var siteSettingsStore: SiteSettingsStore
    /// OBSERVED：工具栏菜单的"双语对照"勾选态从它派生（同 siteSettingsStore
    /// 的理由——切换/进度要立即重绘）。
    @ObservedObject var bilingualService: BilingualReadingService = .shared
    var quickDialStore: QuickDialStore { appState.quickDialStore }
    var readingListStore: ReadingListStore { appState.readingListStore }
    var pluginStore: PluginStore { appState.pluginStore }
    var tabGroupStore: TabGroupStore { appState.tabGroupStore }
    var elementBlockStore: ElementBlockStore { appState.elementBlockStore }
    var videoAdBlocker: VideoAdBlocker { appState.videoAdBlocker }
    var conversationStore: ConversationStore { appState.conversationStore }
    var devToolsStore: DevToolsStore { appState.devToolsStore }
    var searchHistoryStore: SearchHistoryStore { appState.searchHistoryStore }

    /// v0.9.15 ①-2：取当前 input/textarea 的文本与选区，交给拼写面板。
    private func beginSpellCheck() {
        guard let web = tabManager.selectedTab?.browser.webView else { return }
        Task { @MainActor in
            let script = """
            const el = document.activeElement;
            if (!el || (el.tagName !== 'INPUT' && el.tagName !== 'TEXTAREA')) {
                return {kind: 'none'};
            }
            const fields = Array.from(document.querySelectorAll('input,textarea'));
            return {kind: 'field', text: String(el.value || ''),
                    start: Number(el.selectionStart || 0),
                    end: Number(el.selectionEnd || 0),
                    index: fields.indexOf(el)};
            """
            let value = try? await web.callAsyncJavaScript(
                script, arguments: [:], in: nil, contentWorld: .page)
            guard let dict = value as? [String: Any],
                  dict["kind"] as? String == "field",
                  let text = dict["text"] as? String,
                  let index = dict["index"] as? Int else {
                spellCheckRequest = SpellCheckRequest(
                    text: "", fieldIndex: nil, apply: { _, _ in })
                return
            }
            spellCheckRequest = SpellCheckRequest(
                text: text, fieldIndex: index,
                apply: { range, replacement in
                    let js = """
                    var fields = document.querySelectorAll('input,textarea');
                    var el = fields[\(index)];
                    if (!el || el.value !== \(JSString.literal(text))) return false;
                    el.setRangeText(\(JSString.literal(replacement)),
                                    \(range.location), \(range.location + range.length), 'end');
                    el.dispatchEvent(new Event('input', {bubbles: true}));
                    return true;
                    """
                    web.callAsyncJavaScript(js, arguments: [:],
                                            in: nil, in: .page,
                                            completionHandler: nil)
                })
        }
    }

    /// Rebuilt each render from current state. Cheap — it's a value type.
    /// Routes `BrowserCommand`s from the app menus. See `CommandDispatcher`
    /// and `docs/ARCHITECTURE.md` (L1-1).
    var commandDispatcher: CommandDispatcher {
        CommandDispatcher(
            tabManager: tabManager,
            settings: settings,
            contentBlocker: contentBlocker,
            videoAdBlocker: videoAdBlocker,
            bookmarkStore: bookmarkStore,
            siteSettingsStore: appState.siteSettingsStore,
            historyStore: historyStore,
            openSettings: { openWindow(id: "settings") },
            toggleWhiteboard: { WhiteboardPanel.shared.toggle() },
            toggleAgentBall: {
                ballPanel.toggle()
            },
            bindings: .init(
                showHistory: $showHistory,
                showWorkflows: $showWorkflows,
                showActivity: $showActivity,
                showBookmarks: $showBookmarks,
                showPlugins: $showPlugins,
                showElementBlock: $showElementBlock,
                showPasswordManager: $showPasswordManager,
                showAdBlockStats: $showAdBlockStats,
                showTabSwitcher: $showTabSwitcher,
                showSidebar: $showSidebar,
                isFindBarVisible: $isFindBarVisible,
                showWorkspaces: Binding(
                    get: { appState.showWorkspacesPanel },
                    set: { appState.showWorkspacesPanel = $0 }
                ),
                showSearchEverywhere: Binding(
                    get: { appState.showSearchEverywhere },
                    set: { appState.showSearchEverywhere = $0 }
                ),
                showClipboardHistory: Binding(
                    get: { appState.showClipboardHistory },
                    set: { appState.showClipboardHistory = $0 }
                ),
                showReadingList: $showReadingList,
                showCommandPalette: $showCommandPalette,
                showAgentPanel: $showAgentPanel,
                showTabOverview: $showTabOverview,
                showTabLifecycle: $showTabLifecycle
            ),
            actions: .init(
                newGuestWindow: {
                    let id = UUID()
                    Log.app.info("new guest window action \(id.uuidString, privacy: .public)")
                    WindowRoleRegistry.shared.stageGuestWindow(id)
                    openWindow(id: "main", value: id)
                },
                newWindow: {
                    // Open a native SwiftUI window via the id'd WindowGroup.
                    // Each window gets its own ContentView (and TabManager),
                    // sharing the global AppState. Replaces the manual
                    // NSHostingView+NSWindow approach so window lifecycle,
                    // state restoration, and standard chrome are handled by
                    // SwiftUI. See docs/ARCHITECTURE.md (L2 multi-window).
                    // 带值组的 openWindow 有两个坑（2026-10-05 E2E 实测）：
                    // ① 必须用 id:value: 重载——id 单参重载对 WindowGroup(for:)
                    //    静默 no-op；② value 不能传 nil——nil 是 no-op 语义，
                    //    传真 UUID 直达新会话（等价 onAppear 的 mint 路径）。
                    openWindow(id: "main", value: UUID())
                },
                toggleBookmark: { toggleBookmark() },
                toggleFullScreen: { toggleFullScreen() },
                showFindBar: { showFindBar() },
                hideFindBar: { hideFindBar() },
                printPage: { printPage() },
                savePage: { savePage() },
                startScreenshot: { startScreenshot() },
                startScreenshotWindow: { startScreenshotWindow() },
                pinClipboardImage: { pinClipboardImage() },
                recordGIF: { fps in startGIFRecording(fps: fps) },
                makeExplainerVideo: { makeExplainerVideo() },
                toggleDevTools: { toggleDevTools() },
                captureFullPage: { captureFullPage() },
                captureFullPagePNG: { captureFullPagePNG() },
                focusUrlBar: { focusUrlBar() },
                openFile: { openFileInNewTab() },
                closeWindow: { hostingWindow?.close() },
                reopenClosedWindow: {
                    // 整窗重开（v0.8.52）：最近关闭的窗口快照 → 新窗口。
                    guard let closed = ClosedWindowStore.shared.mostRecent(),
                          let id = ClosedWindowRestorer.stage(closed) else { return }
                    openWindow(id: "main", value: id)
                },
                findNext: { performFindNext() },
                findPrevious: { performFindPrevious() },
                addToReadingList: { addToReadingList() },
                askAgentAboutPage: { askAgentAboutPage() },
                clearUrlFocus: { isUrlFocused = false }
            )
        )
    }

    @State var isAgentConfigured = false
    @State var isFindBarVisible = false
    @State var showHistory = false
    @State var showWorkflows = false
    @State var showActivity = false
    @State var showBookmarks = false
    @State var showPlugins = false
    @State var showReadingList = false
    /// 订阅面板（v0.8.45）：工具栏 more 菜单 / 订阅入口打开。
    @State var showFeedsPanel = false
    @State var showTabSwitcher = false
    /// 全窗口标签概览（0.2.19）：Safari ⇧⌘\ 式缩略图网格。
    @State var showTabOverview = false
    /// 标签生命周期摘要（v0.9.33 B-01）：只读快照，不触发懒建。
    @State var showTabLifecycle = false
    /// 最近关闭标签面板（v0.8.11 标签快照恢复）。
    @State var showRecentlyClosed = false
    @State var showSidebar = false
    @State var showElementBlock = false
    @State var showAdBlockStats = false
    @State var showPasswordManager = false
    @State var showSearchHistory = false
    @State var showUndoToast = false
    @State var mediaQueries: [MediaQueryItem] = []
    /// Brief action confirmation (bookmark added/removed, page saved, …)
    /// shown over the content area — silent actions read as broken ones.
    @State var actionToast: StatusBarToast?
    /// ⌘K command palette visibility (0.1.16).
    @State var showCommandPalette = false
    /// 标签拖出监视计时器（拖出窗口边界 → 撕出为新窗口）。
    @State var tearOutTimer: Timer?
    /// 更新检查器（更新横幅/手动检查共用）。
    @ObservedObject var updateChecker = UpdateChecker.shared
    /// 崩溃恢复提示（v0.9.22 ①-1）。
    @ObservedObject var crashRecovery = CrashRecoveryCenter.shared

    /// Payload for the auto-dismissing action toast (icon + localized text).
    struct StatusBarToast: Equatable {
        let icon: String
        let text: String
    }
    @State var videoAdBlockerToast: String?
    @State var autoAdCleanToast: String?
    @State var dppEventToast: (host: String, event: String)?
    @State var lastBlockedRuleId: UUID?
    @State var lastBlockedSelector = ""
    @State var lastBlockedXpath: String?
    @State var findString = ""
    @State var findHasMatch = false
    @State var findMatchCount = 0
    @State var findCurrentIndex = 0
    /// 查找大小写敏感（粘性偏好；@AppStorage 直接持久化）。
    @AppStorage("findCaseSensitive", store: AppPrefs.defaults) var findCaseSensitive = false
    /// 整词查找（v0.8.81 批 2）：自绘高亮，主框架；不支持时回退普通查找。
    @AppStorage("findWholeWord", store: AppPrefs.defaults) var findWholeWord = false
    /// 首个命中的上下文片段（±40 字符；查找栏预览行）。
    @State var findSnippet = ""
    /// 原生窗口全屏（⌃⌘F）：只影响标签栏给红绿灯留的边距（全屏时红绿灯
    /// 浮在内容上），**不再收起 chrome**——全屏浏览没有标签栏没法用。
    @State var isWindowFullScreen = false
    /// 站点视频/元素全屏：WebKit 自建的整屏窗口（`WebCoreFullScreenWindow`）
    /// 盖住整屏，此时才收起 chrome。与窗口全屏是两件事，必须分开判：
    /// 前者是"视频占满屏幕"，后者是"窗口占满屏幕、但还要能切标签"。
    @State var isSiteFullScreen = false
    @State var showAgentPanel = false
    @State private var hostingWindow: NSWindow?
    @State var aiFloatingPanel: AgentFloatingPanel?
    @State var showDevToolsPanel = false
    /// v0.9.15 ①-2：手动拼写检查请求。
    @State private var spellCheckRequest: SpellCheckRequest?

    /// 主列（0.6.3）：原 body 的整列内容——垂直标签栏模式下作为 HSplitView
    /// 的右栏（见 body）。
    @ViewBuilder
    var mainStack: some View {
        VStack(spacing: 0) {
            if let tab = tabManager.selectedTab {
                // 只有**站点自己发起的整屏**（视频/元素全屏）与本地视频
                // 「播放模式」（IINA 式）才收掉标签栏与工具栏——前者是
                // WebKit 的整屏窗口在盖屏，后者由播放器声明。原生窗口全屏
                //（⌃⌘F）保持 chrome 可见：全屏浏览不能切标签等于没法用。
                if !isSiteFullScreen && !settings.verticalTabBar {
                    PlayerImmersiveGate(tab: tab) { tab in
                        tabBarSection(for: tab)
                    }
                }
                // 更新横幅（v0.8.94 件 3）：放在标签栏**之后**。此前它在最前面，
                // 于是每次出现都把标签栏往下推、自己还压在红绿灯上（用户截图
                // "更新条打乱顶部布局"）。放在标签栏下方：标签栏锚点不动，横幅
                // 只占内容区上方一行；站点整屏时随 chrome 一起隐藏。
                if !isSiteFullScreen {
                    UpdateBannerView(checker: updateChecker)
                }
                SelectedTabContent(
                    tab: tab, content: self, actions: b,
                    showSidebar: showSidebar,
                    showAgentPanel: $showAgentPanel,
                    showDevToolsPanel: showDevToolsPanel,
                    isFindBarVisible: isFindBarVisible,
                    isFullScreen: isSiteFullScreen,
                    onAskAI: { prompt in
                        aiSession.sendMessage(prompt)
                        showAgentPanel = true
                        // 登记键统一用 sessionKey（"session-<uuid>"）——通知
                        // 深链（NotificationRouter）按这个键读；此前写裸 UUID
                        // 读取永远落空（面板已开还会被再 toggle 一次关掉）。
                        AgentPanelVisibilityStore.shared.record(key: tabManager.sessionKey, shown: true)
                    }
                )
                .overlay { tabOverviewOverlay }
                .animation(.layoutSpring, value: showTabOverview)
            }
        }
        .preferredColorScheme(settings.appearanceTheme == .system ? nil : settings.appearanceTheme == .dark ? .dark : .light)
        .overlay {
            // 悬浮球：窗口内覆盖层（真液态玻璃；位置/展开状态自管理）。
            // 全屏 VideoPro 里让位：球会压住编辑器侧栏/预览，编辑器本身已有
            // 完整的工具侧栏（回到工具箱后可继续用球）。
            let inVideoPro = tabManager.selectedTab?.isOnToolsPage == true
                && tabManager.selectedTab?.toolsPageSelection?.lowercased() == "videoeditor"
            if ballPanel.isEnabled, !inVideoPro {
                AgentBallOverlay(state: ballPanel)
            }
        }
        // 必须挂在 `.overlay` **之后**：environment 修饰符只作用于它包住的
        // 子树，挂在前面时 overlay 内容是兄弟节点，`\.appAccent` 拿不到设置值，
        // 悬浮球会退回系统蓝（用户实测"全面展开颜色主题脱离配置偏好"）。
        .appAccent(settings.accentColor.color)
        .ignoresSafeArea(.all, edges: .top)
        .overlay(alignment: .topTrailing) {
            if windowContext.isGuest {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.questionmark")
                        .font(.system(size: 11, weight: .semibold))
                    Text(String(localized: "Guest"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Button(String(localized: "End Guest Session")) {
                        windowContext.endGuestSession()
                        hostingWindow?.close()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(appAccent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.bar))
                .overlay(Capsule().strokeBorder(Color.orange.opacity(0.5), lineWidth: 0.5))
                .padding(.top, 7)
                .padding(.trailing, 14)
                .help(String(localized: "This window uses temporary data; closing it clears cookies and storage."))
            }
        }
        .background(WindowChromeGuard(
            onWindow: { hostingWindow = $0 },
            onBecomeKey: {
                // This window just became key — record it as the
                // session-persistence target. (AI tools do NOT depend on this;
                // each window's AI session is pinned to its own TabManager.)
                appState.attach(tabManager: tabManager)
            },
            standardChrome: usageMode.mode == .agentFocus
        ))
        .onAppear {
            tabManager.startAutoRefreshScheduler()
            // 首窗相位（0.6.4 启动分段第三拍；每个窗口都会打，首条即首窗）。
            Log.app.info("launch phase: first window content appeared +\(Int(Date().timeIntervalSince(DesireApp.launchStart) * 1000), privacy: .public)ms")
            LaunchAudit.mark("first window")
            LaunchAudit.summarize()
            // 上次运行的主线程停滞 → 非阻塞提示（v0.8.49；同一 stall 只提示一次）。
            // 只认可信记录（v0.8.76）：此前心跳按墙钟计时，机器睡眠也会被记成
            // 停滞——用户每天早上打开应用都会看到一条假警报。
            if let stall = RuntimeHealthMonitor.lastStall()?.record,
               Date().timeIntervalSince(stall.startedAt) < 24 * 3600 {
                let stampKey = "app.lastStallToastShownAt"
                let stamp = stall.startedAt.timeIntervalSince1970
                if AppPrefs.defaults.double(forKey: stampKey) < stamp {
                    AppPrefs.defaults.set(stamp, forKey: stampKey)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        actionToast = StatusBarToast(
                            icon: "waveform.path.ecg",
                            text: String(localized: "Last run had a main-thread stall — diagnostics were recorded."))
                    }
                }
            }
            // 后台标签页缩略图轮捕的 tab 源（hover 预览秒开，见 TabThumbnailStore）。
            thumbnailStore.setTabsProvider { [tabManager] in tabManager.tabs }
            if aiFloatingPanel == nil {
                aiFloatingPanel = AgentFloatingPanel(
                    store: aiSession,
                    conversationStore: conversationStore,
                    accentColor: settings.accentColor.color
                )
            }
            configureBallPanel()
            if !isAgentConfigured {
                // Record this window as the session-persistence target, then
                // bind the AI agent to a surface pinned to THIS window's
                // TabManager (fixed — not the last-key-window pointer, which
                // is what made the floating AI panel act on the wrong
                // window). One `configure(with:)` call replaces the former
                // 13-parameter `configureStores`.
                appState.attach(tabManager: tabManager)
                aiSession.configure(with: effectiveAgentSurface())
                isAgentConfigured = true
                StartupMetric.markFirstWindowInteractive()
            }
            restoreSessionIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // B1 安全网（v0.8.8）：锁屏/未激活状态下启动时，首窗内容可能
            // 从未构建（WKWebView/窗口渲染在未激活进程不跑）——onAppear 的
            // 恢复编排整段没执行，窗口停在零标签。应用真正活动化后重跑。
            // 排除 isTerminating（终止流程补发事件的既有坑同源）；最多 3 次
            // 防止与"用户手动关光标签"打架（关最后一标签默认连窗关，只剩
            // 理论边界）。
            guard !TabSessionCoordinator.shared.isTerminatingNow,
                  restoreRepairCount < 3 else { return }
            guard tabManager.tabs.isEmpty else { return }
            restoreRepairCount += 1
            Log.app.info("session restore re-run on activation (attempt \(self.restoreRepairCount, privacy: .public))")
            restoreSessionIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                // App hidden/terminated: force a full re-archive so the blob
                // on disk reflects the final state, not the last fingerprint
                // hit.
                tabManager.persistSession(force: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openWebApp)) { note in
            // 桥/深链打开 App Mode 窗口（openWindow 只在视图环境里可用）。
            if let raw = note.userInfo?["id"] as? String,
               let id = UUID(uuidString: raw) {
                WebAppLaunchRequest.pending = nil
                openWindow(id: "webapp", value: id)
            }
        }
        .task {
            // 冷启动由启动器带来（v0.8.95 件 2）：主窗就绪后补开应用窗。
            if let pending = WebAppLaunchRequest.pending {
                WebAppLaunchRequest.pending = nil
                openWindow(id: "webapp", value: pending)
            }
        }
        .task {
            // 更新后 What's New：单个窗口认领（--automation 下自动跳过）。
            try? await Task.sleep(for: .milliseconds(700))
            WhatsNewStore.shared.presentIfNeeded()
        }
        .sheet(isPresented: $whatsNew.isPresented) {
            WhatsNewSheet(sync: appState.syncStore)
        }
        .sheet(item: $spellCheckRequest) { request in
            SpellCheckPanel(request: request)
        }

        .sheet(isPresented: $showTabLifecycle) {
            TabLifecycleSheet(
                report: tabManager.lifecycleReport(),
                onActivate: { index in
                    tabManager.selectTab(at: index)
                    showTabLifecycle = false
                })
        }
        .sheet(isPresented: $showRecentlyClosed) {
            RecentlyClosedPanel(                tabManager: tabManager,
                settings: settings,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                onOpenClosedWindow: { closed in
                    if let id = ClosedWindowRestorer.stage(closed) {
                        openWindow(id: "main", value: id)
                    }
                })
        }
        .sheet(isPresented: $promotionShare.isPresented) {
            PromotionShareSheet()
        }
        .sheet(isPresented: $showFeedsPanel) {
            FeedsPanel(onClose: { showFeedsPanel = false },
                       onOpen: { url in
                           showFeedsPanel = false
                           openFeedArticle(url)
                       },
                       onOpenInTab: { url in
                           showFeedsPanel = false
                           if let tab = tabManager.selectedTab {
                               b.navigateToURL(url, for: tab)
                           }
                       })
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            guard let window = note.object as? NSWindow else { return }
            if Self.isSiteFullscreenWindow(window, hosting: hostingWindow) {
                isSiteFullScreen = true
            } else if window === hostingWindow {
                isWindowFullScreen = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            guard let window = note.object as? NSWindow else { return }
            if Self.isSiteFullscreenWindow(window, hosting: hostingWindow) {
                isSiteFullScreen = false
            } else if window === hostingWindow {
                isWindowFullScreen = false
            }
        }
        // Agent 任务中途提问（askUser）时自动弹出面板 —— 提问卡片只存在于面板里，
        // 面板没开时用户根本看不见，回合会无限挂起（已开则不动，避免误关）。
        .onReceive(aiSession.promptCenter.$pending) { pending in
            if pending != nil, !showAgentPanel {
                showAgentPanel = true
                AgentPanelVisibilityStore.shared.record(key: tabManager.sessionKey, shown: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            // 多窗口联动：deliveryTarget 跟随 key window——此前只有
            // "最新创建者接管"，切回旧窗后语音/定时/无 window 桥调用仍会
            // 打到新窗的会话（0.6.2 验收抓到）。
            guard note.object as? NSWindow === hostingWindow else { return }
            AgentScheduler.shared.deliveryTarget = aiSession
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            // 本窗口即将关闭：把它的 TabManager 从协调器摘掉——否则僵尸
            // manager 会在退出时把已关窗口的会话写回 session-index，下次
            // 启动多还一扇窗（2026-10-15 实测，见 unregister 注释）。
            guard note.object as? NSWindow === hostingWindow else { return }
            TabSessionCoordinator.shared.unregister(tabManager)
            // 投递目标若正是本窗口的会话，转交给还在世的会话——否则后续回合
            // 的工具会继续打到这扇已关的窗口上（实测：点击/导航静默失效）。
            AgentScheduler.shared.sessionDidClose(aiSession)
        }
        .onReceive(CommandBus.shared.publisher) { command in
            // The bus is app-wide: ⌘T/⌘W/⌘R… must act only in the KEY
            // window, not in every open window at once.
            guard hostingWindow === NSApp.keyWindow else { return }
            commandDispatcher.handle(command)
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireCheckSpelling)) { _ in
            guard hostingWindow === NSApp.keyWindow else { return }
            beginSpellCheck()
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireCloseWindow)) { note in
            // 只关**该会话所在的窗口**（工具按会话点名；后台挂起窗口也能关）。
            guard let wanted = note.userInfo?["session"] as? String,
                  let mine = AgentScheduler.shared.liveSessions()
                      .first(where: { $0.store === aiSession })?.id.uuidString,
                  wanted == mine else { return }
            hostingWindow?.close()
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireSwitchProfile)) { note in
            guard let session = note.userInfo?["session"] as? String,
                  session == tabManager.sessionKey,
                  let raw = note.userInfo?["profile"] as? String else { return }
            let target: UUID? = raw == "default" ? nil
                : UUID(uuidString: raw).flatMap { id in
                    ProfileStore.shared.profiles.contains(where: { $0.id == id }) ? id : nil
                }
            switchProfile(to: target)
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireOpenGuestWindow)) { _ in
            // 只有一个窗口认领：活动 manager 所属的窗口（桥/后台没有 key
            // window 时仍能开）。菜单命令走 CommandBus 的 key 守卫，独立。
            guard !windowContext.isGuest,
                  TabSessionCoordinator.shared.activeTabManager === tabManager else { return }
            let id = UUID()
            WindowRoleRegistry.shared.stageGuestWindow(id)
            openWindow(id: "main", value: id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireOpenNewWindow)) { note in
            // 只让**该会话所在的窗口**开新窗（工具按会话点名；应用后台也可用，
            // 不经过 CommandBus 的 key-window 守卫）。
            guard let wanted = note.userInfo?["session"] as? String,
                  let mine = AgentScheduler.shared.liveSessions()
                      .first(where: { $0.store === aiSession })?.id.uuidString,
                  wanted == mine else { return }
            openWindow(id: "main", value: UUID())
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireShowAgentPanel)) { note in
            // 菜单栏快速入口（v19）：亮出 Agent 面板。不能走 CommandBus——
            // 弹窗打开时它自己是 key window，上面的 key 守卫会把命令丢掉。
            // **显式点名会话**（DevTools 检查器试跑，v0.7.19）：只在该会话所在
            // 窗口亮；缺省按"持有投递目标会话"收敛到唯一窗口（首窗接管）。
            if let wanted = note.userInfo?["session"] as? String {
                let mine = AgentScheduler.shared.liveSessions()
                    .first(where: { $0.store === aiSession })?.id.uuidString
                guard mine == wanted else { return }
            } else {
                let target = AgentScheduler.shared.deliveryTarget
                guard target == nil || aiSession === target else { return }
            }
            showAgentPanel = true
            AgentPanelVisibilityStore.shared.record(key: tabManager.sessionKey, shown: true)
            hostingWindow?.makeKeyAndOrderFront(nil)
            Log.agent.info("menu bar quick entry: panel shown in window \(sessionID?.uuidString ?? "-", privacy: .public)")
        }
        .onChange(of: tabManager.selectedTab?.id) { _, _ in
            // 阅读进度：切走前先把旧标签采一次（换表后就没机会了），再换跟踪对象。
            ReadingProgressTracker.shared.captureNow()
            ReadingProgressTracker.shared.track(tab: tabManager.selectedTab)
        }
        .onChange(of: b.undoRule?.id) { _, ruleID in
            // BrowsingActions publishes the interception; the toast lives in
            // view state — bridge the two (this link was missing, so the
            // undo toast never appeared).
            guard let ruleID, let rule = b.undoRule else { return }
            lastBlockedRuleId = ruleID
            lastBlockedSelector = b.undoCssSelector
            showUndoToast = true
            _ = rule
        }
        .modifier(PanelsRouter(
            settings: settings,
            historyStore: historyStore,
            bookmarkStore: bookmarkStore,
            searchHistoryStore: searchHistoryStore,
            readingListStore: readingListStore,
            elementBlockStore: elementBlockStore,
            passwordStore: passwordStore,
            pluginStore: pluginStore,
            tabManager: tabManager,
            videoAdBlocker: videoAdBlocker,
            profileDataStore: tabManager.profileDataStore,
            contentBlockerStore: contentBlocker,
            agentSession: aiSession,
            onOpenAgentPanel: {
                showAgentPanel = true
                appState.showSearchEverywhere = false
            },
            historyStoreRef: historyStore,
            bookmarkStoreRef: bookmarkStore,
            readingListStoreRef: readingListStore,
            showHistory: $showHistory,
            showWorkflows: $showWorkflows,
            showActivity: $showActivity,
            showBookmarks: $showBookmarks,
            showSearchHistory: $showSearchHistory,
            showPlugins: $showPlugins,
            showReadingList: $showReadingList,
            showElementBlock: $showElementBlock,
            showAdBlockStats: $showAdBlockStats,
            showPasswordManager: $showPasswordManager,
            showWorkspacesPanel: Binding(
                get: { appState.showWorkspacesPanel },
                set: { appState.showWorkspacesPanel = $0 }
            ),
            showSearchEverywhere: Binding(
                get: { appState.showSearchEverywhere },
                set: { appState.showSearchEverywhere = $0 }
            ),
            showClipboardHistory: Binding(
                get: { appState.showClipboardHistory },
                set: { appState.showClipboardHistory = $0 }
            ),
            onNavigate: { url in
                if let tab = tabManager.selectedTab { navigateToURL(url, for: tab) }
            },
            onStartElementPicker: {
                if let tab = tabManager.selectedTab {
                    tab.browser.isPickingElement = true
                    tab.browser.webView.evaluateJavaScript(WebView.pickerJS, completionHandler: nil)
                }
            },
            onDeleteBookmark: { bookmarkStore.remove($0) },
        ))
        .overlay(alignment: .center) { shortcutOverlayButtons }
        .overlay(alignment: .bottom) { undoToastOverlay }
        .overlay(alignment: .bottom) { actionToastOverlay }
        .overlay(alignment: .top) { crashRecoveryBanner }
        .task {
            try? await Task.sleep(for: .milliseconds(900))
            crashRecovery.evaluateIfNeeded()
        }
        .overlay {
            if showCommandPalette {
                // Dimmed backdrop click = dismiss.
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { showCommandPalette = false }
                CommandPalette(
                    makeSources: { makePaletteSources() },
                    onRun: { command in
                        commandDispatcher.handle(command)
                    },
                    onActivate: { row, newTab in
                        activatePaletteRow(row, newTab: newTab)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 80)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .overlay(alignment: .bottom) { screenshotToastOverlay }
        .overlay(alignment: .top) { videoAdBlockerToastOverlay }
        .overlay(alignment: .top) { autoAdCleanToastOverlay }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("autoAdCleanBlocked"))) { note in
            guard let host = note.userInfo?["host"] as? String,
                  let count = note.userInfo?["count"] as? Int else { return }
            autoAdCleanToast = String(localized: "AI auto-blocked \(count) element(s) on \(host)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if let toast = autoAdCleanToast, toast.contains(host) {
                    autoAdCleanToast = nil
                }
            }
        }
        .overlay(alignment: .top) { dppEventToastOverlay }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("dppEventSuppressed"))) { note in
            guard let host = note.userInfo?["host"] as? String,
                  let event = note.userInfo?["event"] as? String else { return }
            // 引导（用户要求）：站点支持 DPP 事件但被默认档拦下 → 给一键开启，
            // 点完立刻生效（本站 draft 档），不用去设置翻。
            dppEventToast = (host: host, event: event)
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                if dppEventToast?.host == host { dppEventToast = nil }
            }
        }
        .overlay(alignment: .bottom) { translateBarOverlay }
    }

    /// 标签概览（0.2.19）：盖住内容区，工具栏保持可见。独立成属性是为了
    /// 把 body 的泛型表达式拆小——整块内联时 Swift 编译器会 type-check 超时。
    @ViewBuilder
    private var tabOverviewOverlay: some View {
        if showTabOverview {
            TabOverviewView(
                tabManager: tabManager,
                tabGroupStore: tabGroupStore,
                accentColor: settings.accentColor.color,
                content: self,
                onSelectTab: { index in
                    isUrlFocused = false
                    tabManager.selectTab(at: index)
                },
                onCloseTab: { index in
                    tabManager.closeTab(at: index)
                },
                onAddTab: {
                    tabManager.addTab(javaScriptEnabled: settings.isJavaScriptEnabled,
                                      contentBlocker: contentBlocker,
                                      videoAdBlocker: videoAdBlocker,
                                      autoPlayPolicy: settings.autoPlayPolicy,
                                      newTabPosition: settings.newTabPosition)
                },
                onClose: { showTabOverview = false },
                onShowLifecycle: {
                    showTabOverview = false
                    showTabLifecycle = true
                }
            )
            .transition(.opacity)
        }
    }

    /// body 壳（0.6.3）：垂直标签栏开启且非站点整屏时，侧栏与主列并排
    /// （HSplitView 分隔条可拖，宽度由 VerticalTabBarView 的 AppStorage 持久化）；
    /// 其余情况维持顶部标签栏形态。
    var body: some View {
        ZStack {
            browserShell
            // 关窗语义（v0.8.24）：专注模式下关掉最后一扇窗 → 降级 browser，
            // 避免下次启动又落在工作台而用户以为"浏览器不见了"。
            WindowCloseObserver { closed in
                guard !TabSessionCoordinator.shared.isTerminatingNow else { return }
                guard AppModeStore.shared.mode == .agentFocus else { return }
                let others = NSApp.windows.filter { $0 !== closed && $0.isVisible }
                guard others.isEmpty else { return }
                AppModeCoordinator.apply(.browser)
            }
            .frame(width: 0, height: 0)
            // 混合模式的 Agent 窗口标题（v0.8.24）：窗口级角色标记。
            AgentWindowTitleMarker(title: String(localized: "Agent Workspace")) {
                WindowRoleRegistry.shared.role(for: tabManager.sessionKey) == .agent
            } sessionKey: {
                tabManager.sessionKey
            }
            .frame(width: 0, height: 0)
            if usageMode.mode == .agentFocus {
                AgentWorkspaceView(store: aiSession,
                                   conversationStore: conversationStore,
                                   content: self,
                                   onExit: { AppModeCoordinator.apply(.browser) })
                    .transition(.opacity)
            }
        }
        .onChange(of: usageMode.mode) { _, newMode in
            // 回合进行中切模式：先记下，跑完再重配——中途换工具面会让
            // 这一轮的后续工具打到另一个浏览面上（v0.8.23 迁移规则）。
            if aiSession.isProcessing {
                pendingSurfaceMode = newMode
            } else {
                reconfigureAgentSurface(for: newMode)
            }
        }
        .onChange(of: showAgentPanel) { _, shown in
            if shown, windowContext.isGuest {
                showAgentPanel = false
                actionToast = StatusBarToast(
                    icon: "person.crop.circle.badge.questionmark",
                    text: String(localized: "Agent is disabled in Guest windows"))
            }
        }
        .onChange(of: aiSession.isProcessing) { _, processing in
            guard !processing, let pending = pendingSurfaceMode else { return }
            pendingSurfaceMode = nil
            reconfigureAgentSurface(for: pending)
        }
        .sheet(isPresented: Binding(
            get: { usageMode.guideMode != nil },
            set: { if !$0 { usageMode.dismissGuide() } }
        )) {
            if let mode = usageMode.guideMode {
                ModeGuideSheet(mode: mode) { usageMode.dismissGuide() }
            }
        }
        .translationTask(systemTranslation.configuration) { session in
            await systemTranslation.run(session: session)
        }
        .translationTask(textTranslation.configuration) { session in
            await textTranslation.run(session: session)
        }
        .onDisappear {
            windowContext.endGuestSession()
        }
    }

    @ViewBuilder
    private var browserShell: some View {
        if settings.verticalTabBar && !isSiteFullScreen {
            HSplitView {
                if let selected = tabManager.selectedTab {
                    PlayerImmersiveGate(tab: selected) { _ in
                        VerticalTabBarView(
                    tabManager: tabManager,
                    tabGroupStore: tabGroupStore,
                    settings: settings,
                    selectedIndex: tabManager.selectedIndex,
                    isFullScreen: isWindowFullScreen,
                    onSelectTab: { index in
                        isUrlFocused = false
                        tabManager.selectTab(at: index)
                    },
                    onCloseTab: { index in
                        let tabId = tabManager.tabs[index].id
                        thumbnailStore.clearThumbnail(for: tabId)
                        tabManager.closeTab(at: index)
                    },
                    onMoveTab: { tabManager.moveTab(from: $0, to: $1) },
                    onReloadTab: { $0.browser.webView.reload() },
                    onCopyTabURL: { tab in
                        if let url = tab.browser.webView.url {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(url.absoluteString, forType: .string)
                        }
                    },
                    onToggleAudioMute: { index in
                        tabManager.tabs[index].audioMuted.toggle()
                    },
                    onTogglePin: { index in
                        tabManager.tabs[index].isPinned.toggle()
                    },
                    onCloseOtherTabs: { index in
                        let keptId = tabManager.tabs[index].id
                        for t in tabManager.tabs where t.id != keptId {
                            thumbnailStore.clearThumbnail(for: t.id)
                        }
                        tabManager.closeOthers(keeping: index)
                    },
                    onCloseTabsToRight: { index in
                        for i in (index + 1..<tabManager.tabs.count) {
                            thumbnailStore.clearThumbnail(for: tabManager.tabs[i].id)
                        }
                        tabManager.closeToTheRight(of: index)
                    },
                    onCloseTabsToLeft: { index in
                        for i in (0..<index) {
                            thumbnailStore.clearThumbnail(for: tabManager.tabs[i].id)
                        }
                        tabManager.closeToTheLeft(of: index)
                    },
                    onCopyAllTabLinks: { markdown in
                        // 无痕标签的 URL 不进剪贴板（批量导出不做隐私外泄）。
                        let pairs = tabManager.tabs.filter { !$0.isIncognito }.map { tab in
                            (title: tab.displayTitle,
                             url: tab.browser.webView.url?.absoluteString ?? tab.urlString)
                        }
                        let text = TabLinkList.render(TabLinkList.entries(pairs), markdown: markdown)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    },
                    onMoveTabToNewWindow: { index in
                        guard tabManager.tabs.indices.contains(index) else { return }
                        tearOut(tab: tabManager.tabs[index])
                    },
                    onMoveTabToWindow: { index, target in
                        moveTabToOtherWindow(index, target)
                    },
                    otherWindows: otherWindowTargets,
                    onRemoveFromGroup: { tabGroupStore.removeTabFromAll($0) },
                    tabGroups: tabGroupStore.groups,
                    onToggleGroupCollapse: { tabGroupStore.toggleCollapsed($0) },
                    onDeleteGroup: { tabGroupStore.delete($0) },
                    onAddToGroup: { tabId, groupId in tabGroupStore.addTab(tabId, to: groupId) },
                    onRenameGroup: { id, name in tabGroupStore.rename(id, to: name) },
                    onCreateGroup: { index in createGroupFromTab(index) },
                    tabGroupColor: { [gColors = [Color.red, .orange, .yellow, .green, .blue, .purple, .pink, .brown]] tabId in
                        tabGroupStore.group(for: tabId).map { gColors[$0.colorIndex % gColors.count] }
                    }
                    )
                    }
                    .frame(maxHeight: .infinity)
                }
                mainStack
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            mainStack
        }
    }

    // MARK: - Actions

    /// 通知里那个窗口是不是"站点整屏窗口"（WebKit 为视频/元素全屏自建的
    /// `WebCoreFullScreenWindow`）。只有这一类窗口才收起浏览器 chrome；其它
    /// 窗口（Web App、Agent、设置等）进入原生全屏与本窗口无关，不能按
    /// `window !== hosting` 判断——否则 Web App 全屏会误把浏览器 chrome 收起。
    static func isSiteFullscreenWindow(_ window: NSWindow, hosting: NSWindow?) -> Bool {
        if let hosting, window === hosting { return false }
        return String(describing: type(of: window)).contains("WebCoreFullScreenWindow")
    }

    func toggleFullScreen() {
        NSApp.mainWindow?.toggleFullScreen(nil)
    }

    /// File ▸ Open Location (⌘L)：聚焦地址栏并全选。
    func focusUrlBar() {
        isUrlFocused = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            NotificationCenter.default.post(name: URLBarField.selectAllNotification, object: nil)
        }
    }

    /// File ▸ Open File… (⌘O)：本地文件在新标签打开（沙盒下 NSOpenPanel
    /// 授予的 URL 可读）。
    func openFileInNewTab() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Open File")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // R2-15：sheet 异步（runModal 冻结整个 app）。
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            tabManager.addTab(
                url: url.absoluteString,
                javaScriptEnabled: settings.isJavaScriptEnabled,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                autoPlayPolicy: settings.autoPlayPolicy,
                newTabPosition: settings.newTabPosition
            )
        }
    }

    /// Bookmarks ▸ Add to Reading List：当前页入阅读列表（去重）。
    func addToReadingList() {
        guard let tab = tabManager.selectedTab,
              let url = tab.browser.webView.url?.absoluteString ?? (tab.urlString.isEmpty ? nil : tab.urlString),
              !tab.isOnNewTabPage else { return }
        let title = tab.browser.pageTitle.isEmpty ? url : tab.browser.pageTitle
        if !readingListStore.items.contains(where: { $0.url == url }) {
            readingListStore.add(title: title, url: url)
        }
        withAnimation(.overlaySpring) { actionToast = StatusBarToast(
            icon: "book.read",
            text: String(localized: "Added to Reading List")
        ) }
    }

    /// 模式切换后重配 Agent 工具面（v0.8.23）：专注模式指向内嵌浏览面板，
    /// 其余模式回到本窗口。
    private func reconfigureAgentSurface(for mode: AppUsageMode) {
        aiSession.configure(with: effectiveAgentSurface())
    }

    /// 工具目标规则（v0.8.23）：专注 → 内嵌面板；混合 → 用户窗口的会话默认
    /// 指向 Agent 角色窗口；其余 → 本窗口。
    private func effectiveAgentSurface() -> any BrowserToolSurface {
        let base = WindowToolSurface(app: appState, tabManager: tabManager)
        switch usageMode.mode {
        case .agentFocus:
            return WindowToolSurface(app: appState,
                                     tabManager: AgentPaneManager.shared.ensure())
        case .hybrid:
            if WindowRoleRegistry.shared.role(for: tabManager.sessionKey) == .agent {
                return base
            }
            if let agentManager = WindowTargetResolver.agentManager() {
                return ModeAwareToolSurface(base: base, tabManager: agentManager)
            }
            return base
        case .browser:
            return base
        }
    }

    /// Agent ▸ Ask About This Page (⌘⇧A)：让活动会话的 Agent 阅读并
    /// 总结当前页面。
    func askAgentAboutPage() {
        guard let tab = tabManager.selectedTab, !tab.isOnNewTabPage else { return }
        let url = tab.browser.webView.url?.absoluteString ?? tab.urlString
        aiSession.sendMessage("请阅读当前页面（\(url)）并总结要点。")
        showAgentPanel = true
    }

    func toggleBookmark() {
        guard let added = b.toggleBookmark() else { return }
        withAnimation(.overlaySpring) { actionToast = StatusBarToast(
            icon: "bookmark.fill",
            text: added ? String(localized: "Bookmark Added") : String(localized: "Bookmark Removed")
        ) }
    }

    // MARK: - Profile switching (0.2.10)

    /// Switches this window's browsing persona. New tabs use the profile's
    /// isolated data store; existing tabs are NOT retroactively changed.
    func switchProfile(to profileID: UUID?) {
        windowContext.setProfile(profileID)
        appState.applyProfile(profileID)
    }

    // MARK: - 标签拖出/拖回（0.2.13 提前）

    /// 标签拖动开始：监视鼠标位置，拖出自窗口边界即撕出为新窗口。
    func beginTearOutWatch(for tab: Tab) {
        guard let window = hostingWindow else { return }
        let sourceFrame = window.frame.insetBy(dx: -16, dy: -16)
        let startLocation = NSEvent.mouseLocation
        tearOutTimer?.invalidate()
        // Timer 在主线程调度（Timer.scheduledTimer 默认当前 run loop），
        // 闭包直接同步执行即可，无需跨线程捕获。
        tearOutTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { timer in
            let mouse = NSEvent.mouseLocation
            // 已松手 → 放弃（落点没出窗口，保持原状）
            guard NSEvent.pressedMouseButtons & 1 == 1 else { timer.invalidate(); return }
            // 需要明显拖出（>60pt 位移且离开窗口），防误触
            guard hypot(mouse.x - startLocation.x, mouse.y - startLocation.y) > 60 else { return }
            guard !sourceFrame.contains(mouse) else { return }
            timer.invalidate()
            tearOut(tab: tab)
        }
    }

    /// 撕出：暂存标签 → 从本窗移除 → 开新窗口接纳。
    func tearOut(tab: Tab) {
        let newSessionID = UUID()
        guard let window = hostingWindow else { return }
        tabGroupStore.removeTabFromAll(tab.id)
        TabTransfer.stage(tab, for: newSessionID)
        tabManager.moveOut(tab)
        if tabManager.tabs.isEmpty {
            window.close()
        }
        openWindow(id: "main", value: newSessionID)
    }

    /// 拖回：把其他窗口的标签并入本窗口指定位置。
    func transferIn(fromSession sourceSession: UUID, tabID: UUID, index: Int?) {
        guard sourceSession != sessionID,
              let source = TabSessionCoordinator.shared.manager(forSession: sourceSession),
              let tab = source.tabs.first(where: { $0.id == tabID }) else { return }
        tabGroupStore.removeTabFromAll(tabID)
        source.moveOut(tab)
        if let index {
            tabManager.insert(tab, at: index)
            tabManager.selectTab(at: index)
        } else {
            tabManager.absorb(tab)
            tabManager.selectTab(at: tabManager.tabs.count - 1)
        }
    }

    /// ⌘S / File ▸ Save Page: captures the current page as a webarchive into
    /// the download folder, recorded as a completed download row.
    func savePage() {
        b.savePage(for: tabManager.selectedTab) { outcome in
            switch outcome {
            case .saved:
                self.actionToast = StatusBarToast(
                    icon: "arrow.down.doc.fill",
                    text: String(localized: "Page Saved")
                )
            case .failed(let message):
                self.actionToast = StatusBarToast(
                    icon: "exclamationmark.triangle.fill",
                    text: message
                )
            }
        }
    }
    func inspectElement() { b.inspectElement() }

    func toggleDevTools() {
        showDevToolsPanel.toggle()
        b.toggleDevMode()
    }

    func loadHome(for tab: Tab) { b.loadHome(for: tab) }

    /// 会话恢复编排入口（onAppear 与激活自愈共用；v0.8.8 从 onAppear 抽出）。
    /// 零标签窗口才动作——SessionRestore 内部各分支幂等（本窗口会话恢复/
    /// 采纳最近会话/兜底新标签），重复调用不会重复开页。
    private func restoreSessionIfNeeded() {
        guard tabManager.tabs.isEmpty else { return }
        if sessionID == nil { sessionID = UUID() }
        if let restored = SessionRestore.run(
            for: tabManager,
            context: .init(
                tabManager: tabManager,
                appState: appState,
                settings: settings,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker,
                existingSessionID: sessionID,
                onStartupNotice: { message in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        actionToast = StatusBarToast(
                            icon: "arrow.counterclockwise.circle",
                            text: message
                        )
                    }
                },
                openFreshTab: { b.openFreshTab() },
                openStartupURLs: { urls in
                    // 启动页集/主页（v0.7.19）：逐个开标签，末条自然成为选中。
                    for url in urls {
                        tabManager.addTab(
                            url: url,
                            incognito: false,
                            javaScriptEnabled: settings.isJavaScriptEnabled,
                            contentBlocker: contentBlocker,
                            videoAdBlocker: videoAdBlocker,
                            autoPlayPolicy: settings.autoPlayPolicy,
                            newTabPosition: .end
                        )
                    }
                },
                openWindowForRestore: {
                    // 多窗口恢复（v0.8.0 崩溃 / v0.8.52 正常退出同样走这里）：
                    // 新窗带全新 UUID，由 SessionRestore 认领 pending key
                    // （不是这个 UUID 自己的会话）。
                    openWindow(id: "main", value: UUID())
                }
            )
        ) {
            sessionID = restored.sessionID
            windowContext.sessionKey = restored.sessionKey
            // frame 还原由窗口标记（AgentWindowTitleMarker）在拿到真实
            // NSWindow 后执行——这里只绑定身份，不碰几何（v0.8.52）。
        }
    }

    func navigateToURL(_ input: String, for tab: Tab) { b.navigateToURL(input, for: tab) }

    func showFindBar() {
        findString = ""
        findSnippet = ""
        findHasMatch = false
        findMatchCount = 0
        findCurrentIndex = 0
        isFindBarVisible = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            isFindFocused = true
        }
    }

    func hideFindBar() {
        isFindBarVisible = false
        findString = ""
        findSnippet = ""
        findHasMatch = false
        findMatchCount = 0
        findCurrentIndex = 0
        if let tab = tabManager.selectedTab {
            let target = ReaderTargetCore.findTarget(
                isReadingMode: tab.browser.isReadingMode,
                readerReady: tab.browser.readerController.isReady,
                hasPage: !tab.isOnNewTabPage)
            switch target {
            case .reader:
                tab.browser.readerController.clearFind()
            case .page:
                tab.browser.webView.evaluateJavaScript(WebView.wholeWordClearJS(),
                                                       completionHandler: nil)
            case .none:
                break
            }
        }
        NSApp.mainWindow?.makeFirstResponder(nil)
    }

    private func resetFindState() {
        findHasMatch = false
        findMatchCount = 0
        findCurrentIndex = 0
        findSnippet = ""
    }

    /// 应用 Reader 查找结果（FindBar 状态；整词不支持时回退标准查找）。
    private func applyReaderFind(_ outcome: ReaderFindOutcome?) {
        guard let outcome else { return }
        if outcome.unsupportedWholeWord {
            findWholeWord = false
            performFindAll()
            return
        }
        findMatchCount = outcome.count
        findHasMatch = outcome.hasMatch
        findCurrentIndex = max(0, outcome.currentIndex)
        findSnippet = outcome.snippet
    }

    /// 整词查找的统一入口（index = 目标序号；负数/越界按环形处理）。
    private func runWholeWordFind(index: Int) {
        guard let tab = tabManager.selectedTab, !findString.isEmpty else { return }
        let js = WebView.wholeWordFindJS(query: findString,
                                         caseSensitive: findCaseSensitive,
                                         index: index)
        tab.browser.webView.evaluateJavaScript(js) { value, _ in
            guard let result = value as? [String: Any] else { return }
            if result["unsupported"] as? Bool == true {
                DispatchQueue.main.async {
                    // 系统不支持 CSS Highlight：撤掉开关，走 WebKit 普通查找。
                    findWholeWord = false
                    performFindAll()
                }
                return
            }
            let count = (result["count"] as? NSNumber)?.intValue ?? 0
            let current = (result["index"] as? NSNumber)?.intValue ?? 0
            let snippet = (result["snippet"] as? String) ?? ""
            DispatchQueue.main.async {
                findMatchCount = count
                findHasMatch = count > 0
                findCurrentIndex = current >= 0 ? current : 0
                findSnippet = snippet
            }
        }
    }

    func performFindAll() {
        guard let tab = tabManager.selectedTab, !findString.isEmpty else {
            resetFindState()
            return
        }
        let readerTarget = ReaderTargetCore.findTarget(
            isReadingMode: tab.browser.isReadingMode,
            readerReady: tab.browser.readerController.isReady,
            hasPage: !tab.isOnNewTabPage)
        switch readerTarget {
        case .reader:
            let query = findString
            let caseSensitive = findCaseSensitive
            let wholeWord = findWholeWord
            Task { @MainActor in
                let outcome = await tab.browser.readerController.find(
                    query: query, caseSensitive: caseSensitive,
                    wholeWord: wholeWord, backwards: false, wraps: false,
                    startFresh: true)
                guard findString == query else { return }
                applyReaderFind(outcome)
            }
            return
        case .none:
            resetFindState()
            return
        case .page:
            break
        }
        if findWholeWord {
            runWholeWordFind(index: 0)
            return
        }
        let config = WKFindConfiguration()
        config.wraps = false
        config.caseSensitive = findCaseSensitive
        tab.browser.webView.find(findString, configuration: config) { result in
            findHasMatch = result.matchFound
            if result.matchFound {
                findCurrentIndex = 0
            }
        }
        tab.browser.webView.evaluateJavaScript(
            WebView.findCountJS(query: findString, caseSensitive: findCaseSensitive)) { value, _ in
            if let count = value as? Int {
                DispatchQueue.main.async {
                    findMatchCount = count
                }
            }
        }
        tab.browser.webView.evaluateJavaScript(
            WebView.findSnippetJS(query: findString, caseSensitive: findCaseSensitive)) { value, _ in
            DispatchQueue.main.async {
                findSnippet = (value as? String) ?? ""
            }
        }
    }

    func performFindNext() {
        guard let tab = tabManager.selectedTab, !findString.isEmpty else { return }
        let readerTarget = ReaderTargetCore.findTarget(
            isReadingMode: tab.browser.isReadingMode,
            readerReady: tab.browser.readerController.isReady,
            hasPage: !tab.isOnNewTabPage)
        switch readerTarget {
        case .reader:
            let query = findString
            let caseSensitive = findCaseSensitive
            let wholeWord = findWholeWord
            Task { @MainActor in
                let outcome = await tab.browser.readerController.find(
                    query: query, caseSensitive: caseSensitive,
                    wholeWord: wholeWord, backwards: false, wraps: true,
                    startFresh: false)
                guard findString == query else { return }
                applyReaderFind(outcome)
            }
            return
        case .none:
            resetFindState()
            return
        case .page:
            break
        }
        if findWholeWord {
            runWholeWordFind(index: findCurrentIndex + 1)
            return
        }
        let config = WKFindConfiguration()
        config.wraps = true
        config.caseSensitive = findCaseSensitive
        tab.browser.webView.find(findString, configuration: config) { result in
            findHasMatch = result.matchFound
            if result.matchFound && findMatchCount > 0 {
                findCurrentIndex = (findCurrentIndex + 1) % findMatchCount
            }
        }
    }

    func performFindPrevious() {
        guard let tab = tabManager.selectedTab, !findString.isEmpty else { return }
        let readerTarget = ReaderTargetCore.findTarget(
            isReadingMode: tab.browser.isReadingMode,
            readerReady: tab.browser.readerController.isReady,
            hasPage: !tab.isOnNewTabPage)
        switch readerTarget {
        case .reader:
            let query = findString
            let caseSensitive = findCaseSensitive
            let wholeWord = findWholeWord
            Task { @MainActor in
                let outcome = await tab.browser.readerController.find(
                    query: query, caseSensitive: caseSensitive,
                    wholeWord: wholeWord, backwards: true, wraps: true,
                    startFresh: false)
                guard findString == query else { return }
                applyReaderFind(outcome)
            }
            return
        case .none:
            resetFindState()
            return
        case .page:
            break
        }
        if findWholeWord {
            runWholeWordFind(index: findCurrentIndex - 1)
            return
        }
        let config = WKFindConfiguration()
        config.backwards = true
        config.wraps = true
        config.caseSensitive = findCaseSensitive
        tab.browser.webView.find(findString, configuration: config) { result in
            findHasMatch = result.matchFound
            if result.matchFound && findMatchCount > 0 {
                findCurrentIndex = (findCurrentIndex - 1 + findMatchCount) % findMatchCount
            }
        }
    }

    func zoomTab(by delta: Double) { b.zoom(by: delta) }

    func zoomTab(to value: Double) { b.zoom(to: value) }

    func printPage() { b.printPage() }

    func startScreenshot() { b.startScreenshot(saveFolder: settings.screenshotFolder) }

    func startScreenshotWindow() { b.startWindowScreenshot(saveFolder: settings.screenshotFolder) }

    func pinClipboardImage() { b.pinClipboardImage() }

    func startGIFRecording(fps: Int) { b.startGIFRecording(fps: fps) }

    /// 讲解视频入口（右键/命令面板/工具菜单共用）：把任务交给 Agent。
    func makeExplainerVideo() { ExplainerComposer.shared.handOffToAgent() }

    func refreshMediaQueries(for tab: Tab) { b.refreshMediaQueries(for: tab) { mediaQueries = $0 } }

    func captureResponsiveScreenshot(for tab: Tab) { b.captureResponsiveScreenshot(for: tab) }

    func captureFullPage() { b.captureFullPage() }

    func captureFullPagePNG() { b.captureFullPagePNG(saveFolder: settings.screenshotFolder) }

    func captureFullPageToBooks() { b.captureFullPageToBooks() }

    func subscribeToFeed(_ url: String) {
        b.subscribeToFeed(url)
    }

    func openFeedArticle(_ url: String) {
        b.openFeedArticle(url)
    }

    func togglePictureInPicture() { b.togglePictureInPicture() }
}


/// 按窗口角色写 NSWindow.title（v0.8.24）。SwiftUI 的 WindowGroup 没有
/// 按角色改标题的 API；这里在视图挂上窗口后写一次，并在恢复完成后补两次
/// （sessionKey 是在 ContentView.onAppear 的恢复流程里才写上的）。
private struct AgentWindowTitleMarker: NSViewRepresentable {
    let title: String
    let isAgentWindow: () -> Bool
    let sessionKey: () -> String?

    final class Coordinator {
        var task: Task<Void, Never>?
        /// 每个 sessionKey 的 frame 只还原一次（key 在恢复流程里会从临时
        /// UUID 变成采纳的会话 key——变化后补一次即可，不反复 setFrame）。
        var framedKeys: Set<String> = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        schedule(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        schedule(view, coordinator: context.coordinator)
    }

    private func schedule(_ view: NSView, coordinator: Coordinator) {
        // 角色是在 ContentView.onAppear 的恢复流程里才写上的，且 SwiftUI 不会
        // 因此重绘——所以这里轮询到成功为止（最多 6 秒），只写一次。
        coordinator.task?.cancel()
        coordinator.task = Task { @MainActor in
            // 5 分钟窗口内持续校正（SwiftUI 在状态变化时会重设窗口标题）。
            for _ in 0..<1200 {
                if let window = view.window {
                    // 所有窗口都登记（diag/Peek 需要），agent 角色额外写标题。
                    let key = sessionKey()
                    WindowSurfaceRegistry.shared.register(window, sessionKey: key)
                    // 多窗口位置还原（v0.8.52）：拿到真实 NSWindow 后按快照
                    // 设置一次 frame（补开的窗口用排定值，首窗用它会话里存的）。
                    if let key, !key.isEmpty, !coordinator.framedKeys.contains(key) {
                        if let pending = TabSessionCoordinator.shared
                            .pendingRestoreFrame(for: key) {
                            coordinator.framedKeys.insert(key)
                            WindowFrameRestorer.apply(window: window, sessionKey: key,
                                                      frame: pending.frame,
                                                      cascade: pending.cascade)
                        } else if let frame = TabSessionCoordinator.shared
                            .storedFrame(for: key) {
                            coordinator.framedKeys.insert(key)
                            WindowFrameRestorer.apply(window: window, sessionKey: key,
                                                      frame: frame)
                        }
                    }
                    let agent = isAgentWindow()
                    if agent, window.title != title {
                        window.title = title
                    }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}

/// 播放器沉浸（本地视频「播放模式」）时的 chrome 收放 gate。
/// **为什么是个子视图**：ContentView 只观察 windowContext→manager 链，Tab 级
/// 变化不会让它重算 body——判定必须放进 @ObservedObject tab 的子视图里才有
/// 响应性（Tab 对 browser 字段是选择性转发，mediaPlayerImmersive 有专属 sink）。
private struct PlayerImmersiveGate<Content: View>: View {
    @ObservedObject var tab: Tab
    @ViewBuilder var content: (Tab) -> Content

    var body: some View {
        if !tab.browser.mediaPlayerImmersive {
            content(tab)
        }
    }
}
