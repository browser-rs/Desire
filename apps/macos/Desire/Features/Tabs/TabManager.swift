import AppKit
import Combine
import os
import SwiftUI
import WebKit

@MainActor
class Tab: ObservableObject {
    let id: UUID
    let browser: BrowserState
    let isIncognito: Bool
    /// 访客窗口标签（v0.9.9 ①-2）：共享窗口的非持久 store，但不写会话。
    let isGuest: Bool
    let guestDataStore: WKWebsiteDataStore?
    /// Container this tab belongs to (nil = default store). Fixed at tab
    /// creation — the data store is baked into the webview configuration.
    let containerID: UUID?
    @Published var urlString = ""
    @Published var isLoading = false

    /// 用户点「停止」（工具栏叉/菜单 ⌘.）：除了 stopLoading，还补两件事——
    /// ① `window.stop()` 文档级中止（掐解析阻塞的脚本请求）；
    /// ② **立即认领已停止态**：对"永不响应的挂死连接"，WebKit 既不会取消
    ///    （实测 32 个 CDN 请求挂十几分钟，stopLoading/window.stop 都不动）
    ///    也不会有任何 didFinish/didFail 回调——不认领的话 isLoading 永远
    ///    停在 true，叉点了"没反应"（用户实测报告，2026-10-15）。认领后
    ///    图标立刻翻回 ↻，挂死页可一键重载重试；若旧加载稍后真收尾，
    ///    回调再置一次 false 也无害。
    func stopUserLoad() {
        browser.webView.stopLoading()
        browser.webView.evaluateJavaScript("window.stop()", completionHandler: nil)
        isLoading = false
    }
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isOnNewTabPage = true
    /// 内置工具页（v0.8.27）：true = 该标签渲染 `desire://tools` 工具集合。
    @Published var isOnToolsPage = false
    /// 工具页当前选中的工具 id（nil = 默认第一个）。
    @Published var toolsPageSelection: String?
    @Published var displayTitle = "新标签页"
    @Published var isPinned = false
    @Published var isSuspended = false
    /// 挂起时长展示（v0.8.19 挂起管理）：suspend 时盖戳、唤醒清除。
    @Published var suspendedAt: Date?
    /// 标签自动刷新（v0.8.20 基础件 1）：nil = 关；挂起的标签不刷。
    @Published var autoRefreshInterval: TimeInterval?
    var lastAutoRefresh = Date()

    /// 档位设置（pill 右键直调；调度在 TabManager.startAutoRefreshScheduler）。
    func setAutoRefresh(_ interval: TimeInterval?) {
        autoRefreshInterval = interval
        lastAutoRefresh = Date()
    }
    @Published var responsiveConfig = ResponsiveConfig()
    var lastAccessed = Date()
    var suppressHistoryOnce = false

    /// Snapshot captured *before* a tab is suspended. `loadHTMLString("")`
    /// destroys the live page (clears `webView.url`, DOM, scroll, form state),
    /// so we must save what's needed to restore it. `interactionState`
    /// preserves back/forward history + page state when available.
    var suspendedURL: URL?
    var suspendedTitle: String?
    var suspendedInteractionState: Data?
    /// 挂起前的滚动位置（URL 重载回退路径用——interactionState 路径由
    /// WebKit 自带恢复；`loadHTMLString("")` 清空页面时 lastScrollY 会被
    /// didStart 归零，所以必须在挂起瞬间抓走）。v0.8.49 批 4。
    var suspendedScrollY: Double = 0
    /// 挂起前的视觉快照（v0.7.4 切换感知优化）：恢复时 `interactionState`
    /// 回灌后 WebKit 重建页面树要 250-350ms（实测探针），期间 webview 是
    /// 白屏——垫这张图淡出，"白屏跳变"变"快照过渡"。恢复完成即置 nil
    /// 释放（挂起为省内存，快照不能常驻）。
    /// 挂起视觉快照（批 3 第 6 件）：改存 **JPEG 压缩数据**（~150KB）——
    /// 此前存解码位图 NSImage（1200px 宽 ≈ 1-4MB/标签），挂 30 个标签就是
    /// 几十 MB 常驻。恢复叠加层显示前才解码（每标签只解一次）。压缩在
    /// 后台队列做（挂起发生在 sweep 路径，不抢主线程）。
    @Published var suspendedSnapshotData: Data?

