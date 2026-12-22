import AppKit
import SwiftUI
import WebKit
import os

struct Toolbar: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    struct Actions {
        let goBack: () -> Void
        let goForward: () -> Void
        let reload: () -> Void
        let loadHome: () -> Void
        let navigate: (String) -> Void
        let toggleBookmark: () -> Void
        let toggleFullScreen: () -> Void
        let inspectElement: () -> Void
        let suggestionSelect: (AddressSuggestion) -> Void
        let printPage: () -> Void
        let zoomIn: () -> Void
        let zoomOut: () -> Void
        let resetZoom: () -> Void
        let toggleReader: () -> Void
        let captureFullPage: () -> Void
        let captureFullPagePNG: () -> Void
        let captureFullPageToBooks: () -> Void
        let showFeeds: () -> Void
        let subscribeFeed: (String) -> Void
        let captureScreenshot: () -> Void
        let captureScreenshotWindow: () -> Void
        /// 出声标签中心（v0.8.91 件 6）：扬声器菜单的四个动作。
        let jumpToAudioTab: (Tab) -> Void
        let pauseAudioTab: (Tab) -> Void
        let toggleAudioTabMute: (Tab) -> Void
        let pauseAllAudio: () -> Void
        let addToReadingList: (_ title: String, _ url: String) -> Void
        let togglePictureInPicture: () -> Void
        let toggleResponsiveMode: () -> Void
        let toggleTranslate: () -> Void
        let toggleDarkMode: () -> Void
        let toggleSiteAutoPlay: () -> Void
        let organizeTabs: () -> Void
        let undoOrganizeTabs: () -> Void
        /// 按主题整理（一次模型调用）；返回创建的组数，失败原因在
        /// `TabOrganizer.shared.lastError`。
        let organizeTabsByTopic: () async -> Int
        let toggleAgentPanel: () -> Void
        let toggleAgentFloatingPanel: () -> Void
        let toggleDevTools: () -> Void
        let toggleBilingual: () -> Void
        /// 站点控制中心（锁图标弹层）的聚合动作——只含父视图能实现的部分；
        /// 依赖 Toolbar 本地状态的 editFont / 关弹层 由 Toolbar 就地补全。
        let siteControls: SiteControlActions
        /// 把本站 JavaScript 恢复为"跟随全局"（v0.8.95 件 6）。
        let enableSiteJavaScript: () -> Void
    }

    /// 父视图侧的站点控制动作（无 UI 状态依赖）。
    struct SiteControlActions {
        let zoomIn: () -> Void
        let zoomOut: () -> Void
        let zoomReset: () -> Void
        let toggleDarkMode: () -> Void
        let toggleAutoPlay: () -> Void
        let setSiteJavaScript: (Bool) -> Void
        let manageBlocked: () -> Void
        let clearOverrides: () -> Void
        /// 站点动作栏（v0.8.1）。
        let watchPage: () -> Void
        let recordWorkflow: () -> Void
    }

    /// 本站 JavaScript 被显式关闭（v0.8.95 件 6）：地址栏右侧显示 JS 徽标。
    let isSiteJavaScriptDisabled: Bool

    @ObservedObject var tab: Tab
    /// 工具栏布局（v0.8.83）：显示/隐藏 + 右侧一排排序。私有且有默认值，
    /// 不参与 memberwise init。
    @ObservedObject private var toolbarLayout = ToolbarCustomizationStore.shared
    /// 使用模式（v0.9.0 件 3）：非默认模式下在地址区左端显示徽标，点开
    /// 说明 + 切换。首切引导在 ContentView、通知分级在 ProactiveNotificationStore。
    @ObservedObject private var usageMode = AppModeStore.shared
    /// DPP 徽标用（自观察子视图 DPPBadge 消费；Toolbar 本体不观察它——
    /// pageProtocol 变化只影响徽标，不需要整个工具栏重绘）。
    let browserState: BrowserState
    let isReadingMode: Bool
    /// Dark-mode override for the current page (computed by parent from
    /// `siteSettingsStore.darkModeEnabled(for: host)`). Toolbar no longer
    /// observes `SiteSettingsStore` directly — it gets the derived value
    /// when the parent rebuilds it (on URL change or dark-mode toggle).
    let isDarkMode: Bool
    /// 站点自动播放许可（父视图按 host 派生，同 isDarkMode 的传递方式）。
    let isSiteAutoPlayAllowed: Bool
    /// 该标签的双语对照开着与否（父视图从 BilingualReadingService 派生）。
    let isBilingualOn: Bool
    /// Search-engine picker state, derived from `Settings`.
    let searchEngineState: SearchEngineState
    /// Not observed on purpose: the toolbar only CALLS into the model
    /// (move/selected/reset) and never renders its state. Observing it made
    /// every keystroke's suggestion publish re-render the entire toolbar.
    /// The suggestion dropdown (in ContentView's overlay) observes the model.
    let suggestionModel: AddressSuggestionsModel
    let downloadStore: DownloadStore
    let passwordStore: PasswordStore
    /// 同步状态点（v0.7.25 可发现性）：只读 store 的发布状态。
    @ObservedObject var syncStore: SyncStore
    /// 出声标签中心（v0.8.91 件 6）：非空时工具栏右侧出现扬声器菜单。
    @ObservedObject var audioCenter: AudioTabCenter
    /// Dev-tools toggle tint. Passed as a plain Bool (refreshed by the parent
    /// when `toggleDevTools()` flips the panel flag) instead of observing the
    /// whole DevToolsStore — otherwise every console message / network event
    /// from a chatty page would re-render the toolbar.
    let isDevModeEnabled: Bool
    @Binding var isUrlFocused: Bool
    /// 地址栏的**全局** frame —— 候选下拉按它对齐（与容器全局原点相减得相对偏移）。
    @Binding var urlFieldFrame: CGRect
    let actions: Actions
    @Binding var showHistory: Bool
    @Binding var showBookmarks: Bool
    @Binding var showPlugins: Bool
    @Binding var showReadingList: Bool
    @Binding var showElementBlock: Bool
    @Binding var showSearchHistory: Bool
    let openWindow: (String) -> Void
    /// 地址栏多行批量打开（v0.8.31 批次二）：非空 = 待确认的 URL 集。
    @State private var batchURLs: [String] = []

    /// Called on every keystroke in the address field. The parent captures
    /// the stores that `suggestionModel.build` needs (`bookmarkStore`,
    /// `historyStore`, `settings`) so Toolbar doesn't hold them.
    let onTextChange: (String) -> Void
    /// 扩展面板（0.2.17）：插件列表/固定管理 + 固定图标点击运行。
    @ObservedObject var pluginStore: PluginStore
    /// Tab-to-Search（v0.8.6）：输入恰为引擎关键字时返回该关键字（Tab 补成
    /// "kw " 进入搜索模式）；nil = 不是关键字，Tab 走"接受首条建议"。
    var tabToSearch: ((String) -> String?)? = nil
    var onRunPlugin: ((Plugin) -> Void)? = nil
    /// 当前弹 popup 的插件（0.3.3）。
    @State var popupPlugin: Plugin?
    /// Profile 切换器（0.3.5）：人物名录 + 活跃人物 + 切换回调。
    var profiles: [DesireProfile] = []
    var activeProfileID: UUID? = nil
    var onSwitchProfile: ((UUID?) -> Void)? = nil

    /// Derived search-engine state passed in by the parent so Toolbar doesn't
    /// hold `Settings` directly (AGENTS.md: Composites take Props-in/
    /// Callbacks-out, not Stores).
    struct SearchEngineState {
        let currentEngine: SearchEngine
        /// Display name of the engine that would ACTUALLY run a search right
        /// now (a selected custom engine wins over `currentEngine`).
        let effectiveEngineName: String
        let customEngines: [CustomSearchEngine]
        let selectedCustomEngineId: UUID?
        let onSelectEngine: (SearchEngine) -> Void
        let onSelectCustom: (UUID) -> Void
    }

    /// 下载 popover 的展示状态由独立单例持有（v0.7.30）：不再挂在
    /// AppState 的 @Published 上，避免开关面板让整个 ContentView/WebView 重绘。
    @ObservedObject private var downloadsPresentation = DownloadsPresentation.shared
    @Binding var showWorkspaces: Bool
    @State private var showPasswords = false
    @State private var showMoreMenu = false
    @State private var showSecurityInfo = false
    @State private var showOutboundInfo = false
    @State private var showExtensionsPanel = false
    @State private var showWebAppInstall = false
    @State private var showWebApps = false
    @State private var showJobs = false
    @State private var showArtifacts = false
    @State private var showDatasetCollect = false
    @ObservedObject private var playbooks = PlaybookStore.shared
    @State private var runPlaybook: Playbook?
    @State private var showAgentActions = false
    @State private var showTabResources = false
    /// 主题整理的异步结果（一次模型调用；成功/失败都在这里给用户一个交代）。
    @State private var topicOrganizeNote: String?
    /// 站点设置（字体弹层 + 控制中心共用；非观察引用：Toolbar 只把它交给
    /// 弹层构造，不读它的状态——同 downloadStore/passwordStore 的传递方式）。
    let siteSettingsStore: SiteSettingsStore
    /// 站点权限（v0.8.80）：锁弹层的权限编辑与矩阵同源（非观察引用，交给弹层）。
    let permissionStore: PermissionStore
    /// 地址自动填充（v0.8.80 多档案）：站点弹层的"填充地址"菜单。
    let formAutofillStore: FormAutofillStore
    /// 全局自动播放档（父视图传入）：站点控制中心据此解析"生效值"——
    /// 视频平台在"需要用户手势"档下默认豁免，开关不能只看站点覆写。
    let globalAutoPlay: AutoPlayPolicy
    /// 本站拦截规则数（父视图按 host 派生；弹层打开时取当次渲染值）。
    var blockedElementCount: Int? = nil
    @State private var showFontSheet = false
    @State private var fontSheetHost = ""
    /// Cached bookmark-state for the current page, passed from the parent.
    let isBookmarked: Bool
    /// 标签概览切换（v0.8.83 可选按钮；父视图传 ContentView 的 showTabOverview）。
    var onToggleTabOverview: (() -> Void)? = nil
    /// Local editing buffer for the address field. Binding the field directly
    /// to `tab.urlString` (a `@Published` property observed by this view)
    /// created a feedback loop: each keystroke wrote `tab.urlString`, which
    /// fired `tab.objectWillChange`, which re-evaluated `body`, which rebuilt
    /// `URLBarField` and disrupted the NSTextField's field editor mid-edit
    /// (broken input). The local buffer keeps typing off the publish path;
    /// it only commits to `tab.urlString` on submit / paste-and-go, and is
    /// refreshed from the page URL when not actively editing.
    @State private var editingURL: String = ""

    private var zoomPercent: String {
        let pct = Int((tab.browser.pageZoom * 100).rounded())
        return "\(pct)%"
    }

    /// What the address field should show when not actively editing: the
    /// current page URL, or the tab's `urlString` for pages that haven't
    /// committed yet (new tab, in-flight navigation).
    private var displayedURL: String {
        // 内置页面（v0.8.27）：地址栏显示 desire://tools…，不是 webview 里
        // 残留的旧页 URL。
        if tab.isOnToolsPage { return tab.urlString }
        // 查看器挂载中（v0.8.12 表格/图片/zip/文档）：显示文件路径而非
        // webview 里残留的旧页 URL——地址栏要反映"用户当前在看什么"。
        if let path = viewerFilePath { return path }
        if let url = tab.browser.existingWebView?.url?.absoluteString, !url.isEmpty {
            return url
        }
        return tab.isOnNewTabPage ? "" : tab.urlString
    }

    /// 当前挂载的查看器文件路径（nil = 无查看器）。
    private var viewerFilePath: String? {
        tab.browser.pdfViewerURL?.path
            ?? tab.browser.mediaViewerURL?.path
            ?? tab.browser.spreadsheetViewerURL?.path
            ?? tab.browser.imageEditorURL?.path
            ?? tab.browser.archiveViewerURL?.path
            ?? tab.browser.jsonViewerURL?.path
            ?? tab.browser.presentationViewerURL?.path
            ?? tab.browser.documentViewerURL?.path
    }

    var body: some View {
        HStack(spacing: 12) {
            navGroup
            urlBarGroup
            if toolbarLayout.isVisible(.zoom) { zoomButton }
            // Chrome 式扩展：固定的插件图标在拼图按钮左侧（缩放与 Agent 之间）。
            pinnedPluginsRow
            if toolbarLayout.isVisible(.extensions) { extensionsButton }
            if toolbarLayout.isVisible(.syncStatus) {
                SyncStatusIndicator(store: syncStore)
            }
            trailingButtons
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.bottom, 6)
        .background(.bar)
        .popover(isPresented: $showPasswords) {
            PasswordPanel(passwordStore: passwordStore)
        }
        .sheet(isPresented: $showFontSheet) {
            SiteFontSheet(host: fontSheetHost, store: siteSettingsStore) {
                // 改一项立即重注入（不用刷新）。
                SiteFontApplier.apply(to: tab.browser.webView, host: fontSheetHost, store: siteSettingsStore)
            }
        }
        .sheet(isPresented: $showWebApps) {
            WebAppsPanel()
        }
        .sheet(isPresented: $showJobs) {
            JobsPanel()
        }
        .sheet(isPresented: $showArtifacts) {
            ArtifactsPanel()
        }
        .sheet(isPresented: $showDatasetCollect) {
            DatasetCollectSheet()
        }
        .sheet(item: $runPlaybook) { playbook in
            PlaybookRunSheet(playbook: playbook) { prompt in
                AgentScheduler.shared.deliveryTarget?
                    .sendMessage(prompt, recordHistory: false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openJobsPanel)) { _ in
            showJobs = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .desireDismissPanelsForTermination)) { _ in
            showPasswords = false
            showFontSheet = false
            showWebApps = false
            showJobs = false
            showArtifacts = false
            showDatasetCollect = false
            runPlaybook = nil
            showAgentActions = false
            showTabResources = false
            showWebAppInstall = false
            showExtensionsPanel = false
            showSecurityInfo = false
            showOutboundInfo = false
            showMoreMenu = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .openArtifactsPanel)) { _ in
            showArtifacts = true
        }
        .sheet(isPresented: $showAgentActions) {
            AgentActionsPanel()
        }
        .sheet(isPresented: $showTabResources) {
            if let manager = TabSessionCoordinator.shared.activeTabManager {
                TabResourceCenterSheet(manager: manager)
            }
        }
        .sheet(isPresented: $showWebAppInstall) {
            if let url = tab.browser.webView.url {
                WebAppInstallSheet(url: url, suggestedName: tab.browser.pageTitle,
                                   webView: tab.browser.webView)
            }
        }
        .alert(String(localized: "Open All in Tabs?"), isPresented: Binding(
            get: { !batchURLs.isEmpty },
            set: { if !$0 { batchURLs = [] } })) {
            Button(String(localized: "Open %lld Tabs").replacingOccurrences(
                of: "%lld", with: "\(batchURLs.count)")) {
                for urlString in batchURLs {
                    TabSessionCoordinator.shared.activeTabManager?.addTab(url: urlString)
                }
                batchURLs = []
            }
            Button(String(localized: "Cancel"), role: .cancel) { batchURLs = [] }
        } message: {
            Text(batchURLs.prefix(3).map { URL(string: $0)?.host ?? $0 }.joined(separator: "\n"))
        }
        .alert(String(localized: "Organize Tabs by Topic"),
               isPresented: Binding(
                get: { topicOrganizeNote != nil },
                set: { if !$0 { topicOrganizeNote = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { topicOrganizeNote = nil }
        } message: {
            Text(topicOrganizeNote ?? "")
        }
        .onChange(of: searchEngineState.currentEngine) { _, _ in
            refreshSuggestionsForEngineChange()
        }
        .onChange(of: searchEngineState.selectedCustomEngineId) { _, _ in
            refreshSuggestionsForEngineChange()
        }
        .onChange(of: isUrlFocused) { _, focused in
            // **聚焦时不要播种缓冲**：未聚焦期间 `.onChange(of: displayedURL)` 已经把它
            // 同步成当前 URL，所以播种本来是多余的；而聚焦通知是**晚一帧**到的
            // （NSViewRepresentable 里同步置位会报 "Publishing changes from within view
            // updates"，见 URLBarField），于是"点进来马上一打字"时，这一帧的播种会把刚
            // 打的字覆盖回 URL —— 用户实测到的就是"输入马上被清空 / 建议闪一下"。
            guard !focused else { return }
            suggestionModel.reset()
            // Leaving edit mode: revert to the page URL. Submit/escape
            // handlers already committed or reverted as needed; this
            // covers the click-away case.
            editingURL = displayedURL
        }
        .onAppear {
            editingURL = displayedURL
        }
        // When the page navigates (and the field is not focused), keep the
        // address field in sync with the new URL.
        .onChange(of: displayedURL) { _, value in
            if !isUrlFocused { editingURL = value }
        }
    }

    /// 导航组与地址栏共享高度，保持工具栏的视觉基线一致。
    private static let inputRowHeight: CGFloat = 30

    // MARK: - Nav Group

    private var navGroup: some View {
        HStack(spacing: 10) {
            BackForwardButton(direction: .back, browser: tab.browser, canGo: tab.canGoBack, action: actions.goBack)
            BackForwardButton(direction: .forward, browser: tab.browser, canGo: tab.canGoForward, action: actions.goForward)
            CapsuleButton(systemName: tab.isLoading ? "xmark" : "arrow.clockwise", action: {
                if tab.isLoading { tab.stopUserLoad() } else { actions.reload() }
            }, help: tab.isLoading ? "Stop" : "Reload")
            if toolbarLayout.isVisible(.home) {
                CapsuleButton(systemName: "house", action: actions.loadHome, help: "Home")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.inputRowHeight)
        .background(
            // 导航组要"有边界"（v0.9.2 件 16）：旧版用 controlBackgroundColor，
            // 在 `.bar` 材质上与底色完全相同（深色下都是 0.146），胶囊看不见，
            // 左边的视觉边界退化成第一个图标（距窗口 28pt），而右侧最后一个
            // 按钮的图标距右边只有 ~13pt——用户报"前进后退左边距和右边距不一致"。
            // 与地址栏（v0.8.95 同款修法）统一：浅填充 + 细描边，左缘落在 12pt。
            Capsule()
                .fill(Color.primary.opacity(0.06))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                )
        )
    }

    // MARK: - URL Bar Group

    /// 使用模式徽标（v0.9.0 件 3）：非默认模式才出现；点开说明 + 切换菜单。
    private var usageModeBadge: some View {
        Menu {
            ForEach(AppUsageMode.allCases, id: \.self) { mode in
                Button {
                    usageMode.setMode(mode)
                } label: {
                    Text(usageMode.mode == mode ? "✓ \(mode.title)" : mode.title)
                }
            }
            Divider()
            Text(usageMode.mode.detail)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: usageMode.mode == .agentFocus
                      ? "brain.head.profile" : "rectangle.split.2x1")
                    .imageScale(.small)
                Text(usageMode.mode == .agentFocus
                     ? String(localized: "Workspace") : String(localized: "Hybrid"))
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(appAccent)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(usageMode.mode.title + " — " + usageMode.mode.detail)
    }

    private var urlBarGroup: some View {
        HStack(spacing: 4) {
            if usageMode.mode != .browser { usageModeBadge }
            if (tab.browser.effectiveProtocol?.profile ?? "").lowercased() == "checkout" {
                Image(systemName: "cart.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
                    .help(String(localized: "Checkout page — orders require your confirmation. Amount and merchant come from the page's declared order summary; this is not a security certification."))
                    .accessibilityLabel(Text("Checkout page"))
            }
            let outboundActions = (tab.browser.effectiveProtocol?.actions ?? []).filter {
                ($0.effects ?? "").lowercased() == "outbound" && $0.name != "place-order"
            }
            if !outboundActions.isEmpty {
                Button { showOutboundInfo.toggle() } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
                .help(String(localized: "This page declares outbound actions — sending requires confirmation; this is not a security certification."))
                .accessibilityLabel(Text("Outbound actions"))
                .popover(isPresented: $showOutboundInfo, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Outbound actions"))
                            .font(.system(size: 12, weight: .semibold))
                        Text(String(localized: "This page can send messages, submit forms or publish. Desire asks before every send."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(outboundActions.map(\.name), id: \.self) { name in
                            Text("• " + name)
                                .font(.system(size: 10.5, design: .monospaced))
                        }
                    }
                    .padding(12)
                    .frame(width: 260, alignment: .leading)
                }
            }
            Button {
                showSecurityInfo.toggle()
            } label: {
                // 混合内容（0.2.15）：https 页面引用 http 子资源时锁换警告
                // 三角——连接是加密的，但页面完整性存疑。
                let mixed = tab.browser.mixedContentTotal > 0
                Image(systemName: mixed
                      ? "exclamationmark.triangle.fill"
                      : (tab.browser.isSecure ? "lock.fill" : "lock.open"))
                    .foregroundStyle(mixed
                                     ? Color.orange
                                     : (tab.browser.isSecure ? Color.secondary : Color.orange))
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .help(tab.browser.mixedContentTotal > 0
                  ? "Connection Secure · Mixed Content (\(tab.browser.mixedContentTotal) insecure resources)"
                  : (tab.browser.isSecure ? "Connection Secure" : "Connection Not Secure"))
            .popover(isPresented: $showSecurityInfo) {
                // v0.9.20：弹层内容（安全检查 + 站点设置 + 权限 + 站点动作 + 本站
                // Agent + 底部清理）实测 916pt 高，超过弹层可用高度后**底部被
                // 直接裁掉**（「清除本站覆盖/清除本站数据」点不到，用户实测）。
                // 改为可滚动并限高：所有行都能滚到，弹层不再吃掉半行。
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        SecurityInfoView(trust: tab.browser.isSecure ? tab.browser.serverTrust : nil,
                                         host: tab.browser.existingWebView?.url?.host ?? "",
                                         mixedContentTotal: tab.browser.mixedContentTotal,
                                         mixedContentScripts: tab.browser.mixedContentScripts)
                        if let webView = tab.browser.existingWebView,
                           let host = webView.url?.host, !host.isEmpty, !tab.isOnNewTabPage {
                            Divider()
                            SiteControlsView(
                                host: host,
                                dataStore: webView.configuration.websiteDataStore,
                                store: siteSettingsStore,
                                permissionStore: permissionStore,
                                autofillStore: formAutofillStore,
                                globalAutoPlay: globalAutoPlay,
                                pageZoom: tab.browser.pageZoom,
                                blockedCount: blockedElementCount ?? 0,
                                popupBlocks: tab.browser.popupBlocks,
                                tabID: tab.id,
                                undoPageEdit: {
                                    Task { @MainActor in
                                        _ = await BrowserToolProvider.undoPageEditBothWorlds(
                                            webView, steps: 1)
                                    }
                                },
                                redoPageEdit: {
                                    Task { @MainActor in
                                        _ = await BrowserToolProvider.redoPageEditBothWorlds(
                                            webView, steps: 1)
                                    }
                                },
                                currentURL: webView.url?.absoluteString,
                                isReaderActive: isReadingMode,
                                actions: SiteControlsView.Actions(
                                    zoomIn: actions.siteControls.zoomIn,
                                    zoomOut: actions.siteControls.zoomOut,
                                    zoomReset: actions.siteControls.zoomReset,
                                    toggleDarkMode: actions.siteControls.toggleDarkMode,
                                    toggleAutoPlay: actions.siteControls.toggleAutoPlay,
                                    setSiteJavaScript: actions.siteControls.setSiteJavaScript,
                                    editFont: {
                                        fontSheetHost = host
                                        showFontSheet = true
                                    },
                                    manageBlocked: {
                                        showSecurityInfo = false
                                        actions.siteControls.manageBlocked()
                                    },
                                    clearOverrides: actions.siteControls.clearOverrides,
                                    toggleReader: actions.toggleReader,
                                    fillAddress: { id in
                                        let script = formAutofillStore.fillScript(for: id)
                                        // dom-tools（__desireFillProfile）在 agent 隔离世界，页面世界没有。
                                        webView.evaluateJavaScript(
                                            script, in: nil, in: WebView.agentToolWorld,
                                            completionHandler: nil)
                                    },
                                    fillCard: { id in
                                        guard let script = PaymentCardStore.shared.fillScript(for: id) else { return }
                                        webView.evaluateJavaScript(
                                            script, in: nil, in: WebView.agentToolWorld,
                                            completionHandler: nil)
                                    },
                                    setSiteMuted: { muted in
                                        siteSettingsStore.setMuted(muted, for: host)
                                        tab.audioMuted = muted
                                    },
                                    setSiteAdBlockExempt: { exempt in
                                        siteSettingsStore.setAdBlockExempt(exempt, for: host)
                                    },
                                    setSiteAutoBilingual: { enabled in
                                        siteSettingsStore.setAutoBilingual(enabled, for: host)
                                        if enabled,
                                           !BilingualReadingService.shared.isOn(tabID: tab.id) {
                                            BilingualReadingService.shared.toggleInterlinear(
                                                webView: webView, tabID: tab.id,
                                                preference: AppState.live?.aiPreference)
                                        }
                                    },
                                    watchPage: actions.siteControls.watchPage,
                                    recordWorkflow: actions.siteControls.recordWorkflow))
                        }
                    }
                    .padding(16)
                    .frame(width: 352, alignment: .leading)
                }
                .frame(maxHeight: 600)
            }

            URLBarField(
                text: $editingURL,
                isFocused: $isUrlFocused,
                accent: NSColor(appAccent),
                onSubmit: {
                    // Enter commits the keyboard-highlighted suggestion. Row
                    // 0 IS the typed-text action ("go to X" / "search for
                    // X"), so a fresh list commits what was typed; an empty
                    // list falls back to raw navigation.
                    // P1-7：防抖窗口内列表可能是上一次击键的代次——只有
                    // 归属当前输入才采用，否则按原文裸导航。
                    if suggestionModel.ownsCurrentInput(from: editingURL),
                       let selected = suggestionModel.selected() {
                        actions.suggestionSelect(selected)
                    } else {
                        let target = editingURL
                        tab.urlString = target
                        actions.navigate(target)
                    }
                },
                onPasteAndGo: {
                    if let str = NSPasteboard.general.string(forType: .string) {
                        // 多行 URL → 批量确认（≥2 行才触发；单行走原导航）。
                        let batch = URLBatch.parse(str)
                        if !batch.isEmpty {
                            batchURLs = batch
                            return
                        }
                        editingURL = str
                        tab.urlString = str
                        actions.navigate(str)
                    }
                },
                onMoveSelection: { delta in
                    // 列表非空时把 ↑/↓ 交给候选下拉（`isUrlFocused` 修好后它真的会显示，
                    // 见 URLBarField 的注释）；为空则交还文本域移动光标。
                    guard !suggestionModel.isEmpty else { return false }
                    suggestionModel.moveSelection(by: delta)
                    return true
                },
                onTabCompletion: { reverse in
                    guard !reverse else { return false }
                    // Tab-to-Search 优先于"接受首条建议"（同 Chrome：关键字
                    // 刚打完时 Tab 是进入搜索模式，不是补全候选）。
                    if let keyword = tabToSearch?(editingURL) {
                        editingURL = keyword + " "
                        return true
                    }
                    guard !suggestionModel.isEmpty else { return false }
                    if let first = suggestionModel.suggestion(at: 0) {
                        editingURL = first.url
                        return true
                    }
                    return false
                },
                onEscape: {
                    suggestionModel.reset()
                    isUrlFocused = false
                    // Restore the field to the current page URL on escape.
                    editingURL = displayedURL
                },
                onTextChange: { newValue in
                    onTextChange(newValue)
                }
            )
            .frame(minWidth: 80, maxWidth: .infinity)
            .layoutPriority(1)

            if isSiteJavaScriptDisabled {
                Button {
                    actions.enableSiteJavaScript()
                } label: {
                    Text("JS")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .foregroundStyle(.orange)
                        .background(Capsule().fill(.orange.opacity(0.18)))
                }
                .buttonStyle(.plain)
                .help("JavaScript is disabled for this site — click to re-enable")
            }

            if !isUrlFocused {
                HoverIcon(systemName: isReadingMode ? "doc.text.fill" : "doc.text", action: actions.toggleReader, disabled: tab.isOnNewTabPage, help: isReadingMode ? "Exit Reader Mode" : "Reader Mode")
                    .foregroundStyle(isReadingMode ? appAccent : .secondary)

                HoverIcon(systemName: isBookmarked ? "bookmark.fill" : "bookmark", action: actions.toggleBookmark, disabled: tab.isOnNewTabPage, help: isBookmarked ? "Remove Bookmark" : "Bookmark This Page")
                    .foregroundStyle(isBookmarked ? appAccent : .secondary)
            }

            searchEngineButton
        }
        .padding(.horizontal, 10)
        .frame(height: Self.inputRowHeight)
        .background(
            // v0.8.95：输入框要"看得出来"。旧版用 controlBackgroundColor，在
            // `.bar` 材质上两种主题里几乎同色（用户反馈"背景没了"）——改成
            // 跟随主题的浅填充 + 细描边：浅色下淡灰、深色下淡白，都看得见。
            Capsule()
                .fill(isUrlFocused ? appAccent.opacity(0.06) : Color.primary.opacity(0.06))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isUrlFocused ? appAccent.opacity(0.65) :
                            tab.isIncognito ? Color.purple.opacity(0.35) :
                            Color.primary.opacity(0.12), lineWidth: isUrlFocused ? 1.5 : 0.5)
                )
                .animation(.transitionNormal, value: isUrlFocused)
        )
        // 量的是**这个胶囊**（用户眼里的"输入栏"）而不是里面那个 16pt 高的文本框，
        // 候选下拉据此对齐：同宽、同起点、紧贴下沿。
        .onGeometryChange(for: CGRect.self) { proxy in
            // 用**全局**坐标测，再在 SelectedTabContent 里减去容器自身的全局原点：
            // 差值不依赖"命名坐标空间是否解析成功"，比直接测相对偏移稳。
            proxy.frame(in: .global)
        } action: { frame in
            if frame != urlFieldFrame { urlFieldFrame = frame }
        }
        .layoutPriority(1)
    }

    /// 引擎切了但输入框里已经有查询词时，建议列表还是旧引擎解析出的 URL；
    /// 直接回车会打开旧引擎。重跑一次 onTextChange（用当前 Settings）把
    /// 第 0 行换成新引擎——不需要等重启/重输。
    private func refreshSuggestionsForEngineChange() {
        guard isUrlFocused else { return }
        let query = editingURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        onTextChange(editingURL)
    }

    private var searchEngineButton: some View {
        let state = searchEngineState
        return Menu {
            // Native Toggle in a menu gets the system checkmark. A Button with
            // an HStack + SF Symbol silently drops the image in macOS menus —
            // that is why the current engine had no visible selection.
            ForEach(SearchEngine.allCases, id: \.self) { engine in
                Toggle(engine.rawValue, isOn: Binding(
                    get: {
                        state.selectedCustomEngineId == nil
                            && state.currentEngine == engine
                    },
                    set: { selected in
                        if selected { state.onSelectEngine(engine) }
                    }))
            }
            Divider()
            ForEach(state.customEngines) { engine in
                Toggle(engine.name, isOn: Binding(
                    get: { state.selectedCustomEngineId == engine.id },
                    set: { selected in
                        if selected { state.onSelectCustom(engine.id) }
                    }))
            }
            if state.customEngines.isEmpty {
                Text("No custom engines")
                    .foregroundStyle(.secondary)
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .imageScale(.small)
        }
        .menuStyle(.borderlessButton)
        .frame(width: 20)
        .help("Search Engine: \(state.effectiveEngineName)")
    }

    // MARK: - Zoom Button

    private var zoomButton: some View {
        Button {
            actions.resetZoom()
        } label: {
            Text(zoomPercent)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 22)
        }
        .buttonStyle(.plain)
        .help("Zoom Level — Click to reset to 100%")
    }

    // MARK: - Trailing Buttons

    /// 插件图标：优先扩展包自带 PNG（R2 归一），缺省回退 SF Symbol。
    /// 右下角角标 = chrome.action.setBadgeText（扩展会话态）。
    private func pluginIconView(_ plugin: Plugin) -> AnyView {
        let base: AnyView
        if let data = plugin.iconPNG, let image = NSImage(data: data) {
            base = AnyView(
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle()))
        } else {
            base = AnyView(
                Image(systemName: plugin.toolbarIcon)
                    .font(.system(size: 12))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle()))
        }
        guard let badge = pluginStore.badges[plugin.id], !badge.isEmpty else {
            return base
        }
        return AnyView(base.overlay(alignment: .bottomTrailing) {
            Text(badge)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 2.5)
                .frame(minWidth: 10, minHeight: 10)
                .background(Capsule().fill(Color.red))
                .offset(x: 6, y: 5)
        })
    }

    @ViewBuilder
    private var pinnedPluginsRow: some View {
        let pinned = pluginStore.plugins.filter { $0.isEnabled && $0.isPinned }
        if !pinned.isEmpty {
            HStack(spacing: 2) {
                ForEach(pinned) { plugin in
                    Button {
                        if plugin.popupHTML != nil {
                            popupPlugin = plugin
                        } else {
                            onRunPlugin?(plugin)
                        }
                    } label: {
                        pluginIconView(plugin)
                            .font(.system(size: 12))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(plugin.popupHTML != nil
                          ? "\(plugin.name) (popup)"
                          : "Run \"\(plugin.name)\" on this page")
                    .popover(item: $popupPlugin, arrowEdge: .bottom) { pl in
                        ExtensionPopupWebView(plugin: pl)
                    }
                }
            }
        }
    }

    /// 拼图按钮 + 扩展面板：全部插件列表（启用开关 + 固定开关）。
    private var extensionsButton: some View {
        Button {
            showExtensionsPanel = true
        } label: {
            Image(systemName: "puzzlepiece")
                .font(.system(size: 12))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Extensions")
        .popover(isPresented: $showExtensionsPanel) {
            extensionsPanel
        }
    }

    private var extensionsPanel: some View {
        VStack(spacing: 0) {
            if pluginStore.plugins.isEmpty {
                Text("No plugins installed")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                ForEach(Array(pluginStore.plugins.enumerated()), id: \.element.id) { index, plugin in
                    HStack(spacing: 10) {
                        pluginIconView(plugin)
                            .font(.system(size: 12))
                            .foregroundStyle(plugin.isEnabled ? appAccent : .secondary)
                            .frame(width: 22, height: 22)
                            .background(
                                Circle().fill(appAccent.opacity(plugin.isEnabled ? 0.12 : 0.05))
                            )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(plugin.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(plugin.isEnabled ? .primary : .secondary)
                            if !plugin.description.isEmpty {
                                Text(plugin.description)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        // 固定：钉住后图标常驻工具栏。
                        Button {
                            pluginStore.togglePin(plugin.id)
                        } label: {
                            Image(systemName: plugin.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 11))
                                .foregroundStyle(plugin.isPinned ? appAccent : .secondary)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .help(plugin.isPinned ? "Unpin from toolbar" : "Pin to toolbar")
                        // 启用开关。
                        Toggle("", isOn: Binding(
                            get: { plugin.isEnabled },
                            set: { pluginStore.setEnabled(plugin.id, $0) }
                        ))
                        .labelsHidden()
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(minHeight: 40)
                    if index < pluginStore.plugins.count - 1 {
                        Divider()
                    }
                }
            }
            Divider()
            HStack {
                Spacer()
                Button {
                    showExtensionsPanel = false
                    showPlugins = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 10, weight: .medium))
                        Text("Manage Plugins")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(appAccent.opacity(0.18)))
                    .foregroundStyle(appAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 300)
    }

    /// DPP 徽标：当前页声明了 Desire Page Protocol 时可见（自观察 BrowserState，
    /// 协议解析完成/导航清空都会驱动显隐）。可点开 popover：本站声明概览 +
    /// 事件档位快捷切换 + 提示注入开关——站点支持 DPP 时就地引导开启体验。
    private struct DPPBadge: View {
        @ObservedObject var state: BrowserState
        @ObservedObject private var hub = PageEventHub.shared
        @ObservedObject private var config = DPPConfigStore.shared
        /// 适配器清单也是徽标的依据：只带下载规则、没有视图/动作的适配器（外挂适配最常见
        /// 的形态）此前永远不显示——"网页适配了 DPP，按钮旁边却什么都没有"（2026-11-26 实测）。
        @ObservedObject private var adapterStore = DPPAdapterStore.shared
        @State private var showsPopover = false
        let accent: Color

        /// 当前页的 host（事件档位是 per-site 的）。
        private var host: String {
            state.webView.url?.host?.lowercased() ?? ""
        }

        /// 本站匹配的适配器（页面没有原生声明也算"适配了 DPP"）。
        private var matchedAdapter: DPPAdapter? {
            guard let url = state.webView.url else { return nil }
            return adapterStore.adapter(for: url)
        }

        var body: some View {
            if state.effectiveProtocol != nil || matchedAdapter != nil {
                Button {
                    showsPopover.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 9, weight: .semibold))
                        Text("DPP")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(showsPopover ? accent.opacity(0.14) : .clear)
                            .overlay(Capsule().stroke(accent.opacity(0.55), lineWidth: 1))
                    )
                    .contentShape(Rectangle())
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .help(matchedAdapter.map { "本站有 DPP 适配器「\($0.name)」— 点击查看与配置" }
                      ?? "此页面声明了 Desire Page Protocol — 点击查看与配置")
                .popover(isPresented: $showsPopover, arrowEdge: .bottom) {
                    DPPBadgePopover(
                        host: host,
                        protocolView: state.effectiveProtocol,
                        adapter: matchedAdapter,
                        hub: hub,
                        config: config,
                        accent: accent
                    )
                }
            }
        }
    }

    /// 徽标 popover：就地引导——本站声明概览、事件档位（per-site）快捷
    /// 三选、提示注入开关。细粒度配置在 设置 → AI → DPP 协议。
    private struct DPPBadgePopover: View {
        let host: String
        let protocolView: DesireProtocol?
        /// 本站匹配的适配器（可能只带下载规则）。
        let adapter: DPPAdapter?
        @ObservedObject var hub: PageEventHub
        @ObservedObject var config: DPPConfigStore
        let accent: Color

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                if let adapter {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("站点适配器：\(adapter.name)")
                            .font(.system(size: 11, weight: .semibold))
                        Text(adapterSummary(adapter))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                }
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(accent)
                    Text("DPP")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    if let profile = protocolView?.profile {
                        Text(profile)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(accent.opacity(0.14)))
                    }
                    Spacer()
                }
                Text(summaryLine)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Divider()

                if !host.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("本站事件档位（\(host)）")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { hub.mode(for: host) },
                            set: { hub.setMode($0, for: host) }
                        )) {
                            Text("关闭").tag(PageEventPolicy.modeOff)
                            Text("草稿").tag(PageEventPolicy.modeDraft)
                            Text("全自动").tag(PageEventPolicy.modeAuto)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                        .labelsHidden()
                        Text("全自动 = 页面事件直接唤醒智能体并行动（敏感动作仍会询问）")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    Toggle(isOn: Binding(
                        get: { config.promptHints },
                        set: { config.setPromptHints($0) }
                    )) {
                        Text("在工具结果中注入 DPP 提示")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                Divider()
                Text("更多配置：设置 → AI → DPP 协议")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(width: 280)
        }

        /// 适配器摘要：绑定的站点/路径 + 下载规则（有的话）。
        private func adapterSummary(_ adapter: DPPAdapter) -> String {
            var parts = ["站点 \(adapter.hosts.joined(separator: ", "))"]
            if !adapter.pathPrefixes.isEmpty { parts.append("路径 \(adapter.pathPrefixes.joined(separator: "、"))") }
            if let rules = adapter.download {
                var facts: [String] = []
                switch rules.perPageRule {
                case .one: facts.append("每页 1 部")
                case .many: facts.append("每页多部")
                case nil: break
                }
                facts.append("每路 \(rules.connections ?? DPPDownloadRules.defaultConnections) 连接")
                if let engine = rules.enginePreference { facts.append("方式 \(engine.rawValue)") }
                if !facts.isEmpty { parts.append("下载规则：" + facts.joined(separator: " · ")) }
            }
            return parts.joined(separator: "；")
        }

        private var summaryLine: String {
            guard let dpp = protocolView else {
                return adapter != nil ? "本站有 DPP 适配器" : ""
            }
            var parts: [String] = []
            if !dpp.views.isEmpty { parts.append("视图 \(dpp.views.count)") }
            if !dpp.actions.isEmpty { parts.append("动作 \(dpp.actions.count)") }
            if !dpp.events.isEmpty { parts.append("事件 \(dpp.events.count)") }
            return parts.isEmpty ? "该页声明了协议" : parts.joined(separator: " · ")
        }
    }

    /// 右侧一排的可选按钮（v0.8.83）：顺序来自 `toolbarLayout`，默认值
    /// 与旧布局一致（Agent → DevTools → Downloads）。
    @ViewBuilder
    private func optionalButton(_ item: ToolbarItem) -> some View {
        switch item {
        case .agent:
            Button { actions.toggleAgentFloatingPanel() } label: {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Agent (Floating Window)")
            .accessibilityLabel(Text("Agent (Floating Window)"))

        case .devTools:
            Button { actions.toggleDevTools() } label: {
                Image(systemName: "ladybug")
                    .font(.system(size: 12))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isDevModeEnabled ? appAccent : .primary)
            .help("Developer Tools")
            .accessibilityLabel(Text("Developer Tools"))

        case .downloads:
            DownloadButton(store: downloadStore,
                           showDownloads: $downloadsPresentation.isPresented)

        case .bookmarks:
            optionalIconButton("bookmark", label: "Bookmarks") { showBookmarks = true }

        case .readingList:
            optionalIconButton("text.book.closed", label: "Reading List") {
                showReadingList = true
            }

        case .share:
            optionalIconButton("square.and.arrow.up", label: "Share") {
                shareCurrentPage()
            }

        case .reader:
            optionalIconButton("book", label: "Reader") { actions.toggleReader() }

        case .tabOverview:
            if let onToggleTabOverview {
                optionalIconButton("square.grid.2x2", label: "Tab Overview") {
                    onToggleTabOverview()
                }
            }

        case .home, .zoom, .extensions, .syncStatus:
            EmptyView()
        }
    }

    private func optionalIconButton(_ systemName: String, label: String,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey(label)))
        .accessibilityLabel(Text(LocalizedStringKey(label)))
    }

    private var trailingButtons: some View {
        HStack(spacing: 6) {
            // 有标签在出声才出现（不占固定槽位、不改默认布局）。
            if !audioCenter.audible.isEmpty {
                SpeakerMenu(center: audioCenter, actions: SpeakerMenu.Actions(
                    jump: actions.jumpToAudioTab,
                    pause: actions.pauseAudioTab,
                    toggleMute: actions.toggleAudioTabMute,
                    pauseAll: actions.pauseAllAudio))
            }
            DPPBadge(state: browserState, accent: appAccent)
            ForEach(toolbarLayout.visibleOrder()) { item in
                optionalButton(item)
            }

            Button {
                showMoreMenu = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .rotationEffect(.degrees(90))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("More")
            .accessibilityLabel("More")
            .popover(isPresented: $showMoreMenu, arrowEdge: .top) {
                // 30+ 项的溢出菜单（v0.7.29 用户反馈）：固定 VStack 在 14 寸屏上
                // 会超出屏幕。按可见高度封顶并让内容滚动；高屏一屏放下，矮屏可滚。
                // 宽度/行高/分组由 moreMenuContent 统一（不再是裸 Label 堆）。
                ScrollView(.vertical) {
                    moreMenuContent
                }
                .scrollIndicators(.visible)
                .frame(width: 300, height: moreMenuHeight)
            }

            if !profiles.isEmpty {
                profileMenu
            }
        }
    }

    /// Profile 头像切换器（0.3.5）：活跃人物色圈 + Default 人形。
    private var profileMenu: some View {
        Menu {
            Button(activeProfileID == nil ? "✓ Default" : "Default") {
                onSwitchProfile?(nil)
            }
            ForEach(profiles) { profile in
                Button(activeProfileID == profile.id
                       ? "✓ \(profile.name)"
                       : profile.name) {
                    onSwitchProfile?(profile.id)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(activeProfileColor)
                    .frame(width: 20, height: 20)
                Image(systemName: "person.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.95))
            }
        }
        .menuStyle(.borderlessButton)
        .frame(width: 24)
        .help("Profile")
        .accessibilityLabel(Text("Profile"))
    }

    private var activeProfileColor: Color {
        guard let active = profiles.first(where: { $0.id == activeProfileID }) else {
            return Color.secondary.opacity(0.55)
        }
        return desireColor(named: active.colorName)
    }

    // MARK: - More Menu

    /// 溢出菜单最大高度：可见高度的 ~2/3（14 寸屏约 540pt），至少 320pt。
    private var moreMenuHeight: CGFloat {
        let visible = NSScreen.main?.visibleFrame.height ?? 800
        return min(560, max(320, visible * 0.68))
    }

    private var moreMenuContent: some View {
        VStack(spacing: 1) {
            if !playbooks.playbooks.isEmpty {
                moreMenuSection("Do this for me") {
                    ForEach(playbooks.playbooks.prefix(6)) { playbook in
                        moreMenuItem("Do: \(playbook.name)", "book.pages") {
                            runPlaybook = playbook
                        }
                    }
                }
            }
            moreMenuSection("Browse") {
                moreMenuItem("History", "clock.arrow.circlepath", shortcut: "⌘Y") { showHistory = true }
                moreMenuItem("Bookmarks", "bookmark") { showBookmarks = true }
                moreMenuItem("Search History", "magnifyingglass") { showSearchHistory = true }
                moreMenuItem("Passwords", "key.fill") { showPasswords = true }
                moreMenuItem("Downloads", "arrow.down.circle") {
                    downloadsPresentation.isPresented = true
                }
                moreMenuItem("Organize Tabs", "square.grid.3x3") { actions.organizeTabs() }
                moreMenuItem("Tab Resources…", "gauge.with.dots.needle.33percent") { showTabResources = true }
                moreMenuItem("Organize Tabs by Topic…", "sparkles") {
                    Task { @MainActor in
                        let count = await actions.organizeTabsByTopic()
                        if count > 0 {
                            topicOrganizeNote = String(localized: "Created \(count) topic group(s). Undo with “Undo Organize Tabs”.")
                        } else {
                            topicOrganizeNote = TabOrganizer.shared.lastError
                                ?? String(localized: "No topic groups were created.")
                        }
                    }
                }
                moreMenuItem("Undo Organize Tabs", "arrow.uturn.backward") { actions.undoOrganizeTabs() }
            }
            moreMenuSection("Collections") {
                moreMenuItem("Workspaces", "square.stack.3d.up") { showWorkspaces = true }
                moreMenuItem("Reading List", "bookmark.slash") { showReadingList = true }
                moreMenuItem("Plugins", "applescript", shortcut: "⇧⌘P") { showPlugins = true }
                moreMenuItem("Element Blocker", "eye.slash") { showElementBlock = true }
            }
            moreMenuSection("This Page") {
                moreMenuItem(isBookmarked ? "Remove Bookmark" : "Bookmark This Page",
                             isBookmarked ? "bookmark.slash" : "bookmark.fill",
                             shortcut: "⌘D") { actions.toggleBookmark() }
                    .disabled(tab.isOnNewTabPage)
                moreMenuItem("Add to Reading List", "bookmark.slash") {
                    let url = tab.browser.webView.url?.absoluteString ?? tab.urlString
                    let title = tab.browser.pageTitle
                    actions.addToReadingList(title, url)
                }
                .disabled(tab.isOnNewTabPage)
                moreMenuItem("Dark Mode", isDarkMode ? "moon.circle.fill" : "moon.circle") {
                    actions.toggleDarkMode()
                }
                .disabled(tab.isOnNewTabPage)
                moreMenuItem("Page Font…", "textformat.size") {
                    fontSheetHost = tab.browser.webView.url?.host ?? ""
                    showFontSheet = true
                }
                .disabled(tab.isOnNewTabPage)
                moreMenuItem(isSiteAutoPlayAllowed ? "Site Auto-Play On" : "Site Auto-Play Off",
                             isSiteAutoPlayAllowed ? "play.circle.fill" : "play.circle") {
                    actions.toggleSiteAutoPlay()
                }
                .disabled(tab.isOnNewTabPage)
                moreMenuItem("Picture in Picture", "pip") { actions.togglePictureInPicture() }
                    .disabled(tab.isOnNewTabPage)
                moreMenuItem("Share…", "square.and.arrow.up") { shareCurrentPage() }
                    .disabled(tab.isOnNewTabPage)
                moreMenuItem("Page Share Card", "rectangle.on.rectangle.angled") {
                    Task { await generateShareCard() }
                }
                .disabled(tab.isOnNewTabPage)
                moreMenuItem("Install as Web App…", "square.grid.2x2") {
                    showWebAppInstall = true
                }
                .disabled(tab.isOnNewTabPage)
            }
            moreMenuSection("View") {
                moreMenuItem("Zoom In", "plus.magnifyingglass", shortcut: "⌘=") { actions.zoomIn() }
                moreMenuItem("Zoom Out", "minus.magnifyingglass", shortcut: "⌘-") { actions.zoomOut() }
                moreMenuItem("Reset Zoom", "1.magnifyingglass", shortcut: "⌘0") { actions.resetZoom() }
                moreMenuItem("Print…", "printer", shortcut: "⌘P") { actions.printPage() }
                moreMenuItem("Full Page PNG…", "photo.on.rectangle", shortcut: "⌃⇧⌘5") { actions.captureFullPagePNG() }
                moreMenuItem("Full Page PDF…", "photo.on.rectangle.angled") { actions.captureFullPage() }
                moreMenuItem("Save PDF to Books", "books.vertical") { actions.captureFullPageToBooks() }
                moreMenuItem("Feeds…", "antenna.radiowaves.left.and.right") { actions.showFeeds() }
                if let feedURL = tab.browser.discoveredFeedURL {
                    moreMenuItem("Subscribe to this site", "plus.circle.dashed") {
                        actions.subscribeFeed(feedURL)
                    }
                }
                moreMenuItem("Screenshot Region…", "crop", shortcut: "⇧⌘5") { actions.captureScreenshot() }
                moreMenuItem("Screenshot Window…", "macwindow", shortcut: "⌃⇧⌘6") { actions.captureScreenshotWindow() }
            }
            moreMenuSection("Tools") {
                moreMenuItem("Translate…", "translate") { actions.toggleTranslate() }
                moreMenuItem(isBilingualOn ? "Bilingual Reading On" : "Bilingual Reading",
                             isBilingualOn ? "character.book.closed.fill" : "character.book.closed") {
                    actions.toggleBilingual()
                }
                .disabled(tab.isOnNewTabPage)
                moreMenuItem("Safari Web Inspector", "ladybug", shortcut: "⇧⌘I") { actions.inspectElement() }
                moreMenuItem("DevTools Panel (Beta)", "hammer", shortcut: "⇧⌘D") { actions.toggleDevTools() }
                moreMenuItem("Responsive Design Mode", "rectangle.on.rectangle", shortcut: "⇧⌘M") {
                    actions.toggleResponsiveMode()
                }
                moreMenuItem("Full Screen", "arrow.up.left.and.arrow.down.right", shortcut: "⌃⌘F") {
                    actions.toggleFullScreen()
                }
            }
            moreMenuSection("App") {
                moreMenuItem("Web Apps…", "square.stack") { showWebApps = true }
                moreMenuItem("Jobs…", "square.stack.3d.up") { showJobs = true }
                moreMenuItem("Collect Table…", "tablecells") { showDatasetCollect = true }
                moreMenuItem("Agent Actions…", "clock.arrow.circlepath") { showAgentActions = true }
                moreMenuItem("Agent", "wand.and.stars") { actions.toggleAgentPanel() }
                moreMenuItem("Preferences…", "gearshape", shortcut: "⌘,") { openWindow("settings") }
            }
        }
        .padding(.vertical, 6)
    }

    private func moreMenuSection<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 3)
            content()
        }
    }

    private func moreMenuItem(
        _ titleKey: LocalizedStringKey,
        _ icon: String,
        shortcut: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        MoreMenuRow(titleKey: titleKey, icon: icon, shortcut: shortcut) {
            showMoreMenu = false
            action()
        }
    }

    private func shareCurrentPage() {
        guard let url = tab.browser.webView.url else { return }
        let items: [Any] = [url]
        let picker = NSSharingServicePicker(items: items)
        guard let contentView = NSApp.mainWindow?.contentView else { return }
        let rect = NSRect(x: contentView.bounds.midX, y: contentView.bounds.maxY - 100, width: 1, height: 1)
        picker.show(relativeTo: rect, of: contentView, preferredEdge: .minY)
    }

    /// 网页分享卡（v0.7.24）：首屏图 + 标题/域名 + 旁路摘要 → PNG 进下载目录。
    private func generateShareCard() async {
        do {
            let outcome = try await PageShareCardService.generate()
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Share card saved"),
                body: String(localized: "\(outcome.title) — saved to Downloads (\(outcome.width)×\(outcome.height))."),
                tier: .routine)
        } catch {
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Share card failed"),
                body: error.localizedDescription,
                tier: .routine)
        }
    }
}

