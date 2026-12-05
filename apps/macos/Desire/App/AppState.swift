import Combine
import os
import SwiftUI

/// Global app state container — now a composition root over four domain
/// containers (`BrowsingState`, `AgentState`, `PrivacyState`, `SystemState`).
///
/// Previously this held all ~22 stores flat (a god object / manual service
/// locator). The stores now live on the scoped containers; the accessors
/// below forward to them so existing call sites (`appState.bookmarkStore`,
/// ...) keep working unchanged.
///
/// `hasRestoredSession` is the only non-store state here — a non-persistent
/// flag set by the first window's `onAppear` to gate session restore.
///
/// Note: this type is intentionally NOT a `BrowserToolSurface`. Tool
/// surfaces are per-window (`WindowToolSurface`) so each AI session acts on
/// its own window's tabs; a shared surface here would target whichever
/// window was last key.
@MainActor
class AppState: ObservableObject {
    /// Process-wide instance (weak, same pattern as `DownloadStore.live`) —
    /// the automation bridge reaches app-shell UI state through it.
    static private(set) weak var live: AppState?

    let browsing: BrowsingState
    let ai: AgentState
    let privacy: PrivacyState
    let system: SystemState
    /// 云同步（书签/快拨/阅读列表/快捷键）。挂在组合根而非域容器：
    /// 一个域横跨 BrowsingState（书签等）与 SystemState（快捷键）。
    let syncStore: SyncStore

    /// Whether the downloads popover is open. Lives here (not in Toolbar
    /// local state) so the automation bridge can open the panel to
    /// screenshot SwiftUI chrome that the webview-only /screenshot misses.
    /// 工作区面板（0.7.13）：命名标签组保存/恢复。
    @Published var showWorkspacesPanel = false
    /// 集中搜索面板（0.7.14）：⌘⇧F 四源同搜。
    @Published var showSearchEverywhere = false
    /// 剪贴板历史面板（v0.8.19 ⌘⇧V）。
    @Published var showClipboardHistory = false

    /// Tracks whether the launch session has been restored. Set to true by
    /// the first window's `onAppear`; subsequent user-opened windows skip
    /// restore and open a fresh tab instead of cloning the saved session.
    /// Non-persistent — resets each app launch.
    var hasRestoredSession = false