    /// Capture the current page state so it can survive suspension.
    /// Must be called *before* the page is blanked.
    func captureSuspendedState() {
        browser.suspendedIntentionally = true
        suspendedURL = browser.webView.url ?? URL(string: urlString)
        suspendedTitle = browser.webView.title
        suspendedScrollY = browser.lastScrollY
        if let state = browser.webView.interactionState {
            suspendedInteractionState = try? NSKeyedArchiver.archivedData(
                withRootObject: state,
                requiringSecureCoding: true
            )
        }
        // 现场诊断（v0.9.19 ①-1）：捕获到的地址/状态/滚动是恢复策略的输入，
        // 恢复异常时先看这一行。
        let captureURL = suspendedURL?.absoluteString ?? "nil"
        let captureStateBytes = suspendedInteractionState?.count ?? -1
        let captureScroll = suspendedScrollY
        Log.tabs.info("tab suspend capture: url=\(captureURL, privacy: .public) state=\(captureStateBytes, privacy: .public)B scroll=\(captureScroll, privacy: .public)")
        // 视觉快照：挂起发生在后台 sweep（不在用户操作路径），异步回调
        // 落到本 tab；窗口 <=1200 宽控制位图体积。回调晚于清空也没关系——
        // takeSnapshot 拍的是发起时刻的合成结果。
        browser.webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self, let image else { return }
            let maxW: CGFloat = 1200
            if image.size.width > maxW {
                let ratio = maxW / image.size.width
                image.size = NSSize(width: maxW, height: image.size.height * ratio)
            }
            let scaled = image
            Task.detached(priority: .utility) { [weak self] in
                // JPEG 压缩走后台队列：位图→位图格式→压缩都是 CPU 活，
                // 挂起 sweep 一次可能处理多个标签。
                guard let tiff = scaled.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.45]) else { return }
                let data = jpeg
                Task { @MainActor [weak self] in
                    self?.suspendedSnapshotData = data
                }
            }
        }
    }

    /// Restore the page after suspension.
    ///
    /// v0.9.19 ①-1：恢复方式交给 `TabRestorePolicy` 决定。关键约束——**同一个
    /// 活着的 webview 绝不再回灌 `interactionState`**：挂起时它被
    /// `loadHTMLString("")` 换过文档，恢复期间回灌会让 WebKit 把一条
    /// `DidSameDocumentNavigationForFrameViaJS` 判为无效 IPC 并终止内容进程
    ///（正式版 7 天 25 份 `ExcUserFault` 报告，调用点就是这里）。活视图改走
    /// 它自己的回退项（`go(to:)`），拿不到再 URL 重载；只有新视图
    ///（懒建首建 / 骨架重建 / 启动恢复）才回灌 interactionState。
    func restoreSuspendedState() {
        browser.suspendedIntentionally = false
        browser.contentProcessCrashed = false
        browser.crashAutoReloadSuppressed = false
        // 唤醒入口（批 1B）：unsuspend / SuspendedTabView.reload / 桥自动
        // 唤醒都汇到这里——懒建 webview 的首次创建从此处开始不计"意外建"。
        browser.isWebViewWakeExpected = true
        browser.lastRestoreAt = Date()
        let restoreStart = Date()
        defer { Log.tabs.debug("tabswitch restoreSuspendedState total: \(Date().timeIntervalSince(restoreStart) * 1000, format: .fixed(precision: 1))ms") }
        let live = browser.hasLiveWebView
        let input = TabRestorePolicy.Input(
            hasLiveWebView: live,
            hasInteractionState: suspendedInteractionState != nil,
            suspendedURL: suspendedURL,
            backItemURL: live ? browser.webView.backForwardList.backList.last?.url : nil)
        let mode = TabRestorePolicy.decide(input)
        let restoreURLText = suspendedURL?.absoluteString ?? "nil"
        Log.tabs.info("tabswitch restore policy: \(String(describing: mode), privacy: .public) live=\(live, privacy: .public) url=\(restoreURLText, privacy: .public)")
        var restored = false
        if case .interactionState = mode {
            restored = applyArchivedInteractionState()
        }
        if !restored, case .backItem(let url) = mode {
            restored = goToBackItem(url)
        }
        if !restored,
           let url = suspendedURL ?? browser.webView.url ?? URL(string: urlString),
           !TabRestorePolicy.isBlank(url),
           InternalURLPolicy.shouldLoadInWebView(url.absoluteString) {
            // didStart 会把 lastScrollY 归零，这里先把目标位置交给
            // didFinish 的恢复钩子（WebView.pendingScrollRestore）。
            if suspendedScrollY > 0 { browser.pendingScrollRestore = suspendedScrollY }
            browser.webView.load(URLRequest(url: url))
        }
        suspendedURL = nil
        suspendedTitle = nil
        suspendedInteractionState = nil
        suspendedScrollY = 0
    }

    /// 把归档的 `interactionState` 回灌给**新** webview（活视图不走这里）。
    private func applyArchivedInteractionState() -> Bool {
        guard let data = suspendedInteractionState else { return false }
        do {
            let unarchiveStart = Date()
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
            unarchiver.requiresSecureCoding = true
            let state = unarchiver.decodeObject(of: [NSData.self], forKey: NSKeyedArchiveRootObjectKey)
            Log.tabs.debug("tabswitch unarchive \(data.count)B: \(Date().timeIntervalSince(unarchiveStart) * 1000, format: .fixed(precision: 1))ms")
            guard let state else { return false }
            let applyStart = Date()
            browser.webView.interactionState = state
            Log.tabs.debug("tabswitch apply interactionState: \(Date().timeIntervalSince(applyStart) * 1000, format: .fixed(precision: 1))ms")
            return true
        } catch {
            Log.tabs.error("interactionState decode failed — falling back to reload: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 活视图：回到清空前的那一页（普通回退导航，不碰 interactionState）。
    private func goToBackItem(_ url: URL) -> Bool {
        guard let item = browser.webView.backForwardList.backList.last(where: {
            TabRestorePolicy.equivalent($0.url, url)
        }) else { return false }
        if suspendedScrollY > 0 { browser.pendingScrollRestore = suspendedScrollY }
        let started = browser.webView.go(to: item) != nil
        if started {
            Log.tabs.info("tabswitch restore via back item: \(url.absoluteString, privacy: .public)")
        }
        return started
    }

    private var cancellables = Set<AnyCancellable>()

    /// 统一的缩放落点（v0.7.18）：菜单（⌘+/⌘-/⌘0）/工具栏/智能体工具**全部
    /// 走这里**——双写 state 与 webview，并把**每站缩放**记进站点设置
    /// （下次导航由 didCommit 应用回来；1.0 = 清除站点记录，Chrome 同语义）。
    /// 此前只有工具栏路径记录：菜单/工具改的缩放在下次导航会被 didCommit
    /// 的"应用已存值"直接覆盖回去（看着像"缩放自己弹回去了"）。
    func applyPageZoom(_ zoom: Double, rememberIn store: SiteSettingsStore?) {
        let clamped = min(5.0, max(0.5, zoom))
        browser.pageZoom = clamped
        browser.webView.pageZoom = clamped
        if let store, let host = browser.webView.url?.host, !host.isEmpty {
            store.setZoom(clamped, for: host)
        }
    }

    /// 音频静音状态：**劫持式**（TabAudioControl，0.6.3 升级）——原一次性
    /// `e.muted = true` 会被站点 1.5s 后的取消静音脚本破功（视频站播放器
    /// 惯用手法）；劫持 getter 后站点 set 无效。browser.isMuted 保持同步
    /// 供 TabBar 图标与既有管线（audioState 检测）使用。
    var audioMuted: Bool {
        get { browser.isMuted }
        set {
            browser.isMuted = newValue
            Task { await TabAudioControl.apply(newValue, to: browser.webView) }
        }
    }

    /// 性能快照（0.6.4，右键"复制性能快照"）：代理指标 + 标识，纯文本进剪贴板。
    /// 展示用 URL（批 1B）：渲染路径（标签胶囊/搜索/tooltip）统一走这里——
    /// 挂起标签读 suspend 时快照的 URL，**不碰 webView**（懒建标签会被
    /// 渲染路径击穿，一次渲染建出 N 个 webview）；活标签才读 webView.url。
    var displayURLString: String {
        if isSuspended || !browser.hasLiveWebView {
            return suspendedURL?.absoluteString ?? urlString
        }
        return browser.webView.url?.absoluteString ?? urlString
    }

    var perfSnapshotText: String {
        let url = browser.webView.url?.absoluteString ?? urlString
        return """
        URL: \(url)
        Title: \(displayTitle)
        DOM nodes: \(browser.lastDomNodeCount)
        Long tasks: \(browser.lastLongTaskCount) (total \(browser.lastLongTaskMs)ms)
        Suspended: \(isSuspended)
        """
    }

    /// 是否正在播放音频
    var isPlayingAudio: Bool {
        browser.isPlayingAudio
    }

    init(id: UUID = UUID(), url: String? = nil, incognito: Bool = false, javaScriptEnabled: Bool = true, contentBlocker: ContentBlockerStore? = nil, videoAdBlocker: VideoAdBlocker? = nil, autoPlayPolicy: AutoPlayPolicy = .requireUserAction, containerID: UUID? = nil, profileDataStore: WKWebsiteDataStore? = nil, loadsPage: Bool = true, isGuest: Bool = false, guestDataStore: WKWebsiteDataStore? = nil) {
        self.id = id
        self.isIncognito = incognito
        self.isGuest = isGuest
        self.guestDataStore = guestDataStore
        self.containerID = containerID
        // Profile data store takes precedence over container (profile is a
        // broader isolation boundary than per-tab containers).
        let resolvedDataStore = profileDataStore ?? containerID.flatMap { ContainerStore.shared.dataStore(for: $0) }
        // **按站点自动播放**（2026-10-10）：站点覆写优先于全局策略。Web 公开
        // API 里 mediaTypesRequiringUserActionForPlayback 只能在 webview 创建
        // 时烙进去（逐导航覆写没有公开通道，WKWebpagePreferences 无此属性），
        // 所以算在 Tab 构造这个咽喉点——外链/中键新标签/target=_blank/Agent
        // 开页/会话恢复全走 addTab → 这里，一处挂钩全路径生效。已知边界：
        // 空白新标签里同标签导航到已授权站点不吃覆写（策略已随 webview 定格）。
        // 2026-10-21：视频平台在全局"需要用户手势"档下**默认豁免**（见
        // AutoPlayPolicy.isVideoHost）——否则直开视频详情页只会得到黑屏 +
        // 播放键。用户仍可用站点覆写 .block 或全局 .never 收紧。
        let effectiveAutoPlay: AutoPlayPolicy = {
            guard let host = url.flatMap({ URL(string: $0)?.host }) else { return autoPlayPolicy }
            let override = AppState.live?.siteSettingsStore.autoPlayOverride(for: host)?.rawValue
            return .resolved(global: autoPlayPolicy, host: host, siteOverrideRaw: override,
                             engagement: MediaEngagementStore.shared.isHighEngagement(host))
        }()
        // 批 1B：`loadsPage == false`（恢复期非选中标签）→ 懒建 WebView——
        // BrowserState 只存规格，配置与 webview 推迟到首次唤醒/访问。
        browser = BrowserState(incognito: incognito, javaScriptEnabled: javaScriptEnabled, contentBlocker: contentBlocker, videoAdBlocker: videoAdBlocker, autoPlayPolicy: effectiveAutoPlay, containerDataStore: resolvedDataStore, deferWebView: !loadsPage, devToolsTabID: id, guestDataStore: guestDataStore)
        // 超级拖拽（0.7.13；v0.9.24 ①-1）：handler 无条件挂在每个标签上，
        // 开关由 MouseGestureStore 在回调里判断——打开设置后已有标签立即生效。
        browser.superDragLinkHandler = { urlString in
            guard MouseGestureStore.shared.superDragEnabled else { return }
            guard let urlString else {
                MouseGestureStore.shared.noteNonLinkDragStart()
                return
            }
            MouseGestureStore.shared.noteLinkDragStart(urlString: urlString, at: .zero)
        }
        // DevTools 记录器（0.7.5）：console/network 接收端随 webview 创建
        // 挂上（归属 = 本 tab id），后台标签页也持续记录——此前接收端随
        // SwiftUI 视图挂/卸，转后台即断流。
        // 批 1B：归属与安装移入 BrowserState 的创建点（devToolsTabID 参数）——
        // 恢复期懒建标签在首次唤醒（createWebViewNow）时才武装，这里不再
        // 触碰 webView（否则懒建失效）。手势在 makeWebView 统一设置。
        if let url {
            urlString = url
            // 内置页面（desire://…）由 SwiftUI 渲染，绝不交给 WKWebView：
            // view 未挂载时 navigationDelegate 还是 nil，WebKit 会把 desire://
            // 当成外部 scheme 交给 LaunchServices，拉起 /Applications 的正式版
            //（2026-12-17 实测：跑 video-parity 时正式版被打开 VideoPro）。
            if InternalURLPolicy.shouldLoadInWebView(url) {
                isOnNewTabPage = false
                // loadsPage = false：会话恢复的**非选中**标签用——只记 URL 不发起
                // 加载（挂起态首次 activate 时由 restoreSuspendedState 恢复）。
                // 此前 init 立即 load，N 个标签启动即 N 个并发请求（P0-B）。
                // 批 1B：`loadsPage == false` 的恢复标签连 WebView 骨架也不建
                // （deferWebView）——实测 40 标签省 ~250ms 启动（restoreTabs.ms）。
                if loadsPage, let validURL = URL(string: url) {
                    browser.webView.load(URLRequest(url: validURL))
                }
            }
        }
        browser.$pageTitle
            .sink { [weak self] title in
                self?.displayTitle = title
            }
            .store(in: &cancellables)
        // R2-11：**选择性转发**。此前 browser 的所有 @Published 一律 send 给
        // Tab → TabPillView/SelectedTabContent 全量重算；其中两个高频字段把整层
        // UI 连坐：
        //   • hoveredLinkURL（每掠过一个链接 2 发）——唯一消费者（链接预览条）
        //     已抽成 LinkPreviewBar 子视图，自己观察 BrowserState，不经 Tab；
        //   • detectedMedia（嗅探器每资源一发）——只有桥/工具**拉取式**读取，
        //     无响应式消费者。
        // 其余字段 SelectedTabContent 都响应式依赖（工具栏/进度条/错误页/阅读
        // 模式/选择 AI 浮层…），保留转发。pageTitle 已有专属 sink（displayTitle）。
        browser.$isSecure
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$pageZoom
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$isPlayingAudio
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$isMuted
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$isReadingMode
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$isReaderLoading
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$readerTitle
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$lastError
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$pendingOTPHint
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$pendingDangerousDownload
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$pendingBeforeUnload
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$isPickingElement
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$mixedContentTotal
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$mixedContentScripts
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$serverTrust
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$selectionAI
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        browser.$estimatedProgress
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        // 播放器沉浸（本地视频播放模式）驱动 chrome 收放，需要全链路响应。
        browser.$mediaPlayerImmersive
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }
}

@MainActor
class TabManager: ObservableObject {
    /// 恢复期度量（v0.8.84 批 1A）：一次 `apply(session:)` 的分段计时。
    /// `/diag/startup.restoreTabs` 读取；sinceLaunch 累计（run 数区分多次装载），
    /// last = 最近一次（工作区/Agent 面板装载也会写，启动后立即读桥即启动值）。
    struct RestoreAudit {
        var runs = 0
        var tabs = 0
        var eagerTabs = 0
        var ms = 0
        var eagerMs = 0

        var dictionary: [String: Any] {
            ["runs": runs, "tabs": tabs, "eagerTabs": eagerTabs,
             "ms": ms, "eagerMs": eagerMs]
        }

        mutating func merge(_ other: RestoreAudit) {
            runs += other.runs
            tabs += other.tabs
            eagerTabs += other.eagerTabs
            ms += other.ms
            eagerMs += other.eagerMs
        }
    }

    static private(set) var restoreAuditSinceLaunch = RestoreAudit()
    static private(set) var lastRestoreAudit: RestoreAudit?

    @Published var tabs: [Tab] = []
    @Published var selectedIndex = 0
    /// 出声标签中心（v0.8.91 件 6）：扬声器菜单与媒体键的数据面（随管理器创建）。
    private(set) lazy var audioCenter: AudioTabCenter = AudioTabCenter(tabManager: self)
    /// 分屏浏览（0.2.15）：与选中标签并排显示的第二个标签，nil = 单栏。
    /// 选中标签即主栏；选中分屏对象本身 = 解除分屏（该标签转正为主栏）。
    @Published var splitPartnerID: UUID?
    /// Called when the user closes the last tab — the owning window should
    /// close itself rather than leaving an empty tab bar.
    var onRequestWindowClose: (() -> Void)?
    /// A closed tab's identity for reopen. URL alone loses incognito and
    /// container context — a private tab resurrected as a normal one would
    /// leak its navigation into the persistent cookie store and disk history.
    struct RecentlyClosedTab {
        let url: String
        let isIncognito: Bool
        let containerID: UUID?
    }

    private var recentlyClosed: [RecentlyClosedTab] = []

    /// 最近关闭只读视图（v0.8.11 标签快照恢复面板；新→旧）。
    var recentlyClosedSnapshot: [RecentlyClosedTab] {
        recentlyClosed.reversed()
    }

    /// 按记录恢复任意一条（面板点击；从队列摘除防重复恢复）。
    @discardableResult
    func reopen(record: RecentlyClosedTab,
                javaScriptEnabled: Bool,
                contentBlocker: ContentBlockerStore?,
                videoAdBlocker: VideoAdBlocker?) -> Bool {
        // RecentlyClosedTab 无 id：按 url+container 组合摘除最后一条匹配。
        if let idx = recentlyClosed.lastIndex(where: { $0.url == record.url && $0.containerID == record.containerID }) {
            recentlyClosed.remove(at: idx)
        } else {
            recentlyClosed.removeAll { $0.url == record.url }
        }
        addTab(url: record.url, incognito: record.isIncognito,
               javaScriptEnabled: javaScriptEnabled,
               contentBlocker: contentBlocker,
               videoAdBlocker: videoAdBlocker,
               containerID: record.containerID)
        return true
    }

    /// Records a tab for ⌘⇧T before teardown. webView.url is nil for
    /// suspended tabs (the live page was blanked) — fall back to the tab's
    /// stored URL so every close path records.
    private func recordClosed(_ tab: Tab) {
        let url = tab.browser.webView.url?.absoluteString ?? tab.urlString
        guard !url.isEmpty else { return }
        recentlyClosed.append(RecentlyClosedTab(
            url: url, isIncognito: tab.isIncognito, containerID: tab.containerID
        ))
        if recentlyClosed.count > 20 { recentlyClosed.removeFirst() }
        RecentlyClosedStore.shared.record(
            url: url, title: tab.displayTitle,
            isIncognito: tab.isIncognito, containerID: tab.containerID)
    }
    private var suspendTimer: Timer?
    /// Set by a DispatchSourceMemoryPressure event; consumed by the next
    /// suspendIdleTabs sweep to suspend additional LRU background tabs.
    var memoryPressureActive = false
    /// 进程级内存压力镜像（批 3 第 15 件）：下载闸等非 TabManager 消费方读取。
    nonisolated(unsafe) static var mainMemoryPressureActive = false
    /// Window-level profile data store — new tabs in this window use it.
    /// Set by ContentView when the user switches profiles.
    var profileDataStore: WKWebsiteDataStore?
    /// 访客窗口（v0.9.9 ①-2）：临时 store，所有标签共享；不写会话。
    var isGuest = false
    var guestDataStore: WKWebsiteDataStore?
    var profileID: UUID?
    /// Per-window session storage key (set by ContentView once the window's
    /// value-based session UUID is known). Nil until then: persistence and
    /// restore are no-ops for unkeyed windows.
    var sessionKey: String?
    /// 本窗口新标签的默认容器（v0.8.23）：Agent 窗口 = Agent 专用容器，
    /// 用户窗口 = nil（沿用档案）。显式 containerID 仍然优先。
    var defaultContainerID: UUID?

    init(headless: Bool = false) {
        // Session persistence is process-wide (one shared storage key): each
        // window's TabManager registers with the coordinator instead of
        // running its own timer — the per-window timers used to overwrite
        // the shared key and destroy every other window's tabs.
        // headless（后台 Agent Runner）：不注册、不落盘、不起挂起/内存计时器——
        // 它只是一块离屏工作区，不能污染窗口会话。
        guard !headless else { return }
        TabSessionCoordinator.shared.register(self)
        startSuspendTimer()
        startMemoryPressureMonitor()
    }

    /// System memory pressure events set `memoryPressureActive` so the next
    /// suspend sweep suspends LRU background tabs beyond the time threshold.
    private var memoryPressureSource: DispatchSourceMemoryPressure?

    private func startMemoryPressureMonitor() {
        // v0.7.28：warning 之外补 critical（立即巡检，不等 60s）与 normal
        // （清除标志）。此前只监听 warning 且标志**从不复位**——首次警告后
        // 每次巡检都会把全部后台候选挂起，后台标签越用越少。
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical, .normal], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            // v0.9.19 F2：事件数据在回调线程读出，状态变更跳主 actor。
            let event = source?.data ?? []
            Task { @MainActor in
                guard let self else { return }
                if event.contains(.normal) {
                    self.memoryPressureActive = false
                    Self.mainMemoryPressureActive = false
                    Log.tabs.info("memory pressure cleared")
                    return
                }
                self.memoryPressureActive = true
                Self.mainMemoryPressureActive = true
                let critical = event.contains(.critical)
                Log.tabs.info("memory pressure event received (critical=\(critical, privacy: .public))")
                // 视觉清道（批 3 第 6 件）：立即释放可再生的常驻内存——
                // 挂起快照（压缩数据）与缩略图缓存。这些在下次挂起/选中时
                // 重新生成，选中的活标签不受影响。
                self.purgeRestorableVisuals()
                if critical {
                    // 紧急：收紧深度挂起（全部挂起标签立即重建骨架）并跑巡检
                    //（标志已置位，内存水位分支会清后台）。
                    self.tightenDeepSuspend = true
                    self.suspendIdleTabs()
                }
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    deinit {
        suspendTimer?.invalidate()
    }

    func startSuspendTimer() {
        suspendTimer?.invalidate()
        suspendTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor [weak self] in
                self?.suspendIdleTabs()
            }
        }
    }

    func stopSuspendTimer() {
        suspendTimer?.invalidate()
        suspendTimer = nil
    }

    /// Suspend idle tabs to save battery and memory.
    /// When a tab is suspended, its WKWebView content is unloaded but
    /// the view is kept so it can be restored quickly.
    private func suspendIdleTabs() {
        let configured = AppPrefs.defaults.double(forKey: "suspendAfterMinutes")
        guard configured >= 0 else { return }
        let actualThreshold = configured > 0 ? configured * 60 : 30 * 60

        // 豁免：选中、分屏伙伴、固定、新标签页、无痕、**正在播放音频**（内存
        // 压力分支一直有这条豁免；常规巡检漏过——听歌 30 分钟被静默切歌，BUG-3）、
        // **Agent 正在操作的标签**（0.6.2 检查点后 Agent 常跑长任务——后台标签
        // 被挂起 = 正在执行的页面动作被腰斩，工具结果报错）。
        let busyAgentTabIDs = Set(AgentScheduler.shared.liveSessions()
            .compactMap { $0.store?.boundTabManager?.selectedTab?.id })
        for tab in tabs where tab.id != selectedTab?.id && tab.id != splitPartnerID && !tab.isPinned && !tab.isOnNewTabPage && !tab.isIncognito && !tab.isPlayingAudio && !busyAgentTabIDs.contains(tab.id) && !AgentScheduler.shared.isTabLeased(tab.id) {
            if -tab.lastAccessed.timeIntervalSinceNow > actualThreshold {
                if !tab.isSuspended {
                    Log.tabs.info("tab suspended (idle \(Int(-tab.lastAccessed.timeIntervalSinceNow), privacy: .public)s): \(tab.displayTitle, privacy: .public)")
                    tab.captureSuspendedState()
                    tab.isSuspended = true
                    tab.browser.webView.stopLoading()
                    tab.browser.webView.loadHTMLString("", baseURL: nil)
                }
            }
        }

        // 大页面守护（0.6.4）：后台标签 DOM 节点数超阈值即挂起——WebKit 无公开
        // per-tab 内存 API，节点数是约定好的代理指标（page-perf.js 每 5s 上报；
        // 诚实口径已写进路线图）。豁免集与闲置分支一致；阈值 25_000 节点。
        // 设置「Large Page Guard」可关（默认开）。
        guard AppPrefs.defaults.object(forKey: "largePageGuard") as? Bool ?? true else { return }
        let bloated = tabs.filter { tab in
            tab.id != selectedTab?.id && !tab.isPinned && !tab.isIncognito
                && !tab.isPlayingAudio && !busyAgentTabIDs.contains(tab.id)
                && !tab.isSuspended && tab.browser.lastDomNodeCount > 25_000
                && !AgentScheduler.shared.isTabLeased(tab.id)
        }
        for tab in bloated {
            Log.tabs.info("tab suspended (large page: \(tab.browser.lastDomNodeCount, privacy: .public) DOM nodes): \(tab.displayTitle, privacy: .public)")
            tab.captureSuspendedState()
            tab.isSuspended = true
            tab.browser.webView.stopLoading()
            tab.browser.webView.loadHTMLString("", baseURL: nil)
        }

        // 内存管家（批 3 第 14 件）：后台标签 DOM **总量**超预算时按
        // "重量 × 最久未看"逐个挂起最重的，直到回到预算内。豁免集与
        // 既有 sweep 一致（选中/分屏/固定/新标签页/无痕/播放/Agent 租约）。
        // 设置 tabMemoryBudgetNodes（0 = 关）。
        let budget = AppPrefs.defaults.integer(forKey: "tabMemoryBudgetNodes")
        if budget > 0 {
            let candidates = tabs.filter { tab in
                tab.id != selectedTab?.id && tab.id != splitPartnerID && !tab.isPinned
                    && !tab.isOnNewTabPage && !tab.isIncognito && !tab.isPlayingAudio
                    && !busyAgentTabIDs.contains(tab.id) && !tab.isSuspended
                    && tab.browser.hasLiveWebView
                    && !AgentScheduler.shared.isTabLeased(tab.id)
            }
            let total = candidates.reduce(0) { $0 + max(1, $1.browser.lastDomNodeCount) }
            if SuspendPolicy.shouldSuspend(totalNodes: total, budget: budget) {
                let order = SuspendPolicy.evictionOrder(candidates.map {
                    ($0.id, $0.browser.lastDomNodeCount, $0.lastAccessed)
                })
                var remaining = total
                var suspendedCount = 0
                for id in order where remaining > budget {
                    guard let tab = tabs.first(where: { $0.id == id }),
                          let index = tabs.firstIndex(where: { $0.id == id }) else { continue }
                    tab.captureSuspendedState()
                    tab.isSuspended = true
                    remaining -= max(1, tab.browser.lastDomNodeCount)
                    suspendedCount += 1
                    tab.browser.webView.stopLoading()
                    tab.browser.webView.loadHTMLString("", baseURL: nil)
                    Log.tabs.info("memory governor: suspended '\(tab.displayTitle, privacy: .public)' (\(tab.browser.lastDomNodeCount) nodes, total \(remaining)/\(budget))")
                    _ = index
                }
                if suspendedCount > 0 {
                    Log.tabs.info("memory governor: \(suspendedCount) tab(s) suspended, total \(remaining)/\(budget) nodes")
                }
            }
        }

        deepSuspendIfNeeded()

        // Memory watermark: suspend LRU background tabs when the system
        // reports memory pressure. Exemptions: selected, pinned, incognito,
        // playing audio, split partner.
        if memoryPressureActive {
            let candidates = tabs
                .filter { $0.id != selectedTab?.id && $0.id != splitPartnerID && !$0.isPinned && !$0.isOnNewTabPage
                    && !$0.isIncognito && !$0.isSuspended && !$0.isPlayingAudio
                    && !AgentScheduler.shared.isTabLeased($0.id) }
                .sorted { $0.lastAccessed < $1.lastAccessed }
            for tab in candidates {
                tab.captureSuspendedState()
                tab.isSuspended = true
                tab.browser.webView.stopLoading()
                tab.browser.webView.loadHTMLString("", baseURL: nil)
                Log.tabs.info("memory watermark: suspended '\(tab.displayTitle, privacy: .public)'")
            }
            // v0.7.28：内存事件是"一次性信号"——消费掉。否则首次警告后
            // 每次巡检都会继续挂起所有后台候选（sticky 标志，真实 bug）。
            memoryPressureActive = false
        }
    }

    /// 二级挂起（PERF-9 完整版）：两级释放都做——
    /// ① 快照 LRU 上限 `deepSnapshotCap` 份，超出的最旧挂起标签释放
    ///    interactionState（恢复退回干净 URL 重载）；
    /// ② webview 骨架重建：挂起标签超过 `deepRebuildCap` 后，最旧的挂起
    ///    标签调 `BrowserState.rebuildWebView()`——旧 WKWebView（13 个
    ///    script handler + 全套 userScript + WebKit 内部结构）真正释放，
    ///    换上同配置空白视图。挂起态 UI 是 SuspendedTabView、representable
    ///    已 dismantle（handler 已摘），工具路径对挂起标签拒绝——重建对
    ///    外不可见；恢复走既有 URL 重载，makeNSView 重新 observe。
    private func deepSuspendIfNeeded() {
        let suspended = tabs
            .filter { $0.isSuspended }
            .sorted { $0.lastAccessed > $1.lastAccessed }

        let withSnapshot = suspended.filter { $0.suspendedInteractionState != nil }
        for tab in withSnapshot.dropFirst(Self.deepSnapshotCap) {
            tab.suspendedInteractionState = nil
        }

        // 骨架重建：最近的 `deepRebuildCap` 个挂起标签保留原 webview
        // （快速恢复），更旧的逐个重建。
        // 内存压力收紧（批 3 第 6 件）：有效 cap=0，全部重建；消费即复位。
        let effectiveRebuildCap = tightenDeepSuspend ? 0 : Self.deepRebuildCap
        if tightenDeepSuspend {
            tightenDeepSuspend = false
            Log.tabs.info("deep suspend tightened by memory pressure")
        }
        for tab in suspended.dropFirst(effectiveRebuildCap) {
            // 懒建挂起标签（批 1B）没有骨架——已是"无 webview"态，跳过
            //（否则 rebuild 反而会创建一个）。
            guard tab.browser.hasLiveWebView else { continue }
            // file:// 页面（webarchive/本地预览）不重建——它们的恢复依赖
            // 视图内状态而非 URL 重载，重建后打不开。
            if tab.browser.webView.url?.isFileURL == true { continue }
            tab.browser.rebuildWebView()
        }
        if suspended.count > Self.deepRebuildCap {
            Log.tabs.info("deep suspend: rebuilt webview skeleton for \(suspended.count - Self.deepRebuildCap) LRU tab(s)")
        }
    }

    /// 内存压力收紧标志（批 3 第 6 件）：warning/critical 置位，下一次
    /// deepSuspendIfNeeded 把 deepRebuildCap 视为 0——所有带骨架的挂起标签
    /// 立即重建（骨架 ≈ 全套脚本+WebKit 内部结构），消费即复位。
    private var tightenDeepSuspend = false

    /// 释放可再生的视觉内存（挂起快照压缩数据 + 缩略图缓存）。
    /// 选中的活标签不受影响（快照只属于挂起标签）。
    private func purgeRestorableVisuals() {
        var purged = 0
        for tab in tabs where tab.isSuspended {
            if tab.suspendedSnapshotData != nil { tab.suspendedSnapshotData = nil; purged += 1 }
        }
        TabThumbnailStore.purgeAllCaches()
        Log.tabs.info("memory purge: dropped \(purged) suspended snapshot(s) + thumbnail cache")
    }

    /// 桥模拟（`POST /diag/memory-pressure`，仅自动化实例）：把真实
    /// DispatchSource 事件的手工版本喂给同一条处理链。
    func simulateMemoryPressure(critical: Bool) {
        memoryPressureActive = true
        Self.mainMemoryPressureActive = true
        purgeRestorableVisuals()
        if critical {
            tightenDeepSuspend = true
            suspendIdleTabs()
        } else {
            suspendIdleTabs()
        }
    }

    static let deepSnapshotCap = 12
    /// 保留原 webview 骨架的挂起标签数（LRU 头部）。
    static let deepRebuildCap = 6

    /// 自动刷新调度（v0.8.20 基础件 1）：5s 中央 tick，到点的非挂起
    /// 标签 reload（手动 reload 路径复用 actions.reloadTab 的语义——
    /// 这里直接走 browser reload，不动选中态）。
    private var autoRefreshTimer: Timer?

    func startAutoRefreshScheduler() {
        guard autoRefreshTimer == nil else { return }
        // 跳一帧（不用 assumeIsolated：定时器回调偶发非主线程 fire 时它是
        // PAC 崩溃——2026-11-10 崩溃报告实证，同 ClipboardHistoryStore）。
        autoRefreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = Date()
                for tab in self.tabs where tab.autoRefreshInterval != nil && !tab.isSuspended {
                    guard now.timeIntervalSince(tab.lastAutoRefresh) >= (tab.autoRefreshInterval ?? 0) else { continue }
                    tab.lastAutoRefresh = now
                    tab.browser.webView.reload()
                    Log.tabs.info("auto-refresh: \(tab.displayTitle, privacy: .public)")
                }
            }
        }
    }

    func suspendAllBackgroundTabs() {
        for tab in tabs where tab.id != selectedTab?.id && tab.id != splitPartnerID && !tab.isPinned && !tab.isIncognito {
            // 正在出声的标签不挂起（音乐/视频会突然断掉）；资源中心会在
            // 可挂起计数里排除它们，用户仍可显式关闭/切换。
            guard !tab.browser.isPlayingAudio else { continue }
            suspend(tab)
        }
    }

    /// 挂起单个标签（快照 → 清空 live page）。自动策略与资源中心共用，
    /// 避免两处各写一遍 capture/stop/blank 的时序。
    func suspend(_ tab: Tab) {
        guard !tab.isSuspended else { return }
        tab.captureSuspendedState()
        tab.isSuspended = true
        tab.suspendedAt = Date()
        tab.browser.webView.stopLoading()
        tab.browser.webView.loadHTMLString("", baseURL: nil)
    }

    func unsuspend(_ tab: Tab) {
        if tab.isSuspended {
            Log.tabs.info("tab unsuspended: \(tab.displayTitle, privacy: .public)")
        }
        guard tab.isSuspended else { return }
        tab.isSuspended = false
        tab.suspendedAt = nil
        tab.restoreSuspendedState()
    }

    var selectedTab: Tab? {
        guard tabs.indices.contains(selectedIndex) else { return nil }
        return tabs[selectedIndex]
    }

    /// 只读标签生命周期快照（v0.9.33 B-01）：只访问不会创建 webview 的属性，
    /// 供 `/tabs/lifecycle` 与状态 Sheet 使用。
    func lifecycleReport(now: Date = Date()) -> TabLifecycleCore.Report {
        let selected = selectedIndex
        let inputs = tabs.enumerated().map { index, tab -> TabLifecycleCore.RowInput in
            let existingURL = tab.browser.existingWebView?.url?.absoluteString
            let liveURL = existingURL ?? tab.urlString
            let saved = tab.suspendedURL?.absoluteString
            let displayURL: String
            if tab.browser.hasLiveWebView {
                displayURL = liveURL
            } else if tab.isSuspended {
                displayURL = saved ?? tab.urlString
            } else {
                displayURL = liveURL
            }
            let input = TabLifecycleCore.Input(
                id: tab.id,
                isSelected: index == selected,
                isSuspended: tab.isSuspended,
                hasLiveWebView: tab.browser.hasLiveWebView,
                isLoading: tab.isLoading,
                isOnNewTabPage: tab.isOnNewTabPage,
                hasSavedState: tab.suspendedInteractionState != nil,
                savedURL: saved,
                urlString: tab.urlString,
                crashed: tab.browser.contentProcessCrashed)
            return TabLifecycleCore.RowInput(
                input, title: tab.displayTitle, url: displayURL,
                pinned: tab.isPinned, incognito: tab.isIncognito)
        }
        return TabLifecycleCore.report(inputs: inputs, selectedIndex: selected, now: now)
    }

    /// 多窗口 Agent 的窗口标识：跟随选中标签标题（NSWindow.title 未被
    /// SwiftUI 场景维护——用它做稳定可读的窗口名）。
    var windowTitle: String { selectedTab?.displayTitle ?? "新标签页" }

    /// The tab shown in the split pane, if any (id may go stale across
    /// churn — every mutating path below clears it).
    var splitPartner: Tab? {
        guard let id = splitPartnerID else { return nil }
        return tabs.first(where: { $0.id == id })
    }

    /// 分屏对象标签的当前下标（不存在/已失效 → nil）。
    var splitPartnerIndex: Int? {
        guard let id = splitPartnerID else { return nil }
        return tabs.firstIndex(where: { $0.id == id })
    }

    /// 直接设置/清除分屏右栏（桥端点用；nil = 解除分屏）。程序化切换与
    /// toggle 不同：幂等 set，不做二次点击解除。
    func setSplitPartner(at index: Int?) {
        guard let index, tabs.indices.contains(index), tabs[index].id != selectedTab?.id else {
            splitPartnerID = nil
            persistSession()
            return
        }
        splitPartnerID = tabs[index].id
        tabs[index].lastAccessed = Date()
        persistSession()
    }

    /// `makeActive = false`：后台打开（不抢选中——"后台打开"偏好，0.6.3）。
    /// 仅影响选中态；插入位置仍随 `newTabPosition`。
    func addTab(url: String? = nil, incognito: Bool = false, javaScriptEnabled: Bool = true, contentBlocker: ContentBlockerStore? = nil, videoAdBlocker: VideoAdBlocker? = nil, autoPlayPolicy: AutoPlayPolicy = .requireUserAction, newTabPosition: NewTabPosition = .end, containerID: UUID? = nil, profileDataStore: WKWebsiteDataStore? = nil, makeActive: Bool = true) {
        // P0-A：显式参数缺省时兜底窗口的档案 store——此前该参数全仓无人传，
        // Profile 的 cookie 隔离整条链路断在这里（切人物后登录态全进默认
        // store，跨档案串档）。
        let resolvedContainer = containerID ?? defaultContainerID
        // 内置 desire:// 不在 Tab.init 里 load 进 WKWebView（否则在 SwiftUI
        // 挂载前 navigationDelegate 为 nil，WebKit 会调用 LaunchServices 打开
        // 正式版）；标签创建后统一走 InternalPages 路由。
        let internalDestination = url.flatMap { InternalPages.parse($0) }
        let tabURL = InternalURLPolicy.isInternal(url) ? nil : url
        let tab = Tab(url: tabURL, incognito: incognito || isGuest, javaScriptEnabled: javaScriptEnabled, contentBlocker: contentBlocker, videoAdBlocker: videoAdBlocker, autoPlayPolicy: autoPlayPolicy, containerID: resolvedContainer, profileDataStore: profileDataStore ?? self.profileDataStore, isGuest: isGuest, guestDataStore: isGuest ? guestDataStore : nil)
        defer {
            BridgeEventBus.shared.publish("tabOpened", ["index": tabs.firstIndex(where: { $0.id == tab.id }) ?? -1, "count": tabs.count])
            ExtensionEventHub.shared.fire("tabs.onCreated", tabID: tab.id, extra: ["url": url ?? "", "index": tabs.firstIndex(where: { $0.id == tab.id }) ?? -1])
        }
        switch newTabPosition {
        case .end:
            tabs.append(tab)
            if makeActive { selectedIndex = tabs.count - 1 }
        case .afterCurrent:
            let insertIndex = min(selectedIndex + 1, tabs.count)
            tabs.insert(tab, at: insertIndex)
            if makeActive { selectedIndex = insertIndex }
        }
        if let destination = internalDestination {
            InternalPages.open(destination, in: tab)
        }
        persistSession()
    }

    func duplicateTab(at index: Int, javaScriptEnabled: Bool, contentBlocker: ContentBlockerStore?, videoAdBlocker: VideoAdBlocker? = nil, autoPlayPolicy: AutoPlayPolicy = .requireUserAction) {
        guard tabs.indices.contains(index) else { return }
        let source = tabs[index]
        let url = source.isOnToolsPage
            ? nil
            : (source.browser.webView.url?.absoluteString
                ?? (source.isOnNewTabPage ? nil : source.urlString))
        let newTab = Tab(url: url, incognito: source.isIncognito, javaScriptEnabled: javaScriptEnabled, contentBlocker: contentBlocker, videoAdBlocker: videoAdBlocker, autoPlayPolicy: autoPlayPolicy, containerID: source.containerID, profileDataStore: profileDataStore)
        newTab.isPinned = source.isPinned
        if source.isOnToolsPage {
            InternalPages.open(InternalDestination.tools(param: source.toolsPageSelection),
                               in: newTab)
        }
        tabs.insert(newTab, at: index + 1)
        selectedIndex = index + 1
        persistSession()
    }

    // MARK: - 跨窗口迁移（拖出/拖回）

    /// Removes a tab WITHOUT tearing it down — the Tab (and its live
    /// BrowserState/webview) is transferred to another window's manager.
    /// Not recorded in recentlyClosed (it isn't a close).
    func moveOut(_ tab: Tab) {
        guard let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tabs.remove(at: idx)
        if tab.id == splitPartnerID {
            splitPartnerID = nil
        }
        if selectedIndex >= tabs.count {
            selectedIndex = max(0, tabs.count - 1)
        }
        persistSession()
    }

    /// Adopts a tab transferred from another window (appended + selected).
    func absorb(_ tab: Tab) {
        tabs.append(tab)
        selectedIndex = tabs.count - 1
        persistSession()
    }

    /// Adopts a transferred tab at a specific index.
    func insert(_ tab: Tab, at index: Int) {
        let idx = min(max(0, index), tabs.count)
        tabs.insert(tab, at: idx)
        persistSession()
    }

    func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        // Closing the last tab closes the window instead of leaving an
        // empty tab strip (matches expected macOS browser UX).
        if tabs.count <= 1 {
            onRequestWindowClose?()
            return
        }
        let tab = tabs[index]
        recordClosed(tab)
        tearDown(tab)
        tabs.remove(at: index)
        defer {
            BridgeEventBus.shared.publish("tabClosed", ["closedId": tab.id.uuidString, "count": tabs.count])
            ExtensionEventHub.shared.fire("tabs.onRemoved", tabID: tab.id, extra: ["windowId": sessionKey ?? ""])
        }
        if tab.id == splitPartnerID {
            splitPartnerID = nil
        }
        // 关闭选中**左侧**的标签：remove 后同一 selectedIndex 指到右移一位
        // 的标签——用户正看的标签没动、高亮却跳走了（Chrome/Safari 惯例 =
        // 保持所见，选中索引随删除左移一格）。
        if index < selectedIndex {
            selectedIndex -= 1
        }
        if selectedIndex >= tabs.count {
            selectedIndex = tabs.count - 1
        }
        // 关闭主栏后选中若落在分屏对象上 → 解除分屏。
        if tabs[selectedIndex].id == splitPartnerID {
            splitPartnerID = nil
        }
        persistSession()
    }

    @discardableResult
    func reopenLastClosedTab(javaScriptEnabled: Bool, contentBlocker: ContentBlockerStore?, videoAdBlocker: VideoAdBlocker? = nil, autoPlayPolicy: AutoPlayPolicy = .requireUserAction) -> Bool {
        guard let record = recentlyClosed.popLast() else { return false }
        addTab(url: record.url, incognito: record.isIncognito, javaScriptEnabled: javaScriptEnabled, contentBlocker: contentBlocker, videoAdBlocker: videoAdBlocker, autoPlayPolicy: autoPlayPolicy, containerID: record.containerID)
        return true
    }

    func closeOthers(keeping index: Int) {
        guard tabs.indices.contains(index) else { return }
        let kept = tabs[index]
        // 固定标签不参与"关闭其他/左侧/右侧"（v0.9.19 F4，Safari/Chrome 同款）：
        // 先算幸存集合，再按原顺序过滤。
        let survivors = Set(tabs.filter { $0.id == kept.id || $0.isPinned }.map(\.id))
        for tab in tabs where !survivors.contains(tab.id) {
            recordClosed(tab)
            tearDown(tab)
        }
        tabs = tabs.filter { survivors.contains($0.id) }
        selectedIndex = tabs.firstIndex(where: { $0.id == kept.id }) ?? 0
        // 保留的标签要么不是分屏对象，要么成了唯一标签——两种情况都解除。
        splitPartnerID = nil
        persistSession()
    }

    func closeToTheLeft(of index: Int) {
        guard tabs.indices.contains(index) else { return }
        let anchorID = tabs[index].id
        let selectedID = tabs.indices.contains(selectedIndex) ? tabs[selectedIndex].id : nil
        // 固定标签保留（v0.9.19 F4）。
        let doomed = Set(tabs[..<index].filter { !$0.isPinned }.map(\.id))
        for tab in tabs where doomed.contains(tab.id) {
            recordClosed(tab)
            tearDown(tab)
        }
        tabs = tabs.filter { !doomed.contains($0.id) }
        if let selectedID, let newIndex = tabs.firstIndex(where: { $0.id == selectedID }) {
            selectedIndex = newIndex
        } else {
            selectedIndex = tabs.firstIndex(where: { $0.id == anchorID }) ?? 0
        }
        if let partnerID = splitPartnerID, !tabs.contains(where: { $0.id == partnerID }) {
            splitPartnerID = nil
        }
        persistSession()
    }

    func closeToTheRight(of index: Int) {
        guard tabs.indices.contains(index) else { return }
        let anchorID = tabs[index].id
        let selectedID = tabs.indices.contains(selectedIndex) ? tabs[selectedIndex].id : nil
        // 固定标签保留（v0.9.19 F4）。
        let doomed = Set(tabs[(index + 1)...].filter { !$0.isPinned }.map(\.id))
        for tab in tabs where doomed.contains(tab.id) {
            recordClosed(tab)
            tearDown(tab)
        }
        tabs = tabs.filter { !doomed.contains($0.id) }
        if let selectedID, let newIndex = tabs.firstIndex(where: { $0.id == selectedID }) {
            selectedIndex = newIndex
        } else {
            selectedIndex = tabs.firstIndex(where: { $0.id == anchorID }) ?? 0
        }
        if let partnerID = splitPartnerID, !tabs.contains(where: { $0.id == partnerID }) {
            splitPartnerID = nil
        }
        persistSession()
    }

    /// Releases the tab's WKWebView resources so it can be deallocated
    /// promptly under tab churn. Without this the webview is only freed
    /// when the `Tab` itself deinits, which can lag behind close.
    private func tearDown(_ tab: Tab) {
        // PDF 工作台登记随标签关闭立即失效（/pdf/pages → no-open-pdf）。
        if let pdfURL = tab.browser.pdfViewerURL {
            PDFWorkbenchRegistry.shared.unregister(fileURL: pdfURL)
        }
        // 关标签（含关其他/左右）同步清标签组成员（v0.9.2 件 2）：此前只有
        // 跨窗口移动会摘除，关掉的标签继续计入组内。
        AppState.live?.tabGroupStore.removeTabFromAll(tab.id)
        // 页面操作账本（v0.9.22 ③-1）：关标签即清（内存账本不跨标签/不落盘）。
        PageEditLedgerStore.shared.drop(tabID: tab.id)
        PageClickLedgerStore.shared.drop(tabID: tab.id)
        // 懒建挂起标签（批 1B）没有 webview——无媒体可停、无页面可清，
        // 直接跳过（否则关闭动作反而会触发一次创建）。
        guard tab.browser.hasLiveWebView else { return }
        // 停媒体 + 清页（0.7.2 走查实测：只 stopLoading 时 WebContent 进程
        // 继续解码——关掉 YouTube 标签后视频/声音仍在播，非必现）。挂起
        // 路径的 loadHTMLString 清页机制同源，已验证可靠。
        tab.browser.webView.evaluateJavaScript(
            "document.querySelectorAll('video,audio').forEach(function(m){try{m.pause();m.removeAttribute('src');m.load();}catch(e){}})",
            completionHandler: nil
        )
        tab.browser.webView.stopLoading()
        tab.browser.webView.loadHTMLString("", baseURL: nil)
        tab.browser.webView.uiDelegate = nil
        tab.browser.webView.navigationDelegate = nil
    }

    func moveTab(from source: Int, to target: Int) {
        guard tabs.indices.contains(source),
              tabs.indices.contains(target),
              source != target else { return }
        let movedTab = tabs.remove(at: source)
        let insertIndex = source < target ? target - 1 : target
        tabs.insert(movedTab, at: min(insertIndex, tabs.count))

        if selectedIndex == source {
            selectedIndex = insertIndex
        } else {
            var sel = selectedIndex
            if source < sel { sel -= 1 }
            if insertIndex <= sel { sel += 1 }
            selectedIndex = sel
        }
        persistSession()
    }

    func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        let previousID = tabs[selectedIndex].id
        persistSession()
        selectedIndex = index
        // 选中分屏对象 = 解除分屏（它转正为主栏，避免主栏分栏同标签）。
        if tabs[index].id == splitPartnerID {
            splitPartnerID = nil
        }
        tabs[index].lastAccessed = Date()
        if tabs[index].isSuspended {
            unsuspend(tabs[index])
        }
        if tabs[index].id != previousID {
            ExtensionEventHub.shared.fire("tabs.onActivated", tabID: tabs[index].id, extra: [
                "previousTabId": previousID.uuidString,
                "index": index,
            ])
        }
        // 视频页补播（2026-10-23）：开在后台标签的视频，页面里的可见性检查会
        // 让补播一直等到切回来——但页面内定时器的 play() 没有用户手势，只能由
        // 原生侧在切标签时重新起一轮 evaluateJavaScript（它带可信激活）。
        tabs[index].browser.kickStaleAutoplayIfNeeded(restart: true)
    }

    // MARK: - 分屏浏览（0.2.15）

    /// 把 `index` 标签设为分屏右栏；已是右栏则解除。主栏（选中标签）不能
    /// 分屏自己——选中标签被设为分屏对象时视为解除。
    func toggleSplitPartner(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        let id = tabs[index].id
        if splitPartnerID == id || id == selectedTab?.id {
            splitPartnerID = nil
        } else {
            splitPartnerID = id
            tabs[index].lastAccessed = Date()
        }
        persistSession()
    }

    // MARK: - Session persistence

    /// Legacy UserDefaults key — read once during migration, then deleted.
    /// The live key lives on `TabSessionCoordinator.storageKey`.
    private let legacySessionKey = "desire.session"

    /// Cached per-tab session archives. Archiving `interactionState` runs
    /// on the main thread; without the fingerprint check the 15s session
    /// timer re-archived EVERY tab on EVERY tick even when nothing changed
    /// (a heavy page costs tens of ms per archive).
    private struct SessionArchive {
        let url: String?
        let title: String?
        let historyCount: Int
        let data: Data?
    }
    private var sessionArchives: [UUID: SessionArchive] = [:]

    // MARK: - Session persistence

    /// Persists THIS window's tabs under its own session key via
    /// `TabSessionCoordinator`. No-op until the window is keyed.
    func persistSession(force: Bool = false) {
        guard !isGuest else { return }
        guard let sessionKey else { return }
        TabSessionCoordinator.shared.persistWindow(self, key: sessionKey, force: force)
    }

    /// Appends this window's non-incognito tabs to the merged session blob.
    /// Called by the coordinator for every registered window. `fileprivate`
    /// because `SavedTab` is a private type co-located with the coordinator.
    func appendSessionTabs(into savedTabs: inout [SavedTab], force: Bool,
                           only: Set<UUID>? = nil) {
        guard !isGuest else { return }
        for tab in tabs where !tab.isIncognito {
            if let only, !only.contains(tab.id) { continue }
            // For a suspended tab the live webview has been blanked, so use
            // the snapshot captured at suspend time. Otherwise `webView.url`
            // is nil and `interactionState` encodes an empty page, which
            // corrupted sessions and produced blank tabs on app restart.
            if tab.isSuspended {
                if let url = tab.suspendedURL?.absoluteString, !url.isEmpty {
                    savedTabs.append(SavedTab(tabID: tab.id, url: url, isOnNewTabPage: false, isPinned: tab.isPinned, sessionState: tab.suspendedInteractionState, containerID: tab.containerID))
                } else if tab.isOnNewTabPage || tab.isOnToolsPage {
                    savedTabs.append(SavedTab(tabID: tab.id, url: nil, isOnNewTabPage: true, isPinned: tab.isPinned, sessionState: nil, containerID: tab.containerID))
                } else if tab.urlString.hasPrefix("http") {
                    savedTabs.append(SavedTab(tabID: tab.id, url: tab.urlString, isOnNewTabPage: false, isPinned: tab.isPinned, sessionState: tab.suspendedInteractionState, containerID: tab.containerID))
                }
                continue
            }

            let stateData = force
                ? captureInteractionState(for: tab)
                : cachedOrCapturedInteractionState(for: tab)
            if let url = tab.browser.webView.url?.absoluteString, !url.isEmpty {
                savedTabs.append(SavedTab(tabID: tab.id, url: url, isOnNewTabPage: false, isPinned: tab.isPinned, sessionState: stateData, containerID: tab.containerID))
            } else if tab.isOnNewTabPage {
                savedTabs.append(SavedTab(tabID: tab.id, url: nil, isOnNewTabPage: true, isPinned: tab.isPinned, sessionState: nil, containerID: tab.containerID))
            } else if tab.urlString.hasPrefix("http"), let u = URL(string: tab.urlString) {
                savedTabs.append(SavedTab(tabID: tab.id, url: u.absoluteString, isOnNewTabPage: false, isPinned: tab.isPinned, sessionState: stateData, containerID: tab.containerID))
            }
        }
        // Drop archive entries for closed tabs.
        let liveIds = Set(tabs.map(\.id))
        sessionArchives = sessionArchives.filter { liveIds.contains($0.key) }
    }

    /// Returns the cached archive when the tab's fingerprint (url/title/
    /// history depth) is unchanged; otherwise archives and refreshes it.
    private func cachedOrCapturedInteractionState(for tab: Tab) -> Data? {
        let wv = tab.browser.webView
        let url = wv.url?.absoluteString
        let title = wv.title
        let historyCount = wv.backForwardList.backList.count + wv.backForwardList.forwardList.count
        if let cached = sessionArchives[tab.id],
           cached.url == url, cached.title == title, cached.historyCount == historyCount {
            return cached.data
        }
        let data = captureInteractionState(for: tab)
        sessionArchives[tab.id] = SessionArchive(url: url, title: title, historyCount: historyCount, data: data)
        return data
    }

    private func captureInteractionState(for tab: Tab) -> Data? {
        guard let state = tab.browser.webView.interactionState else { return nil }
        // 使用 NSSecureCoding 编码，与解码保持一致
        return try? NSKeyedArchiver.archivedData(withRootObject: state, requiringSecureCoding: true)
    }

    /// Restores this window's tabs from its per-window session file.
    /// Returns false when the file is absent/corrupt — callers fall back to
    /// legacy adoption or a fresh tab.
    @discardableResult
    func restoreSession(forKey key: String, javaScriptEnabled: Bool, contentBlocker: ContentBlockerStore?, videoAdBlocker: VideoAdBlocker? = nil) -> Bool {
        guard !isGuest else { return false }
        guard let session = DiskStore.load(SavedSession.self, key: key) else { return false }
        if let profileID = session.profileID {
            self.profileID = profileID
            profileDataStore = ProfileStore.shared.dataStore(for: profileID)
        }
        apply(session: session, javaScriptEnabled: javaScriptEnabled, contentBlocker: contentBlocker, videoAdBlocker: videoAdBlocker)
        return true
    }

    /// Rebuilds tabs from a decoded session (per-window restore and legacy
    /// adoption share this path).
    func apply(session: SavedSession, javaScriptEnabled: Bool, contentBlocker: ContentBlockerStore?, videoAdBlocker: VideoAdBlocker? = nil) {
        // 恢复期度量（批 1A）：整个装载 + 选中标签急切恢复的分段计时。
        let auditStart = Date()
        var auditEagerMs = 0
        tabs = []

        // R2-4：只有**选中标签**急切恢复；其余标签走现成的挂起机制——原始
        // interactionState 数据直接挂到 `suspendedInteractionState`（不解码、
        // 不 load），首次 activate 时由 selectTab → unsuspend →
        // restoreSuspendedState 恢复。此前：主线程串行解码 N 份归档 + 未带
        // 状态的标签立即 load（N 个并发请求哄抢），启动转圈随标签数线性恶化。
        let selectedIdx = min(session.selectedIndex, max(0, session.tabs.count - 1))

        for (i, saved) in session.tabs.enumerated() {
            let url = saved.isOnNewTabPage ? nil : saved.url
            let isSelected = i == selectedIdx
            let tab = Tab(id: saved.tabID, url: url, javaScriptEnabled: javaScriptEnabled, contentBlocker: contentBlocker, videoAdBlocker: videoAdBlocker, containerID: saved.containerID, profileDataStore: profileDataStore, loadsPage: isSelected)
            tab.isPinned = saved.isPinned

            if isSelected {
                let eagerStart = Date()
                applyEagerly(saved, to: tab)
                auditEagerMs += Int(Date().timeIntervalSince(eagerStart) * 1000)
            } else {
                tab.suspendedInteractionState = saved.sessionState
                tab.suspendedURL = saved.isOnNewTabPage ? nil : saved.url.flatMap(URL.init(string:))
                tab.isSuspended = true
            }

            tabs.append(tab)
        }

        selectedIndex = selectedIdx

        // 分屏配对恢复（v0.9.4 件 1-2）：只在配对的标签确实恢复出来、
        // 且不是当前选中标签时生效；否则静默降级为单栏（旧会话没有这个键）。
        if let partnerID = session.splitPartnerTabID,
           partnerID != tabs[selectedIdx].id,
           tabs.contains(where: { $0.id == partnerID }) {
            splitPartnerID = partnerID
        } else {
            splitPartnerID = nil
        }

        // 恢复期度量落账（批 1A）：sinceLaunch 累计 + last 覆盖。
        var audit = RestoreAudit()
        audit.runs = 1
        audit.tabs = session.tabs.count
        audit.eagerTabs = 1
        audit.ms = Int(Date().timeIntervalSince(auditStart) * 1000)
        audit.eagerMs = auditEagerMs
        Self.restoreAuditSinceLaunch.merge(audit)
        Self.lastRestoreAudit = audit
    }

    /// 选中标签的急切恢复（原 apply 循环体：解码 interactionState + 无状态
    /// 时立即 load）。
    private func applyEagerly(_ saved: SavedTab, to tab: Tab) {
        var restoredInteractionState = false
        if let data = saved.sessionState {
            // P0-B：Tab.init 已按 url 发出一次 fresh load——它会把紧随其后的
            // interactionState 恢复作废（本函数注释里自己警告过的竞争）。先
            // 停掉在途加载再恢复。
            tab.browser.webView.stopLoading()
            // NSSecureCoding 解码：根对象实证为 NSData（WebKit 把
            // interactionState 归档为数据块），允许列表据此收窄。
            do {
                let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
                unarchiver.requiresSecureCoding = true
                let state = unarchiver.decodeObject(of: [NSData.self], forKey: NSKeyedArchiveRootObjectKey)
                if let state = state {
                    tab.browser.webView.interactionState = state
                    restoredInteractionState = true
                }
            } catch {
                // 解码失败，忽略状态恢复
            }
        }

        // When interactionState restored, it already carries the page +
        // history: a fresh load here would CANCEL the restoration and
        // reduce the tab to a bare URL load (scroll/session state lost).
        if !restoredInteractionState, !saved.isOnNewTabPage, let urlString = saved.url,
           InternalURLPolicy.shouldLoadInWebView(urlString), let parsed = URL(string: urlString) {
            tab.suppressHistoryOnce = true
            tab.browser.webView.load(URLRequest(url: parsed))
        }
    }
}