private struct BackForwardButton: View {
    enum Direction { case back, forward }
    let direction: Direction
    let browser: BrowserState
    let canGo: Bool
    let action: () -> Void

    /// 历史列表**按需读取**（v0.9.19 ①-1）：渲染工具栏时不能为了画右键
    /// 菜单就把懒建标签的 webview 建出来——此前每次 body 求值都会碰
    /// `browser.webView`，启动/切换时给挂起标签打"意外建"fault。
    private var list: [WKBackForwardListItem] {
        guard let webView = browser.existingWebView else { return [] }
        return direction == .back ? webView.backForwardList.backList.reversed()
                                  : webView.backForwardList.forwardList
    }

    private var systemName: String {
        direction == .back ? "chevron.left" : "chevron.right"
    }

    private var help: String {
        direction == .back ? "Back" : "Forward"
    }

    var body: some View {
        CapsuleButton(systemName: systemName, action: action, disabled: !canGo, help: help)
            .contextMenu {
                if list.isEmpty {
                    Text(direction == .back ? "No History" : "No Forward History")
                }
                ForEach(list, id: \.url) { item in
                    Button(item.title ?? item.url.absoluteString) {
                        browser.existingWebView?.go(to: item)
                    }
                }
            }
    }
}

private struct DownloadButton: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: DownloadStore
    @Binding var showDownloads: Bool
    @State private var isHovering = false

    var body: some View {
        Button {
            Log.app.info("DL panel: button click, show=\(showDownloads)")
            showDownloads.toggle()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: store.hasActive ? "arrow.down.circle.fill" : "arrow.down.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(store.hasActive ? appAccent : .primary)
                if store.activeCount > 0 {
                    Text("\(store.activeCount)")
                        .font(.system(size: 9, weight: .bold))
                        .padding(3)
                        .background(appAccent)
                        .foregroundStyle(.white)
                        .clipShape(Circle())
                        .offset(x: 7, y: -7)
                }
            }
            // 24×24 = 工具栏尾部按钮统一规格（wand/ladybug/ellipsis 同）。
            // 曾是 28×28：半宽多 2pt 把下载圆心挤出 + 号正上方（用户实测对不齐）。
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isHovering ? Color(nsColor: .controlBackgroundColor) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Downloads")
        .accessibilityLabel(Text("Downloads"))
        .onHover { isHovering = $0 }
        .popover(isPresented: $showDownloads) {
            DownloadPanel(store: store)
        }
    }
}

/// 工具栏溢出菜单的一行：统一 28pt 高、图标列固定、hover 高亮、快捷键右对齐。
/// 与原生菜单的密度/对齐一致，避免裸 Label 堆出来的"不和谐"。
private struct MoreMenuRow: View {
    @Environment(\.isEnabled) private var isEnabled
    let titleKey: LocalizedStringKey
    let icon: String
    let shortcut: String?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 18, alignment: .leading)
                    .foregroundStyle(isEnabled ? AnyShapeStyle(.secondary)
                                               : AnyShapeStyle(.tertiary))
                Text(titleKey)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                Spacer(minLength: 12)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isHovering && isEnabled ? Color.primary.opacity(0.07) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { isHovering = $0 }
    }
}
