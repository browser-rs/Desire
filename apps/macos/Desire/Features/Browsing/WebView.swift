import AppKit
import ObjectiveC
import os
import Combine
import Security
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// A non-empty text selection reported by `selection-ai.js`, with the
/// selection rect in viewport CSS pixels (for positioning the AI bar).
/// `edit` 非空表示选区落在可编辑元素里（就地改写，v0.9.4 件 3-1）。
struct SelectionAIInfo: Equatable {
    let text: String
    let viewportX: CGFloat
    let viewportY: CGFloat
    var edit: SelectionEditAnchor? = nil
}

/// A pending `beforeunload` confirmation: the page has registered a
/// beforeunload handler and is navigating away, and the user (or the
/// automation bridge) must choose to leave (discard form data) or stay.
/// `respond` is single-fire — the sheet button and the bridge may race.
@MainActor
final class PendingBeforeUnload {
    let message: String
    /// Dismisses the on-screen sheet programmatically (set by the
    /// coordinator that presented it); a no-op when the user already clicked.
    var programmaticDismiss: (() -> Void)?

    private let completion: (Bool) -> Void
    private var resolved = false

    init(message: String, completion: @escaping (Bool) -> Void) {
        self.message = message
        self.completion = completion
    }

    func respond(leave: Bool) {
        guard !resolved else { return }
        resolved = true
        programmaticDismiss?()
        completion(leave)
    }
}

/// 高危下载确认（0.2.15 加固）：安装器/可执行脚本/磁盘镜像的下载在
/// navigationResponse 决策点被取消，改为挂起这条非阻塞确认（模态
/// NSAlert 会冻结自动化桥——密码保存条的同款教训）。确认后 URL 进
/// `dangerousDownloadAllowedURLs` 白名单并重载放行一次。
@MainActor
final class PendingDangerousDownload {
    let url: URL
    let filename: String
    var programmaticDismiss: (() -> Void)?

    private let completion: (Bool) -> Void
    private var resolved = false

    init(url: URL, filename: String, completion: @escaping (Bool) -> Void) {
        self.url = url
        self.filename = filename
        self.completion = completion
    }

    func respond(_ allow: Bool) {
        guard !resolved else { return }
        resolved = true
        programmaticDismiss?()
        completion(allow)
    }
}

/// HTTP Basic/Digest 质询的挂起提示（v0.9.19 ①-2）：同一保护空间的多个挑战
/// （主框架 + 子资源 + 重定向）共用一次输入，答复后统一续跑。
@MainActor
final class PendingAuthChallenge {
    let space: URLProtectionSpace
    private var completions: [(URLSession.AuthChallengeDisposition, URLCredential?) -> Void] = []
    private var resolved = false

    var host: String { space.host }
    var realm: String { space.realm ?? "" }

    init(space: URLProtectionSpace) {
        self.space = space
    }

    func matches(_ other: URLProtectionSpace) -> Bool {
        other.host == space.host && other.port == space.port
            && (other.realm ?? "") == (space.realm ?? "")
            && other.protocol == space.protocol
    }

    func queue(_ completion: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard !resolved else {
            completion(.performDefaultHandling, nil)
            return
        }
        completions.append(completion)
    }

    func respond(user: String, password: String) {
        guard !resolved else { return }
        resolved = true
        let credential = URLCredential(user: user, password: password, persistence: .forSession)
        // 会话级缓存：同一保护空间的后续挑战（跳转/刷新/子资源）不再弹栏。
        URLCredentialStorage.shared.set(credential, for: space)
        let pending = completions
        completions.removeAll()
        for completion in pending { completion(.useCredential, credential) }
    }

    func cancel() {
        guard !resolved else { return }
        resolved = true
        let pending = completions
        completions.removeAll()
        for completion in pending { completion(.cancelAuthenticationChallenge, nil) }
    }
}

@MainActor
class BrowserState: ObservableObject {
    /// 主 webview。**懒建**（v0.8.84 批 1B）：恢复期未选中的标签以
    /// `deferWebView: true` 构造——配置与 webview 都推迟到首次访问。
    /// 唤醒入口（`Tab.restoreSuspendedState`）先置 `isWebViewWakeExpected`；
    /// 标签仍挂起时被访问 = 启动路径违规触碰，计"意外建"并 fault（带栈）。
    /// 除本类型的 `createWebViewNow()`/`rebuildWebView()` 外不得赋值。
    private var _webView: BrowserWKWebView?
    /// 下一次 webview 创建是否属于预期唤醒（唤醒入口置位、创建即消费）。
    var isWebViewWakeExpected = false
    /// 该实例是否走懒建（恢复标签）。非懒建实例在 init 即创建。
    private let isDeferredWebView: Bool
    /// 懒建计数（全部原因）——`/diag/startup.lazyWebViews` 读取。
    static private(set) var lazyWebViewCreations = 0
    /// **意外建**计数：挂起中的懒建标签被启动/遍历路径触碰。
    static private(set) var unexpectedLazyWebViewCreations = 0
    static private(set) var lastUnexpectedLazyCreation: String?
    /// 骨架重建计数（v0.9.19 ①-1）：深度挂起每轮巡检重建的 webview 数。
    /// 此前无计数——"每 60s 重建所有超限标签"只能靠日志推断（R16）。
    static private(set) var skeletonRebuilds = 0

    /// 回答挂起的 HTTP 认证（v0.9.19 ①-2）。
    func resolveAuth(user: String, password: String) {
        pendingAuth?.respond(user: user, password: password)
        pendingAuth = nil
    }

    func cancelAuth() {
        pendingAuth?.cancel()
        pendingAuth = nil
    }

    var hasLiveWebView: Bool { _webView != nil }
    /// 不创建 webview 的读取（v0.9.19 ①-1）：渲染/诊断路径用它，懒建标签被
    /// 遍历时拿 nil 而不是把 webview 建出来（工具栏/标签资源中心此前会在
    /// 启动或切换时给挂起标签打"意外建"fault）。
    var existingWebView: BrowserWKWebView? { _webView }
    var webView: BrowserWKWebView { ensureWebView(reason: .access) }

    enum WebViewCreationReason { case eager, wake, access, rebuild }

    @discardableResult
    func ensureWebView(reason: WebViewCreationReason) -> BrowserWKWebView {
        if let w = _webView { return w }
        let unexpected = isDeferredWebView && reason == .access && !isWebViewWakeExpected
        let wv = createWebViewNow(reason: reason)
        isWebViewWakeExpected = false
        Self.lazyWebViewCreations += 1
        if unexpected {
            Self.unexpectedLazyWebViewCreations += 1
            let stack = Thread.callStackSymbols.dropFirst(2).prefix(6).joined(separator: " | ")
            Self.lastUnexpectedLazyCreation = String(stack.prefix(400))
            Log.tabs.fault("lazy webview created while tab suspended (unexpected touch) — \(stack, privacy: .public)")
        }
        return wv
    }
    /// DPP（Desire Page Protocol）：当前页面解析出的协议（didFinish 后由
    /// coordinator 解析缓存）。nil = 页面无协议。pageExtract/pageProtocol
    /// 工具与 page_context 增强消费。
    var pageProtocol: DesireProtocol? = nil
    /// F-17：页面原生声明（适配包合并前）与 JS 解析层（L3/L2/L1/L0）；
    /// 仅运行时检查用途，不持久化、不进协议编码。
    var pageNativeProtocol: DesireProtocol? = nil
    var pageProtocolLayer: String? = nil
    /// F-17：解析时实际应用的适配包快照（之后启停/改包不影响来源解释）。
    var appliedAdapterSnapshot: DPPAdapter? = nil
    /// 最近一次成功 DPP 动作（v0.9.11 ⑧-1）：每 tab 一条，导航/刷新清空；
    /// pageUndo 只认这一条。
    var lastDPPAction: DPPActionUndoCore.Record? = nil
    /// 本页 DPP 解析**已经完成**（无论有没有协议）。与 pageProtocol 搭配
    /// 区分"还没解析完"和"解析了、无协议"——navigate 的 signals.ready 等
    /// 待靠它避免给每个普通页面白加延迟。
    var pageProtocolChecked = false
    /// DPP 站点级声明（`/.well-known/desire.json`，仅在页面声明了协议时
    /// 拉取——渐进，不把每次导航升级成站点指纹探针）。消费走 effectiveProtocol。
    var siteProtocol: DesireProtocol? = nil
    /// 跨源子框架的 DPP 声明（0.7 切片一）：每个未见过的框架 URL 一条，
    /// frameInfo 供 per-frame 提取/动作（切片二）定位框架。导航即清空。
    struct FrameProtocolEntry {
        let url: URL
        let frameInfo: WKFrameInfo
        let declaration: DesireProtocol
        var layer: String? = nil
    }
    var frameProtocols: [FrameProtocolEntry] = []
    /// 子框架登记（v0.9.20 ③-1）：**所有** iframe（含未声明 DPP 的跨源帧）
    /// 最近一次上报的 URL 与 frameInfo，供通用工具的 `frame` 参数定位。
    /// 只按 URL 去重（同 URL 的多个 iframe 视为一个——与 DPP 帧登记同口径）；
    /// 主框架导航清空。
    struct FrameEntry {
        let url: URL
        let frameInfo: WKFrameInfo
    }
    var frames: [FrameEntry] = []
    /// 站点级 + 页面级合并视图：页面级字段优先，context 逐键覆盖。
    /// profile 缺省时经站点级页面地图（pages）按当前路径回补全。
    var effectiveProtocol: DesireProtocol? {
        var merged = DesireProtocol.merged(
            site: siteProtocol, page: pageProtocol,
            frames: frameProtocols.map { ($0.url.absoluteString, $0.declaration) })
        if var m = merged, m.profile == nil, let path = webView.url?.path,
           let hint = siteProtocol?.pageMapProfile(for: path) {
            m.profile = hint
            merged = m
        }
        return merged
    }
    /// 插件消息 handler（extensionWorld + per-plugin world）是否已注册——
    /// Coordinator.observe() 置位、stopObserving() 复位。新 webview 的首次
    /// 加载可能快于 SwiftUI 建 representable，内容脚本此时 postMessage 会
    /// 静默丢失（WebKit 丢给未接线的 handler 名，不抛错）——didFinish 的
    /// 插件注入在未就绪时改为挂起，注册完成后补跑（consumePendingPluginInject）。
    var areExtHandlersRegistered = false
    /// 挂起中的插件注入（值 = didFinish 的页面 URL）。
    var pendingPluginInjectURL: URL?
    /// This page runs in an incognito tab (non-persistent data store).
    /// Downloads created here are tagged private so they never reach the
    /// shared download history on disk.
    let isIncognito: Bool
    /// Current user text selection (nil when collapsed/empty) — drives the
    /// selection AI bar in `SelectedTabContent`.
    @Published var selectionAI: SelectionAIInfo?
    @Published var estimatedProgress: Double = 0
    /// 本地视频「播放模式」（IINA 式）：收起标签栏/工具栏，画面占满内容区。
    /// 由 MediaViewerView 经 SelectedTabContent 的闭包驱动；chrome gate 见
    /// ContentView.PlayerImmersiveGate（Tab 侧有对应的选择性转发 sink）。
    @Published var mediaPlayerImmersive = false
    @Published var pageTitle: String = "Desire"
    @Published var isSecure: Bool = false
    /// 混合内容（0.2.15 加固）：https 页面上加载的 http 子资源计数。
    /// scripts 单列——被动脚本才是真正的风险面。
    @Published var mixedContentTotal: Int = 0
    @Published var mixedContentScripts: Int = 0
    /// 高危下载确认（非阻塞条 + 桥可代答）。
    @Published var pendingDangerousDownload: PendingDangerousDownload?
    /// 用户确认"仍然下载"的 URL——重载放行一次后移除。
    var dangerousDownloadAllowedURLs: Set<String> = []
    /// WebExtension：该页是否有 tabs.* 事件监听（决定事件 hub 是否向此
    /// 页 evaluate）。
    var hasExtensionTabListeners = false
    /// OTP 提示条（0.3.6）：页面出现验证码输入框时非 nil（值为字段名），
    /// 导航开始时清空。
    @Published var pendingOTPHint: String?
    @Published var lastError: Error?
    /// 严格 HTTPS-only 下升级失败的 HTTP 原地址（v0.8.80）：非 nil = 错误页显示
    /// "继续访问 HTTP 版本"按钮；点击后加载并清空。成功导航 / 重载时清空。
    @Published var insecureFallbackURL: URL?
    /// Default comes from 设置 ▸ Appearance ▸ Page Zoom (UserDefaults 直读,
    /// 对新建标签生效；已存在的标签不受影响)。
    @Published var pageZoom: Double = AppPrefs.defaults.object(forKey: "defaultPageZoom") as? Double ?? 1.0
    @Published var serverTrust: SecTrust?
    @Published var isPlayingAudio: Bool = false
    /// 超级拖拽（0.7.13）：链接 mousedown 上报（宿主在 mouseUp 判定拖动）。
    /// 由 TabManager 装配（MouseGestureStore 开启时才有实现）。
    var superDragLinkHandler: ((String?) -> Void)?
    @Published var isMuted: Bool = false
    /// 本标签刚被**主动挂起**（blank 掉页面）。WebKit 随后回收该 WebContent
    /// 进程是预期行为，不能再记成"渲染进程崩溃"（用户切回来会看到误报横幅）。
    var suspendedIntentionally = false
    /// 最近一次挂起恢复的时刻（v0.9.19 ①-1）：内容进程在恢复后 3 秒内退出
    /// 归为 `restoreRace`（恢复方式问题），其余才记普通崩溃——区分"我们的
    /// 恢复路径把进程弄死了"与"页面自己崩了"。
    var lastRestoreAt: Date?
    /// 渲染进程崩溃自愈中（0.6.4）：自动重载完成（didCommit）即清除。
    @Published var contentProcessCrashed = false
    /// 防崩溃循环命中（v0.7.28）：10s 内二次崩溃时不再自动重载——横幅要
    /// 如实写"已停止自动刷新"，不能再说"页面已自动恢复"。
    @Published var crashAutoReloadSuppressed = false
    /// 最近一次滚动位置（v0.7.29）：内容进程崩溃后用于恢复；正常导航清零。
    @Published var lastScrollY: Double = 0
    var pendingScrollRestore: Double?
    /// 大页面守护代理指标（page-perf.js 每 5s 上报；WebKit 无公开 per-tab 内存）。
    @Published var lastDomNodeCount = 0
    /// 视频速度接管值（0.6.5；1 = 未接管）。
    @Published var playbackRate: Double = 1
    @Published var lastLongTaskCount = 0
    @Published var lastLongTaskMs = 0
    @Published var isReadingMode = false

    /// 视频速度接管（0.6.5）：经 video-speed.js 页面桥应用到当前与未来
    /// 媒体元素；rate 钳制 0.25–3。
    func setPlaybackRate(_ rate: Double) {
        playbackRate = min(3, max(0.25, rate))
        webView.evaluateJavaScript(
            "window.__desireVideoSpeed && window.__desireVideoSpeed.set(\(playbackRate))",
            completionHandler: nil)
    }
    /// **内建 PDF 查看器**：主框架导航落 PDF 且 WKWebView 不显示时，取消
    /// 导航、下载到本地临时文件、置此 URL——SelectedTabContent 渲染
    /// PDFViewerView（PDFKit）。nil = 非 PDF 查看态。关闭 = 置 nil 并回
    /// 原 URL（viewerReturnURL）。
    @Published var pdfViewerURL: URL?
    /// PDF 进度记忆的稳定身份键（v0.8.21 查缺补漏）：临时文件名带 UUID，
    /// 网页 PDF 每次打开路径都不同——用源 URL 当键才能跨次恢复。
    @Published var pdfViewerSourceKey: String?
    /// 表格直开（v0.8.12 旗舰 A）：非 nil = 该标签渲染表格查看器。
    @Published var spreadsheetViewerURL: URL?
    /// Feed 发现（v0.8.45）：didFinish 探测到 <link rel="alternate" type="*rss*|*atom*">
    /// 时置值（绝对 URL）——工具栏据此显示"订阅此站点"。nil = 本页无 feed。
    @Published var discoveredFeedURL: String?
    @Published var spreadsheetViewerFileName = ""

    /// 图片编辑器（v0.8.12 旗舰 D）：非 nil = 该标签渲染图片编辑器。
    @Published var imageEditorURL: URL?
    @Published var imageEditorFileName = ""
    /// 编辑器会话与 tab 同生命周期（非视图）：SelectedTabContent 只挂当前选中
    /// 标签，会话若活在视图里，切走标签 = 会话销毁 = 未保存状态消失，且 AI
    /// 对后台标签的编辑器无法路由。URL 变化时重建。
    var imageEditorSession: ImageEditorSession?

    /// VideoPro 编辑器会话（与标签同生命周期，ImagePro 同款）：切走标签
    /// 不销毁工程，后台标签的编辑器也能被 `/video/edit session=` 定向。
    var videoProStore: VideoEditorStore?

    /// 打开视频编辑器的唯一入口（路由层调用；**勿在视图 body 里创建**——
    /// 每次重算都会建一个僵尸会话）。
    @discardableResult
    func ensureVideoProStore() -> VideoEditorStore {
        if let videoProStore { return videoProStore }
        let store = VideoEditorStore()
        videoProStore = store
        return store
    }

    /// 打开图片编辑器的唯一入口（路由层调用，勿在视图 body 里创建会话——
    /// StateObject 自动闭包每次重算都会执行，会灌僵尸会话并反复读盘）。
    func openImageEditor(url: URL, fileName: String) {
        // 大图先问（v0.8.91 件 14）：确认档/拒绝档走异步的"问 → 解码"，普通尺寸仍是
        // 同步路径。同一张图正在问时不重复弹。
        if LargeImageGuard.needsPrompt(for: url), imageEditorSession?.fileURL != url {
            guard largeImagePromptURL != url else { return }
            largeImagePromptURL = url
            Task { @MainActor [weak self] in
                _ = await self?.openImageEditorAwaiting(url: url, fileName: fileName)
                self?.largeImagePromptURL = nil
            }
            return
        }
        imageEditorFileName = fileName
        imageEditorURL = url
        if imageEditorSession?.fileURL != url {
            imageEditorSession = ImageEditorSession(fileURL: url, name: fileName)
        }
    }

    /// 等得出结果的打开：大图要等用户在确认框里选，建好会话才回；取消回 nil。
    /// 普通尺寸等价于同步的 `openImageEditor`。
    func openImageEditorAwaiting(url: URL, fileName: String) async -> ImageEditorSession? {
        if LargeImageGuard.needsPrompt(for: url), imageEditorSession?.fileURL != url {
            switch await LargeImageGuard.load(from: url) {
            case .cancelled:
                return nil
            case .image(let image, let downsampledFrom):
                guard let image else { return nil }
                imageEditorFileName = fileName
                imageEditorURL = url
                let session = ImageEditorSession(fileURL: url, name: fileName,
                                                 preloaded: image, downsampledFrom: downsampledFrom)
                imageEditorSession = session
                return session
            }
        }
        openImageEditor(url: url, fileName: fileName)
        return imageEditorSession
    }

    /// 正在等确认框的那张大图（防重复弹）。
    private var largeImagePromptURL: URL?

    /// 压缩包查看器（v0.8.12 旗舰 C）：非 nil = 该标签渲染 ArchiveViewer。
    @Published var archiveViewerURL: URL?
    @Published var archiveViewerFileName = ""

    /// 办公文档查看器（v0.8.12 旗舰 B）：非 nil = 该标签渲染 DocumentViewer。
    @Published var documentViewerURL: URL?
    @Published var documentViewerFileName = ""
    /// 内置页面（v0.8.27）：about / fallback 等标签内渲染的 desire:// 页面。
    @Published var internalPage: InternalPageKind?
    /// 电子书阅读器（v0.8.34）：书库条目或待导入的本地文件。
    @Published var ebookViewerBookID: UUID?
    @Published var ebookViewerFileURL: URL?
    @Published var ebookViewerFileName = ""
    /// 深链打开书籍时的起始章（`desire://books/<id>?chapter=N`，v0.8.35）。
    @Published var ebookViewerInitialChapter: Int?
    /// 全库搜索跳转时要高亮的关键词（v0.8.36）。
    @Published var ebookViewerInitialQuery: String?
    /// Markdown 工作台（v0.9.3 件 7-3）：非 nil = 该标签渲染可编辑 .md 视图。
    @Published var markdownViewerURL: URL?
    @Published var markdownViewerFileName = ""
    /// JSON 查看器（v0.8.26 办公增强）：非 nil = 该标签渲染 JSONViewer。
    @Published var jsonViewerURL: URL?
    @Published var jsonViewerFileName = ""
    /// 演示文稿查看器（v0.8.26 办公增强）：非 nil = 该标签渲染 PPTX 大纲。
    @Published var presentationViewerURL: URL?
    @Published var presentationViewerFileName = ""
    /// PDF 查看器关闭时返回的页面地址。
    @Published var pdfViewerReturnURL: URL?
    /// PDF 下载中（主框架 PDF 导航的过渡态——渲染进度条而非白页）。
    @Published var isPDFLoading = false
    /// **本地媒体查看器**（拖入 mp4/mov/webm/mp3 等）：AVPlayer 直接播
    /// 本地文件——不走 WKWebView file:// 媒体管线（受播放策略/进程状态
    /// 影响，实测出现过元数据不加载的假死且报错不可见）。
    @Published var mediaViewerURL: URL?
    @Published var mediaViewerFileName = ""
    /// 展示用文件名。
    @Published var pdfViewerFileName = ""
    @Published var isReaderLoading = false
    @Published var readerTitle = ""
    @Published var readerContent = ""
    /// 提取时的页面 URL（v0.7.28）：阅读视图用它做 baseURL——相对图片/链接
    /// 才能加载；主文档导航到别的 URL 时据此自动退出阅读模式。
    @Published var readerBaseURLString = ""
    @Published var hoveredLinkURL: String?
    @Published var isPickingElement = false
    /// A beforeunload confirmation awaiting a decision (also resolvable via
    /// the automation bridge). nil when nothing is pending.
    @Published var pendingBeforeUnload: PendingBeforeUnload?
    /// 挂起的 HTTP 认证提示（v0.9.19 ①-2）。
    @Published var pendingAuth: PendingAuthChallenge?
    /// 导航守卫零 JS 化的数据面（v0.8.84 批 2 第 3 件）：`beforeunload-watch.js`
    /// 在页面注册 beforeunload 监听器的瞬间经创建期弱代理置位。导航守卫
    /// 只在此标志为真时跑合成探针——没有监听器的页面（绝大多数）不再付
    /// 一次 JS 往返。新文档 didStart 时复位（documentStart 眼线随新文档
    /// 重新登记）。
    var hasBeforeUnloadListener = false
    // MARK: - 弹窗策略（v0.9.21 ①-1）

    /// 本页被拦掉的弹窗次数：站点规则拦的由开窗决策树精确计数，引擎拦的靠页面探针
    /// （`window.open` 返回 null）上报。新文档开始加载时归零。
    @Published var popupBlocks = 0
    /// 宿主已经把一次无尺寸 `window.open` 转成新标签（返回值只能给页面 null）：
    /// 页面探针会因此误报“被拦弹窗”，这里在短暂窗口内吃掉对应的一次上报。
    private var suppressedPopupProbeReports = 0
    private var popupProbeSuppressionReset: Task<Void, Never>?
    /// 最近一次写给引擎的"无手势放不放行"（没写过 = nil）：值没变就不再写。
    private var appliedGesturelessAllowed: Bool?

    /// 把弹窗策略同步给引擎偏好 `javaScriptCanOpenWindowsAutomatically`。视图创建之后改
    /// 仍然生效（spike (b)），所以导航决策点、设置 / 站点规则变化、界面更新时各同步一次。
    /// host 为 nil = 还不知道站点（创建期、about:blank），只看设置。
    func syncPopupPreference(_ webView: WKWebView, host: String?) {
        let rule = host.flatMap { $0.isEmpty ? nil : $0 }
            .flatMap { AppState.live?.privacy.permissionStore.decision(for: $0, type: .popups) }
        let allowed = PopupPolicyCore.allowsGestureless(
            setting: AppState.live?.settings.blockGesturelessPopups ?? false,
            autoplayNever: createdAutoPlayPolicy == .never, rule: rule)
        guard allowed != appliedGesturelessAllowed else { return }
        appliedGesturelessAllowed = allowed
        webView.configuration.preferences.javaScriptCanOpenWindowsAutomatically = allowed
    }