struct SavedTab: Codable {
    /// 标签稳定身份（v0.9.2 件 2：随会话落盘，标签组成员跨重启可对上）。
    /// 旧文件缺这个键时解码成新 UUID，向后兼容。
    let tabID: UUID
    let url: String?
    let isOnNewTabPage: Bool
    var isPinned: Bool
    let sessionState: Data?
    let containerID: UUID?

    init(tabID: UUID, url: String?, isOnNewTabPage: Bool, isPinned: Bool, sessionState: Data?, containerID: UUID? = nil) {
        self.tabID = tabID
        self.url = url
        self.isOnNewTabPage = isOnNewTabPage
        self.isPinned = isPinned
        self.sessionState = sessionState
        self.containerID = containerID
    }

    enum CodingKeys: String, CodingKey {
        // v0.9.2 件 2：tabID 随会话落盘（旧文件缺键 → 新 UUID），标签组
        // 成员才能跨重启对上。in-memory-only 的旧注释已作废。
        case tabID, url, isOnNewTabPage, isPinned, sessionState, containerID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tabID = try container.decodeIfPresent(UUID.self, forKey: .tabID) ?? UUID()
        url = try container.decodeIfPresent(String.self, forKey: .url)
        isOnNewTabPage = try container.decode(Bool.self, forKey: .isOnNewTabPage)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        sessionState = try container.decodeIfPresent(Data.self, forKey: .sessionState)
        containerID = try container.decodeIfPresent(UUID.self, forKey: .containerID)
    }
}