    init() {
        let t0 = Date()
        func lap(_ what: String) {
            Log.app.info("launch phase: AppState.\(what, privacy: .public) +\(Int(Date().timeIntervalSince(t0) * 1000), privacy: .public)ms")
            LaunchAudit.mark("AppState.\(what)")
        }
        browsing = BrowsingState()
        lap("BrowsingState")
        ai = AgentState()
        lap("AgentState")
        privacy = PrivacyState()
        system = SystemState()
        lap("SystemState")
        // 凭据域的密码库按需构造（构造要枚举钥匙串属性，不进启动路径）：给 SyncStore
        // 一个取用闭包，而不是在这里把实例造出来。
        let privacyState = privacy
        syncStore = SyncStore(
            bookmarkStore: browsing.bookmarkStore,
            quickDialStore: browsing.quickDialStore,
            readingListStore: browsing.readingListStore,
            historyStore: browsing.historyStore,
            shortcutStore: system.keyboardShortcutStore,
            settings: system.settings,
            agentPreferenceStore: ai.preference,
            passwordStore: { privacyState.passwordStore }
        )
        lap("SyncStore")
        // 墓碑裁剪的累计审计（v0.8.94 件 5）：把每次裁剪的条数按域记进偏好。
        SyncRetentionLog.install()
        remoteControlStore = RemoteControlStore(syncStore: syncStore)
        lap("RemoteControlStore")
        Self.live = self
        lap("live-set")
        // 后台任务（v0.8.39）：恢复残留命令（标 interrupted）+ 补偿已终态
        // 但 watcher 尚未交付的订阅。放在 live 之后，备注能写回会话。
        _ = BackgroundCommandStore.shared
        JobEventCenter.shared.reconcileAtLaunch()
        // 存储健康 + 统一 GC（v0.8.80 批 6）：启动 10s 后一次，之后每日。
        StorageMaintenance.start()
        lap("background-jobs")
        // 恢复上次活跃人物的数据作用域（cookie 隔离由各窗口在
        // 创建标签时经 profileDataStore 各自恢复）。
        let saved = AppPrefs.defaults.string(forKey: "desire.activeProfile")
            .flatMap(UUID.init(uuidString:))
        if saved != nil, ProfileStore.shared.profile(for: saved) != nil {
            ProfileStore.shared.activeProfileID = saved
            browsing.bookmarkStore.applyScope(profileID: saved)
            browsing.historyStore.applyScope(profileID: saved)
            browsing.quickDialStore.applyScope(profileID: saved)
        }
        lap("profile-restore")
        // 云同步：已登录才生效（内部自延迟 + 定时器，不占启动路径）。
        ClipboardHistoryStore.shared.startPolling()
        BackupScheduler.start()
        // 端上语义索引：加载已有分片 + 错峰增量构建（不占启动路径）。
        SemanticIndexStore.shared.start()
        // Spotlight 索引：错峰首建（数据源变更由语义索引的防抖回调顺带触发）。
        SpotlightIndexer.start()
        syncStore.startAutoSync()
        lap("startAutoSync")
        FeedFetcher.shared.startTimer()
        lap("feedTimer")
        // 密钥单条目后台预读：Keychain 授权窗可能延迟/隐藏，绝不能在启动
        // 主线程同步等它（2026-10-22 实测主线程卡在 SecItemCopyMatching）。
        Task { await AppSecretsVault.shared.preload() }
        // 使用模式（v0.8.23）：混合模式在首窗就绪后补开 Agent 窗口；专注模式
        // 无需额外窗口（工作台在首窗内覆盖）。角色随 pendingRole 交给 SessionRestore。
        if AppModeStore.shared.mode == .hybrid {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                AppModeCoordinator.ensureAgentWindow()
            }
        }
        // 定时下载：应用关闭期间到点的任务在首个 tick 补跑。
        DownloadScheduler.shared.start()
        // 批量下载断点续传：上次未完成的批次放回队列（内部异步，不占启动路径）。
        BatchMediaExportStore.shared.restoreIfNeeded()
        // 插件 background 运行时：启用且带 backgroundCode 的插件起常驻宿主
        //（内部异步加载；后续增/改/启停经 PluginStore.onPluginsChanged 对账）。
        PluginBackgroundRuntime.shared.syncAll()
        // 远程控制：开关开着且已登录才连中继。
        remoteControlStore.startIfEnabled()
        // 匿名归因：首启事件只上报一次（默认开、可在运营页关闭；不发 PII）。
        GrowthReporter.shared.reportFirstLaunchIfNeeded()
    }

    // MARK: - Forwarding accessors
    // Preserve the flat API existing consumers expect; each delegates to the
    // owning scoped container.

    // Browsing
    var bookmarkStore: BookmarkStore { browsing.bookmarkStore }
    var historyStore: HistoryStore { browsing.historyStore }
    let remoteControlStore: RemoteControlStore
    var downloadStore: DownloadStore { browsing.downloadStore }
    var quickDialStore: QuickDialStore { browsing.quickDialStore }
    var readingListStore: ReadingListStore { browsing.readingListStore }
    var tabGroupStore: TabGroupStore { browsing.tabGroupStore }
    var searchHistoryStore: SearchHistoryStore { browsing.searchHistoryStore }

    // AI
    var conversationStore: ConversationStore { ai.conversationStore }
    var aiPreference: AgentPreferenceStore { ai.preference }

    // Privacy
    var contentBlocker: ContentBlockerStore { privacy.contentBlocker }
    var passwordStore: PasswordStore { privacy.passwordStore }
    var formAutofillStore: FormAutofillStore { privacy.formAutofillStore }
    var permissionStore: PermissionStore { privacy.permissionStore }
    var elementBlockStore: ElementBlockStore { privacy.elementBlockStore }
    var videoAdBlocker: VideoAdBlocker { privacy.videoAdBlocker }
    var privacyModeStore: PrivacyModeStore { privacy.privacyModeStore }
    var safeBrowsingStore: SafeBrowsingStore { privacy.safeBrowsingStore }

    // System
    var settings: Settings { system.settings }
    var siteSettingsStore: SiteSettingsStore { system.siteSettingsStore }
    var devToolsStore: DevToolsStore { system.devToolsStore }
    var pluginStore: PluginStore { system.pluginStore }

    // MARK: - Session persistence wiring

    /// Records the active window's TabManager as the session-persistence
    /// target. Called on window creation and again whenever the window
    /// becomes key (WindowChromeGuard.onBecomeKey). AI tools no longer ride
    /// this pointer — see `WindowToolSurface`.
    func attach(tabManager: TabManager) {
        TabSessionCoordinator.shared.setActive(tabManager)
    }

    /// Profiles 闭环（0.3.5）：切换活跃人物——cookie 隔离走各窗口的
    /// profileDataStore（窗口自己管），数据作用域（书签/历史/快拨）
    /// 在这里统一切桶。当前人物持久化，重启沿用。
    func applyProfile(_ id: UUID?) {
        ProfileStore.shared.activeProfileID = id
        AppPrefs.defaults.set(id?.uuidString, forKey: "desire.activeProfile")
        bookmarkStore.applyScope(profileID: id)
        historyStore.applyScope(profileID: id)
        quickDialStore.applyScope(profileID: id)
    }
}