    /// 站点规则拦下的一次（决策树里有回调，精确计数）。
    func notePopupBlockedByRule() {
        popupBlocks += 1
    }

    /// 页面探针上报：这次 `window.open` 拿到了 null。只有引擎在拦、决策树没在拦时才计数
    /// （站点 deny 时每一次尝试都走决策树，那边已经数过了）。
    func clearPopupProbeSuppression() {
        popupProbeSuppressionReset?.cancel()
        popupProbeSuppressionReset = nil
        suppressedPopupProbeReports = 0
    }

    func expectPopupProbeSuppression() {
        suppressedPopupProbeReports += 1
        popupProbeSuppressionReset?.cancel()
        popupProbeSuppressionReset = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.suppressedPopupProbeReports = 0
        }
    }

    func notePopupProbeReported() {
        if suppressedPopupProbeReports > 0 {
            suppressedPopupProbeReports -= 1
            return
        }
        guard popupBlocks < PopupPolicyCore.probeReportCap else { return }
        let host = existingWebView?.url?.host ?? ""
        let rule = host.isEmpty ? nil
            : AppState.live?.privacy.permissionStore.decision(for: host, type: .popups)
        guard PopupPolicyCore.countsProbe(
            setting: AppState.live?.settings.blockGesturelessPopups ?? false,
            autoplayNever: createdAutoPlayPolicy == .never, rule: rule) else { return }
        popupBlocks += 1
    }

    /// didFinish 发起的页面求值次数（v0.8.84 批 2 第 5 件，didStart 归零；
    /// /page/timing 暴露）——按发起点计，间接路径（双语流水线内部的多段
    /// 求值等）算一次。"简单页面 ≤4" 的验收读数。
    var jsRoundTrips = 0
    /// 守卫决策计数（`/diag/startup.navGuard` 读取）：probe = 有监听器走了
    /// 合成探针；skip = 无监听器零 JS 放行（本项优化的收益面）。
    static var unloadProbesRun = 0
    static var unloadProbesSkipped = 0
    /// 站点触发的工作流提示（v0.8.0）：非模态条，点 Run 才回放。
    @Published var pendingWorkflowSuggestion: WorkflowSuggestion?
    /// Media resources sniffed on this page (network + DOM scan). Cleared
    /// when a navigation commits to a new page. Consumed by the AI
    /// `listPageVideos` tool; capped, session-scoped, never persisted.
    @Published var detectedMedia: [MediaResource] = []
    var onAIElementPicked: ((String, String) -> Void)?
    /// DPP Studio 圈选回调（v0.8.4）：选择器 + outerHTML 摘要。
    var onDPPStudioPick: ((String, String) -> Void)?

    /// 元素拾取器这次是给谁用的。
    ///
    /// 拾取器只有一条消息通道（`elementPicker`），但有三条消费链：DevTools 的
    /// Element 页签、元素屏蔽弹窗、AI 上下文。此前原生侧无条件优先 AI 分支，
    /// 于是 Element 页签永远是空的、屏蔽弹窗也弹不出来。现在由"谁启动拾取"
    /// 显式声明意图，原生侧按意图分发。
    enum ElementPickIntent { case block, devTools, ai, dppStudio }
    var elementPickIntent: ElementPickIntent = .block
    let videoAdBlocker: VideoAdBlocker?
    /// 阅读模式控制器（v0.9.46 B-17）：随标签生命周期共享，弱引用 reader webview。
    let readerController = ReaderController()

    /// webview 创建时烙入的自动播放策略（公开 API 只能在创建期设置）。用于
    /// 识别"创建时被全局档压住、但当前 host 按视频站默认已允许"的边界：
    /// 空白新标签里输入/打开 YouTube 时策略已定格为 requireUserAction，
    /// didFinish 时由 `Coordinator` 用一次可信的 evaluateJavaScript 补播。
    let createdAutoPlayPolicy: AutoPlayPolicy
    /// 自动播策略补烙（v0.8.8）：本标签已因"视频站 + 创建期烙了限制策略"
    /// 就地重开过一次（防循环；见 didFinish 钩子）。
    var autoPlayReopenDone = false

    /// 懒建规格（批 1B）：构造期参数在 init 存下，`createWebViewNow` 消费——
    /// 恢复标签的配置与 webview 都推迟到首次访问。
    private let creationJavaScriptEnabled: Bool
    private let creationContentBlocker: ContentBlockerStore?
    /// 供 Coordinator 在导航提交时应用站点豁免（v0.9.19 ①-3）。
    var pageContentBlocker: ContentBlockerStore? { creationContentBlocker }
    private let creationContainerDataStore: WKWebsiteDataStore?
    private let creationGuestDataStore: WKWebsiteDataStore?
    private let creationDevToolsTabID: UUID?

    init(incognito: Bool = false, javaScriptEnabled: Bool = true, contentBlocker: ContentBlockerStore? = nil, videoAdBlocker: VideoAdBlocker? = nil, autoPlayPolicy: AutoPlayPolicy = .requireUserAction, containerDataStore: WKWebsiteDataStore? = nil, deferWebView: Bool = false, devToolsTabID: UUID? = nil, guestDataStore: WKWebsiteDataStore? = nil) {
        self.isIncognito = incognito
        self.videoAdBlocker = videoAdBlocker
        self.createdAutoPlayPolicy = autoPlayPolicy
        self.creationJavaScriptEnabled = javaScriptEnabled
        self.creationContentBlocker = contentBlocker
        self.creationContainerDataStore = containerDataStore
        self.creationGuestDataStore = guestDataStore
        self.isDeferredWebView = deferWebView
        self.creationDevToolsTabID = devToolsTabID
        if deferWebView {
            // 恢复期懒建（批 1B）：不建配置、不建 webview——首次访问走
            // ensureWebView → createWebViewNow。意外触碰由计数器与 fault 暴露。
            return
        }
        createWebViewNow(reason: .eager)
    }

    /// 构造配置（init 急切路径与懒建共用；参数来自构造期存下的规格）。
    private func makeConfiguration() -> WKWebViewConfiguration {
        let javaScriptEnabled = creationJavaScriptEnabled
        let containerDataStore = creationContainerDataStore
        let contentBlocker = creationContentBlocker
        let config = WKWebViewConfiguration()
        // 扩展 WAR 资源（v0.9.16 ①-1）：页面/内容脚本只能读清单内路径。
        var warByPlugin: [UUID: [ExtensionManifestCore.WAREntry]] = [:]
        var resourcesByPlugin: [UUID: String] = [:]
        for plugin in AppState.live?.pluginStore.plugins ?? [] where plugin.isEnabled {
            if let entries = plugin.webAccessibleResources, !entries.isEmpty {
                warByPlugin[plugin.id] = entries
            }
            if let path = plugin.resourcesPath {
                resourcesByPlugin[plugin.id] = path
            }
        }
        if !warByPlugin.isEmpty {
            config.setURLSchemeHandler(
                ExtensionResourceSchemeHandler(resources: resourcesByPlugin,
                                               war: warByPlugin),
                forURLScheme: "desire-war")
        }
        if let store = AppState.live?.pluginStore {
            store.installContentScriptUserScripts(on: config.userContentController)
        }
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        let webpagePrefs = WKWebpagePreferences()
        webpagePrefs.allowsContentJavaScript = javaScriptEnabled
        config.defaultWebpagePreferences = webpagePrefs
        // 无手势的 window.open 放不放行（v0.9.21 ①-1）：创建期按设置 × 自动播放档定
        // （「从不」档一直顺带关掉它，保持不变）；导航决策点再按站点规则同步。
        config.preferences.javaScriptCanOpenWindowsAutomatically = PopupPolicyCore.allowsGestureless(
            setting: AppState.live?.settings.blockGesturelessPopups ?? false,
            autoplayNever: createdAutoPlayPolicy == .never, rule: nil)

        // Performance optimizations
        config.preferences.setValue(true, forKey: "DOMPasteAllowed")
        config.preferences.setValue(false, forKey: "suppressesIncrementalRendering") // Render progressively

        switch createdAutoPlayPolicy {
        case .allowAll:
            config.mediaTypesRequiringUserActionForPlayback = []
        case .requireUserAction:
            config.mediaTypesRequiringUserActionForPlayback = [.video, .audio]
        case .never:
            config.mediaTypesRequiringUserActionForPlayback = [.video, .audio]
        }
        if let guestDataStore = creationGuestDataStore {
            // 访客窗口：窗口内所有标签共享同一个临时 store（不是每个标签各建
            // 一个 nonPersistent，否则同窗口登录态不共享）。
            config.websiteDataStore = guestDataStore
            ProxyWebStores.register(guestDataStore)
        } else if isIncognito {
            config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
            ProxyWebStores.register(config.websiteDataStore)
        } else if let containerDataStore {
            // Container tab: dedicated persistent data store — cookies,
            // sessions, and site storage are isolated per container.
            config.websiteDataStore = containerDataStore
        }
        // Privacy settings (cookie accept policy, WebRTC kill switch) ride
        // EVERY new webview configuration — this wiring was missing, so the
        // Settings pickers were dead controls.
        PrivacyModeStore.shared.applyPrivacySettingsStore(to: config)
        // Use a full, real-Safari User-Agent (see `_desktopSafariUA` for the
        // exact requirements). The base macOS WKWebView UA is just
        //   Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15
        //   (KHTML, like Gecko)   <-- missing Version/ and Safari/ tokens
        // Cloudflare and other WAFs treat that as an unknown client, which is
        // why "由 Cloudflare 提供的性能和安全服务" verification challenges fire on
        // most sites. `applicationNameForUserAgent` is only the fallback for
        // the very first request (before the per-view `customUserAgent` below
        // takes over); it must stay free of extra tokens so the fallback is
        // also a complete, genuine-shaped Safari UA.
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        // HTML5 Fullscreen API 必须保持开启 —— 它就是视频全屏本身：WebKit
        // 会为全屏元素新建一个覆盖整屏的窗口（WebCoreFullScreenWindow）并把
        // 页面视口放大到整屏，视频层随之铺满。
        //
        // 历史教训（2026-09-20，三轮全屏返工的真根因）：全屏曾经"只有网页
        // 区域大小、四周黑边"，原因是注入的 fullscreen-shim 覆盖了
        // Element.prototype.requestFullscreen 做纯 CSS 满屏——原生 API 被
        // 覆盖后 WebKit 全屏管线永远不跑，元素只能被 CSS 钉在 webview 视口
        // （= 窗口减去 chrome）里。最小宿主对照实验已证实：同一份页面，
        // 不注入 shim → WebCoreFullScreenWindow + 视口 2560x1440（正常）；
        // 注入 shim → fullscreenState 停在 notInFullscreen、视口不变。
        // 结论：**任何覆盖 requestFullscreen/exitFullscreen 的注入脚本都
        // 会废掉全屏**，勿再引入（shim 文件与注册行已删除）。
        config.preferences.isElementFullscreenEnabled = true
        // Live Text / 图像分析（VisionKit）关闭：WebKit 会对页面里的视频帧
        // 自动跑文本提取，并在 webview 内装入 VKCImageAnalysis 浮层
        // （日志：[com.apple.WebKit:ImageAnalysis] Installing image analysis
        // overlay view）。该浮层在布局过渡（进入全屏、缩放、窗口尺寸变化）
        // 中以 0×0 bounds 计算出 NaN contentsRect，触发 AppKit 几何断言
        // 直接杀死进程（EXC_BREAKPOINT _NSViewValidateGeometry ←
        // VKCImageAnalysisBaseView/updateCurrentDisplayedViewContentsRect，
        // 2026-09-20 崩溃报告）。Desire 没有 Live Text UI，关掉最干净。
        // 键名无公开 API（WKWebView 无 allowsImageAnalysis），走 KVC —
        // 与本文件既有的 developerExtrasEnabled 同路。
        config.setValue(false, forKey: "systemTextExtractionEnabled")
        config.applicationNameForUserAgent = "Version/26.5 Safari/605.1.15"
        contentBlocker?.apply(to: config)
        // Network interception rules (0.1.13): block/redirect applied to
        // every new webview; late rules distribute to registered views.
        InterceptStore.shared.apply(to: config.userContentController)
        // Community filter lists (EasyList) — process-wide singleton.
        FilterListStore.shared.apply(to: config)
        // 插件 declarativeNetRequest 规则集（每插件一份编译好的列表）。
        PluginDNRStore.shared.apply(to: config.userContentController)
        if let videoAdBlocker, PluginStore.liveBuiltInAdGuardEnabled {
            // v0.8.32 稳定优先（用户裁定"自动播放好不如没有"）：
            // **保留**被动层——视频站 CSS/JS 规则 + 反检测横幅清除（都是静默、
            // 不碰播放器状态机）。
            // **退役**主动层——first-click-guard（拦截首次点击，会吞播放键
            // 的可信激活）与 yt-anti-detect（ytInitialPlayerResponse 陷阱，
            // 被 YouTube 检测后 enforcement 暂停的真触发器）。档案文件保留。
            // JSON 剪裁不在这里：由 UserScriptLoader.builtinScripts 按同一插件
            // 门控注入一次（2026-11-10 改），避免同脚本双投。
            config.userContentController.addUserScript(videoAdBlocker.documentStartScript())
            config.userContentController.addUserScript(videoAdBlocker.documentEndScript())
            config.userContentController.addUserScript(videoAdBlocker.documentEndAntiAdblockScript())
        }

        // Desire's own always-on user scripts, centralized in
        // UserScriptLoader.builtinScripts() — the WebExtension registry
        // rebuilds builtins + extension scripts after enable/disable churn
        // (removeAllUserScripts is the only removal API available).
        for script in UserScriptLoader.builtinScripts() {
            config.userContentController.addUserScript(script)
        }
        // YouTube 起播补刀 + 黑屏海报守卫（2026-10-21）。allowAll 由
        // **本标签生效的策略**决定（站点覆写/视频平台默认已在 Tab 构造算好），
        // 不能在脚本里读全局档，否则"站点已阻断"仍会被补刀拉起来。
        let playbackGuard = UserScriptLoader.load("yt-playback-guard")
            .replacingOccurrences(of: "__DESIRE_AUTOPLAY_ALLOWED__",
                                  with: createdAutoPlayPolicy == .allowAll ? "true" : "false")
        if !playbackGuard.isEmpty, ProcessInfo.processInfo.environment["DESIRE_AB_FORCE_GUARD"] != nil {
            config.userContentController.addUserScript(
                WKUserScript(source: playbackGuard, injectionTime: .atDocumentEnd,
                             forMainFrameOnly: true))
        }
        // Vim 模式（v0.8.6）：可选开关。JS 按键捕获 + 原生消息回调。
        if VimMode.isEnabled {
            if let vimScript = VimMode.userScript {
                config.userContentController.addUserScript(vimScript)
            }
        }
        // Cookie 弹窗自动处理（0.6.5）：policy 变化对新导航生效（与站点
        // 偏好模式一致）；内插偏好给 cookie-banner-guard.js。
        let cookiePolicy = AppState.live?.settings.cookieBannerPolicy ?? "off"
        if cookiePolicy != "off" {
            let guard_js = """
            window.__desireCookiePref = '\(cookiePolicy)';
            """
            config.userContentController.addUserScript(
                WKUserScript(source: guard_js, injectionTime: .atDocumentStart,
                             forMainFrameOnly: false, in: .page))
            if let url = Bundle.main.url(forResource: "cookie-banner-guard", withExtension: "js"),
               let source = try? String(contentsOf: url, encoding: .utf8) {
                config.userContentController.addUserScript(
                    WKUserScript(source: source, injectionTime: .atDocumentEnd,
                                 forMainFrameOnly: false, in: .page))
            }
        }
        // 站点静音劫持（0.6.3，page world）：static 部分常驻；开关由
        // Tab.isMuted 的 didSet 经 TabAudioControl.apply 运行时切换。
        config.userContentController.addUserScript(TabAudioControl.userScript())
        // WebExtension API runtime — isolated world (page JS can't see it).
        if let extScript = UserScriptLoader.extensionAPIScript() {
            config.userContentController.addUserScript(extScript)
        }
        // 每插件独立 world 也各注入一份（消息传递/background 通信在此 world
        // 跑——插件间身份与全局互不覆盖）。启动后新装的插件由 observe() 的
        // per-plugin handler 注册补齐；user script 是 webview 定格的，新插件
        // 的 world script 会在下一次导航的 webview 上生效（与 content script
        // 注入的时序一致）。
        if let pluginStore = AppState.live?.pluginStore {
            for plugin in pluginStore.plugins where plugin.isEnabled {
                // 必须落进该插件自己的 world——历史上这里重复加的是
                // extensionWorld 那份，per-plugin world 里 chrome 恒 undefined。
                if let script = UserScriptLoader.extensionAPIScript(in: WebView.pluginWorld(plugin.id)) {
                    config.userContentController.addUserScript(script)
                }
            }
            Log.userScripts.info("webview init: injected webext-api into \(pluginStore.plugins.filter { $0.isEnabled }.count, privacy: .public) plugin world(s)")
        }
        // 导航守卫眼线的接收端（批 2 第 3 件）：**创建期**注册（而非 hosting
        // 期）——documentStart 的上报不能等 SwiftUI 挂载。弱代理避免
        // controller→handler→self 的强持有环（BrowserState 是标签生命周期，
        // 强环会让关掉的标签永不释放）。脚本在 page world；这里同 world 收。
        // 弹窗探针（v0.9.21 ①-1）同款：page world 的 popup-probe.js 在 documentStart
        // 就可能上报（页面加载即 window.open），接收端同样必须创建期就在。
        let pageProbeProxy = WeakScriptMessageProxy(state: self)
        config.userContentController.add(
            pageProbeProxy,
            contentWorld: .page,
            name: "beforeUnloadWatch")
        config.userContentController.add(
            pageProbeProxy,
            contentWorld: .page,
            name: "popupProbe")
        // 页面操作账本（v0.9.22 ③-1）：journal 每批结束把原始 JSON 上报宿主，
        // 两本 journal（page / agentToolWorld）都要接。
        config.userContentController.add(
            pageProbeProxy, contentWorld: .page, name: "pageEditBatch")
        config.userContentController.add(
            pageProbeProxy, contentWorld: WebView.agentToolWorld, name: "pageEditBatch")
        // 页面通知桥（v0.9.8 件 ①-1）：page world 的 web-notifications.js 把
        // Notification.requestPermission / new Notification 转给宿主；单例不强持有
        // 标签，不存在 controller→handler→state 的释放环。
        config.userContentController.add(
            WebNotificationBridge.shared,
            contentWorld: .page,
            name: "desireNotify")
        return config
    }

    /// 创建 webview 并完成武装（DevTools 归属 + Cookie 策略注册）——
    /// init 急切路径与懒建共用这一个入口。
    @discardableResult
    private func createWebViewNow(reason: WebViewCreationReason) -> BrowserWKWebView {
        let config = makeConfiguration()
        let wv = Self.makeWebView(configuration: config)
        // DevTools 记录器归属 = 本 tab（批 1B：从 Tab.init 移到创建点——
        // 懒建时这里就是首次武装时机，急切路径语义不变）。
        if let devToolsTabID = creationDevToolsTabID {
            wv.devToolsTabID = devToolsTabID
            DevToolsRecorder.shared.install(in: wv)
        }
        // Cookie-policy changes must reach this OPEN page too.
        PrivacyModeStore.shared.registerWebView(wv)
        _webView = wv
        return wv
        // drawsBackground 保持默认（不透明）：0.3.9 曾用 KVC 关掉它试图
        // 消 resize 过场闪（8a880f6），历轮实测均未通过——透明内容让
        // WebKit 无法只拉伸旧帧过渡 resize，每帧合成页面背景反而加剧
        // 闪烁。勿再关闭。（UA/手势等实例级设置集中在 makeWebView。）
    }

    /// 统一的 webview 构造（init 与二级挂起重建共用）：UA、手势等
    /// 实例级设置全部集中在这。
    private static func makeWebView(configuration: WKWebViewConfiguration) -> BrowserWKWebView {
        let view = BrowserWKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.allowsLinkPreview = true
        // 加载空白期别闪白（v0.9.2 件 15）：页面画出来之前 WebKit 用
        // underPageBackgroundColor 作底；跟随系统深浅色，和窗口背景一致。
        view.underPageBackgroundColor = .underPageBackgroundColor
        // Web Inspector（v0.8.94 件 6）：公开的 isInspectable 让 Safari 的「开发」
        // 菜单能检查本应用的页面。Debug / --automation 默认开，Release 默认关
        //（设置 → Developer 可手动打开）；菜单"检查元素"显示前也会打开它。
        view.isInspectable = InspectorAccess.current
        // Set the full Safari 26.5 UA on the WKWebView instance itself.
        // (See `applyDesktopSafariUA(to:)` for why this is on the view, not
        // the configuration.)
        applyDesktopSafariUA(to: view)
        return view
    }

    /// 下载 PDF 到临时目录并进入查看器状态（重复查看同一 URL 复用已下文件，
    /// 带 HEAD 式大小/日期校验的成本太高——临时目录由系统清）。
    func presentPDFViewer(for url: URL, suggestedName: String) {
        pdfViewerSourceKey = url.absoluteString
        let safeName = suggestedName.isEmpty ? url.lastPathComponent : suggestedName
        let local = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-pdf-" + UUID().uuidString.prefix(8)
                + "-" + safeName)
        isPDFLoading = true
        pdfViewerURL = nil
        pdfViewerReturnURL = webView.url
        Task { [weak self] in
            Log.pdf.info("PDF fetch task started: \(url.absoluteString, privacy: .public)")
            do {
                var req = URLRequest(url: url)
                req.timeoutInterval = 60
                let (data, response) = try await ProxyEnvironment.session.data(for: req)
                Log.pdf.info("PDF fetch done: \(data.count)B status=\((response as? HTTPURLResponse)?.statusCode ?? -1) url=\(response.url?.absoluteString ?? "-", privacy: .public)")
                guard (response as? HTTPURLResponse)?.statusCode == 200 || response.url == url else {
                    throw URLError(.badServerResponse)
                }
                try data.write(to: local, options: .atomic)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    isPDFLoading = false
                    pdfViewerURL = local
                    self.pdfViewerFileName = safeName
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    isPDFLoading = false
                    // 回退原行为：直接再 load（落地白页，同旧版），但给出提示。
                    pdfViewerURL = nil
                    lastError = error
                }
            }
        }
    }

    /// 退出 PDF 查看器：清状态，回到进入前的页面。
    func dismissPDFViewer() {
        pdfViewerURL = nil
        if let back = pdfViewerReturnURL {
            pdfViewerReturnURL = nil
            webView.load(URLRequest(url: back))
        }
    }

    /// **视频页补播**（2026-10-23 收口）：WebKit 的自动播放策略只能在 webview
    /// 创建期烙入——空白新标签/从非视频页同标签跳进视频站时策略已定格为
    /// requireUserAction，页面自己 setTimeout 的 play() 会被 NotAllowedError
    /// 拒绝，表现就是"转圈、点一下播放键立刻能播"。
    ///
    /// 实测（macOS 26.5 / WKWebView，2026-10-23）：`evaluateJavaScript` 调
    /// `playVideo()`/`play()` **确实带可信手势**，在 requireUserAction 下也能
    /// 起播。原有补播只试两次、且页面在后台时直接跳过——开在后台标签的视频
    /// 永远等不到，切回来也没有第二次机会（用户"时灵时不灵"）。
    ///
    /// 现在：延长时间窗重试 + 每次重试前看页面可见性（隐藏就继续等）+
    /// 切标签时再起一轮；用户一旦交互/视频已经开始就停手。
    func kickStaleAutoplayIfNeeded(restart: Bool = false) {
        guard createdAutoPlayPolicy != .allowAll,
              let host = webView.url?.host,
              let app = AppState.live,
              app.siteSettingsStore.effectiveAutoPlay(for: host, global: app.settings.autoPlayPolicy) == .allowAll
        else { return }
        autoplayKickTask?.cancel()
        autoplayKickGeneration += 1
        let generation = autoplayKickGeneration
        let delays: [Double] = restart
            ? [0, 1.5, 4, 8, 14, 22]
            : [0.8, 1.8, 3.2, 5.5, 8.5, 12.5, 18, 25]
        let js = """
        (function() {
            if (!window.__desireAutoKickWatch) {
                window.__desireAutoKickWatch = true;
                // 只有点在播放器/视频上的交互才算"用户接管"——点页面别处、
                // 滚动不该让后台标签里的补播放弃。
                ['pointerdown','touchstart'].forEach(function(t) {
                    document.addEventListener(t, function(e) {
                        try {
                            var el = e.target;
                            if (el && el.closest && (el.closest('#movie_player') || el.closest('video'))) {
                                window.__desireUserInteracted = true;
                            }
                        } catch (err) {}
                    }, { capture: true, passive: true });
                });
            }
            // SPA 换视频（YouTube 站内点击）URL 会变：新一轮起播重新判定，
            // 不继承上一页的用户交互标记。
            if (window.__desireAutoKickURL !== location.href) {
                window.__desireAutoKickURL = location.href;
                window.__desireUserInteracted = false;
            }
            if (window.__desireUserInteracted) return 'user';
            if (location.pathname.indexOf('/watch') !== 0 &&
                location.pathname.indexOf('/shorts') !== 0 &&
                location.pathname.indexOf('/embed') !== 0) return 'not-video';
            if (document.visibilityState === 'hidden') return 'hidden';
            var v = document.querySelector('video');
            if (!v) return 'no-video';
            if (!v.paused || v.currentTime > 0.5) return 'playing';
            var p = document.getElementById('movie_player');
            try { if (p && p.playVideo) p.playVideo(); } catch (e) {}
            if (!v.paused) return 'kicked';
            try { v.play().catch(function() {}); } catch (e2) {}
            return v.paused ? 'blocked' : 'kicked';
        })()
        """
        autoplayKickTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for delay in delays {
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
                guard !Task.isCancelled, generation == self.autoplayKickGeneration,
                      self.webView.url?.host == host else { return }
                let value = try? await self.webView.evaluateJavaScript(js)
                guard let status = value as? String else { continue }
                if status == "playing" || status == "user" || status == "not-video" {
                    return
                }
                Log.tabs.debug("autoplay kick: \(status, privacy: .public) after \(delay, format: .fixed(precision: 1))s")
            }
        }
    }

    private var autoplayKickTask: Task<Void, Never>?
    private var autoplayKickGeneration = 0

    /// **二级挂起的 webview 重建**（PERF-9 完整版）：释放旧 WKWebView 骨架
    /// （13 个 script handler + 全套 userScript + WebKit 内部结构——挂起省
    /// 页面内存，骨架此前却常驻），换上同配置的空白新视图。挂起标签的
    /// UI 已是 SuspendedTabView（webview 不在视图层，representable 已
    /// dismantle、handler 已摘），工具路径对挂起标签本就拒绝——重建对
    /// 它们不可见。恢复 = Tab.restoreSuspendedState 的既有 URL 重载，
    /// makeNSView 重新 observe（remove-before-add 幂等）。Cookie 策略
    /// 注册照 init 同款：旧的随释放消亡（弱引用 box），新的注册。
    func rebuildWebView() {
        // 懒建挂起标签（批 1B）没有骨架——它们已是"最深度"的挂起态，
        // 无可重建；恢复时由 ensureWebView 现建。
        guard let old = _webView else { return }
        let config = old.configuration
        // 摘掉旧视图上的 delegate（stopObserving 只在 representable
        // dismantle 跑——挂起态它已经跑过；这里兜底再摘，幂等）。
        old.stopLoading()
        old.navigationDelegate = nil
        old.uiDelegate = nil
        let fresh = Self.makeWebView(configuration: config)
        Self.skeletonRebuilds += 1
        // DevTools 记录器随新视图重装（0.7.5）——归属从旧视图带过去。
        fresh.devToolsTabID = old.devToolsTabID
        DevToolsRecorder.shared.install(in: fresh)
        PrivacyModeStore.shared.registerWebView(fresh)
        fresh.loadHTMLString("", baseURL: nil)
        _webView = fresh
        objectWillChange.send()
    }

    /// Records a sniffed media resource: dedupe by URL (refresh in place),
    /// newest first, hard cap so pathological pages can't grow it forever.
    func record(detectedMedia resource: MediaResource) {
        if let idx = detectedMedia.firstIndex(where: { $0.url == resource.url }) {
            detectedMedia[idx] = resource
        } else {
            detectedMedia.insert(resource, at: 0)
            if detectedMedia.count > 100 {
                detectedMedia.removeLast(detectedMedia.count - 100)
            }
        }
    }

    /// Applies the full desktop Safari User-Agent to a WKWebView instance.
    ///
    /// The macOS quirk that matters: `WKWebViewConfiguration` has no
    /// `customUserAgent` (nor a KVC key for one) on any platform — the
    /// configuration only offers `applicationNameForUserAgent`, which merely
    /// appends a token to the short default UA. The view-level
    /// `WKWebView.customUserAgent` property (public since macOS 10.11) is the
    /// only way to install a complete UA, so it is set right after the view
    /// is constructed, and again in `didStartProvisionalNavigation` (WebKit
    /// bug 313542: the first `load(_:)` request can still go out with the
    /// configuration fallback).
    ///
    /// This is the **single source of truth** for the desktop UA — every
    /// BrowserState instance starts with the same string so the back-forward
    /// cache and WAFs see a consistent identity.
    static func applyDesktopSafariUA(to webView: WKWebView) {
        webView.customUserAgent = _desktopSafariUA
    }

    /// Cached desktop User-Agent for Desire.
    ///
    /// Byte-identical to what Safari 26.5 on macOS 26.5 (Tahoe) emits. Every
    /// token matters, and nothing may be appended:
    ///
    /// - `Mac OS X 10_15_7` is the legacy OS-string WebKit still emits;
    ///   changing it to a real `26_5_2` trips Cloudflare's "unknown browser"
    ///   rule.
    /// - The string must **end** with `Safari/605.1.15`. WAFs validate
    ///   Safari-claiming UAs against that exact shape, so a trailing product
    ///   token (`Desire/0.1` — RFC 9110-legal as it is) marks the client as
    ///   non-genuine and brings back the Cloudflare challenge / block page on
    ///   plain page loads. Chrome and Firefox can afford extra tokens because
    ///   they sit on WAFs' known-browser lists; a WebKit browser claiming
    ///   Safari cannot. Desire's identity travels in other channels (bundle
    ///   ID, About panel), not in the UA.
    static let _desktopSafariUA: String =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/26.5 Safari/605.1.15"
}