/// Internal: `ContentView` triggers legacy adoption which hands a decoded
/// `SavedSession` back across files.
struct SavedSession: Codable {
    let tabs: [SavedTab]
    let selectedIndex: Int
    let profileID: UUID?
    /// 分屏配对（v0.9.4 件 1-2）：只在双方都随会话保存时写入。
    /// 旧文件缺键 → nil（不恢复分屏），解码安全。
    var splitPartnerTabID: UUID? = nil
}

/// Process-wide owner of tab-session persistence.
///
/// Sessions are stored PER WINDOW under `session-<uuid>.json`, where the
/// uuid rides the window itself via a value-based WindowGroup — so multiple
/// windows no longer overwrite each other's tabs, and each window restores
/// its own set after relaunch. A single coordinator owns the 15s timer and
/// the termination hook; `applicationShouldTerminate` force-persists every
/// live window and writes the session index, and the first window of the
/// next launch prunes sessions whose windows were closed since.
///
/// One-time legacy adoption: the pre-multiwindow merged session ("session"
/// key) is offered to the first window that has no own session file.
@MainActor
final class TabSessionCoordinator {
    static let shared = TabSessionCoordinator()
    static let legacyStorageKey = "session"
    static let indexKey = "session-index"
    static let archiveIndexKey = "session-archive-index"
    /// 多窗口快照索引（v0.8.52）：`[WindowSnapshot]`，与裸 key 的旧索引并行。
    static let windowIndexKey = "window-index-v2"

    private struct WeakManager { weak var manager: TabManager? }
    private var managers: [WeakManager] = []
    private var activeManager: TabManager?
    private var timer: Timer?
    private var isTerminating = false
    /// 启动时哨兵已在 = 上次异常终止（含 kill -9 / 崩溃）。
    private static let runningSentinelKey = "session.running"

    private(set) var launchedAfterCrash = AppPrefs.defaults.bool(forKey: "session.running")

    private init() {
        sanitizeWindowIndexes()
    }

    /// 启动自愈（v0.8.53 回归）：清理历史版本污染的索引——
    /// `session-index` 去重并剔除无会话文件的 key（0.8.51 的重复键缺陷在
    /// 磁盘上留下的脏数据），`window-index-v2` 按 sessionKey 去重。
    /// 崩溃恢复本来就只挑"有非空会话文件"的 key，剔除无文件条目是安全的。
    private func sanitizeWindowIndexes() {
        let fm = FileManager.default
        if let index: [String] = DiskStore.load([String].self, key: Self.indexKey) {
            var seen = Set<String>()
            let cleaned = index.filter { key in
                seen.insert(key).inserted
                    && fm.fileExists(atPath: DiskStore.directory
                        .appendingPathComponent("\(key).json").path)
            }
            if cleaned != index {
                DiskStore.save(cleaned, key: Self.indexKey)
                Log.tabs.info("session-index sanitized: \(index.count) → \(cleaned.count) key(s)")
            }
        }
        if let snapshots: [WindowSnapshot] = DiskStore.load([WindowSnapshot].self,
                                                            key: Self.windowIndexKey),
           !snapshots.isEmpty {
            var seen = Set<String>()
            let cleaned = snapshots.filter { seen.insert($0.sessionKey).inserted }
            if cleaned.count != snapshots.count {
                DiskStore.save(cleaned, key: Self.windowIndexKey)
                Log.tabs.info("window-index-v2 sanitized: \(snapshots.count) → \(cleaned.count) snapshot(s)")
            }
        }
    }