struct WebView: NSViewRepresentable {
    @ObservedObject var state: BrowserState
    @ObservedObject var downloadStore: DownloadStore
    @ObservedObject var passwordStore: PasswordStore
    @ObservedObject var formAutofillStore: FormAutofillStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var siteSettingsStore: SiteSettingsStore
    /// Write-only reference (used in the `devConsole` message handler to push
    /// console messages into the store). Not `@ObservedObject`: WebView never
    /// renders from this store, so observing it would invalidate the
    /// representable on every console line from every frame — pure overhead.
    let devToolsStore: DevToolsStore
    /// 这个 webview 所属的标签页。调试面板的 store 是 app 级共享的，每条
    /// console / network 记录都要带上它才能按标签页过滤（见 DevToolsStore.TabScope）。
    let tabID: UUID
    @Binding var urlString: String
    @Binding var isLoading: Bool
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    var httpsUpgradeEnabled: Bool = true
    /// 严格 HTTPS-only（v0.8.80）：升级失败**不**自动回退 http——停在错误页，
    /// 由用户决定是否继续访问不安全的 HTTP 版本（ErrorPageView 的"继续访问"按钮）。
    var httpsOnlyMode: Bool = false
    /// YouTube 赞助商片段跳过开关（didFinish 注入 sponsorblock.js）。
    var sponsorBlockEnabled: Bool = false
    /// 启用的 SponsorBlock 类别（随开关注入页面）。
    var sponsorBlockCategories: [String] = []
    var onOpenLinkInNewTab: ((URL) -> Void)?
    /// 页面内 desire:// 内置链接 → 宿主路由（不交给 WebKit/LaunchServices，v0.9.34 修复）。
    var onOpenInternalURL: ((InternalDestination) -> Void)?
    /// 链接 → 无痕标签（v0.8.52 批 4）。
    var onOpenLinkInIncognito: ((URL) -> Void)?
    /// 选区 → 指定搜索引擎（v0.8.52 批 4）。
    var onSearchTextWithEngine: ((String, SearchEngine) -> Void)?
    /// 文件拖入且网页没接住 → 宿主开新标签（v0.8.22）。
    var onOpenFilesInNewTabs: (([URL]) -> Void)?
    /// 自动播策略补烙（v0.8.8）：didFinish 发现视频站 + 本应 allowAll 但创建期
    /// 烙了限制 → 请求宿主按 toggleSiteAutoPlay 同款"就地重开"换新 webview。
    var onReopenWithAutoPlay: ((URL) -> Void)?
    var onSearchText: ((String) -> Void)?
    var onPageFinished: ((URL, String) -> Void)?
    var onElementPicked: ((String, String?) -> Void)?
    /// Forwarded from the `videoAdBlocked` WKScriptMessage handler.
    /// Parameters: (blockedCount, siteKey, actionKey). `siteKey` is one of
    /// "youtube" / "bilibili" / "tencent" / ... `actionKey` is optional
    /// ("skip" / "seek") — when set the count is already 1.
    var onVideoAdBlocked: ((Int, String?, String?) -> Void)?
    /// Cookie 弹窗自动处理命中（0.6.5）：(pref, buttonLabel)。
    var onCookieGuardHandled: ((String, String) -> Void)?
    var onInspectedElement: ((InspectedElement) -> Void)?
    /// WebExtension API（0.2.13）：tabs.* 的宿主窗口通道。
    var onQueryTabs: (() -> [[String: Any]])?
    /// WebExtension tabs.update/get 用：返回本窗口的 TabManager。
    var onTabManager: (() -> TabManager?)?
    var onCreateTab: ((String) -> Void)?
    var onRemoveTab: ((String) -> Void)?
    @ObservedObject var elementBlockStore: ElementBlockStore

    /// 插件代码与 WebExtension API 运行在隔离 content world：页面 JS
    /// 看不到（也不能伪造）`browser.*`；DOM 共享，JS 全局隔离。
    static let extensionWorld = WKContentWorld.world(name: "desireExtensions")
    /// Agent 工具求值专用隔离世界：window/JS 原型与页面世界隔离——页面不能
    /// 覆盖我们的查询函数（__desireQueryAll、__desireSnapshot 等）也不能猴补
    /// DOM 原型来改写 Agent 的选择器求值（探针实证：页面世界一行
    /// `window.__desireQueryAll = …` 曾可劫持动作目标）。DOM 跨世界共享，
    /// click/fill/scroll 语义不变（实验 3 六项验证）。
    /// **留页面世界的例外**：协议解析器（读页面的 window.desire /
    /// __desireProtocolExposed）、executeJS（语义就是页面上下文）、
    /// getNetworkLog / waitForElement(networkIdle)（依赖 network-monitor 在
    /// 页面世界的 __desireNetLog 与 XHR/fetch 猴补）。
    /// 注意：evaluateJavaScript(_:in:in:) 重载不回传完成值，跨世界求值一律用
    /// callAsyncJavaScript(contentWorld:)（探针实测）。
    static let agentToolWorld = WKContentWorld.world(name: "desireAgentTools")

    /// 每插件独立 world（扩展间隔离：`__desireExtID` 等身份变量不再互相覆盖）。
    /// handler 需注册到每个插件的 world（observe() 循环注册）。
    static func pluginWorld(_ id: UUID) -> WKContentWorld {
        WKContentWorld.world(name: "desirePlugin-" + id.uuidString)
    }

    // Computed (not `static let`) so the file is read from the bundle lazily
    // on first use rather than at type-init time, before Bundle.main is ready.
    static var pickerJS: String { UserScriptLoader.load("element-picker") }

    static var exitPickerJS: String { UserScriptLoader.load("element-picker-exit") }