    /// 终止流程进行中（ContentView 激活自愈等旁路据此让路——AppKit 在
    /// applicationShouldTerminate 之后会给窗口补发 willClose，别在退出
    /// 尾声再开标签/建窗）。
    var isTerminatingNow: Bool { isTerminating }

    func sessionKey(for id: UUID) -> String { "session-" + id.uuidString }

    /// 反向解析（v0.8.52）：`session-<uuid>` → UUID（窗口间移动/搜索用）。
    func sessionID(forKey key: String) -> UUID? {
        let prefix = "session-"
        guard key.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(key.dropFirst(prefix.count)))
    }

    /// 全部存活窗口的 TabManager（webext windows.getAll 用；弱引用自动清理）。
    func liveManagers() -> [TabManager] {
        managers.removeAll { $0.manager == nil }
        return managers.compactMap(\.manager)
    }

    /// 按窗口会话 UUID 查找 TabManager（跨窗口标签迁移用）。
    func manager(forSession sessionID: UUID) -> TabManager? {
        let key = sessionKey(for: sessionID)
        managers.removeAll { $0.manager == nil }
        return managers.first(where: { $0.manager?.sessionKey == key })?.manager
    }

    func register(_ manager: TabManager) {
        managers.removeAll { $0.manager == nil }
        guard !managers.contains(where: { $0.manager === manager }) else { return }
        // SwiftUI 场景重建会造出**同 sessionKey 的新 manager**（旧实例滞留）：
        // 只留最新的那个，否则索引/快照会出现重复键，persist 侧要处处去重。
        if let key = manager.sessionKey {
            managers.removeAll { $0.manager !== manager && $0.manager?.sessionKey == key }
        }
        managers.append(WeakManager(manager: manager))
        AppPrefs.defaults.set(true, forKey: Self.runningSentinelKey)
        startTimerIfNeeded()
    }

    /// Called when a window becomes key so the recorded selection follows
    /// the window the user is actually looking at.
    func setActive(_ manager: TabManager) {
        activeManager = manager
        if let key = manager.sessionKey {
            lastActiveTimes[key] = Date()
        }
    }

    /// 每个窗口最后一次成为 key 的时间（v0.8.52 多窗口恢复排序用）。
    private var lastActiveTimes: [String: Date] = [:]

    /// The active window's TabManager — read by the automation server.
    var activeTabManager: TabManager? {
        // 活动窗口正常可见 → 直接返回。**活动窗口关掉/不可见时回退到任一
        // 可见窗口**：桥端点与工具解析都从这里取目标，返回死窗口的（空）
        // 标签列表会误导外部驱动——2026-10-15 实测：关掉活动窗口后 /state
        // 显示空标签、测试清理扫不到真窗口里的 fixture 标签。
        if let activeManager,
           let activeTab = activeManager.selectedTab,
           activeTab.browser.webView.window?.isVisible != false {
            return activeManager
        }
        let visible = managers.compactMap(\.manager)
            .last(where: { $0.selectedTab?.browser.webView.window?.isVisible == true })
        return visible ?? activeManager ?? managers.compactMap(\.manager).last
    }

    /// Persists ONE window's tabs under its own key.
    func persistWindow(_ manager: TabManager, key: String, force: Bool) {
        var savedTabs: [SavedTab] = []
        manager.appendSessionTabs(into: &savedTabs, force: force)
        guard !savedTabs.isEmpty else {
            DiskStore.remove(key: key)
            return
        }
        let session = SavedSession(tabs: savedTabs, selectedIndex: manager.selectedIndex,
                                   profileID: manager.profileID,
                                   splitPartnerTabID: manager.splitPartnerID)
        // 会话快照带上一份备份（v0.8.49 批 1）：主文件损坏时回退 .bak。
        DiskStore.saveWithBackup(session, key: key)
    }

    /// Persists every registered window (15s timer / willTerminate).
    ///
    /// 同时把**当前存活窗口的会话 key** 写进 index：崩溃/强杀时多窗口恢复
    /// 依赖它（此前 index 只在优雅退出写，崩溃后只剩"最新文件"一个窗口可
    /// 采纳）。index 在每次 tick 覆盖为 live 集合；正常退出路径也会再写一次。
    func persistAll(force: Bool) {
        managers.removeAll { $0.manager == nil }
        for box in managers {
            guard let manager = box.manager, let key = manager.sessionKey else { continue }
            persistWindow(manager, key: key, force: force)
        }
        // 去重：同一 sessionKey 只留一条（场景重建期间可能短暂重复）。
        var seenKeys = Set<String>()
        let keys = managers.compactMap { box -> String? in
            guard let key = box.manager?.sessionKey,
                  seenKeys.insert(key).inserted else { return nil }
            return key
        }
        if !keys.isEmpty {
            DiskStore.save(keys, key: Self.indexKey)
            persistWindowIndex()
        }
    }

    /// 多窗口快照索引（v0.8.52）：key + frame + 角色 + 活跃时间 + 标签数。
    /// 与旧 `session-index` 并行写——旧版本回退仍能读裸 key 数组。
    private func persistWindowIndex() {
        let now = Date()
        // 不用 uniqueKeysWithValues：SwiftUI 场景重建期间可能同时存在两个
        // 同 sessionKey 的 manager，旧索引也可能已有重复键——那会直接 SIGTRAP
        // （2026-11-11 崩溃报告：persistWindowIndex → Dictionary.init trapping）。
        var previous: [String: WindowSnapshot] = [:]
        for snapshot in DiskStore.load([WindowSnapshot].self,
                                       key: Self.windowIndexKey) ?? [] {
            previous[snapshot.sessionKey] = snapshot
        }
        var seen = Set<String>()
        var snapshots: [WindowSnapshot] = []
        for box in managers {
            guard let manager = box.manager, let key = manager.sessionKey,
                  seen.insert(key).inserted else { continue }
            snapshots.append(windowSnapshot(for: manager, key: key, now: now,
                                            previous: previous[key]))
        }
        guard !snapshots.isEmpty else { return }
        DiskStore.save(snapshots, key: Self.windowIndexKey)
    }

    private func windowSnapshot(for manager: TabManager, key: String, now: Date,
                                previous: WindowSnapshot?) -> WindowSnapshot {
        let window = WindowSurfaceRegistry.shared.window(for: key)
            ?? manager.selectedTab?.browser.webView.window
        let frame = window.map {
            WindowFrame(x: $0.frame.origin.x, y: $0.frame.origin.y,
                        width: $0.frame.size.width, height: $0.frame.size.height)
        }
        return WindowSnapshot(
            sessionKey: key,
            frame: frame,
            role: WindowRoleRegistry.shared.role(for: key).rawValue,
            isActive: window?.isKeyWindow ?? false,
            lastActiveAt: lastActiveTimes[key] ?? previous?.lastActiveAt ?? now,
            tabCount: manager.tabs.count,
            isMinimized: window?.isMiniaturized ?? false)
    }

    /// Called from applicationShouldTerminate — windows are still open here.
    /// Force-persists every window, records the live session index, and
    /// flushes the DiskStore debounce queue synchronously.
    func prepareForTermination() {
        isTerminating = true
        AppPrefs.defaults.set(false, forKey: Self.runningSentinelKey)
        persistAll(force: true)
        var keys = managers.compactMap { $0.manager?.sessionKey }
        // 一扇窗都不剩（用户关了最后一扇窗）：仍把最后关闭的会话作为
        // "最近会话"——下次启动照常恢复，而不是把它归档掉。
        if keys.isEmpty, let lastClosed = lastClosedSessionKey, !lastClosed.isEmpty {
            keys = [lastClosed]
        }
        // 本次运行期间关掉的**其他**窗口：key 还在旧 index 里但不在此次的
        // live 集合——先归档（既有机制，可经"恢复已归档会话"找回）再落
        // 新 index。不归档的话文件会一直躺着，且旧 index 会在下次启动
        // 参与"最近会话"择取（幽灵窗口复活事件的一半根因）。
        pruneOrphanSessions(keeping: Set(keys), removeIndex: false)
        DiskStore.save(keys, key: Self.indexKey)
        DiskStore.flushSync()
    }

    /// 最近关闭的窗口的会话 key：关掉**最后一扇窗**再退出时，仍把它作为
    /// "上次会话"留给下次启动采纳（关窗 ≠ 清仓；Chrome 同语义）。
    private var lastClosedSessionKey: String?

    /// 记录一扇用户关闭的窗口（整窗快照，供 RecentlyClosedPanel 重开）。
    /// 同步取快照，延迟判定是否真的关闭——退出流程与 SwiftUI 场景重建都会
    /// 误发 willClose（2026-11-11 实测：退出时把全部窗口记成"已关闭"、
    /// 关测试窗时把用户窗也记了一条）。
    private func stageClosedWindowRecord(_ manager: TabManager, key: String) {
        var savedTabs: [SavedTab] = []
        manager.appendSessionTabs(into: &savedTabs, force: true)
        guard !savedTabs.isEmpty else { return }
        let window = WindowSurfaceRegistry.shared.window(for: key)
            ?? manager.selectedTab?.browser.webView.window
        let frame = window.map {
            WindowFrame(x: $0.frame.origin.x, y: $0.frame.origin.y,
                        width: $0.frame.size.width, height: $0.frame.size.height)
        }
        let fallbackTitle = manager.tabs.first(where: { !$0.isOnNewTabPage })?.displayTitle ?? ""
        let windowTitle = window?.title ?? ""
        let title = windowTitle.isEmpty ? fallbackTitle : windowTitle
        let session = SavedSession(tabs: savedTabs,
                                   selectedIndex: manager.selectedIndex,
                                   profileID: manager.profileID,
                                   splitPartnerTabID: manager.splitPartnerID)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !self.isTerminating else { return }
            // 窗口其实还活着（场景重建/误发 willClose）：不记录。
            let alive = self.managers.compactMap(\.manager).contains { other in
                other.sessionKey == key
                    && other.tabs.contains { $0.browser.webView.window?.isVisible == true }
            }
            guard !alive else { return }
            ClosedWindowStore.shared.record(session: session, frame: frame, title: title)
        }
    }

    /// 窗口关闭时摘除其 manager（ContentView 的 willClose 观察调用）。
    /// 不摘除的话：SwiftUI 窗口 close 后实例不立即释放 → manager 存活 →
    /// 退出时它照样 persistAll + 进 index → 下次启动多还一扇窗/抢"最近
    /// 会话"位（2026-10-15 实测：测试窗口关掉后复活成幽灵窗口）。
    func unregister(_ manager: TabManager) {
        if let key = manager.sessionKey {
            lastClosedSessionKey = key
            // 整窗快照（v0.8.52 批 2）：只在**真的关了**这扇窗时记录。
            // 同步取快照（标签还在），1.5s 后再决定：退出流程中（isTerminating）
            // 或窗口其实还活着（SwiftUI 场景重建会误发 willClose）都不记录。
            if !isTerminating, WindowRoleRegistry.shared.role(for: key) == .user {
                stageClosedWindowRecord(manager, key: key)
            }
            // **关窗即归档它的会话文件**（v0.7.18）：文件留在 storage/ 会变成
            // 下次启动"最近会话"采纳的诱饵——实测一天攒了 23 个已关窗口的
            // 会话文件，直接导致"幽灵窗口/投递目标指向已关窗口/启动找不到
            // 活动会话"这一串；归档后仍可从「已归档会话」面板找回。
            //
            // **最后一扇窗不归档**：关了它再退出时，它要按上面
            // lastClosedSessionKey 的语义留作"最近会话"（prepareForTermination
            // 会把它写进索引）被下次启动采纳——归档了索引就指向一个不在
            // storage/ 的 key，而采纳侧"跳过无文件的 key"会把它滤掉，用户
            // 回来看到的是更旧的会话甚至空白窗口。
            //
            // **退出中不归档**：若 AppKit 在终止流程里给窗口补发 willClose
            // （非用户关窗），此刻索引已经写好（prepareForTermination），
            // 再归档就是"索引指向已归档文件"——把索引里全部活动窗口的会话
            // 都变成采纳不到的死键。退出路径的落盘/归档由 prepareForTermination
            // 一手包办，这里只认真正的用户关窗。
            //
            // "还有别的窗口吗"**不能只数存活 manager**：SwiftUI 关闭窗口后
            // 实例不立即释放（本类注释的老现象），已关窗口的 manager 会滞留
            // 存活一阵；再加上无会话键的游离 manager（离屏快照等一次性实例），
            // 按存活数判断会把"最后一扇窗"误判成"还有别的窗"（2026-10-16 实测：
            // 关掉唯一窗口时 othersRemain=true，用户会话被归档、下次启动恢复
            // 落空）。判据改看**真正挂在窗口上的视图**：别的 manager 只要有一
            // 个标签的 webview 还挂在活的 NSWindow 上，才算"还有窗口"。
            // 挂起标签没有挂上去 → 可能少算（少算的方向是"保守不归档"，安全）。
            let live = managers.compactMap(\.manager)
            let othersRemain = live.contains { other in
                other !== manager && other.tabs.contains { $0.browser.webView.window != nil }
            }
            let archived = othersRemain && !isTerminating
            if archived {
                archiveSessionFile(key: key)
            }
            let othersInfo = live.filter { $0 !== manager }
                .map { "\($0.sessionKey ?? "nokey")/\($0.tabs.count)t" }
                .joined(separator: ",")
            Log.tabs.info("close: key=\(key, privacy: .public) others=[\(othersInfo, privacy: .public)] terminating=\(self.isTerminating, privacy: .public) archived=\(archived, privacy: .public)")
        }
        managers.removeAll { $0.manager == nil || $0.manager === manager }
        if activeManager === manager {
            activeManager = managers.compactMap(\.manager).last
        }
    }

    /// Moves session files whose windows were closed since the last
    /// termination into an archive (newest 5 kept) instead of deleting them
    /// — a wrongly-pruned session would be unrecoverable. No-op when the
    /// index is missing (crash before quit — keep everything rather than
    /// guess).
    /// - Parameter removeIndex: 归档后是否删除索引。**启动路径**要删（旧索引
    ///   已消费，删除防止被下次启动误采纳）；**退出路径**（prepareForTermination）
    ///   传 false——那里紧接着就要写新索引，先删再写只会引入同键 remove/save
    ///   竞态（2026-10-15 实测：索引被旧代 remove 抹掉，会话恢复全丢）。
    func pruneOrphanSessions(keeping keep: Set<String>, removeIndex: Bool = true) {
        guard let index: [String] = DiskStore.load([String].self, key: Self.indexKey) else { return }
        var archived: [String] = DiskStore.load([String].self, key: Self.archiveIndexKey) ?? []
        let fm = FileManager.default
        // Agent 角色的会话永远不归档：它由 Agent 窗口按角色恢复（v0.8.23）。
        let protected = keep.union(WindowRoleRegistry.shared.agentSessionKeys())
        for key in index where !protected.contains(key) {
            if let name = Self.moveToArchive(key: key) {
                archived.append(name)
            }
        }
        while archived.count > 5 {
            let oldest = archived.removeFirst()
            try? fm.removeItem(at: Self.archiveDirectory.appendingPathComponent(oldest))
        }
        DiskStore.save(archived, key: Self.archiveIndexKey)
        if removeIndex {
            DiskStore.remove(key: Self.indexKey)
        }
    }

    /// 读一个归档会话（不落盘、不替换窗口）：整窗重开/开新窗用。
    func archivedSession(named fileName: String) -> SavedSession? {
        guard Self.isSafeArchiveName(fileName) else { return nil }
        let url = Self.archiveDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let session = try? JSONDecoder().decode(SavedSession.self, from: data),
              !session.tabs.isEmpty else { return nil }
        return session
    }

    /// 从归档恢复一个会话到指定窗口（**替换**其标签；与工作区恢复同一
    /// apply 路径）。返回恢复后的标签数；文件名非法（含路径分隔/穿越）或
    /// 文件损坏返回 nil。fileName 只接受归档目录里的**纯文件名**。
    func restoreArchivedSession(named fileName: String,
                                into manager: TabManager,
                                settings: Settings,
                                contentBlocker: ContentBlockerStore,
                                videoAdBlocker: VideoAdBlocker) -> Int? {
        guard Self.isSafeArchiveName(fileName) else { return nil }
        let url = Self.archiveDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let session = try? JSONDecoder().decode(SavedSession.self, from: data),
              !session.tabs.isEmpty else { return nil }
        if let pid = session.profileID {
            manager.profileID = pid
            manager.profileDataStore = ProfileStore.shared.dataStore(for: pid)
        }
        manager.apply(session: session,
                      javaScriptEnabled: settings.isJavaScriptEnabled,
                      contentBlocker: contentBlocker,
                      videoAdBlocker: videoAdBlocker)
        return manager.tabs.count
    }

    /// 删除一个归档（文件 + 归档索引条目）。同上只接受纯文件名。
    func removeArchivedSession(named fileName: String) -> Bool {
        guard Self.isSafeArchiveName(fileName) else { return false }
        let url = Self.archiveDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        try? FileManager.default.removeItem(at: url)
        var archived: [String] = DiskStore.load([String].self, key: Self.archiveIndexKey) ?? []
        archived.removeAll { $0 == fileName }
        DiskStore.save(archived, key: Self.archiveIndexKey)
        return true
    }

    /// 把一个会话文件移进归档（幂等；文件不存在返回 nil）。归档索引一并更新，
    /// 超过上限裁掉最旧——`pruneOrphanSessions` 与 `unregister` 共用。
    private func archiveSessionFile(key: String) {
        guard let name = Self.moveToArchive(key: key) else { return }
        var archived: [String] = DiskStore.load([String].self, key: Self.archiveIndexKey) ?? []
        archived.append(name)
        while archived.count > 5 {
            let oldest = archived.removeFirst()
            try? FileManager.default.removeItem(at: Self.archiveDirectory.appendingPathComponent(oldest))
        }
        DiskStore.save(archived, key: Self.archiveIndexKey)
    }

    nonisolated static func moveToArchive(key: String) -> String? {
        let fm = FileManager.default
        let source = DiskStore.directory.appendingPathComponent("\(key).json")
        guard fm.fileExists(atPath: source.path) else { return nil }
        try? fm.createDirectory(at: archiveDirectory, withIntermediateDirectories: true)
        let name = "archived-\(key)-\(Int(Date().timeIntervalSince1970)).json"
        do {
            try fm.moveItem(at: source, to: archiveDirectory.appendingPathComponent(name))
            return name
        } catch {
            return nil
        }
    }

    /// 归档文件名只允许"纯文件名 + archived- 前缀 + .json 后缀"（防路径穿越）。
    nonisolated static func isSafeArchiveName(_ name: String) -> Bool {
        !name.isEmpty
            && name.hasPrefix("archived-")
            && name.hasSuffix(".json")
            && !name.contains("/") && !name.contains("\\") && !name.contains("..")
    }

    nonisolated static var archiveDirectory: URL {
        return StorageRoot.directory
            .appendingPathComponent("session-archives", isDirectory: true)
    }

    /// One-time adoption of the pre-multiwindow merged session; removes the
    /// legacy key so it can't be adopted twice.
    func takeLegacySession() -> SavedSession? {
        guard let session = DiskStore.load(SavedSession.self, key: Self.legacyStorageKey) else { return nil }
        DiskStore.remove(key: Self.legacyStorageKey)
        return session
    }

    /// The most recent session key from the last clean termination's index —
    /// the "continue where you left off" candidate for a freshly launched
    /// first window (whose own window-value restoration never happens on
    /// macOS 26; see ContentView's adoption path).
    ///
    /// 崩溃回收（0.3.8）：哨兵在启动时置位、干净退出时清除——哨兵仍在
    /// = 上次异常终止。此时 index 是更早一次干净退出的（过期），改按
    /// 文件 mtime 找最新的 session-*.json（15s 定时器崩溃前一直在写）。
    func mostRecentSessionKey() -> String? {
        if launchedAfterCrash {
            return newestSessionFileKey()
        }
        let fm = FileManager.default
        // v0.8.53 回归修正：首窗采纳"你最后在用的那扇窗"——v2 快照里活动的、
        // 最近活跃的用户窗口。旧逻辑取 index 顺序的最后一个，而 index 顺序 =
        // 退出时的注册顺序，多窗口下常常不是你最后在用的那扇。
        if let snapshots: [WindowSnapshot] = DiskStore.load([WindowSnapshot].self,
                                                            key: Self.windowIndexKey),
           !snapshots.isEmpty {
            let candidates = snapshots
                .filter { $0.role == "user" || $0.role.isEmpty }
                .filter { $0.tabCount > 0 }
                .sorted { a, b in
                    if a.isActive != b.isActive { return a.isActive }
                    if a.lastActiveAt != b.lastActiveAt { return a.lastActiveAt > b.lastActiveAt }
                    return a.sessionKey < b.sessionKey
                }
            if let picked = candidates.first(where: { snapshot in
                fm.fileExists(atPath: DiskStore.directory
                    .appendingPathComponent("\(snapshot.sessionKey).json").path)
                    && !WindowRoleRegistry.shared.isAgentSession(snapshot.sessionKey)
                    && DiskStore.load(SavedSession.self, key: snapshot.sessionKey)?
                        .tabs.isEmpty == false
            }) {
                return picked.sessionKey
            }
            // v2 全部无效 → 落回旧 index 逻辑
        }
        guard let index: [String] = DiskStore.load([String].self, key: Self.indexKey) else { return nil }
        // **跳过无文件的 key**：纯无痕窗口的可存标签为空，15s tick 会
        // `DiskStore.remove` 自己的会话文件，但 index（上次干净退出写的）
        // 仍列着它的 key——`index.last` 若恰是它，"继续上次会话"就采纳了
        // 一个空 key、真正最新的会话反而不被采纳（P2：纯无痕窗口删自己
        // 会话文件的余波）。
        return index.last {
            fm.fileExists(atPath: DiskStore.directory
                .appendingPathComponent("\($0).json").path)
                // 用户窗口不得把 Agent 会话当成"上次的浏览会话"（v0.8.23）。
                && !WindowRoleRegistry.shared.isAgentSession($0)
        }
    }

    /// 启动哨兵：进程起来即置位；prepareForTermination 清除。
    /// （键值在 launchedAfterCrash 初始化器处内联。）

    // MARK: - 崩溃多窗口恢复（v0.8.0）

    private var pendingRestoreKeys: [String] = []

    /// 崩溃后除首窗外的其他存活窗口会话（最多 `limit` 个）。
    /// index 由 `persistAll` 每 15s 写成 live 集合；没有 index（升级前的旧
    /// 崩溃）时退回只恢复首窗（不猜文件归属）。
    func crashRestoreSessionKeys(excluding: String?, limit: Int = 4) -> [String] {
        guard launchedAfterCrash,
              let index: [String] = DiskStore.load([String].self, key: Self.indexKey) else { return [] }
        let fm = FileManager.default
        var seen = Set<String>()
        var keys: [String] = []
        for key in index where key != excluding {
            guard !WindowRoleRegistry.shared.isAgentSession(key) else { continue }
            guard seen.insert(key).inserted else { continue }
            let path = DiskStore.directory.appendingPathComponent("\(key).json").path
            guard fm.fileExists(atPath: path),
                  let session = session(forKey: key),
                  !session.tabs.isEmpty else { continue }
            keys.append(key)
            if keys.count >= limit { break }
        }
        return keys
    }

    func enqueueRestoreKeys(_ keys: [String]) {
        pendingRestoreKeys = keys
        pendingRestoreFrames = [:]
    }

    /// 本次启动要补开的窗口（v0.8.52）：优先用 v2 快照（带 frame）；没有 v2
    /// 且是崩溃启动时回退旧 index（帧缺失）。上限/年龄/角色过滤在
    /// `WindowRestoreCore.plan`。
    func restorationPlan(excluding adoptedKey: String?,
                         mode: WindowRestoreMode) -> [WindowSnapshot] {
        guard mode == .all else { return [] }
        let fm = FileManager.default
        var stored = DiskStore.load([WindowSnapshot].self, key: Self.windowIndexKey) ?? []
        if stored.isEmpty, launchedAfterCrash {
            stored = crashRestoreSessionKeys(excluding: adoptedKey, limit: 40).map { key in
                WindowSnapshot(sessionKey: key, frame: nil,
                               role: WindowRoleRegistry.shared.role(for: key).rawValue,
                               isActive: false,
                               lastActiveAt: sessionFileDate(key) ?? .distantPast,
                               tabCount: session(forKey: key)?.tabs.count ?? 0)
            }
        }
        guard !stored.isEmpty else { return [] }
        // 用磁盘上的真实会话校正 tabCount（快照可能落后一个 tick），并筛出
        // 真有非空会话文件的 key。
        var existing = Set<String>()
        let corrected = stored.map { snapshot -> WindowSnapshot in
            let path = DiskStore.directory
                .appendingPathComponent("\(snapshot.sessionKey).json").path
            guard fm.fileExists(atPath: path),
                  let session = session(forKey: snapshot.sessionKey),
                  !session.tabs.isEmpty else { return snapshot }
            existing.insert(snapshot.sessionKey)
            var copy = snapshot
            copy.tabCount = session.tabs.count
            return copy
        }
        return WindowRestoreCore.plan(snapshots: corrected, mode: mode,
                                      existingKeys: existing, adoptedKey: adoptedKey,
                                      now: Date())
    }

    /// 首窗自己恢复时用：该 key 上次保存的 frame（v2 索引）。
    func storedFrame(for key: String?) -> WindowFrame? {
        guard let key else { return nil }
        let stored = DiskStore.load([WindowSnapshot].self, key: Self.windowIndexKey) ?? []
        return stored.first { $0.sessionKey == key }?.frame
    }

    /// 本窗排定的 frame 与阶梯序号（补开窗口用）。
    func pendingRestoreFrame(for key: String?) -> (frame: WindowFrame, cascade: Int)? {
        guard let key else { return nil }
        return pendingRestoreFrames[key]
    }

    /// 运行期恢复（整窗重开/工作区开新窗）用：只排 frame，不动待认领 key 队列。
    func stageFrame(for key: String, frame: WindowFrame?, cascade: Int = 0) {
        guard let frame else { return }
        pendingRestoreFrames[key] = (frame, cascade)
    }

    func enqueueRestoreSnapshots(_ snapshots: [WindowSnapshot]) {
        pendingRestoreKeys = snapshots.map(\.sessionKey)
        pendingRestoreFrames = [:]
        let cascades = WindowRestoreCore.cascadeIndexes(for: snapshots.map(\.frame))
        for (snapshot, cascade) in zip(snapshots, cascades) {
            guard let frame = snapshot.frame else { continue }
            pendingRestoreFrames[snapshot.sessionKey] = (frame, cascade)
        }
    }

    /// 计划补开但尚未被任何窗口认领的数量（自愈探针用）。
    var pendingRestoreCount: Int { pendingRestoreKeys.count }

    private var pendingRestoreFrames: [String: (frame: WindowFrame, cascade: Int)] = [:]

    private func sessionFileDate(_ key: String) -> Date? {
        let path = DiskStore.directory.appendingPathComponent("\(key).json").path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// 新开的窗口在普通恢复前先认领一个待恢复会话（崩溃多窗口恢复用）。
    func takePendingRestoreKey() -> String? {
        pendingRestoreKeys.isEmpty ? nil : pendingRestoreKeys.removeFirst()
    }

    /// 扫描 session-*.json，返回 mtime 最新的 key。
    private func newestSessionFileKey() -> String? {
        let fm = FileManager.default
        let dir = DiskStore.directory
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return nil
        }
        let newest = files
            .filter { $0.lastPathComponent.hasPrefix("session-") && $0.pathExtension == "json" }
            .filter {
                !WindowRoleRegistry.shared.isAgentSession(
                    $0.deletingPathExtension().lastPathComponent)
            }
            // 空会话文件（纯无痕窗口的余波）不做采纳候选——否则崩溃后
            // "最新文件"是零标签会话，真正有标签的会话反而不被采纳。
            .filter { file in
                guard let session = DiskStore.load(SavedSession.self, key: file.deletingPathExtension().lastPathComponent) else {
                    return false
                }
                return !session.tabs.isEmpty
            }
            .max { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }
        return newest.map { $0.deletingPathExtension().lastPathComponent }
    }

    /// Loads a stored session without consuming it.
    func session(forKey key: String) -> SavedSession? {
        DiskStore.loadWithBackup(SavedSession.self, key: key)
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.persistAll(force: false)
            }
        }
        // Belt and suspenders: applicationShouldTerminate already prepared
        // termination; willTerminate re-persists (idempotent) and flushes.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            // 这里保留 assumeIsolated（v0.9.19 F2 逐个判断的结果）：willTerminate
            // 的落盘必须在进程退出前**同步**完成，跳 Task 可能赶不上；回调队列
            // 是 .main，主线程保证成立。
            MainActor.assumeIsolated {
                TabSessionCoordinator.shared.prepareForTermination()
            }
        }
    }
}