    /// JS that counts total matches of `query` in the page's text nodes.
    /// Used by the find-in-page UI. NOTE: TreeWalker.nextNode() only returns
    /// a boolean — the text lives on `walk.currentNode.nodeValue` (using
    /// `walk.nodeValue` throws, which used to zero the match count).
    /// 整词查找（v0.8.81 批 2）：WKFindConfiguration 没有整词模式，用
    /// CSS Custom Highlight + TreeWalker 在主框架自绘。返回 {count,index,snippet}
    /// 或 {unsupported:true}；找不到 CSS.highlights 的旧系统由宿主回退普通查找。
    static func wholeWordFindJS(query: String, caseSensitive: Bool, index: Int) -> String {
        let payload: [String: Any] = ["query": query, "caseSensitive": caseSensitive, "index": index]
        let json = (try? JSONSerialization.data(withJSONObject: payload))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        (function(opts){
          var styleId = 'desire-whole-word-style';
          var style = document.getElementById(styleId);
          if (!style) {
            style = document.createElement('style'); style.id = styleId;
            style.textContent = '::highlight(desire-whole-word){background:rgba(255,214,10,.45);}' +
              '::highlight(desire-whole-word-current){background:rgba(255,140,0,.7);color:inherit;}';
            (document.head || document.documentElement).appendChild(style);
          }
          function clearHighlights(){
            if (window.CSS && CSS.highlights) {
              CSS.highlights.delete('desire-whole-word');
              CSS.highlights.delete('desire-whole-word-current');
            }
          }
          if (!opts.query) { clearHighlights(); window.__desireWW = null; return {count:0,index:-1,snippet:''}; }
          if (!window.CSS || !CSS.highlights || typeof Highlight === 'undefined') {
            clearHighlights(); return {unsupported:true,count:0,index:-1};
          }
          var escaped = opts.query.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\\\$&');
          var re;
          try {
            re = new RegExp('(?<![\\\\p{L}\\\\p{N}_])' + escaped + '(?![\\\\p{L}\\\\p{N}_])',
                            opts.caseSensitive ? 'gu' : 'giu');
          } catch (e) { return {error:String(e),count:0,index:-1}; }
          var ranges = [];
          var walker = document.createTreeWalker(document.body || document.documentElement,
            NodeFilter.SHOW_TEXT, {acceptNode:function(n){
              var p = n.parentElement; if (!p) return NodeFilter.FILTER_REJECT;
              if (/^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA|INPUT|SELECT)$/.test(p.tagName)) return NodeFilter.FILTER_REJECT;
              return NodeFilter.FILTER_ACCEPT;
            }});
          var node;
          while ((node = walker.nextNode()) && ranges.length < 2000) {
            var text = node.nodeValue || '';
            if (!text.trim()) continue;
            re.lastIndex = 0;
            var m;
            while ((m = re.exec(text)) && ranges.length < 2000) {
              var r = document.createRange();
              r.setStart(node, m.index); r.setEnd(node, m.index + m[0].length);
              ranges.push(r);
              if (m[0].length === 0) re.lastIndex++;
            }
          }
          var count = ranges.length;
          if (!count) { clearHighlights(); window.__desireWW = null; return {count:0,index:-1,snippet:''}; }
          var idx = ((opts.index || 0) % count + count) % count;
          var all = new Highlight(); ranges.forEach(function(r){ all.add(r); });
          CSS.highlights.set('desire-whole-word', all);
          var current = new Highlight(); current.add(ranges[idx]);
          CSS.highlights.set('desire-whole-word-current', current);
          var rect = ranges[idx].getBoundingClientRect();
          if (rect.top < 0 || rect.bottom > window.innerHeight) {
            window.scrollBy(0, rect.top - window.innerHeight / 2);
          }
          var tn = ranges[idx].startContainer;
          var full = tn.nodeValue || '';
          var s = Math.max(0, ranges[idx].startOffset - 40);
          var e = Math.min(full.length, ranges[idx].endOffset + 40);
          var snippet = (s > 0 ? '…' : '') + full.slice(s, e) + (e < full.length ? '…' : '');
          window.__desireWW = {count: count, index: idx, query: opts.query};
          return {count: count, index: idx, snippet: snippet};
        })(\(json))
        """
    }

    static func wholeWordClearJS() -> String {
        "(function(){if(window.CSS&&CSS.highlights){CSS.highlights.delete('desire-whole-word');CSS.highlights.delete('desire-whole-word-current');}var s=document.getElementById('desire-whole-word-style');if(s)s.remove();window.__desireWW=null;})()"
    }

    static func findCountJS(query: String, caseSensitive: Bool = false) -> String {
        return """
        (function() {
            var t = \(JSString.literal(query));
            if (!t) return 0;
            var flags = \(caseSensitive ? "'g'" : "'gi'");
            var r = new RegExp(t.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\\\$&'), flags);
            var c = 0, walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
            while (walk.nextNode()) { c += (walk.currentNode.nodeValue.match(r) || []).length; }
            return c;
        })()
        """
    }

    /// 首个命中的上下文片段（±context 字符，"…" 标两端截断）——查找栏的
    /// 命中预览行。与 findCountJS 同一套语义（大小写开关共享）；这里用
    /// indexOf 而非正则，避免再养一份正则转义。
    static func findSnippetJS(query: String, caseSensitive: Bool = false, context: Int = 40) -> String {
        return """
        (function() {
            var t = \(JSString.literal(query));
            if (!t) return "";
            var target = t.toLowerCase();
            var walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
            while (walk.nextNode()) {
                var v = walk.currentNode.nodeValue || '';
                var hay = \(caseSensitive ? "v" : "v.toLowerCase()");
                var idx = hay.indexOf(\(caseSensitive ? "t" : "target"));
                if (idx >= 0) {
                    var start = Math.max(0, idx - \(context));
                    var end = Math.min(v.length, idx + t.length + \(context));
                    var before = v.slice(start, idx).replace(/\\s+/g, ' ');
                    var hit = v.substr(idx, t.length);
                    var after = v.slice(idx + t.length, end).replace(/\\s+/g, ' ');
                    return (start > 0 ? '…' : '') + before + hit + after + (end < v.length ? '…' : '');
                }
            }
            return "";
        })()
        """
    }

    /// 阅读进度：当前滚动比例（0..1；不可滚动的短页返回 0）。纯读。
    static let scrollProgressJS = """
    (function() {
        var doc = document.documentElement;
        var max = (doc.scrollHeight || 0) - (window.innerHeight || 0);
        if (max <= 40) return 0;
        var y = window.scrollY || doc.scrollTop || 0;
        return Math.min(1, Math.max(0, y / max));
    })()
    """

    /// 恢复阅读位置：按比例滚到对应位置（短页/比例过小由调用方先过滤）。
    static func restoreScrollJS(ratio: Double) -> String {
        return """
        (function() {
            var doc = document.documentElement;
            var max = (doc.scrollHeight || 0) - (window.innerHeight || 0);
            if (max <= 40) return false;
            window.scrollTo(0, max * \(min(1.0, max(0.0, ratio))));
            return true;
        })()
        """
    }

    /// 混合内容扫描（0.2.15）：https 页面上 http:// 子资源计数，按风险
    /// 分组——script/iframe/object 是主动加载（可执行/可嵌套），img/video
    /// 等是被动加载（主要涉及隐私与完整性）。
    /// 混合内容扫描的**内联段**（v0.8.84 批 2 第 5 件）：didFinish 的 Feed
    /// 发现与混合内容扫描合并为一次往返，这里是嵌进合并探针的扫描语句
    /// （赋值给外层已声明的 `mixed` 变量，自带 try 兜底）。不再是独立 IIFE。
    ///
    /// **只认真正作为子资源发请求的 link**（v0.9.2 件 12）：旧版被动档用
    /// `link[href^="http:"]` 一把抓，把 YouTube 视频页里 schema.org 微数据的
    /// `<link itemprop="url" href="http://www.youtube.com/@jawed">`（从不加载）
    /// 也算成"不安全资源"——播放过视频的标签重启恢复后，地址栏常亮警告三角
    /// （用户实测"重启浏览器时 YouTube 经常这样"）。微数据 / canonical /
    /// alternate / preconnect / dns-prefetch 都不是子资源；link 按 rel 白名单
    /// 收口。另补上原清单漏掉的 poster / track / input[type=image]。
    static let mixedContentScanInlineJS = """
    try {
        var active = document.querySelectorAll('script[src^="http:"], iframe[src^="http:"], object[data^="http:"], embed[src^="http:"], link[rel~="stylesheet"][href^="http:"]');
        var passive = document.querySelectorAll('img[src^="http:"], source[src^="http:"], video[src^="http:"], video[poster^="http:"], audio[src^="http:"], track[src^="http:"], input[type="image"][src^="http:"], link[rel~="preload"][href^="http:"], link[rel~="modulepreload"][href^="http:"], link[rel~="prefetch"][href^="http:"], link[rel~="manifest"][href^="http:"]');
        mixed = { total: active.length + passive.length, scripts: active.length };
    } catch (e) {}
    """

    /// JS that removes an element-block `<style>` rule by its ID, then
    /// restores the hidden elements. Used by the undo-toast overlay.
    static func undoBlockJS(ruleId: UUID, selector: String) -> String {
        return """
        (function() {
            var s = document.getElementById('desire-blocked-\(ruleId.uuidString)');
            if (s) s.remove();
            document.querySelectorAll(\(JSString.literal(selector))).forEach(function(el) { el.style.display = ''; });
        })();
        """
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WebViewContainer {
        let mountStart = Date()
        defer { Log.tabs.debug("tabswitch makeNSView: \(Date().timeIntervalSince(mountStart) * 1000, format: .fixed(precision: 1))ms") }
        let webView = state.webView
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.onOpenLinkInNewTab = { url in
            context.coordinator.parent.onOpenLinkInNewTab?(url)
        }
        webView.onOpenLinkInIncognito = { url in
            context.coordinator.parent.onOpenLinkInIncognito?(url)
        }
        webView.onSearchTextWithEngine = { text, engine in
            context.coordinator.parent.onSearchTextWithEngine?(text, engine)
        }
        webView.onFilesDropped = { urls in
            context.coordinator.parent.onOpenFilesInNewTabs?(urls)
        }
        webView.onSearchText = { text in
            context.coordinator.parent.onSearchText?(text)
        }
        context.coordinator.observe(webView)
        // Container (not the web view itself) — see WebViewContainer for why
        // that indirection is what makes fullscreen video fill the screen.
        return WebViewContainer(webView: webView)
    }

        func updateNSView(_ nsView: WebViewContainer, context: Context) {
            context.coordinator.parent = self
            // per-plugin world 的 desireExt handler 是 webview 创建后装的插件才有的——
            // webview 复用不会重跑 makeNSView/observe，这里幂等补注册（remove-before-add）。
            context.coordinator.registerPluginWorldHandlers(nsView.webView, coordinator: context.coordinator)
            context.coordinator.consumePendingPluginInject(nsView.webView)
            // 弹窗策略（v0.9.21 ①-1）：站点规则是本视图观察的对象，规则一变界面就
            // 更新，这里顺手把引擎偏好对齐到当前 host。
            state.syncPopupPreference(nsView.webView, host: nsView.webView.url?.host)
        }

    static func dismantleNSView(_ nsView: WebViewContainer, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        /// 上次渲染进程崩溃自动重载的时间（防循环节流）。
        var lastCrashReloadAt: Date?
        var parent: WebView
        var lastNavigatedURL: String?
        /// 站点触发的工作流提示去重（同一 URL 只提示一次，导航后重置）。
        var lastWorkflowSuggestionKey: String?
        private var observations: [NSKeyValueObservation] = []
        /// 并发上限（v0.7.19）：名额空出通知的观察句柄（一次安装）。
        private var slotObserver: NSObjectProtocol?
        /// 适配器清单变化的观察（v0.8.77 修 7）：导入/编辑适配器后重解析当前页。
        private var dppAdaptersObserver: NSObjectProtocol?
        /// 弹窗策略的输入变化（设置开关 / 站点弹窗规则）的观察（v0.9.21 ①-1）。
        private var popupPolicyObserver: NSObjectProtocol?
        private var pendingUpgrades: [String: URL] = [:]
        private var fallbackInProgress: Set<String> = []

        private var loadTimeoutTask: Task<Void, Never>?

        private func disarmLoadTimeout() {
            loadTimeoutTask?.cancel()
            loadTimeoutTask = nil
        }

        init(_ parent: WebView) {
            self.parent = parent
        }

        /// Message handler names registered in `observe()` and removed in
        /// `stopObserving()`. Single source of truth: `addScriptMessageHandler`
        /// throws NSException on a duplicate name (crashing at layout time),
        /// so the two lists must never drift apart.
        enum FileLinkKind {
            case download      // 归档/安装类：进下载面板
            case pdfViewer     // PDF：内建查看器
        }

        /// 归档/安装类扩展名（点开语义 = 下载保存；不猜渲染类格式——
        /// 音视频/图片让 WebKit 播，PDF 单独分流查看器，其余格式靠
        /// navigationResponse 的 mime 兜底转下载）。
        private static let archiveExtensions: Set<String> = [
            "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz",
            "dmg", "pkg", "exe", "msi", "iso", "apk", "deb", "rpm",
        ]

        /// 链接 URL 的文件类型分类（无扩展名/不认识的格式返回 nil）。
        static func classifyFileLink(_ url: URL) -> FileLinkKind? {
            let ext = url.pathExtension.lowercased()
            if ext == "pdf" { return .pdfViewer }
            if archiveExtensions.contains(ext) { return .download }
            return nil
        }

        private static let scriptMessageHandlers = [
            "audioState", "mediaFound", "passwordDetect", "passwordSave", "vimAction",
            "readerContent", "hoverLink", "middleClickLink", "selectionAI",
            "workflowEvent", "scrollPosition",
            "elementPicker", "videoAdBlocked", "otpDetect", "pagePerf", "superDragLink",
            "pageClick",
            "cookieGuardHandled", "pageContextMenu", "mediaPipelineEvent",
            // "devConsole"/"netEntry" 不在此列：DevToolsRecorder（0.7.5）
            // 在 webview 创建时独占注册——这里 remove-before-add 会把记录
            // 器摘掉，后台标签页的记录就断了。
        ]

        /// desireExt handler 注册台账（associated object 挂 webview，见
        /// registerPluginWorldHandlers 的零折腾注释）。
        final class ExtHandlerLedger {
            var entries: [String: WKScriptMessageHandler] = [:]
        }

        /// 插件 RPC 身份盒（0.7.4 安全二轮）：每个 world 一个 handler，
        /// 注册时捕获插件 id 与 world（回程求值要同 world，b2ad318）。
        /// 强引用 coordinator——延续原先 userContentController 直接持有
        /// coordinator 的存活语义（替换发生在下一次 remove-before-add）。
        final class ExtRPCBox: NSObject, WKScriptMessageHandler {
            let boundExtID: String?
            let world: WKContentWorld
            let coordinator: Coordinator

            init(boundExtID: String?, world: WKContentWorld, coordinator: Coordinator) {
                self.boundExtID = boundExtID
                self.world = world
                self.coordinator = coordinator
            }

            func userContentController(_ userContentController: WKUserContentController,
                                       didReceive message: WKScriptMessage) {
                coordinator.handleExtensionMessage(message.body, world: world,
                                                   boundExtID: boundExtID)
            }
        }
        static let extHandlerLedgerKey = "desireExtHandlerLedger"
        /// dppFrame user script 注入台账（observe 每次重跑都 addUserScript
        /// 会层层叠加——postMessage N 倍；user script 无枚举/单删 API，
        /// 只能关联对象标记"已注入"）。
        static let dppFrameScriptKey = "dppFrameScriptInstalled"

        func observe(_ webView: WKWebView) {
            let observeStart = Date()
            defer { Log.tabs.debug("tabswitch observe(+handlers): \(Date().timeIntervalSince(observeStart) * 1000, format: .fixed(precision: 1))ms") }
            installPopupPolicyObserverIfNeeded()
            let contentController = webView.configuration.userContentController
            for name in Self.scriptMessageHandlers {
                // Remove-before-add makes re-hosting the same WKWebView
                // (fast tab switches recreate the representable) idempotent
                // instead of throwing on the duplicate name.
                contentController.removeScriptMessageHandler(forName: name)
                contentController.add(self, name: name)
            }
            // WebExtension RPC（extensionWorld + 各插件 world）——注册走
            // registerPluginWorldHandlers 的台账去重（observe 的 remove+add
            // 每次都换桥接对象，会丢导航瞬间在途消息，勿改回）。
            // DPP 事件监听 handler（.page world——desire-protocol.js 的
            // MutationObserver 从 page world postMessage）。
            contentController.removeScriptMessageHandler(
                forName: "desireProtocolEvent", contentWorld: .page)
            contentController.add(self, contentWorld: .page, name: "desireProtocolEvent")
            // DPP 控制通道（.page world——desire-sdk.js expose 后请求重解析，
            // SPA 路由变化的声明由此进缓存）。
            contentController.removeScriptMessageHandler(
                forName: "desireProtocolControl", contentWorld: .page)
            contentController.add(self, contentWorld: .page, name: "desireProtocolControl")
            // 网页高亮右键菜单（v0.9.19 ③-2）：dom-tools.js 在 agentToolWorld 里
            // post 颜色/备注/删除/锚点回传。
            contentController.removeScriptMessageHandler(
                forName: "desireHlAction", contentWorld: WebView.agentToolWorld)
            contentController.add(self, contentWorld: WebView.agentToolWorld,
                                  name: "desireHlAction")
            // DPP 全框架采集器（0.7 跨源视图切片一）：每个框架（含跨源）上报
            // 自身 URL——宿主对未见过的框架跑归一化解析（in: frameInfo）。
            if objc_getAssociatedObject(webView, Self.dppFrameScriptKey) == nil {
                objc_setAssociatedObject(webView, Self.dppFrameScriptKey, true, .OBJC_ASSOCIATION_RETAIN)
                let dppFrameScript = WKUserScript(source: """
try {
  window.webkit.messageHandlers.dppFrame.postMessage(
    JSON.stringify({href: location.href}));
} catch (e) {
  try { window.webkit.messageHandlers.dppFrame.postMessage(
    JSON.stringify({href: location.href, err: String(e)})); } catch (e2) {}
}
""", injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .page)
                contentController.addUserScript(dppFrameScript)
            }
            // handler add 前必须 remove——否则重复宿主化（切标签回位）时
            // WebKit 对重名 handler 直接抛 NSInvalidArgumentException
            //（0.7.5 实测：切回含 dppFrame 的标签即崩）。
            contentController.removeScriptMessageHandler(
                forName: "dppFrame", contentWorld: .page)
            contentController.add(self, contentWorld: .page, name: "dppFrame")
            registerPluginWorldHandlers(webView, coordinator: self)
            // 登记本 tab 的 webview（tabs.sendMessage 的寻址表；快速切标签
            // 重建 representable 时 observe 重跑，登记随之刷新）。
            PluginBackgroundRuntime.shared.registerTabWebview(parent.tabID, webView: webView)
            // 快速切标签会重建 representable（stopObserving 摘过 hub 注册）——
            // 只要页面曾声明过监听，observe 时重新入册。
            if parent.state.hasExtensionTabListeners {
                ExtensionEventHub.shared.register(parent.state)
            }

            observations = [
                webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] wv, _ in
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.state.estimatedProgress = wv.estimatedProgress
                    }
                },
                // canGoBack/canGoForward 实时同步：此前只在 didFinish 更新，
                // SPA 站的 pushState 导航（掘金/知乎等 pjax 路由）不触发
                // didFinish——首页点进文章后后退按钮一直灰着（长按菜单的
                // 栈却是实时的，两处自相矛盾）。KVO 在列表变化瞬间 fire。
                webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] wv, _ in
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.canGoBack = wv.canGoBack
                    }
                },
                webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] wv, _ in
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.canGoForward = wv.canGoForward
                    }
                },
                webView.observe(\.title, options: [.initial, .new]) { [weak self] wv, _ in
                    if let title = wv.title, !title.isEmpty {
                        DispatchQueue.main.async { [weak self] in
                            self?.parent.state.pageTitle = title
                        }
                    }
                },
                // SPA 换视频（YouTube 站内点推荐）不触发 didFinish：URL KVO 是
                // 唯一可靠的"又换了一个视频页"信号。补播按新 URL 重起一轮，
                // 否则创建时被 requireUserAction 定格的标签只能自动播第一个视频。
                webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, wv.url?.host != nil else { return }
                        self.parent.state.kickStaleAutoplayIfNeeded(restart: true)
                    }
                },
            ]
            // handler 全部就位：置就绪标志并补跑挂起中的插件注入
            //（首载快于 representable 建立时 didFinish 把注入挂起了）。
            parent.state.areExtHandlersRegistered = true
            consumePendingPluginInject(webView)
        }

        /// 补跑挂起中的插件注入（handler 注册先于 didFinish 时无挂起、空操作）。
        /// URL 不匹配（挂起后已再次导航）则丢弃——那次导航自己会走正常路径。
        func consumePendingPluginInject(_ webView: WKWebView) {
            guard let url = parent.state.pendingPluginInjectURL else { return }
            parent.state.pendingPluginInjectURL = nil
            guard webView.url?.absoluteString == url.absoluteString else { return }
            AppState.live?.pluginStore.inject(into: webView, for: url, tabID: parent.tabID)
        }

        // 全屏 = WebKit 原生 element fullscreen（见 BrowserState.init 的
        // HTML5 Fullscreen API 注释）：WebKit 自建整屏窗口、自动批准
        // JS 全屏请求、退出由页面/系统管。窗口级同步方案（shim +
        // fullscreenRequest + fullscreenState KVO）三轮实测均致黑屏，
        // 已整体移除——勿再引入。chrome 收起（只在站点整屏时）在
        // ContentView/SelectedTabContent（isSiteFullScreen）。

        /// per-plugin world 的 desireExt handler 注册（幂等 + **零折腾**）。
        /// webview 复用时 observe 不重跑——新装插件的 world 在这里补注册。
        /// **同 coordinator 已注册的 world 直接跳过**：曾经的 remove+add 在
        /// 每轮 updateNSView 都换一次桥接对象，把导航瞬间在途的脚本消息
        /// 丢掉（实测内容脚本首发消息必丢、延时 ≥300ms 才能存活）。
        func registerPluginWorldHandlers(_ webView: WKWebView, coordinator: Coordinator) {
            let contentController = webView.configuration.userContentController
            guard let pluginStore = AppState.live?.pluginStore else { return }
            let ledger = objc_getAssociatedObject(webView, Self.extHandlerLedgerKey)
                as? ExtHandlerLedger ?? ExtHandlerLedger()
            var newlyRegistered = 0
            func ensure(_ world: WKContentWorld, worldKey: String, boundExtID: String?) {
                if let box = ledger.entries[worldKey] as? ExtRPCBox,
                   box.coordinator === coordinator, box.boundExtID == boundExtID { return }
                contentController.removeScriptMessageHandler(
                    forName: "desireExt", contentWorld: world)
                let box = ExtRPCBox(boundExtID: boundExtID, world: world, coordinator: coordinator)
                contentController.add(box, contentWorld: world, name: "desireExt")
                ledger.entries[worldKey] = box
                newlyRegistered += 1
            }
            // extensionWorld：宿主侧 webext/eval 与旧式存储求值的共享世界，
            // 无单一身份 → legacy 回退（读消息体 ext）。真实插件代码一律走
            // per-plugin world（内容脚本/手动运行都在 pluginWorld）。
            ensure(WebView.extensionWorld, worldKey: "__extension__", boundExtID: nil)
            for plugin in pluginStore.plugins where plugin.isEnabled && !plugin.jsCode.isEmpty {
                ensure(WebView.pluginWorld(plugin.id), worldKey: plugin.id.uuidString,
                       boundExtID: plugin.id.uuidString)
            }
            objc_setAssociatedObject(webView, Self.extHandlerLedgerKey, ledger,
                                     .OBJC_ASSOCIATION_RETAIN)
            if newlyRegistered > 0 {
                Log.userScripts.info("plugin world handlers registered: \(newlyRegistered, privacy: .public)")
            }
        }

        func stopObserving() {
            let teardownStart = Date()
            defer { Log.tabs.debug("tabswitch stopObserving: \(Date().timeIntervalSince(teardownStart) * 1000, format: .fixed(precision: 1))ms") }
            observations.removeAll()
            let wv = parent.state.webView
            // P1-2：先 stopLoading（此时 delegate 还在，-999 取消错误会被
            // didFailProvisionalNavigation 接住、isLoading 正常复位），**再**
            // 摘 delegate——顺序反了取消错误无人接收，isLoading 永久卡 true，
            // 工具栏转圈永转。
            wv.stopLoading()
            for name in Self.scriptMessageHandlers {
                wv.configuration.userContentController.removeScriptMessageHandler(forName: name)
            }
            for name in ["desireProtocolEvent", "desireProtocolControl", "dppFrame"] {
                wv.configuration.userContentController.removeScriptMessageHandler(
                    forName: name, contentWorld: .page)
            }
            wv.configuration.userContentController.removeScriptMessageHandler(
                forName: "desireHlAction", contentWorld: WebView.agentToolWorld)
            wv.configuration.userContentController.removeScriptMessageHandler(
                forName: "desireExt", contentWorld: WebView.extensionWorld)
            // 台账一并作废（下次 observe 重新登记，与新 coordinator 配对）。
            objc_setAssociatedObject(wv, Self.extHandlerLedgerKey, nil, .OBJC_ASSOCIATION_RETAIN)
            parent.state.areExtHandlersRegistered = false
            ExtensionEventHub.shared.unregister(parent.state)
            wv.navigationDelegate = nil
            wv.uiDelegate = nil
            wv.onOpenLinkInNewTab = nil
            wv.onOpenLinkInIncognito = nil
            wv.onSearchTextWithEngine = nil
            wv.onFilesDropped = nil
            wv.onOpenInContainer = nil
            wv.onSearchText = nil
        }

        /// WebExtension RPC（0.2.13）：隔离世界里 `browser.*` 的宿主侧。
        /// 协议：{id, ns, fn, args[]} → `_resolve(id, ok, payloadJSON)`，
        /// payload 以 JSON 字面量内嵌（存储值已在 set 时校验可序列化）。
        private func handleExtensionMessage(_ body: Any, world: WKContentWorld,
                         boundExtID: String? = nil) {
            let dictForLog = body as? [String: Any]
            let nsText = dictForLog?["ns"] as? String ?? "?"
            let fnText = dictForLog?["fn"] as? String ?? "?"
            Log.userScripts.info("ext handler: \(nsText, privacy: .public)/\(fnText, privacy: .public)")
            guard let dict = body as? [String: Any],
                  let ns = dict["ns"] as? String,
                  let fn = dict["fn"] as? String else { return }
            let id = dict["id"] as? Int
            let args = dict["args"] as? [Any] ?? []
            // 插件身份：per-plugin world 由注册侧**绑定**（ExtRPCBox，
            // 0.7.4 安全二轮——消息体里的 ext 只是 extensionWorld legacy
            // 路径的回退），插件无法靠改消息体冒名其他插件的存储桶。
            let extID = boundExtID ?? dict["ext"] as? String

            func reply(_ payload: Any?, error: String? = nil) {
                guard let id else { return }
                let json: String
                if let error {
                    // JSString.literal 的转义集（\\ \" \n \r \uXXXX…）是 JSON
                    // 字符串转义的兼容超集——手工两段式曾漏 \r/\u2028。
                    json = JSString.literal(error)
                } else if let payload {
                    // NSJSONSerialization 默认拒绝 String/数字等**标量顶层**
                    // （抛 ObjC 异常且 try? 拦不住——scripting case 实测崩溃）。
                    // 标量手动字符串化，容器才走 JSONSerialization。
                    switch payload {
                    case let scalar as String:
                        json = JSString.literal(scalar)
                    case let number as NSNumber:
                        json = number.stringValue
                    case let bool as Bool:
                        json = bool ? "true" : "false"
                    default:
                        if JSONSerialization.isValidJSONObject(payload),
                           let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
                           let str = String(data: data, encoding: .utf8) {
                            json = str
                        } else {
                            // 非 JSON 容器（DOM 节点等 Objective-C 对象）：
                            // dataWithJSONObject 对它抛的是 ObjC 异常，try?
                            // 拦不住、进程直接 abort——必须先 isValid。
                            json = "null"
                        }
                    }
                } else {
                    json = "null"
                }
                let js = "window.__desireExt && window.__desireExt._resolve(\(id), \(error == nil), \(json))"
                parent.state.webView.evaluateJavaScript(
                    js, in: nil, in: world, completionHandler: nil)
            }

            switch (ns, fn) {
            case ("storage", "get"):
                reply(WebExtensionStore.get(keys: args.first, ext: extID))
            case ("storage", "set"):
                guard let items = args.first as? [String: Any] else {
                    reply(nil, error: "storage.set requires an object")
                    return
                }
                WebExtensionStore.set(items: items, ext: extID)
                reply([:])
            case ("storage", "remove"):
                let keys = (args.first as? [Any])?.compactMap { $0 as? String } ?? []
                WebExtensionStore.remove(keys: keys, ext: extID)
                reply([:])
            case ("storage", "clear"):
                WebExtensionStore.clear(ext: extID)
                reply([:])
            case ("tabs", "query"):
                reply(parent.onQueryTabs?() ?? [])
            case ("tabs", "create"):
                if let url = (args.first as? [String: Any])?["url"] as? String, !url.isEmpty {
                    parent.onCreateTab?(url)
                    reply([:])
                } else {
                    reply(nil, error: "tabs.create requires {url}")
                }
            case ("tabs", "remove"):
                if let single = args.first as? String {
                    parent.onRemoveTab?(single)
                    reply([:])
                } else if let many = args.first as? [String] {
                    many.forEach { parent.onRemoveTab?($0) }
                    reply([:])
                } else {
                    reply(nil, error: "tabs.remove requires id(s)")
                }
            case ("tabs", "update"):
                // Chrome 语义：updateProperties {active, url, pinned}（tabId 从 args[0]）。
                guard args.count >= 2,
                      let tabIDString = args[0] as? String,
                      let props = args[1] as? [String: Any],
                      let tm = parent.onTabManager?(),
                      let target = tm.tabs.first(where: { $0.id.uuidString == tabIDString }),
                      let idx = tm.tabs.firstIndex(where: { $0.id == target.id }) else {
                    reply(nil, error: "tabs.update requires (tabId, props) with a valid tab")
                    return
                }
                if let active = props["active"] as? Bool, active { tm.selectTab(at: idx) }
                if let pinned = props["pinned"] as? Bool { target.isPinned = pinned }
                if let urlString = props["url"] as? String, let u = URL(string: urlString) {
                    target.urlString = urlString
                    target.browser.webView.load(URLRequest(url: u))
                }
                reply([:])
            case ("tabs", "get"):
                guard let tabIDString = args.first as? String,
                      let tm = parent.onTabManager?(),
                      let t = tm.tabs.first(where: { $0.id.uuidString == tabIDString }),
                      let idx = tm.tabs.firstIndex(where: { $0.id == t.id }) else {
                    reply(nil, error: "no such tab")
                    return
                }
                reply(["id": t.id.uuidString, "index": idx,
                       "url": t.browser.webView.url?.absoluteString ?? t.urlString,
                       "title": t.browser.pageTitle,
                       "active": idx == tm.selectedIndex,
                       "incognito": t.isIncognito, "pinned": t.isPinned])
            case ("tabs", "reload"):
                // 页面上下文的 reload（背景同款实现收口在 reloadTab）。
                if let err = PluginBackgroundRuntime.reloadTab(parent.onTabManager?(),
                                            tabIDString: args.first as? String) {
                    reply(nil, error: err)
                } else {
                    reply([:])
                }
            case ("windows", "create"):
                if let url = (args.first as? [String: Any])?["url"] as? String, !url.isEmpty {
                    parent.onCreateTab?(url)
                    reply([:])
                } else {
                    reply(nil, error: "windows.create requires {url}")
                }
            case ("windows", "getAll"):
                let managers = TabSessionCoordinator.shared.liveManagers()
                let wins = managers.enumerated().map { wi, manager -> [String: Any] in
                    ["id": wi,
                     "tabs": manager.tabs.enumerated().map { tidx, t in
                         ["id": t.id.uuidString, "index": tidx,
                          "url": t.browser.webView.url?.absoluteString ?? t.urlString,
                          "title": t.browser.pageTitle] as [String: Any]
                     }]
                }
                reply(Array(wins))
            case ("scripting", "executeScript"), ("scripting", "insertCSS"):
                // MV3 动态注入（宿主侧收口在 PluginBackgroundRuntime.runScripting，
                // 页面/背景 handler 共用；files[] 从插件包资源目录读）。
                guard let details = args.first as? [String: Any] else {
                    reply(nil, error: "scripting requires details")
                    return
                }
                let pluginUUID = extID.flatMap(UUID.init(uuidString:))
                guard let pluginUUID else {
                    reply(nil, error: "no extension identity")
                    return
                }
                PluginBackgroundRuntime.runScripting(
                    details: details, pluginID: pluginUUID,
                    resourcesPath: PluginBackgroundRuntime.shared
                        .resourcesPath(for: pluginUUID),
                    op: fn == "executeScript" ? .execute
                        : (fn == "insertCSS" ? .insert : .remove),
                    fallbackWebView: parent.state.webView) { value, error in
                    reply(value, error: error)
                }
            case ("cookies", "getAll"):
                guard let details = args.first as? [String: Any],
                      let urlString = details["url"] as? String,
                      let filterURL = URL(string: urlString),
                      let pluginID = extID.flatMap(UUID.init(uuidString:)),
                      AppState.live?.pluginStore.canAccessCookies(pluginID: pluginID, at: filterURL) == true else {
                    reply(nil, error: "cookies.getAll requires a permitted http(s) url")
                    return
                }
                parent.state.webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    var list: [[String: Any]] = []
                    for c in cookies {
                        let cookieDomain = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        let host = filterURL.host?.lowercased() ?? ""
                        guard !host.isEmpty,
                              host == cookieDomain || host.hasSuffix("." + cookieDomain) else { continue }
                        list.append(["domain": c.domain, "name": c.name,
                                     "value": c.value, "path": c.path,
                                     "secure": c.isSecure] as [String: Any])
                    }
                    reply(list)
                }
            case ("cookies", "get"):
                guard let details = args.first as? [String: Any],
                      let name = details["name"] as? String,
                      let urlString = details["url"] as? String,
                      let filterURL = URL(string: urlString),
                      let pluginID = extID.flatMap(UUID.init(uuidString:)),
                      AppState.live?.pluginStore.canAccessCookies(pluginID: pluginID, at: filterURL) == true else {
                    reply(nil, error: "cookies.get requires name and a permitted http(s) url")
                    return
                }
                parent.state.webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    let host = filterURL.host?.lowercased() ?? ""
                    let hit = cookies.first {
                        let domain = $0.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        return $0.name == name && (host == domain || host.hasSuffix("." + domain))
                    }
                    reply(hit.map { ["domain": $0.domain, "name": $0.name,
                                     "value": $0.value, "path": $0.path] }
                          ?? NSNull())
                }
            case ("cookies", "set"):
                guard let setDetails = args.first as? [String: Any],
                      let name = setDetails["name"] as? String,
                      let value = setDetails["value"] as? String else {
                    reply(nil, error: "cookies.set requires name/value")
                    return
                }
                // Chrome 语义：domain 可省——从 url 的 host 推导。
                let domain: String
                if let explicit = setDetails["domain"] as? String, !explicit.isEmpty {
                    domain = explicit
                } else if let urlString = setDetails["url"] as? String,
                          let host = URL(string: urlString)?.host {
                    domain = host
                } else {
                    reply(nil, error: "cookies.set requires url or domain")
                    return
                }
                guard let pluginID = extID.flatMap(UUID.init(uuidString:)),
                      let targetURL = URL(string: "https://\(domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))"),
                      AppState.live?.pluginStore.canAccessCookies(pluginID: pluginID, at: targetURL) == true else {
                    reply(nil, error: "cookies.set target is not permitted for this plugin")
                    return
                }
                let props = [HTTPCookiePropertyKey.domain: domain,
                             HTTPCookiePropertyKey.name: name,
                             HTTPCookiePropertyKey.value: value,
                             HTTPCookiePropertyKey.path: setDetails["path"] as? String ?? "/",
                             HTTPCookiePropertyKey.secure: "1"]
                if let cookie = HTTPCookie(properties: props) {
                    parent.state.webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) {
                        reply([:])
                    }
                } else {
                    reply(nil, error: "cookie construction failed")
                }
            case ("notifications", "create"):
                WebExtensionStore.createNotification(args.first as? [String: Any] ?? [:]) { result in
                    reply(result)
                }
            case ("notifications", "clear"):
                let id = args.first as? String ?? ""
                WebExtensionStore.clearNotifications(id.isEmpty ? [] : [id]) { result in
                    reply(result)
                }
            case ("events", "addListener"):
                if let name = args.first as? String, name.hasPrefix("tabs.") {
                    parent.state.hasExtensionTabListeners = true
                    ExtensionEventHub.shared.register(parent.state)
                }
                reply([:])
            case ("runtime", "sendMessageToBackground"):
                Log.userScripts.info("page handler: sendMessageToBackground from \(extID ?? "nil", privacy: .public)")
                // 页面 → background：消息路由（见 PluginBackgroundRuntime）。
                // extID = 发起插件的身份；tabID = 本页面所在标签（sender 用）。
                // 回复目标 = 本页 webview（parent.state.webView，reply 闭包同款）。
                guard let ext = extID.flatMap(UUID.init(uuidString:)) else {
                    reply(nil, error: "no extension identity")
                    return
                }
                let msg = args.first ?? NSNull()
                let sender: [String: Any] = ["tab": parent.tabID.uuidString,
                                             "url": parent.state.webView.url?.absoluteString ?? ""]
                // 路由 id 由 JS 生成上送（args[1]），回包按它找回原 Promise。
                let replyId = (args.count > 1 ? args[1] as? String : nil) ?? UUID().uuidString
                PluginBackgroundRuntime.shared.deliverToBackground(
                    pluginID: ext, message: msg, sender: sender,
                    replyId: replyId, replyWebView: parent.state.webView,
                    replyWorld: world)
                // 回复经 {ns:"runtime", fn:"sendReply"} 异步送达（replyId 路由）。
            case ("runtime", "sendReply"):
                // onMessage 的回复回投（页面 ↔ background 双向共用此通道）。
                let parts = (args.first as? [Any]) ?? []
                let replyId = parts.count > 0 ? String(describing: parts[0]) : ""
                let envelope = parts.count > 1 ? (parts[1] as? [String: Any]) ?? [:] : [:]
                PluginBackgroundRuntime.shared.deliverReply(
                    replyId: replyId,
                    ok: (envelope["ok"] as? Bool) == true,
                    reply: envelope["reply"],
                    noListener: (envelope["noListener"] as? Bool) == true)
                // 该 handler 无 reply 语义（不是 rpc 请求）。
            case ("port", "connect"):
                // 页面端发起长连接：登记端口（含本页 content-script world，
                // background 回包按它求值）并通知 background 页 onConnect。
                guard let portPlugin = extID.flatMap(UUID.init(uuidString:)),
                      let portId = args.first as? String else {
                    reply(nil, error: "port.connect requires extension identity")
                    return
                }
                PluginBackgroundRuntime.shared.openPort(
                    portId: portId, name: (args.count > 1 ? args[1] as? String : nil) ?? "",
                    pluginID: portPlugin,
                    pageWebView: parent.state.webView, pageWorld: world)
                reply([:])
            case ("port", "postMessage"):
                guard let portId = args.first as? String else {
                    reply(nil, error: "port.postMessage requires portId")
                    return
                }
                PluginBackgroundRuntime.shared.portMessage(
                    portId: portId, from: parent.state.webView,
                    payload: args.count > 1 ? args[1] : NSNull())
                reply([:])
            case ("port", "disconnect"):
                if let portId = args.first as? String {
                    PluginBackgroundRuntime.shared.closePort(
                        portId: portId, from: parent.state.webView)
                }
                reply([:])
            default:
                reply(nil, error: "unknown \(ns).\(fn)")
            }
        }

        /// 把这个标签页登记进调试面板的作用域菜单。
        ///
        /// 导航回调（didStart/didFinish）也会登记，但**后台/挂起的标签页拿不到
        /// 导航回调**（挂起时 `navigationDelegate` 被置空，见 TabManager），
        /// 于是"桥在后台标签页里跑了一页"这种情形下菜单里就没有它。消息本身
        /// 一定会到（消息处理器与导航代理无关），所以每条消息也顺手登记一次。
        private func noteTabInDevTools() {
            parent.devToolsStore.noteTab(
                id: parent.tabID,
                title: parent.state.webView.title,
                url: parent.state.webView.url?.absoluteString
            )
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "desireHlAction", let body = message.body as? [String: Any] {
                handleHighlightAction(body, webView: message.webView)
                return
            }
            // 0.7.4 安全重构曾把下面五个分支连着旧 else-if 链一起删掉
            //（9babbed，与 ext 身份重构无关的误伤）——消费端全都活着：tab
            // 声音图标与挂起豁免（audioState）、验证码提示（otpDetect）、
            // DevTools 性能面板 + 大页面挂起判定 + 桥 domNodes（pagePerf）、
            // cookie guard 提示条（cookieGuardHandled）、DPP 事件 hub
            // （desireProtocolEvent）。按本文件"新消息前置早退"惯例恢复。
            if message.name == "audioState", let playing = message.body as? Bool {
                parent.state.isPlayingAudio = playing
                // MEI-lite 计秒（v0.8.32）：有声播放按 host 记参与度。
                if let host = message.webView?.url?.host {
                    if playing {
                        MediaEngagementStore.shared.playStarted(host: host)
                    } else {
                        MediaEngagementStore.shared.playEnded(host: host)
                    }
                }
                return
            }
            if message.name == "mediaPipelineEvent", let dict = message.body as? [String: Any] {
                // 自动播放 oracle（v0.8.32 专项）：暂停/consent 拦截事件 →
                // 环形缓冲 + os_log。第一现场从此常驻，复发可查。
                let stack = dict["stack"] as? String ?? ""
                AutoplayDiagnosticsStore.shared.record(
                    kind: dict["kind"] as? String ?? "pause",
                    actor: PauseStackClassifier.classify(stack: stack),
                    detail: (dict["detail"] as? String ?? "").prefix(240).description)
                return
            } else if message.name == "pageContextMenu", let dict = message.body as? [String: Any] {
                // 右键增强（v0.8.31 批次一）：图片/链接/选区/页面空白处定制菜单。
                // 脚本在派发末尾才上报——页面自己处理过（preventDefault /
                // stopPropagation）的到不了这里。
                let info = PageContextMenu.Info(
                    imageUrl: dict["imageUrl"] as? String ?? "",
                    linkUrl: dict["linkUrl"] as? String ?? "",
                    linkText: dict["linkText"] as? String ?? "",
                    selection: dict["selection"] as? String ?? "",
                    screenX: (dict["screenX"] as? NSNumber)?.doubleValue ?? 0,
                    screenY: (dict["screenY"] as? NSNumber)?.doubleValue ?? 0,
                    pageUrl: dict["pageUrl"] as? String ?? "",
                    trusted: (dict["trusted"] as? NSNumber)?.boolValue ?? true)
                PageContextMenu.show(info)
                return
            } else if message.name == "pageClick", let dict = message.body as? [String: Any],
                      let wv = message.webView {
                if let tabID = PageEditLedgerStore.tabID(for: wv) {
                    PageClickLedgerStore.shared.record(
                        dict, tabID: tabID, fallbackURL: wv.url?.absoluteString)
                }
            } else if message.name == "superDragLink", let dict = message.body as? [String: Any] {
                // 超级拖拽（0.7.13，默认关）：链接上按下时上报 URL，mouseUp 由
                // MouseGestureStore 判定拖动距离后开后台标签。
                parent.state.superDragLinkHandler?(dict["url"] as? String)
                return
            } else if message.name == "otpDetect", let dict = message.body as? [String: String] {
                parent.state.pendingOTPHint = dict["field"] ?? "verification code"
                return
            } else if message.name == "cookieGuardHandled", let dict = message.body as? [String: String] {
                parent.onCookieGuardHandled?(dict["pref"] ?? "", dict["label"] ?? "")
                return
            } else if message.name == "pagePerf", let dict = message.body as? [String: Int] {
                // 主框架守卫（批 2 第 4 件）：脚本已改 mainFrameOnly，这里再兜
                // 一层 frame 判定——历史上小 iframe 的上报会覆盖主框架数据，
                // 大页面守护（>25k 节点）因此被重置（性能+正确性双缺口）。
                guard message.frameInfo.isMainFrame else { return }
                parent.state.lastDomNodeCount = dict["domNodes"] ?? 0
                parent.state.lastLongTaskCount = dict["longTasks"] ?? 0
                parent.state.lastLongTaskMs = dict["longTaskMs"] ?? 0
                return
            } else if message.name == "desireProtocolEvent", let dict = message.body as? [String: Any] {
                let state = parent.state
                let eventHost = state.webView.url?.host ?? ""
                let eventName = dict["eventName"] as? String ?? ""
                var detail = (dict["detail"] as? [String: Any])?.compactMapValues { "\($0)" } ?? [:]
                if !eventName.isEmpty {
                    // v0.9.0 件 7：text-change 的数值阈值在宿主侧判（纯逻辑
                    // 在 DPPEventCore，harness 可测）——跨线才交付；解析不出
                    // 数值时降级为普通文本事件（不静默丢）。
                    let spec = state.pageProtocol?.events[eventName]
                        ?? state.siteProtocol?.events[eventName]
                    var deliver = true
                    if let compare = spec?.compare, detail["on"] == DPPEventCore.onTextChange,
                       let current = detail["value"].flatMap(DPPEventCore.number(in:)) {
                        let previous = detail["previous"].flatMap(DPPEventCore.number(in:))
                        let verdict = DPPEventCore.crossing(previous: previous, current: current,
                                                           compare: compare)
                        if verdict.hit {
                            detail["compareHit"] = "1"
                            detail["current"] = "\(current)"
                            if let direction = verdict.direction { detail["direction"] = direction }
                            if let threshold = compare.threshold { detail["threshold"] = "\(threshold)" }
                        } else {
                            deliver = false
                        }
                    }
                    if deliver {
                        PageEventHub.shared.handleEvent(host: eventHost, eventName: eventName,
                                                        detail: detail,
                                                        declaredDebounce: spec?.debounce)
                    }
                }
                return
            }

            // DPP 全框架采集器（0.7 切片一）：早退处理，不进下方长链——
            // 该 else-if 链已对类型检查器过重（加一个分支就 "failed to produce
            // diagnostic"），新消息名一律走这种前置早退模式。
            if message.name == "dppFrame", let body = message.body as? String {
                handleDPPFrameMessage(body, message: message,
                                      webView: message.webView ?? parent.state.webView)
                return
            } else if message.name == "desireProtocolControl",
                      let dict = message.body as? [String: Any],
                      dict["kind"] as? String == "reparse",
                      let reparseWebView = message.webView {
                // SPA 路由变化重新 expose（desire-sdk.js）→ 防抖重解析：
                // 连续多次 expose 合并成一次，取最后一次的声明。
                reparseTask?.cancel()
                reparseTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled, let self else { return }
                    await self.parsePageProtocol(webView: reparseWebView)
                }
            } else if message.name == "passwordDetect",
                      let host = parent.state.webView.url?.host {
                // **页面加载不读 Keychain**：只登记一个元数据提示，用户点
                // “Fill saved password”后才读这一条并注入（见 PasswordFillBar）。
                parent.passwordStore.suggestFill(domain: host)
            } else if message.name == "passwordSave", let dict = message.body as? [String: String],
                       let username = dict["username"], let password = dict["password"],
                       !username.isEmpty, !password.isEmpty {
                // 域名 = 提交**发起页**的 origin（脚本随消息带来）。submit 后
                // 导航立刻开始，此刻 webView.url 多半已是新页——用它会记错域
                // （跨域跳转/SSO 回跳都踩）。旧会话的脚本没带 origin 才回落。
                let host = URL(string: dict["origin"] ?? "")?.host
                    ?? parent.state.webView.url?.host
                guard let host else { return }
                if parent.passwordStore.isSuppressed(domain: host) { return }
                let existing = parent.passwordStore.find(domain: host, loadSecrets: false)
                // Same username + same password = an ordinary re-login, not
                // worth a prompt. Same username + a different password is a
                // password change — offer to update instead of staying silent.
                // **不在这里读 Keychain**：列表只有元数据，密码未加载时无法
                // 比较；为一次普通登录弹钥匙串授权不值得。v0.9.19 F1 起改用
                // 保存时留的摘要（`matchesStoredPassword`）判断——不读钥匙串，
                // 重新登录不再被当成"密码变了"；没有摘要的旧条目才退回内存比较。
                if let match = existing.first(where: { $0.username == username }) {
                    if let same = parent.passwordStore.matchesStoredPassword(
                        domain: match.domain, username: match.username, password: password) {
                        if same { return }
                    } else if match.password.isEmpty || match.password == password {
                        return
                    }
                    // Non-blocking: the ContentView notice bar renders the prompt
                    // (a sheet here stole focus mid-Agent-task; an earlier
                    // runModal froze the whole app on every login submit).
                    parent.passwordStore.pendingSave?.respond(false)
                    parent.passwordStore.pendingSave = PendingPasswordSave(
                        domain: host, username: username, isUpdate: true
                    ) { [weak store = parent.passwordStore] save in
                        if save {
                            store?.updatePassword(match, to: password)
                        }
                        store?.pendingSave = nil
                    }
                    return
                }
                // Non-blocking: the ContentView notice bar renders the prompt
                // (a sheet here stole focus mid-Agent-task; an earlier
                // runModal froze the whole app on every login submit).
                parent.passwordStore.pendingSave?.respond(false)
                parent.passwordStore.pendingSave = PendingPasswordSave(
                    domain: host, username: username
                ) { [weak store = parent.passwordStore] save in
                    if save {
                        store?.save(domain: host, username: username, password: password)
                    }
                    store?.pendingSave = nil
                }
            } else if message.name == "readerContent", let dict = message.body as? [String: String] {
                Log.userScripts.info("readerContent msg arrived: title=\((dict["title"] ?? "?").prefix(30), privacy: .public) contentChars=\((dict["html"] ?? dict["content"] ?? "").count, privacy: .public)")
                parent.state.readerTitle = dict["title"] ?? ""
                parent.state.readerContent = dict["html"] ?? dict["content"] ?? ""
                // v0.7.28：阅读视图的 baseURL（相对资源可用）+ 导航退出判据。
                parent.state.readerBaseURLString = dict["url"] ?? dict["baseURI"] ?? ""
                parent.state.isReaderLoading = false
            } else if message.name == "workflowEvent", let dict = message.body as? [String: Any] {
                // 录制事件（v0.7.29）：宿主做站点过滤与敏感值清空，页面脚本不做策略。
                WorkflowStore.shared.recordEvent(
                    dict, tabURL: parent.state.webView.url?.absoluteString ?? "")
            } else if message.name == "scrollPosition", let dict = message.body as? [String: Any] {
                if let y = dict["y"] as? Double, y >= 0 {
                    parent.state.lastScrollY = y
                }
            } else if message.name == "hoverLink", let url = message.body as? String {
                parent.state.hoveredLinkURL = url.isEmpty ? nil : url
            } else if message.name == "middleClickLink", let raw = message.body as? String {
                // Middle-click (auxiliary button) on a link — the injected
                // middle-click.js already resolved it against the page URL.
                if let url = URL(string: raw) {
                    parent.onOpenLinkInNewTab?(url)
                }
            } else if message.name == "selectionAI", let dict = message.body as? [String: Any] {
                let text = dict["text"] as? String ?? ""
                if text.isEmpty {
                    parent.state.selectionAI = nil
                } else if let x = (dict["x"] as? NSNumber)?.doubleValue,
                          let y = (dict["y"] as? NSNumber)?.doubleValue {
                    let edit = (dict["edit"] as? [String: Any]).flatMap(SelectionEditAnchor.init(dictionary:))
                    parent.state.selectionAI = SelectionAIInfo(text: text, viewportX: x, viewportY: y, edit: edit)
                }
            } else if message.name == "vimAction", let dict = message.body as? [String: String],
                      let action = dict["action"] {
                Task { @MainActor in
                    switch action {
                    case "closeTab":
                        CommandBus.shared.send(.closeTab)
                    case "newTab":
                        CommandBus.shared.send(.newTab)
                    case "find":
                        CommandBus.shared.send(.toggleFind)
                    default: break
                    }
                }
            } else if message.name == "elementPicker", let dict = message.body as? [String: String],
                      let selector = dict["cssSelector"] {
                let xpath = dict["xpath"]
                parent.state.isPickingElement = false
                switch parent.state.elementPickIntent {
                case .devTools:
                    // 采集完整元素信息填进 Element 页签。
                    Task { [store = parent.devToolsStore, wv = parent.state.webView] in
                        await store.inspectElement(selector: selector, in: wv)
                    }
                    // P1-4：用完还原默认意图——否则之后工具栏的"元素屏蔽"
                    // 拾取被永远劫持进 DevTools 分支。
                    parent.state.elementPickIntent = .block
                case .ai:
                    if let aiHandler = parent.state.onAIElementPicked {
                        parent.state.webView.evaluateJavaScript("""
                        (function() {
                            var el = document.querySelector(\(JSString.literal(selector)));
                            return el ? el.outerHTML.substring(0, 2000) : '';
                        })()
                        """) { result, _ in
                            if let html = result as? String {
                                aiHandler(selector, html)
                            }
                        }
                    } else {
                        parent.onElementPicked?(selector, xpath)
                    }
                case .dppStudio:
                    if let dppHandler = parent.state.onDPPStudioPick {
                        parent.state.webView.evaluateJavaScript("""
                        (function() {
                            var el = document.querySelector(\(JSString.literal(selector)));
                            return el ? el.outerHTML.substring(0, 2000) : '';
                        })()
                        """) { result, _ in
                            if let html = result as? String {
                                dppHandler(selector, html)
                            }
                        }
                    } else {
                        parent.onElementPicked?(selector, xpath)
                    }
                    parent.state.elementPickIntent = .block
                case .block:
                    parent.onElementPicked?(selector, xpath)
                }
            } else if message.name == "mediaFound", let dict = message.body as? [String: Any],
                      let url = dict["url"] as? String, !url.isEmpty {
                let resource = MediaResource(
                    url: url,
                    kind: MediaResource.Kind(rawValue: dict["kind"] as? String ?? "video") ?? .video,
                    mime: dict["mime"] as? String ?? "",
                    sizeBytes: dict["size"] as? Int ?? 0,
                    source: dict["source"] as? String ?? "network",
                    detectedAt: Date()
                )
                parent.state.record(detectedMedia: resource)
            } else if message.name == "videoAdBlocked", let dict = message.body as? [String: Any],
                      let count = dict["count"] as? Int, count > 0 {
                // Forward to the optional closure so the host can show a toast.
                parent.onVideoAdBlocked?(count, dict["site"] as? String, dict["action"] as? String)
            }
        }

        /// 渲染进程崩溃（0.6.4）：表现为白屏/交互消失。自动重载一次恢复；
        /// 10s 内二次崩溃不再自动重载（防崩溃循环），改落日志让用户手动刷新。
        /// 已流出的表单内容不保（进程已死，如实标注）。
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            let now = Date()
            let crashedURL = webView.url?.absoluteString ?? ""
            // 主动挂起会把页面 blank 掉，WebKit 随后回收进程是省内存的预期
            // 路径；把它当崩溃会记录假数据并在切回标签时弹"已自动恢复"横幅。
            // 挂起标签恢复时会重新加载，这里只计数（v0.9.19：/diag/browser 的
            // suppressedSuspendedExits），不进崩溃列表。
            if parent.state.suspendedIntentionally
                || crashedURL.isEmpty || crashedURL == "about:blank" {
                Log.tabs.debug("WebContent exited for a suspended/blank page (expected)")
                BrowserDiagnostics.shared.recordSuppressedExit()
                parent.state.contentProcessCrashed = false
                parent.state.crashAutoReloadSuppressed = false
                return
            }
            // v0.9.19 ①-1：恢复后 3 秒内退出 = 恢复竞态（restoreRace），与
            // "页面自己崩了"分开记——修恢复方式要看的是前者的数量。
            let sinceRestoreMs = parent.state.lastRestoreAt.map {
                Int(now.timeIntervalSince($0) * 1000)
            }
            let kind: BrowserDiagnostics.CrashRecord.Kind =
                (sinceRestoreMs ?? Int.max) < 3000 ? .restoreRace : .crash
            // 挂起/唤醒过渡期的旧内容进程退出不是用户需要看到的"崩溃"：
            // 恢复后自动重载即可，不弹顶部横幅（v0.9.40 用户实测：休眠唤醒
            // 仍看到"渲染进程崩溃"提示，实际是 `loadHTMLString("")` 挂起清页
            // 后旧进程的延迟 terminate 回调撞上唤醒，页面已自愈）。
            if kind == .restoreRace {
                if let last = lastCrashReloadAt, now.timeIntervalSince(last) < 10 {
                    BrowserDiagnostics.shared.recordContentProcessCrash(
                        url: crashedURL, autoReloaded: false, kind: kind,
                        sinceRestoreMs: sinceRestoreMs)
                    parent.state.contentProcessCrashed = false
                    parent.state.crashAutoReloadSuppressed = false
                    return
                }
                lastCrashReloadAt = now
                Log.tabs.info("WebContent exited during suspension restore — reloading quietly")
                parent.state.contentProcessCrashed = false
                parent.state.crashAutoReloadSuppressed = false
                parent.state.pendingScrollRestore = parent.state.lastScrollY > 0
                    ? parent.state.lastScrollY : nil
                BrowserDiagnostics.shared.recordContentProcessCrash(
                    url: crashedURL, autoReloaded: true, kind: kind,
                    sinceRestoreMs: sinceRestoreMs)
                if !webView.isLoading { webView.reload() }
                return
            }
            if let last = lastCrashReloadAt, now.timeIntervalSince(last) < 10 {
                Log.app.error("WebContent process crashed again within 10s — skipping auto-reload (crash loop guard)")
                parent.state.contentProcessCrashed = true
                parent.state.crashAutoReloadSuppressed = true
                BrowserDiagnostics.shared.recordContentProcessCrash(
                    url: crashedURL, autoReloaded: false, kind: kind,
                    sinceRestoreMs: sinceRestoreMs)
                return
            }
            lastCrashReloadAt = now
            Log.app.error("WebContent process crashed — auto-reloading \(crashedURL, privacy: .public)")
            parent.state.contentProcessCrashed = true
            parent.state.crashAutoReloadSuppressed = false
            parent.state.pendingScrollRestore = parent.state.lastScrollY > 0
                ? parent.state.lastScrollY : nil
            BrowserDiagnostics.shared.recordContentProcessCrash(
                url: crashedURL, autoReloaded: true, kind: kind,
                sinceRestoreMs: sinceRestoreMs)
            webView.reload()
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.state.lastScrollY = 0
            // 弹窗计数是"本页"的（v0.9.21 ①-1）：新文档开始加载就归零。
            parent.state.popupBlocks = 0
            parent.state.clearPopupProbeSuppression()
            // 只清这个标签页的日志：导航的是它，别的标签页的日志不该被顺手抹掉。
            if parent.devToolsStore.clearConsoleOnNavigate {
                parent.devToolsStore.clearConsole(tabID: parent.tabID)
            }
            // 让调试面板的作用域菜单尽早有这个标签页（此时标题还没拿到，
            // 先记 URL，didFinish 再补标题）。
            parent.devToolsStore.noteTab(id: parent.tabID, url: webView.url?.absoluteString)
            // A new navigation invalidates the previous failure — without
            // this, the error page kept covering the NEW page whenever the
            // old error was set right before a successful reload.
            parent.state.lastError = nil
            parent.isLoading = true
            parent.state.estimatedProgress = 0
            parent.state.lastError = nil
            parent.state.serverTrust = nil
            parent.state.hoveredLinkURL = nil
            parent.state.mixedContentTotal = 0
            parent.state.mixedContentScripts = 0
            parent.state.pendingOTPHint = nil
            // DPP 协议属旧页：不清的话，didFinish 的异步解析完成前 pageAction
            // 可能拿到上一页的动作声明在新区执行（导航竞态）。站点级同理
            //（旧 host 的站点声明不能漏到新 host 的页面上）。
            parent.state.pageProtocol = nil
            parent.state.pageNativeProtocol = nil
            parent.state.pageProtocolLayer = nil
            parent.state.appliedAdapterSnapshot = nil
            parent.state.pageProtocolChecked = false
            parent.state.lastDPPAction = nil
            parent.state.siteProtocol = nil
            parent.state.frameProtocols = []
            parent.state.frames = []
            // 导航守卫眼线复位（批 2 第 3 件）：新文档的监听器登记由
            // documentStart 眼线重新上报——旧文档的标志不能带进新导航判定。
            parent.state.hasBeforeUnloadListener = false
            parent.state.jsRoundTrips = 0
            // Workaround for WebKit Bug 313542 (https://bugs.webkit.org/show_bug.cgi?id=313542):
            // `customUserAgent` is not applied to the FIRST navigation request
            // when the URL is loaded via `load(_:)` — it only takes effect for
            // links the user taps inside the page. Re-applying it on every
            // provisional-navigation start ensures the very first request
            // (address-bar loads, programmatic loads, redirects) carries the
            // full Safari UA, which Cloudflare and other WAFs require to skip
            // the "由 Cloudflare 提供的性能和安全服务" challenge.
            BrowserState.applyDesktopSafariUA(to: webView)
        }

        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  let serverTrust = challenge.protectionSpace.serverTrust else {
                // v0.9.19 ①-2：Basic/Digest 走会话凭据或弹账号密码栏；
                // 其余（客户端证书/未知）保持系统默认处理。
                let space = challenge.protectionSpace
                let cached = URLCredentialStorage.shared.credentials(for: space)
                switch AuthChallengeCore.decision(method: space.authenticationMethod,
                                                  hasCachedCredential: !(cached?.isEmpty ?? true)) {
                case .useCached:
                    if let credential = cached?.values.first {
                        completionHandler(.useCredential, credential)
                    } else {
                        completionHandler(.performDefaultHandling, nil)
                    }
                case .prompt:
                    if let pending = parent.state.pendingAuth, pending.matches(space) {
                        pending.queue(completionHandler)
                    } else {
                        let pending = PendingAuthChallenge(space: space)
                        pending.queue(completionHandler)
                        parent.state.pendingAuth = pending
                    }
                case .defaultHandling:
                    completionHandler(.performDefaultHandling, nil)
                }
                return
            }

            parent.state.serverTrust = serverTrust

            var error: CFError?
            let isTrusted = SecTrustEvaluateWithError(serverTrust, &error)

            if isTrusted {
                let credential = URLCredential(trust: serverTrust)
                completionHandler(.useCredential, credential)
            } else {
                let host = challenge.protectionSpace.host
                DispatchQueue.main.async {
                    // ① 会话级例外：用户本会话点过"仍然继续"的主机不再询问。
                    // 一次页面加载会对同一主机挑战多次（主框架+子资源+重定向），
                    // 没有记忆就是"疯狂弹窗"（本地自签名站实测）。
                    if ServerTrustExceptions.shared.isGranted(host) {
                        completionHandler(.useCredential, URLCredential(trust: serverTrust))
                        return
                    }
                    // ② 同主机的决策窗已在展示 → 本挑战排队，等第一次的决定
                    //    统一放行/取消。
                    if ServerTrustExceptions.shared.claimPresentation(host) {
                        ServerTrustExceptions.shared.queue(
                            host: host, trust: serverTrust,
                            completionHandler: { disp, cred in
                                completionHandler(disp, cred)
                            })
                        return
                    }
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Invalid Certificate")
                    let errDesc = error?.localizedDescription ?? String(localized: "Unknown Error")
                    alert.informativeText = String(localized: "The certificate for \(host) is not trusted.\n\n\(errDesc)")
                    alert.alertStyle = .critical
                    alert.addButton(withTitle: String(localized: "Continue Anyway"))
                    alert.addButton(withTitle: String(localized: "Cancel"))
                    // PERF-6：sheet 而非 runModal（runModal 冻结整个 app）。
                    // 无窗口（离屏 webview）直接取消——不弹 app 模态。
                    guard let window = webView.window else {
                        ServerTrustExceptions.shared.deny(host)
                        completionHandler(.cancelAuthenticationChallenge, nil)
                        return
                    }
                    alert.beginSheetModal(for: window) { response in
                        if response == .alertFirstButtonReturn {
                            ServerTrustExceptions.shared.grant(host)
                            completionHandler(.useCredential, URLCredential(trust: serverTrust))
                        } else {
                            ServerTrustExceptions.shared.deny(host)
                            completionHandler(.cancelAuthenticationChallenge, nil)
                        }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            // 站点广告拦截豁免（v0.9.19 ①-3）：文档提交时应用——豁免站点从
            // 本 webview 的 controller 上摘掉规则表，离开后加回。首次加载到
            // 豁免站点的子资源在 commit 前仍可能被拦（WebKit 规则表在
            // webview 级；UI 文案如实说明）。
            if let host = webView.url?.host, !host.isEmpty,
               let blocker = parent.state.pageContentBlocker {
                blocker.setExempt(
                    AppState.live?.siteSettingsStore.adBlockExempt(for: host) ?? false,
                    for: webView.configuration.userContentController,
                    host: host)
            }
            // 弹窗策略（v0.9.21 ①-1）：提交后按最终 host 再对齐一次（跨 host 的跳转）。
            parent.state.syncPopupPreference(webView, host: webView.url?.host)
            // 剪贴板读取拦截（v0.8.80）：站点规则 deny 时在页面世界覆盖
            // navigator.clipboard.readText/read（WebKit 没有这项权限 API）。
            // **必须在 didCommit 注入**：didFinish 里 isLoading 已先置 false，测试/页面
            // 可能在注入之前就调用 readText——无手势读取会等系统粘贴授权，把
            // WebContent 卡住（随后 evaluateJavaScript 一起挂，实测）。
            if let host = webView.url?.host, parent.permissionStore.clipboardReadBlocked(for: host) {
                Log.privacy.info("clipboard read guard injected for \(host, privacy: .public)")
                webView.evaluateJavaScript(Self.clipboardReadGuardJS, completionHandler: nil)
            }
            // 页面操作账本（v0.9.22 ③-1）：新文档提交后把同 URL 的批次灌回两个
            // 世界，撤销/重做在导航后仍可用（批次以"可重新应用"的形态进入页面）。
            if let url = webView.url, let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                let tabID = parent.tabID
                Task { @MainActor in
                    await PageEditLedgerStore.shared.restore(
                        tabID: tabID, url: url.absoluteString, webView: webView)
                }
            }
            parent.state.contentProcessCrashed = false
            parent.state.crashAutoReloadSuppressed = false
            // 新文档：清掉上一页的工作流提示（是否再提示由 didFinish 决定）。
            parent.state.pendingWorkflowSuggestion = nil
            lastWorkflowSuggestionKey = nil
            // v0.7.28：主文档真正导航到别的 URL → 阅读模式自动退出（否则
            // 地址栏/前进后退切页后仍显示上一篇的阅读内容）。
            if parent.state.isReadingMode,
               !parent.state.readerBaseURLString.isEmpty,
               webView.url?.absoluteString != parent.state.readerBaseURLString {
                parent.state.isReadingMode = false
                parent.state.isReaderLoading = false
            }
            // 录制跨页面延续（v0.7.29）：脚本每个新文档都会重置开关，导航提交后
            // 在录制中的站点上重新打开它。
            if WorkflowStore.shared.isRecording,
               let host = webView.url?.host?.lowercased(),
               let scope = WorkflowStore.shared.recordingHost,
               host == scope || host.hasSuffix("." + scope) {
                webView.evaluateJavaScript("window.__desireWorkflowRecording = true",
                                           completionHandler: nil)
            }
            // Response headers arrived — the watchdog did its job.
            disarmLoadTimeout()
            // 广告规则可能刚被改过（本地覆盖文件 / 远程包）：把页面里旧代数的
            // 隐藏规则换成本次解析出来的。user script 是 webview 创建时定格的，
            // 只有这条导航路径能把新规则送进已打开的标签页（同代则空操作）。
            if let blocker = parent.state.videoAdBlocker {
                if blocker.isEnabled {
                    webView.evaluateJavaScript(
                        VideoAdRulesStore.shared.cssInstallScript(replaceStale: true),
                        completionHandler: nil
                    )
                } else {
                    // P1-14：关闭开关后，已开标签的隐藏 CSS 要反向移除——
                    // 否则旧标签永远继续拦截（冻结脚本无移除路径）。
                    webView.evaluateJavaScript(
                        "(function(){ var s = document.getElementById('desire-video-ad-css'); if (s) s.remove(); })()",
                        completionHandler: nil
                    )
                }
            }
            // New page — the sniffed media list belongs to the old one.
            parent.state.detectedMedia.removeAll()
            // 选区 AI 条同属旧页（选区/坐标已不存在）——不清会一直悬在
            // 新页面上（P2：selectionAI 不随导航清除）。
            parent.state.selectionAI = nil
            parent.state.isSecure = webView.url?.scheme == "https"
            pendingUpgrades.removeAll()
            if let host = webView.url?.host {
                // Always assign — pageZoom persists per webview, so
                // without an explicit reset a previous site's zoom leaks
                // into sites with no saved value.
                let savedZoom = parent.siteSettingsStore.zoom(for: host)
                webView.pageZoom = savedZoom
                parent.state.pageZoom = savedZoom
            }
        }

        /// well-known 站点级声明缓存（host → 结果 + 抓取时间，10 分钟 TTL；
        /// 失败也缓存——404/离线不重试风暴）。
        static var siteProtocolCache: [String: (proto: DesireProtocol?, at: Date)] = [:]

        /// 拉取 `/.well-known/desire.json`（spec §2 站点级层）。页面级协议
        /// 已存在才会被调用；结果进 state.siteProtocol（消费走 effectiveProtocol）。
        private func fetchSiteProtocolIfNeeded(for webView: WKWebView) {
            guard let url = webView.url, let host = url.host, !host.isEmpty,
                  url.scheme == "https" || url.scheme == "http" else { return }
            if let cached = Self.siteProtocolCache[host],
               Date().timeIntervalSince(cached.at) < 600 {
                parent.state.siteProtocol = cached.proto
                return
            }
            Self.siteProtocolCache[host] = (nil, Date())
            // 用页面内同源 fetch（继承 WebKit 的网络路径）——URLSession 会吃
            // 系统代理（用户机器上有代理时连 127.0.0.1 都不通，实测踩过）。
            Task { @MainActor [weak self] in
                guard let self else { return }
                var proto: DesireProtocol? = nil
                do {
                    let raw = try await webView.callAsyncJavaScript(
                        """
                        return (async function(){
                          try {
                            var r = await fetch('/.well-known/desire.json', {cache: 'no-store'});
                            if (!r.ok) return null;
                            return await r.text();
                          } catch (e) { return null; }
                        })()
                        """,
                        arguments: [:], in: nil, contentWorld: .page)
                    if let text = raw as? String,
                       let decoded = try? JSONDecoder().decode(DesireProtocol.self, from: Data(text.utf8)),
                       !decoded.isEmpty {
                        proto = decoded
                        Log.agent.info("DPP site protocol loaded: \(host, privacy: .public) views=\(decoded.views.count, privacy: .public) actions=\(decoded.actions.count, privacy: .public)")
                    }
                } catch {
                    Log.agent.info("DPP site protocol fetch failed: \(error.localizedDescription, privacy: .public)")
                }
                Self.siteProtocolCache[host] = (proto, Date())
                // 只对还停在该 host 的页面生效
                if self.parent.state.webView.url?.host == host {
                    self.parent.state.siteProtocol = proto
                    // 首次拿到站点级 events 时页面协议多半已解析完（当时没有
                    // extras）——带 extras 重解析一次，站点级事件才能进 observer。
                    if proto?.events.isEmpty == false, self.parent.state.pageProtocol != nil {
                        self.reparseTask?.cancel()
                        self.reparseTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            guard !Task.isCancelled, let self else { return }
                            await self.parsePageProtocol(webView: webView)
                        }
                    }
                }
            }
        }

        /// SPA 重新 expose 的防抖重解析任务（desireProtocolControl 消息）。
        private var reparseTask: Task<Void, Never>?

        // MARK: - 跨源子框架声明聚合（0.7 切片一）

        private func handleDPPFrameMessage(_ body: String, message: WKScriptMessage, webView: WKWebView) {
            // v0.9.20 ③-1：帧登记与 DPP 开关无关（声明解析在 noteFrameProtocol
            // 里另行按开关处理），这里不再提前返回。
            guard let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: String],
                  let href = obj["href"], let url = URL(string: href) else { return }
            noteFrameProtocol(url: url, frameInfo: message.frameInfo,
                              webView: message.webView ?? webView)
        }

        private var pendingFrameParse: [(url: URL, frameInfo: WKFrameInfo)] = []
        private var frameParseTask: Task<Void, Never>?

        /// 采集器上报一个框架：主框架走既有解析；未见过的子框架记下来，
        /// 防抖后逐框架跑归一化解析（evaluateJavaScript in: frameInfo——
        /// 跨源可达性已由 spike 实测，见 docs/DPP-CROSS-ORIGIN-SPIKE.md）。
        private func noteFrameProtocol(url: URL, frameInfo: WKFrameInfo, webView: WKWebView) {
            guard url != webView.url else { return }
            // about:blank 是 iframe 导航落定前的瞬时文档——此刻按 frameInfo
            // 求值常已落在**导航后**的文档上，会把目标框架的声明重复注册
            // 一遍（实测 embed?widget= 场景 about:blank 与真 URL 各一条）。
            // 跳过：真导航完成后 dppFrame 脚本会以真实 URL 重新上报。
            guard url.absoluteString != "about:blank" else { return }
            // v0.9.20 ③-1：子框架登记与 DPP 开关无关——通用工具（listFrames /
            // frame 参数）靠它拿 frameInfo；声明解析仍只在 DPP 开启时跑。
            if !frameInfo.isMainFrame {
                if let existing = parent.state.frames.firstIndex(where: { $0.url == url }) {
                    parent.state.frames[existing] = .init(url: url, frameInfo: frameInfo)
                } else if parent.state.frames.count < FrameRegistryCore.maxFrames {
                    parent.state.frames.append(.init(url: url, frameInfo: frameInfo))
                }
            }
            guard DPPConfigStore.shared.enabled else { return }
            guard !parent.state.frameProtocols.contains(where: { $0.url == url }),
                  !pendingFrameParse.contains(where: { $0.url == url }) else { return }
            pendingFrameParse.append((url, frameInfo))
            frameParseTask?.cancel()
            frameParseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard !Task.isCancelled, let self else { return }
                await self.parseFrameProtocols(webView: webView)
            }
        }

        private func parseFrameProtocols(webView: WKWebView) async {
            let pending = pendingFrameParse
            pendingFrameParse.removeAll()
            let script = UserScriptLoader.load("desire-protocol")
            guard !script.isEmpty else { return }
            for (url, frameInfo) in pending {
                // 站点级 events 不注入子框架（宿主站点协议属主框架语境）。
                let raw: String? = try? await withCheckedThrowingContinuation { cont in
                    webView.callAsyncJavaScript(
                        script, arguments: ["hostExtraEvents": ""],
                        in: frameInfo, in: .page) { result in
                        switch result {
                        case .success(let value): cont.resume(returning: value as? String)
                        case .failure(let error): cont.resume(throwing: error)
                        }
                    }
                }
                guard let raw, let data = raw.data(using: .utf8), raw != "null",
                      let parsed = try? JSONDecoder().decode(DesireProtocol.self, from: data),
                      !parsed.isEmpty else { continue }
                parent.state.frameProtocols.append(
                    .init(url: url, frameInfo: frameInfo, declaration: parsed,
                          layer: DPPProvenanceCore.extractLayer(from: data)))
                Log.agent.info("DPP frame parse: \(url.absoluteString.prefix(90), privacy: .public) views=\(parsed.views.count, privacy: .public) actions=\(parsed.actions.count, privacy: .public)")
            }
        }

        /// 解析页面 DPP 协议（desire-protocol.js 归一化四形态）→ 缓存
        /// state.pageProtocol。静默：解析失败 = 无协议，工具走启发式。
        /// 事件监听由页面内的 MutationObserver 负责（0→正 跳变上报）；
        /// 宿主侧不做轮询（曾经的 installEventPolling 无调用点，已删）。
        /// 网页高亮右键菜单/锚点回传（v0.9.19 ③-2）。
        private func handleHighlightAction(_ body: [String: Any], webView: WKWebView?) {
            guard let idString = body["id"] as? String,
                  let id = UUID(uuidString: idString),
                  let url = (webView?.url ?? parent.state.webView.url)?.absoluteString else {
                return
            }
            switch (body["action"] as? String)?.lowercased() {
            case "created":
                AnnotationStore.shared.setAnchors(
                    id: id, url: url,
                    prefix: body["prefix"] as? String,
                    suffix: body["suffix"] as? String)
            case "color":
                let color = (body["colorIndex"] as? NSNumber)?.intValue
                _ = AnnotationStore.shared.update(id: id, url: url, colorIndex: color)
            case "note":
                _ = AnnotationStore.shared.update(id: id, url: url,
                                                  note: body["note"] as? String ?? "")
            case "delete":
                AnnotationStore.shared.remove(id: id, url: url)
            default:
                break
            }
        }

        private func parsePageProtocol(webView: WKWebView) async {
            installDPPAdapterObserverIfNeeded()
            // DPP 总开关（设置页/桥 /dpp/config）：关 = 完全不解析。
            // pageProtocolChecked 必须置位——工具层的"等解析落地"轮询靠它跳出。
            guard DPPConfigStore.shared.enabled else {
                parent.state.pageProtocol = nil
                parent.state.pageNativeProtocol = nil
                parent.state.pageProtocolLayer = nil
                parent.state.appliedAdapterSnapshot = nil
                parent.state.pageProtocolChecked = true
                return
            }
            let script = UserScriptLoader.load("desire-protocol")
            guard !script.isEmpty else {
                parent.state.pageProtocolChecked = true
                return
            }
            // 站点级 events 作为宿主注入传给解析器（与页面级一起装 observer；
            // 页面级同名键优先）。siteProtocol 未就绪时为空串，fetch 完成后会
            // 带 extras 重解析一次。
            let hostExtraEvents: String = {
                guard let events = parent.state.siteProtocol?.events, !events.isEmpty else { return "" }
                return (try? String(data: JSONEncoder().encode(events), encoding: .utf8)) ?? ""
            }()
            parent.state.jsRoundTrips += 1
            let rawResult = try? await webView.callAsyncJavaScript(
                script, arguments: ["hostExtraEvents": hostExtraEvents], in: nil, contentWorld: .page) as? String
            guard let raw = rawResult, let data = raw.data(using: .utf8) else {
                parent.state.pageProtocol = nil
                parent.state.pageNativeProtocol = nil
                parent.state.pageProtocolLayer = nil
                parent.state.appliedAdapterSnapshot = nil
                parent.state.pageProtocolChecked = true
                Log.agent.info("DPP parse: JS result nil or not string")
                return
            }
            // 无协议页面解析器返回字面 "null"——这是常态不是错误，安静置空
            //（此前每个普通页面都刷一行 decode error）。
            if raw == "null" {
                // **第三方适配包**（2026-10-10）：页面没有任何原生声明时，
                // 按 host 查外挂适配——站点没接入 DPP 的主流页面由第三方
                // 声明（views/signals/actions 同一套协议格式）。页面原生
                // 声明优先：上面已 return，这里只补空白；适配器协议体原样
                // 成为 pageProtocol（动作照走既有审批链，不引入新执行面）。
                if let pageURL = webView.url,
                   let adapter = DPPAdapterStore.shared.adapter(for: pageURL) {
                    var adapted = adapter.protocolBody
                    adapted.revisedAt = Date()
                    parent.state.pageProtocol = adapted.isEmpty ? nil : adapted
                    parent.state.pageNativeProtocol = nil
                    parent.state.pageProtocolLayer = nil
                    parent.state.appliedAdapterSnapshot = adapter
                    parent.state.pageProtocolChecked = true
                    Log.agent.info("DPP adapter applied: \(adapter.name, privacy: .public) views=\(adapted.views.count, privacy: .public) actions=\(adapted.actions.count, privacy: .public)")
                    return
                }
                parent.state.pageProtocol = nil
                parent.state.pageNativeProtocol = nil
                parent.state.pageProtocolLayer = nil
                parent.state.appliedAdapterSnapshot = nil
                parent.state.pageProtocolChecked = true
                return
            }
            do {
                let parsed = try JSONDecoder().decode(DesireProtocol.self, from: data)
                var stored = parsed
                let layer = DPPProvenanceCore.extractLayer(from: data)
                var applied: DPPAdapter?
                // **第三方适配包合并**（2026-10-11 语义修正）：页面原生声明
                // 只是"最低限度的隐式 L0"（如掘金的 JSON-LD）时，硬性原生
                // 优先会让精心校准的社区适配整包失效。改为 merged 语义——
                // 页面键优先（同名 view/action 站点胜）、适配器独有键补齐
                // （likes/comments/actions 进来）。适配器为空 = 原样。
                if let pageURL = webView.url,
                   let adapter = DPPAdapterStore.shared.adapter(for: pageURL) {
                    applied = adapter
                    Log.agent.info("DPP adapter merge: \(adapter.name, privacy: .public) views=\(adapter.protocolBody.views.keys.sorted().joined(separator: ","), privacy: .public)")
                    stored = DesireProtocol.merged(site: adapter.protocolBody, page: parsed) ?? parsed
                }
                stored.revisedAt = Date()
                parent.state.pageNativeProtocol = parsed.isEmpty ? nil : parsed
                parent.state.pageProtocolLayer = layer
                parent.state.appliedAdapterSnapshot = applied
                parent.state.pageProtocol = stored.isEmpty ? nil : stored
                if !stored.warnings.isEmpty {
                    Log.agent.info("DPP parse warnings: \(stored.warnings.joined(separator: "; "), privacy: .public)")
                }
                Log.agent.info("DPP parse: ok url=\(webView.url?.absoluteString.prefix(90) ?? "?", privacy: .public) views=\(stored.views.count, privacy: .public) actions=\(stored.actions.count, privacy: .public) events=\(stored.events.count, privacy: .public) sections=\(stored.sections.keys.sorted().joined(separator: ","), privacy: .public) warnings=\(stored.warnings.count, privacy: .public)")
                // 站点级声明（well-known）：页面确实声明了协议才拉取——渐进，
                // 不把每次导航升级成站点指纹探针。
                if parent.state.pageProtocol != nil {
                    fetchSiteProtocolIfNeeded(for: webView)
                }
            } catch {
                // 容错解码后仍到这里 = JSON 本身坏了（而非字段结构不符）。
                Log.agent.info("DPP decode error: \(error.localizedDescription, privacy: .public) raw=\(raw.prefix(200), privacy: .public)")
                parent.state.pageProtocol = nil
            }
            parent.state.pageProtocolChecked = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let y = parent.state.pendingScrollRestore, y > 0 {
                parent.state.pendingScrollRestore = nil
                let script = "setTimeout(function(){ window.scrollTo(0, \(y)); }, 250);"
                parent.state.jsRoundTrips += 1
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
            parent.isLoading = false
            parent.state.estimatedProgress = 1
            parent.canGoBack = webView.canGoBack
            parent.canGoForward = webView.canGoForward
            parent.state.lastError = nil
            parent.state.insecureFallbackURL = nil
            // 站点级静音（v0.8.80）：进入设了静音的站点自动静音（只加不减——
            // 用户手动静音的标签离开该站后保持静音）。
            if let host = webView.url?.host, AppState.live?.siteSettingsStore.isMuted(for: host) == true {
                parent.state.isMuted = true
                parent.state.jsRoundTrips += 1
                Task { await TabAudioControl.apply(true, to: webView) }
            }
            if let url = webView.url {
                // 查看器挂载中（表格/图片/zip/文档）：webview 的迟到回调不得
                // 改写地址栏（会显示旧页 URL，误导用户当前在看什么）。
                if parent.state.spreadsheetViewerURL == nil,
                   parent.state.imageEditorURL == nil,
                   parent.state.archiveViewerURL == nil,
                   parent.state.documentViewerURL == nil,
                   parent.state.jsonViewerURL == nil,
                   parent.state.presentationViewerURL == nil {
                    parent.urlString = url.absoluteString
                    // Apple Handoff 发射（v0.8.67 批 1）：与地址栏同一分支——
                    // 查看器挂载中的 file:// 页面不广播（接力浏览上下文，
                    // 不接力本地文件）。导航 didFinish 才更新，防半加载页接力。
                    HandoffRelay.shared.update(url: url, title: webView.title)
                }
                lastNavigatedURL = url.absoluteString
                parent.state.isSecure = url.scheme == "https"
                // DPP：异步解析页面协议（解析失败 = 无协议，工具走启发式）。
                Task { @MainActor [weak self, weak webView] in
                    guard let self, let webView else { return }
                    await self.parsePageProtocol(webView: webView)
                }
                parent.onPageFinished?(url, parent.state.pageTitle)
                // Feed 发现（v0.8.45）+ 混合内容扫描（0.2.15）合并为**一次**
                // 往返（v0.8.84 批 2 第 5 件）：两者都是 didFinish 的被动只读
                // 探测，此前各占一次 evaluateJavaScript。https 页才嵌 mixed
                // 段（http 页无混合内容可扫）；查不到 feed 清空（SPA 路由残留）。
                let mixedScan = url.scheme == "https" ? WebView.mixedContentScanInlineJS : ""
                parent.state.jsRoundTrips += 1
                Task { @MainActor [weak self, weak webView] in
                    guard let self, let webView else { return }
                    let js = """
                    (function() {
                        var feed = '';
                        try {
                            var l = document.querySelector('link[rel=\\'alternate\\'][type*=\\'rss\\'],link[rel=\\'alternate\\'][type*=\\'atom\\']');
                            feed = l ? (l.href || '') : '';
                        } catch (e) {}
                        var mixed = { total: 0, scripts: 0 };
                        \(mixedScan)
                        return JSON.stringify({ feed: feed, mixed: mixed });
                    })()
                    """
                    let raw = (try? await webView.evaluateJavaScript(js)) as? String ?? ""
                    guard let data = raw.data(using: .utf8),
                          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
                    let feed = obj["feed"] as? String ?? ""
                    self.parent.state.discoveredFeedURL = feed.isEmpty ? nil : feed
                    if let mixed = obj["mixed"] as? [String: Any],
                       let total = mixed["total"] as? Int,
                       let scripts = mixed["scripts"] as? Int {
                        self.parent.state.mixedContentTotal = total
                        self.parent.state.mixedContentScripts = scripts
                    }
                }
                // 自动播策略补烙（v0.8.8）：新标签页建起的 webview 烙的是默认
                // requireUserAction，之后导航到视频站策略不变——自动播被
                // PageConsentRequired 拦（实测：kick 的信任手势在 WebContent 进
                // 过一次后台后失效，PreventedAutoplay）。这里在**首页落地时**就
                // 地重开一次（与工具栏"授予即重开"同路径），用户点到详情页时
                // 策略已正确。一次性；站点显式 block（effective != allowAll）
                /// 不触发。
                if !parent.state.autoPlayReopenDone,
                   parent.state.createdAutoPlayPolicy != .allowAll,
                   let app = AppState.live,
                   app.siteSettingsStore.effectiveAutoPlay(
                       for: url.host ?? "", global: app.settings.autoPlayPolicy) == .allowAll {
                    parent.state.autoPlayReopenDone = true
                    Log.tabs.info("autoplay policy re-bake: reopening tab for \(url.host ?? "", privacy: .public) (created restrictive)")
                    parent.onReopenWithAutoPlay?(url)
                }
                // 定拍续播**退役（v0.8.32 稳定优先）**：用户裁定"自动播放好
            // 不如没有"——不再补播。YouTube 自己决定是否自动播；没播就
            // 干净的播放键一次点击。浏览器只保证点击后的播放稳定。
            // 调试面板的作用域菜单要显示标题（KVO 的标题晚到，用 live title）。
                parent.devToolsStore.noteTab(
                    id: parent.tabID,
                    title: webView.title ?? parent.state.pageTitle,
                    url: url.absoluteString
                )
                BridgeEventBus.shared.publish("pageReady", [
                    "url": url.absoluteString,
                    // pageTitle KVO lands later — prefer the live title.
                    "title": webView.title ?? parent.state.pageTitle,
                ])

            }
            if let host = webView.url?.host, parent.siteSettingsStore.darkModeEnabled(for: host) {
                parent.state.jsRoundTrips += 1
                webView.evaluateJavaScript(UserScriptLoader.load("dark-mode-inject"), completionHandler: nil)
            }
            // 站点字体（最小字号/字体族）：站点或全局默认开着才注入——两处
            // 都关时页面侧零开销。改值是即时的（弹层/桥/工具），这里是
            // 导航后的常规重施（页面脚本幂等）。
            if let host = webView.url?.host,
               parent.siteSettingsStore.effectiveFont(for: host).isActive {
                parent.state.jsRoundTrips += 1
                SiteFontApplier.apply(to: webView, host: host, store: parent.siteSettingsStore)
            }
            // 站点自动双语（v0.8.62）：该站点设为自动双语且标签未开启 → 自动开
            // （translate 内部走旁路档案 + 缓存，重开页面秒出）。
            if let host = webView.url?.host,
               parent.siteSettingsStore.autoBilingual(for: host),
               !BilingualReadingService.shared.isOn(tabID: parent.tabID),
               !SystemPageTranslationService.shared.isOn(tabID: parent.tabID) {
                parent.state.jsRoundTrips += 1
                if TranslationEnginePreference.current == TranslationEnginePreference.ai {
                    BilingualReadingService.shared.toggleInterlinear(
                        webView: webView, tabID: parent.tabID,
                        preference: AppState.live?.aiPreference)
                } else {
                    SystemPageTranslationService.shared.toggle(
                        webView: webView, tabID: parent.tabID, mode: .interlinear)
                }
            }
            // 双语对照：该标签开着时导航后重施（翻译流水线在后台跑、逐批回填）。
            BilingualReadingService.shared.reapplyIfActive(webView: webView, tabID: parent.tabID)
            // 端上翻译（v0.8.87）：导航后重施（缓存命中秒出）。
            SystemPageTranslationService.shared.reapplyIfActive(webView: webView,
                                                                tabID: parent.tabID)
            // 阅读进度：阅读列表里的页面导航完成后回到上次位置（每条一次）。
            ReadingProgressTracker.shared.restoreIfNeeded(
                webView: webView, url: webView.url?.absoluteString)
            // 静音态跨导航重放：documentStart 劫持随新文档重来（force 状态
            // 归零），didFinish 按本 webview 的 isMuted 补一次强制——否则
            // 静音标签翻页/刷新后声音就回来了。
            if parent.state.isMuted {
                parent.state.jsRoundTrips += 1
                Task { @MainActor [weak webView] in
                    guard let webView else { return }
                    await TabAudioControl.apply(true, to: webView)
                }
            }
            // YouTube 赞助商片段跳过（SponsorBlock 数据，确定性脚本）。
            if parent.sponsorBlockEnabled,
               let host = webView.url?.host,
               host.hasSuffix("youtube.com") {
                let categories = parent.sponsorBlockCategories
                let categoriesJSON = (try? JSONSerialization.data(withJSONObject: categories))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                let script = "window.__desireSBCategories = \(categoriesJSON);\n"
                    + UserScriptLoader.load("sponsorblock")
                parent.state.jsRoundTrips += 1
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
            if let host = webView.url?.host, let js = parent.state.videoAdBlocker?.pageScript(for: host) {
                parent.state.jsRoundTrips += 1
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
            if let host = webView.url?.host {
                let rules = parent.elementBlockStore.matchingRules(for: host)
                let cssSelectors = rules.map(\.cssSelector).filter { !$0.isEmpty }
                let xpathRules = rules.compactMap { $0.xpath }.filter { !$0.isEmpty }
                if !cssSelectors.isEmpty {
                    let css = cssSelectors.map { "\($0) { display: none !important; }" }.joined()
                    parent.state.jsRoundTrips += 1
                    webView.evaluateJavaScript("""
                    (function() {
                        var s = document.createElement('style');
                        s.id = 'desire-blocked-selectors';
                        s.textContent = \(JSString.literal(css));
                        document.head.appendChild(s);
                    })();
                    """, completionHandler: nil)
                }
                // R2-10：xpath 规则合并为一个脚本一次注入——此前每条规则单独
                // 一次 evaluateJavaScript（规则多时成倍占用 WebKit 串行队列）。
                if !xpathRules.isEmpty {
                    let steps = xpathRules.map { xpath -> String in
                        return """
                        try {
                            var el = document.evaluate(\(JSString.literal(xpath)), document, null, XPathResult.FIRST_ORDERED_NODE_TYPE, null).singleNodeValue;
                            if (el) el.style.display = 'none';
                        } catch(e) {}
                        """
                    }.joined(separator: "\n")
                    parent.state.jsRoundTrips += 1
                    webView.evaluateJavaScript(steps, completionHandler: nil)
                }
            }
            if parent.formAutofillStore.isConfigured {
                // 隔离世界求值（__desireFillProfile 是 dom-tools 的隔离世界成员；
                // 页面世界已不再注入 dom-tools）
                parent.state.jsRoundTrips += 1
                webView.evaluateJavaScript(parent.formAutofillStore.fillScript(), in: nil,
                                           in: WebView.agentToolWorld, completionHandler: nil)
            }
            // 页面批注恢复（0.3.7）：按 URL 文本锚定重新包裹高亮。
            // R2-13：首见 URL 的读盘（DiskStore.load 同步 IO）挪后台任务，
            // 读完再跳回主线程注入——不再占 didFinish 关键路径。
            if let url = webView.url?.absoluteString {
                let store = AnnotationStore.shared
                Task { @MainActor in
                    let highlights = await store.highlightsInBackground(for: url)
                        .map { highlight -> [String: Any] in
                            var row: [String: Any] = [
                                "id": highlight.id.uuidString,
                                "text": highlight.text,
                                "colorIndex": highlight.colorIndex,
                            ]
                            if let prefix = highlight.prefix { row["prefix"] = prefix }
                            if let suffix = highlight.suffix { row["suffix"] = suffix }
                            if let note = highlight.note { row["note"] = note }
                            return row
                        }
                    guard !highlights.isEmpty,
                          let data = try? JSONSerialization.data(withJSONObject: highlights),
                          let json = String(data: data, encoding: .utf8) else { return }
                    // evaluateJavaScript(_:in:in:) 只有完成式形式（无 async/throws
                    // 重载——await/try? 都会触发 UnnecessaryEffectMarker 警告）
                    parent.state.jsRoundTrips += 1
                    webView.evaluateJavaScript(
                        "__desireRestoreHighlights(\(json))", in: nil,
                        in: WebView.agentToolWorld, completionHandler: nil)
                }
            }
            // 混合内容扫描已并入上方 Feed 发现的合并探针（批 2 第 5 件）。
            // 历史正文索引（v0.8.0，opt-in）：只在开启时抓一次正文前 3000 字。
            if HistoryContentStore.shared.isEnabled,
               !parent.state.isIncognito,
               let url = webView.url?.absoluteString,
               url.hasPrefix("http") {
                parent.state.jsRoundTrips += 1
                webView.evaluateJavaScript(
                    "(function(){try{var t=document.body?document.body.innerText.slice(0,3000):'';return [document.title||'',t];}catch(e){return ['',''];}})()"
                ) { value, _ in
                    guard let parts = value as? [String], parts.count == 2 else { return }
                    let title = parts[0]
                    let text = parts[1]
                    guard !text.isEmpty else { return }
                    Task { @MainActor in
                        HistoryContentStore.shared.capture(
                            url: url, title: title, text: text, isPrivate: false)
                    }
                }
            }
            // 站点触发的工作流（v0.8.0）：匹配 host 且用户开启提示时，给出
            // 一次性非模态建议；不自动回放、不读 Keychain。
            if !parent.state.isIncognito,
               let url = webView.url?.absoluteString,
               let suggestion = WorkflowStore.shared.suggestion(for: url) {
                let key = suggestion.workflowID.uuidString + "|" + url
                if lastWorkflowSuggestionKey != key {
                    lastWorkflowSuggestionKey = key
                    parent.state.pendingWorkflowSuggestion = suggestion
                }
            }
            parent.state.kickStaleAutoplayIfNeeded()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            Log.agent.error("didFail: \(error.localizedDescription, privacy: .public)")
            disarmLoadTimeout()
            parent.isLoading = false
            // 用户引发的取消（goBack/goForward/新导航打断旧加载 = -999）不是
            // 页面错误——写入 lastError 会让错误页盖住回退后的目标页（用户实测
            // "回退经常触发失败页"）。真正的失败由 didFailProvisionalNavigation
            // 与看门狗上报。raw-code 兜底：部分构建 URLError.code 不归一。
            if (error as NSError).code == NSURLErrorCancelled { return }
            // 下载转换（didBecome download 已置 suppress）收尾时的
            // frame-load-interrupted 同样不是错误——不置 lastError。
            if suppressNextFailError {
                suppressNextFailError = false
                return
            }
            // Store the underlying `Error` so ErrorPageView can map
            // `URLError.code` to category-specific copy (TLS, offline, …)
            // instead of just dumping the raw localized description.
            parent.state.lastError = error
        }

        /// Hands a custom-scheme URL (tg://, spotify://, zoommtg:// …) to
        /// LaunchServices with a Safari-style confirmation naming the handler
        /// app — a page must not be able to launch arbitrary applications
        /// silently. Shows "no app found" when nothing is registered.
        private func confirmAndOpenExternalURL(_ url: URL, from webView: WKWebView) {
            WebExternalLink.confirmAndOpen(url, window: webView.window)
        }

        // 处理新窗口/弹窗（Google 登录 OAuth 需要）
        /// 按站点 JavaScript 开关（v0.8.95 件 6）：WebKit 实现了带
        /// `preferences` 的决策方法后只调它——这里先按目标 host 覆盖
        /// `allowsContentJavaScript`，再把不带 preferences 的整套逻辑原样跑一遍。
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     preferences: WKWebpagePreferences,
                     decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
            if let host = navigationAction.request.url?.host?.lowercased(), !host.isEmpty,
               let site = parent.siteSettingsStore.javaScript(for: host) {
                preferences.allowsContentJavaScript = SiteJavaScriptPolicy.allows(
                    site: site, global: AppState.live?.settings.isJavaScriptEnabled ?? true)
            }
            // GPC 请求头（v0.8.96 件 9）：系统开关同时下发 navigator.globalPrivacyControl
            // 与 `Sec-GPC: 1` 请求头（主框架、子框架与其子资源）。26.x 没有这个接口，
            // 仍靠 gpc-signal.js 注入 JS 属性。
            if #available(macOS 27.0, *),
               navigationAction.targetFrame?.isMainFrame == true,
               AppState.live?.settings.sendGlobalPrivacyControl == true {
                preferences.globalPrivacyControlEnabled = true
            }
            self.webView(webView, decidePolicyFor: navigationAction) { policy in
                decisionHandler(policy, preferences)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            // 弹窗策略（v0.9.21 ①-1）：主框架导航**提交前**按目标 host 同步引擎偏好——
            // 新文档的脚本开跑之前就位。等到 didCommit 才改，页面加载即 window.open
            // 会赶在偏好前面漏网（从已放行的站点跳到别的站点时）。
            if navigationAction.targetFrame?.isMainFrame ?? true {
                parent.state.syncPopupPreference(webView, host: url.host)
            }

            Log.agent.debug("decidePolicy: \(url.absoluteString, privacy: .public) scheme=\(url.scheme ?? "nil", privacy: .public) type=\(navigationAction.navigationType.rawValue) targetFrame=\(navigationAction.targetFrame != nil)")
            // 下载属性（<a download> / blob 另存）：WebKit 把意图标在
            // shouldPerformDownload 上——不接就会"点了下载按钮却把文件当页面
            // 打开"（2026-10-14 E2E 实测）。交给 WKDownload 链（DownloadStore）。
            if navigationAction.shouldPerformDownload {
                decisionHandler(.download)
                return
            }
            // 文件拖入（v0.8.22）：网页没接住的拖放，WebKit 可能试图把文件
            // 导航进当前页——拦下来改开新标签。只认刚拖入的那几个文件，
            // 站点自己的 file:// 导航不受影响。
            if url.isFileURL,
               navigationAction.targetFrame?.isMainFrame == true,
               let browserView = webView as? BrowserWKWebView,
               !browserView.droppedFileURLs.isEmpty,
               browserView.droppedFileURLs.contains(where: {
                   $0.standardizedFileURL == url.standardizedFileURL
               }) {
                browserView.droppedFileURLs = []
                decisionHandler(.cancel)
                parent.onOpenFilesInNewTabs?([url])
                return
            }
            if InternalURLPolicy.isInternal(url.absoluteString) {
                // 内置 desire:// 页面由 SwiftUI 渲染：绝不能交给 WKWebView 加载
                //（无 delegate 时 WebKit 会调 LaunchServices，按默认 handler 拉起
                // /Applications 的正式版并打开对应深链）。
                decisionHandler(.cancel)
                if let destination = InternalPages.parse(url.absoluteString) {
                    parent.onOpenInternalURL?(destination)
                }
                return
            }
            if let scheme = url.scheme?.lowercased(), !Self.internalSchemes.contains(scheme) {
                // Custom application scheme (tg://, spotify://, zoommtg://,
                // vscode:// …) — hand it to the OS so the registered desktop
                // app opens. Anything LaunchServices can't handle surfaces
                // in the confirmation dialog as "no app found".
                decisionHandler(.cancel)
                confirmAndOpenExternalURL(url, from: webView)
                return
            }

            // Safe Browsing（v0.8.92 件 5）：只看主框架 http(s) 导航。关闭时这一步只剩
            // 一次 Bool 判断；命中就取消导航、挂警告页（与 HTTPS-only 的错误页同一条路）。
            if navigationAction.targetFrame?.isMainFrame == true,
               let app = AppState.live, app.safeBrowsingStore.enabled,
               case .warn(let warning) = app.safeBrowsingStore.verdict(for: url) {
                decisionHandler(.cancel)
                app.safeBrowsingStore.noteWarning(warning)
                parent.isLoading = false
                parent.state.lastError = warning
                return
            }

            // If this navigation was initiated by a back/forward gesture or
            // reload (WebKit's UI commands, our goBack()/goForward(), or a
            // user-triggered reload from the toolbar), don't intercept it.
            // The previous version called `webView.load(url)` here, which
            // produced a brand-new history entry on every back, breaking the
            // back button on sites like Bilibili where pages check history
            // depth / referrer for navigation state.
            if navigationAction.navigationType == .backForward ||
               navigationAction.navigationType == .reload {
                decisionHandler(.allow)
                return
            }

            // 自动播策略**预纠**（v0.8.25）：视频站首次导航时，若 webview 是按
            // 默认限制策略创建的，在**提交前**换一次（cancel → 带正确策略重开 →
            // 加载）。此前只在 didFinish 纠正，页面已经播了一秒才被换掉，用户
            // 看到的就是"暂停再播放"。
            if navigationAction.targetFrame?.isMainFrame == true,
               navigationAction.navigationType != .backForward,
               navigationAction.navigationType != .reload,
               let host = url.host?.lowercased(),
               !parent.state.autoPlayReopenDone,
               parent.state.createdAutoPlayPolicy != .allowAll,
               let app = AppState.live,
               app.siteSettingsStore.effectiveAutoPlay(
                   for: host, global: app.settings.autoPlayPolicy) == .allowAll {
                parent.state.autoPlayReopenDone = true
                Log.tabs.info("autoplay policy pre-rebake: \(host, privacy: .public) before commit")
                decisionHandler(.cancel)
                parent.onReopenWithAutoPlay?(url)
                return
            }

            // Frame-less navigation (e.g. target=_blank, window.open from JS).
            // Open in a new tab instead of allowing WebKit to open a new window.
            // 站点弹窗规则 deny 同样管这里（v0.9.21 ①-1 补漏）：这条捷径不经过开窗
            // 决策树，此前 deny 的站点照样开标签。引擎拦无手势弹窗时，合成的链接点击
            // 在页面侧就被拦了，到不了这里——走到这儿的要么有手势，要么引擎没拦。
            if navigationAction.targetFrame == nil {
                let sourceHost = navigationAction.sourceFrame.securityOrigin.host
                let sourceRule = sourceHost.isEmpty ? nil
                    : parent.permissionStore.decision(for: sourceHost, type: .popups)
                if PopupPolicyCore.siteBlocks(sourceRule) {
                    parent.permissionStore.notePopupBlocked()
                    parent.state.notePopupBlockedByRule()
                    Log.privacy.info("popup blocked by site rule (new-tab shortcut): \(sourceHost, privacy: .public)")
                } else if let url = navigationAction.request.url {
                    parent.onOpenLinkInNewTab?(url)
                }
                decisionHandler(.cancel)
                return
            }

            // Cmd+点击链接 — 后台打开新标签
            if navigationAction.modifierFlags.contains(.command) {
                parent.onOpenLinkInNewTab?(url)
                decisionHandler(.cancel)
                return
            }

            // beforeunload 表单保护：主框架导航离开当前文档前，先执行页面
            // 自己注册的 beforeunload 监听器；页面拒绝离开时弹 sheet 询问。
            // 覆盖 .linkActivated/.formSubmitted/.other（含地址栏与 JS 跳转）。
            // back/forward 与 reload 沿用上面"不拦截"的既定策略——地址栏
            // 输入(.other)才是表单数据的主要丢失场景。
            if navigationAction.targetFrame?.isMainFrame == true,
               navigationAction.navigationType == .linkActivated ||
               navigationAction.navigationType == .formSubmitted ||
               navigationAction.navigationType == .other {
                // 零 JS 快路径（批 2 第 3 件）：documentStart 眼线
                // （beforeunload-watch.js，创建期弱代理接收）确认本文档**没有**
                // beforeunload 监听器时，不再付一次合成探针的 JS 往返——直接走
                // 与探针放行分支完全相同的决策（arm + HTTPS 升级 + allow）。
                // 决策计数进 `/diag/startup.navGuard`。
                if parent.state.hasBeforeUnloadListener {
                    BrowserState.unloadProbesRun += 1
                    runBeforeUnloadGuard(webView: webView) { [weak self] allowed in
                    guard allowed, let self else {
                        decisionHandler(allowed ? .allow : .cancel)
                        return
                    }
                    // P1-1：这条 early-return 曾把底部的 armLoadTimeout 闷死
                    // （仅剩 formResubmitted 可达）——挂起的 TCP 永久白页。
                    // 放行时补 arm。
                    self.armLoadTimeout(for: url)
                    // HTTPS 升级（v0.8.80 修正）：此前升级代码在 beforeunload
                    // 守卫**之后**，而主框架的 link/form/address-bar 导航都被守卫
                    // early-return 掉了——升级与"严格 HTTPS-only"从未执行过。
                    if self.performHTTPSUpgradeIfNeeded(url: url, webView: webView) {
                        decisionHandler(.cancel)
                        return
                    }
                    decisionHandler(.allow)
                }
                return
                } else {
                    // 无监听器：镜像探针放行分支的决策序列，减去 JS 往返。
                    BrowserState.unloadProbesSkipped += 1
                    armLoadTimeout(for: url)
                    if performHTTPSUpgradeIfNeeded(url: url, webView: webView) {
                        decisionHandler(.cancel)
                        return
                    }
                    decisionHandler(.allow)
                    return
                }
            }

            // **文件链接当场处理**（衔接正解）：链接本身就是文件时按类型分流，
            // 取消导航、页面平滑留在原地——完全不进入"导航→转下载→失败"的
            // 中间态（此前靠 suppress 静默失败是补丁；白名单猜不全也是错，
            // 无扩展名的文件仍由 navigationResponse 的 mime 兜底转下载）。
            //   · 归档/安装类 → 直接进下载面板（进度/暂停/恢复齐全）；
            //   · PDF → 内建查看器（presentPDFViewer 下载到临时文件）；
            //   · 音视频/图片 → 让 WebKit 播/渲染（allow，不改）。
            if navigationAction.targetFrame?.isMainFrame == true,
               navigationAction.navigationType == .linkActivated
                   || navigationAction.navigationType == .other,
               let kind = Self.classifyFileLink(url) {
                switch kind {
                case .download:
                    parent.downloadStore.startURLSessionDownload(
                        sourceURL: url,
                        filename: url.lastPathComponent,
                        isPrivate: parent.state.isIncognito)
                case .pdfViewer:
                    parent.state.presentPDFViewer(
                        for: url, suggestedName: url.lastPathComponent)
                }
                decisionHandler(.cancel)
                return
            }

            // **iframe breakout 拦截**（视频站防跳转）：子框架里的脚本试图把
            // **主框架**导航到第三方域（window.top.location = …）——正片播放器
            // 被广告/验证中间页顶掉，用户看到的是"换 server 后触发验证、播放失败"。
            // 判据：发起 frame 非主框架 + 目标是主框架 + 目标域与当前页域无父子关系。
            // 放行：用户直接点击链接（linkActivated 会开新页走别的路径）。
            if navigationAction.sourceFrame.isMainFrame == false,
               navigationAction.targetFrame?.isMainFrame == true,
               navigationAction.navigationType != .linkActivated,
               let currentHost = webView.url?.host,
               let targetHost = url.host,
               currentHost != targetHost,
               !currentHost.hasSuffix("." + targetHost),
               !targetHost.hasSuffix("." + currentHost) {
                Log.app.info("iframe breakout blocked: \(targetHost, privacy: .public)")
                decisionHandler(.cancel)
                return
            }

            if navigationAction.targetFrame?.isMainFrame == true {
                armLoadTimeout(for: url)
            }
            decisionHandler(.allow)
        }

        /// Main-frame load watchdog: a server that never responds used to
        /// leave an eternal blank page with zero feedback. 30s → timeout
        /// error page (driven by lastError, same as network failures).
        /// Set by the watchdog before stopLoading() — the resulting
        /// cancelled (-999) provisional failure must NOT overwrite the
        /// meaningful timedOut error we just injected.
        private var suppressNextFailError = false

        private func armLoadTimeout(for url: URL) {
            loadTimeoutTask?.cancel()
            suppressNextFailError = false
            loadTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.parent.isLoading else { return }   // finished meanwhile
                Log.agent.error("load timeout: \(url.absoluteString, privacy: .public)")
                self.suppressNextFailError = true
                self.parent.state.lastError = URLError(
                    .timedOut,
                    userInfo: [NSURLErrorFailingURLErrorKey: url]
                )
                self.parent.state.webView.stopLoading()
                self.parent.isLoading = false
            }
        }

        /// Schemes the webview itself renders or owns. Every OTHER scheme
        /// is treated as an external application scheme and handed to
        /// LaunchServices (see confirmAndOpenExternalURL).
        private static let internalSchemes: Set<String> = [
            "http", "https", "about", "desire", "file", "blob", "data", "javascript", "ws", "wss",
        ]

        // 无法展示的 MIME 类型（.pkg/.dmg/.zip 等直接文件链接）转为下载，
        // 否则 WebKit 会尝试渲染并失败（code 102 "frame load interrupted"）
        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            // Real network capture (0.1.14): main-frame responses land in
            // the DevTools network panel. WebKit exposes no per-subresource
            // request API, so this is v1's honest coverage — the panel used
            // to contain ONLY preview placeholders.
            if let url = navigationResponse.response.url {
                let http = navigationResponse.response as? HTTPURLResponse
                let statusCode = http?.statusCode ?? 0
                let mime = navigationResponse.response.mimeType
                var headers: [String: String]?
                if let allHeaders = http?.allHeaderFields as? [String: Any] {
                    var plain: [String: String] = [:]
                    for (key, value) in allHeaders {
                        plain["\(key)"] = "\(value)"
                    }
                    headers = plain
                }
                let resourceType: NetworkRequest.ResourceType = navigationResponse.isForMainFrame ? .document : .other
                let requestID = parent.devToolsStore.startNetworkRequest(
                    url: url.absoluteString,
                    method: "GET",
                    resourceType: resourceType,
                    tabID: parent.tabID
                )
                parent.devToolsStore.completeNetworkRequest(
                    id: requestID,
                    statusCode: statusCode,
                    statusText: nil,
                    mimeType: mime,
                    responseHeaders: headers,
                    responseBody: nil
                )
            }
            // 内建 PDF 查看器（对齐 Safari）：WKWebView 不渲染 application/pdf
            // （实测主框架导航落白页）——拦下、下载临时文件、PDFKit 展示。
            if navigationResponse.isForMainFrame,
               navigationResponse.response.mimeType == "application/pdf",
               let url = navigationResponse.response.url {
                parent.state.presentPDFViewer(for: url, suggestedName:
                    navigationResponse.response.suggestedFilename ?? url.lastPathComponent)
                decisionHandler(.cancel)
                return
            }
            // Content-Disposition: attachment（服务端让浏览器"存而别开"）——
            // 可展示的 MIME 也得下载；高危类型仍由下面的 !canShowMIMEType 分支
            // 走确认条（attachment + 可展示类型不会是安装器/镜像）。
            if navigationResponse.isForMainFrame,
               let attachmentHTTP = navigationResponse.response as? HTTPURLResponse,
               let disposition = attachmentHTTP.value(forHTTPHeaderField: "Content-Disposition"),
               disposition.lowercased().hasPrefix("attachment") {
                decisionHandler(.download)
                return
            }
            if !navigationResponse.canShowMIMEType {
                // 高危类型落地确认（0.2.15 加固）：安装器/可执行脚本/磁盘
                // 镜像先取消本次导航，挂起非阻塞确认条（模态 NSAlert 会
                // 冻结自动化桥——密码保存条的同款教训）。确认后白名单
                // 放行一次。
                let responseURL = navigationResponse.response.url
                if AppPrefs.defaults.object(forKey: "warnDangerousDownloads") as? Bool ?? true,
                   DownloadStore.isDangerousType(navigationResponse.response),
                   let responseURL,
                   !parent.state.dangerousDownloadAllowedURLs.contains(responseURL.absoluteString) {
                    let name = navigationResponse.response.suggestedFilename
                        ?? responseURL.lastPathComponent
                    parent.state.pendingDangerousDownload = PendingDangerousDownload(
                        url: responseURL, filename: name
                    ) { [weak state = parent.state, weak webView] allow in
                        // 无论放行与否都摘条（respond 只置 resolved，不清
                        // published 字段——密码保存条同款收尾）。
                        state?.pendingDangerousDownload = nil
                        if allow, let webView {
                            state?.dangerousDownloadAllowedURLs.insert(responseURL.absoluteString)
                            webView.load(URLRequest(url: responseURL))
                        }
                    }
                    decisionHandler(.cancel)
                    return
                }
                if let responseURL {
                    parent.state.dangerousDownloadAllowedURLs.remove(responseURL.absoluteString)
                }
                decisionHandler(.download)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            Log.agent.error("didFailProvisional: \(error.localizedDescription, privacy: .public)")
            disarmLoadTimeout()
            // The watchdog's own stopLoading cancels the navigation (-999);
            // keep the meaningful timedOut error it already injected.
            if suppressNextFailError,
               (error as? URLError)?.code == .cancelled
                   || (error as NSError).domain == "WebKitErrorDomain" {
                // -999（取消）或 WKError 域（frame load interrupted——下载转换
                // 的收尾形态）都不是页面错误。
                suppressNextFailError = false
                parent.isLoading = false
                return
            }
            // goBack/goForward/新导航打断引发的取消（-999）同样不是页面错误——
            // 部分构建下 URLError.code 不归一为 .cancelled，按原始 code 兜底。
            // **WebKitErrorFrameLoadInterruptedByPolicyChange (102) 同理**：
            // PDF 拦截的 decisionHandler(.cancel) 就是这个形态（0.7.1 走查
            // 实测：错误页"帧框加载已中断"盖住内建 PDF 查看器）。
            if (error as NSError).code == NSURLErrorCancelled
                || ((error as NSError).domain == WKErrorDomain
                    && (error as NSError).code == 102) {
                parent.isLoading = false
                return
            }
            suppressNextFailError = false
            parent.isLoading = false
            parent.state.lastError = error
            // Only fall back from HTTPS → HTTP when the *upgrade itself*
            // failed with a real network error. The previous version
            // triggered fallback on any non-cancelled error, which caused
            // problems when the user pressed back: the in-flight upgrade
            // navigation gets cancelled by the back action, the cancelled
            // (URLSession `-999`) error is non-cancelled under some macOS
            // builds, and we'd then issue a brand-new HTTP request on top
            // of the back navigation, corrupting history. Restrict the
            // fallback to a small set of well-known error codes that only
            // fire when the server itself couldn't be reached over HTTPS.
            guard let urlError = error as? URLError,
                  let failingURL = urlError.userInfo[NSURLErrorFailingURLErrorKey] as? URL,
                  let httpURL = pendingUpgrades.removeValue(forKey: failingURL.absoluteString) else { return }
            switch urlError.code {
            case .serverCertificateUntrusted,
                 .secureConnectionFailed,
                 .cannotConnectToHost,
                 .cannotFindHost,
                 .timedOut,
                 .networkConnectionLost,
                 .notConnectedToInternet,
                 .dnsLookupFailed:
                if parent.httpsOnlyMode {
                    // 严格模式（v0.8.80）：不回退——错误已经落在 lastError 上（错误页
                    // 在展示），把 HTTP 原地址交给错误页的"继续访问"按钮，由用户决定。
                    // 离线 / 解析失败时 HTTP 同样到不了，不给这个按钮。
                    switch urlError.code {
                    case .notConnectedToInternet, .networkConnectionLost, .dnsLookupFailed:
                        break
                    default:
                        parent.state.insecureFallbackURL = httpURL
                    }
                } else {
                    fallbackInProgress.insert(httpURL.absoluteString)
                    webView.load(URLRequest(url: httpURL))
                }
            case .cancelled:
                break
            default:
                break
            }
        }

        // MARK: - WKUIDelegate - 新窗口

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url,
               InternalURLPolicy.isInternal(url.absoluteString) {
                if let destination = InternalPages.parse(url.absoluteString) {
                    parent.onOpenInternalURL?(destination)
                }
                return nil
            }
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(), !Self.internalSchemes.contains(scheme) {
                // window.open("tg://…") and friends: launch the app instead
                // of leaving a blank new tab behind.
                confirmAndOpenExternalURL(url, from: webView)
                return nil
            }
            // 站点弹窗权限（v0.8.80）：规则挂在**发起方**站点上（sourceFrame 的 host；
            // 没有来源帧时退回目标地址的 host）。deny = 拦截，返回 nil 即不开窗。
            // sourceFrame 在本 SDK 里非可选，securityOrigin.host 恒有值。
            let popupSourceHost = navigationAction.sourceFrame.securityOrigin.host
            let popupRule = popupSourceHost.isEmpty ? nil
                : parent.permissionStore.decision(for: popupSourceHost, type: .popups)
            if PopupPolicyCore.siteBlocks(popupRule) {
                parent.permissionStore.notePopupBlocked()
                parent.state.notePopupBlockedByRule()
                Log.privacy.info("popup blocked by site rule: \(popupSourceHost, privacy: .public)")
                return nil
            }
            // 只有显式窗口特性（width/height/x/y）才给**真弹窗**——OAuth/SSO
            // 弹窗靠 window.opener.postMessage 交回授权码（crates.io 的
            // window.open 带 width/height 实测）。普通 target=_blank 与无尺寸
            // window.open（Google 结果/广告等）按 Safari/Chrome 默认开新标签：
            // 此前把所有 navigationType == .other 的脚本文档开窗都变成独立弹窗
            // 窗口，阅读/搜索链路会被莫名其妙的小窗口打断（v0.9.40 用户反馈）。
            let hasExplicitFeatures = PopupPolicyCore.hasExplicitWindowFeatures(
                width: windowFeatures.width != nil,
                height: windowFeatures.height != nil,
                x: windowFeatures.x != nil,
                y: windowFeatures.y != nil)
            if hasExplicitFeatures {
                return PopupWindowController.present(configuration: configuration,
                                                     features: windowFeatures)
            }
            if let url = navigationAction.request.url {
                // 脚本开的无尺寸窗由宿主转标签、返回 nil 会让页面拿到 null；
                // 探针会把这次 null 当成拦截，短暂吃掉对应上报（不虚增拦截数）。
                if navigationAction.navigationType == .other {
                    parent.state.expectPopupProbeSuppression()
                }
                // 在后台线程中创建新标签页，然后立即导航
                Task { @MainActor in
                    parent.onOpenLinkInNewTab?(url)
                }
            }
            // 返回 nil 表示我们不需要额外的 WebView，新标签页会由 TabManager 创建
            return nil
        }

        // MARK: - WKUIDelegate - beforeunload 表单保护

        /// Synthetic beforeunload dispatch. This WebKit build never fires
        /// the unload event for gesture-less unloads (verified empirically:
        /// the native `runJavaScriptBeforeUnloadConfirmPanelWithMessage`
        /// hook is never consulted, and a `sendBeacon` inside a registered
        /// handler never fires — neither for `load()` nor in-page JS
        /// navigations), so the navigation DECISION point dispatches the
        /// page's own listeners manually. `allowed` is false only when the
        /// page objects AND the user (or the automation bridge) chose to
        /// stay.
        /// 主框架 http 导航的 HTTPS 升级尝试；true = 已发起升级，调用方必须
        /// 直接 return（不再走 .allow）。只在 beforeunload 守卫放行之后调用。
        private func performHTTPSUpgradeIfNeeded(url: URL, webView: WKWebView) -> Bool {
            guard parent.httpsUpgradeEnabled,
                  url.scheme == "http",
                  !["127.0.0.1", "localhost", "::1"].contains(url.host ?? ""),
                  !fallbackInProgress.contains(url.absoluteString),
                  // 严格模式下用户点"继续访问 HTTP"：这一次 http 导航不再升级。
                  parent.state.insecureFallbackURL?.absoluteString != url.absoluteString,
                  var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
            comps.scheme = "https"
            guard let https = comps.url else { return false }
            pendingUpgrades[https.absoluteString] = url
            webView.load(URLRequest(url: https))
            return true
        }

        private func runBeforeUnloadGuard(webView: WKWebView, completion: @escaping (Bool) -> Void) {
            webView.evaluateJavaScript(Self.beforeUnloadProbeJS) { [weak self] result, _ in
                let payload = (result as? String).flatMap {
                    try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
                }
                guard payload?["blocked"] as? Bool == true else {
                    // Page doesn't object (or no handlers) — allow.
                    completion(true)
                    return
                }
                let message = payload?["message"] as? String ?? ""
                Task { @MainActor [weak self] in
                    self?.confirmLeave(webView: webView, pageMessage: message, completion: completion)
                }
            }
        }

        /// 剪贴板读取拦截（v0.8.80）：站点规则 deny 时在**页面世界**把
        /// `navigator.clipboard.readText/read` 换成拒绝。只动实例上的属性
        /// （可配置），不碰原型；页面刷新后由 didFinish 重新注入。
        static let clipboardReadGuardJS = """
        (function(){
          if (!navigator.clipboard) return;
          function blocked(){
            return Promise.reject(new DOMException('Clipboard read is blocked for this site', 'NotAllowedError'));
          }
          try {
            Object.defineProperty(navigator.clipboard, 'readText', {value: blocked, configurable: true});
            Object.defineProperty(navigator.clipboard, 'read', {value: blocked, configurable: true});
          } catch (e) {}
        })();
        """

        /// Probe JS: runs the page's beforeunload listeners synchronously
        /// (property handler + addEventListener via dispatchEvent) and
        /// reports whether the page objects, plus any legacy return-string
        /// message. The property handler is invoked by hand — it would
        /// otherwise run twice (once here, once inside dispatchEvent).
        static let beforeUnloadProbeJS = """
        (function(){
          var e = new Event('beforeunload', {cancelable: true});
          var blocked = false;
          var message = '';
          var prop = window.onbeforeunload;
          if (typeof prop === 'function') {
            window.onbeforeunload = null;
            try {
              var legacy = prop(e);
              if (!(legacy === null || legacy === undefined || legacy === '')) {
                blocked = true;
                message = String(legacy);
              }
            } catch (err) {}
          }
          try { window.dispatchEvent(e); } catch (err) { blocked = true; }
          window.onbeforeunload = prop;
          return JSON.stringify({blocked: !!(blocked || e.defaultPrevented), message: message});
        })()
        """

        @MainActor
        private func confirmLeave(webView: WKWebView, pageMessage: String, completion: @escaping (Bool) -> Void) {
            // A prompt is already up (rapid double navigation): the first
            // decision stays authoritative; later navigations just proceed.
            guard parent.state.pendingBeforeUnload == nil else {
                completion(true)
                return
            }
            // The ContentView notice bar renders the prompt (non-blocking).
            let pending = PendingBeforeUnload(message: pageMessage) { [weak state = parent.state] decision in
                state?.pendingBeforeUnload = nil
                completion(decision)
            }
            parent.state.pendingBeforeUnload = pending
            BridgeEventBus.shared.publish("beforeunloadPending", [
                "url": webView.url?.absoluteString ?? "",
                "message": pageMessage,
            ])
        }

        // MARK: - WKUIDelegate - element fullscreen

        /// Auto-approve the element-fullscreen prompt. Not in the public
        /// SDK headers (WebKit finds this selector at runtime); without it
        /// WebKit shows its own confirm dialog / second window. Pair with
        /// the fullscreenState KVO that drives the window fullscreen.
        @objc func webView(_ webView: WKWebView, runJavaScriptFullScreenPromptForUserWithMessage message: String, completionHandler: @escaping (Bool) -> Void) {
            completionHandler(true)
        }

        // MARK: - WKUIDelegate - 权限请求

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            WebPermissionPrompts.mediaCapture(origin: origin, type: type,
                                              window: webView.window,
                                              store: parent.permissionStore,
                                              decisionHandler: decisionHandler)
        }

        func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            WebPermissionPrompts.geolocation(origin: origin, window: webView.window,
                                             store: parent.permissionStore,
                                             decisionHandler: decisionHandler)
        }

        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            WebFilePicker.present(parameters: parameters, window: webView.window,
                                  completionHandler: completionHandler)
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
            let alert = NSAlert()
            alert.messageText = webView.url?.host ?? ""
            alert.informativeText = message
            alert.addButton(withTitle: String(localized: "OK"))
            // PERF-6：sheet 异步等待；无窗口（后台页）直接当已确认返回。
            guard let window = webView.window else { return }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                alert.beginSheetModal(for: window) { _ in continuation.resume() }
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
            let alert = NSAlert()
            alert.messageText = webView.url?.host ?? ""
            alert.informativeText = message
            alert.addButton(withTitle: String(localized: "OK"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard let window = webView.window else { return false }
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                alert.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response == .alertFirstButtonReturn)
                }
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
            let alert = NSAlert()
            alert.messageText = webView.url?.host ?? ""
            alert.informativeText = prompt
            alert.addButton(withTitle: String(localized: "OK"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            textField.stringValue = defaultText ?? ""
            alert.accessoryView = textField
            guard let window = webView.window else { return nil }
            let confirmed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                alert.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response == .alertFirstButtonReturn)
                }
            }
            guard confirmed else { return nil }
            return textField.stringValue
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            adoptWebDownload(download)
        }

        /// 属性型下载（<a download> / shouldPerformDownload）走 action 侧回调；
        /// response 侧（附件头/不可展示类型）走上面那个——**两处都得接**：
        /// WebKit 找不到 delegate 就没人给 destination，下载 3ms 内失败删档
        ///（2026-10-14 E2E 实测，见 decidePolicyFor navigationAction 的 .download）。
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            adoptWebDownload(download)
        }

        private func adoptWebDownload(_ download: WKDownload) {
            // 主框架导航转下载时 WebKit 会以 frame-load-interrupted 收尾这次
            // 导航——那是下载的正常形态，不是页面错误。置 suppress 让随后的
            // didFail(Provisional) 静默（此前错误页盖住当前页，用户实测
            // GitHub release 下载"页面变成无法加载"而文件实际已下完）。
            suppressNextFailError = true
            let filename = download.originalRequest?.url?.lastPathComponent ?? String(localized: "Download")
            let sourceURL = download.originalRequest?.url
            let id = UUID()
            var item = DownloadItem(
                id: id,
                filename: filename,
                fileURL: nil,
                totalBytes: 0,
                downloadedBytes: 0,
                state: .inProgress,
                error: nil,
                cancel: { [weak download, weak store = parent.downloadStore] in
                    download?.cancel { resumeData in
                        Task { @MainActor [weak store] in
                            store?.storeResumeData(resumeData, for: id)
                        }
                    }
                },
                sourceURL: sourceURL
            )
            // Incognito tab → the row must never reach the shared download
            // history on disk.
            item.isPrivate = parent.state.isIncognito
            // REAL pause for webview downloads: WKDownload cannot be
            // suspended, so pausing cancels it while producing resume data;
            // resuming restarts from the partial file (see resumeDownload).
            item.pauseAction = { [weak download, weak store = parent.downloadStore] in
                download?.cancel { resumeData in
                    Task { @MainActor [weak store] in
                        store?.storeResumeData(resumeData, for: id)
                    }
                }
            }
            item.resumeAction = { [weak self] data in
                Task { await self?.resumeDownload(data, itemID: id) }
            }
            item.engine = .webKit
            parent.downloadStore.add(item: item)
            // 并发上限（v0.7.19）：超限就**按既有暂停机制**把这条停成
            // resumeData 排队（挂住 decideDestination 赌 WebKit 等待窗口的
            // 版本实测会把 parked 下载判失败，弃用）；名额空出由
            // .downloadSlotFreed 回泵，走同一条 checkpoint 竞态安全路径。
            if !parent.downloadStore.beginTransferIfAllowed(excluding: id) {
                parent.downloadStore.pauseForQueue(id: id)
                installSlotObserverIfNeeded()
            }
            // 下载不再由标签页 Coordinator 持有（v0.9.18 卡死修复）：代理、
            // 进度观察与完成回调都在进程级 WebKitDownloadRelay，切标签不丢。
            WebKitDownloadRelay.shared.adopt(
                download, itemID: id, store: parent.downloadStore)
        }

        /// 名额空出的回泵（v0.7.19 并发上限）：放行排队项（走既有 resume 路径，
        /// checkpoint 未到位由 pendingResumeIDs 接力）。
        private func pumpQueuedDownloads() {
            for item in parent.downloadStore.downloads where item.isQueued {
                guard parent.downloadStore.beginTransferIfAllowed(excluding: item.id) else { break }
                parent.downloadStore.resumeFromQueue(id: item.id)
            }
        }

        /// 导入/删除/编辑适配器后，当前页要重新解析一次（不用刷新）。
        private func installDPPAdapterObserverIfNeeded() {
            guard dppAdaptersObserver == nil else { return }
            dppAdaptersObserver = NotificationCenter.default.addObserver(
                forName: .dppAdaptersChanged, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let webView = self.parent.state.webView
                    guard webView.url != nil else { return }
                    await self.parsePageProtocol(webView: webView)
                }
            }
        }

        /// 弹窗策略的输入变了（设置开关 / 站点弹窗规则）：开着的页面重新同步引擎偏好，
        /// 不用刷新（spike (b)：视图创建之后改仍然生效）。
        private func installPopupPolicyObserverIfNeeded() {
            guard popupPolicyObserver == nil else { return }
            popupPolicyObserver = NotificationCenter.default.addObserver(
                forName: .popupPolicyChanged, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let webView = self.parent.state.existingWebView else { return }
                    self.parent.state.syncPopupPreference(webView, host: webView.url?.host)
                }
            }
        }

        private func installSlotObserverIfNeeded() {
            guard slotObserver == nil else { return }
            slotObserver = NotificationCenter.default.addObserver(
                forName: .downloadSlotFreed, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pumpQueuedDownloads()
                }
            }
        }

        /// Restores a paused/failed webview download from its resume data,
        /// keeping the SAME item id and (when known) the SAME partial
        /// destination file so progress and completion land on the original row.
        func resumeDownload(_ resumeData: Data?, itemID: UUID) async {
            guard let resumeData, !resumeData.isEmpty else { return }
            let download = await parent.state.webView.resumeDownload(fromResumeData: resumeData)
            let destination = parent.downloadStore.downloads.first(where: { $0.id == itemID })?.fileURL
            WebKitDownloadRelay.shared.attachResumed(
                download, itemID: itemID, store: parent.downloadStore,
                partialDestination: destination)
        }
    }
}

/// `beforeUnloadWatch` 消息的接收端（v0.8.84 批 2 第 3 件）。
/// 弱持有 `BrowserState`：配置的 userContentController 强持有本代理，
/// 强持有会构成 controller→handler→state→webview→config 的释放环
/// （BrowserState 是标签生命周期对象，环 = 关掉的标签永不释放）。
private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    // 隐式 @MainActor（默认隔离）满足 WKScriptMessageHandler——与 Coordinator
    // 的主 handler 同款；WebKit 回调落在主线程，无需 Task 跳帧。
    weak var state: BrowserState?

    init(state: BrowserState) {
        self.state = state
        super.init()
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        switch message.name {
        case "beforeUnloadWatch": state?.hasBeforeUnloadListener = true
        case "popupProbe": state?.notePopupProbeReported()
        case "pageEditBatch":
            guard let dict = message.body as? [String: Any],
                  let payload = dict["payload"] as? String,
                  let webView = message.webView,
                  let tabID = PageEditLedgerStore.tabID(for: webView) else { break }
            let world = PageEditLedgerCore.World(
                rawValue: (dict["world"] as? String) ?? "page") ?? .page
            PageEditLedgerStore.shared.note(
                payload: payload, tabID: tabID, world: world,
                url: webView.url?.absoluteString)
        default: break
        }
    }
}
