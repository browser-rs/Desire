import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Orchestrates browsing actions that cross Store boundaries (persistence,
/// JS execution, find, zoom, bookmark toggle, screenshot) — logic that
/// previously lived inline in `ContentView`'s action methods, violating
/// AGENTS.md's "禁止在 View 文件里定义业务逻辑".
///
/// ContentView holds one instance as `@StateObject` and delegates every
/// action through it. The coordinator doesn't own UI-local state (which
/// sheet is open, which field is focused) — that stays on ContentView; it
/// only owns business state that crosses Stores.
@MainActor
class BrowsingActions: ObservableObject {
    let tabManager: TabManager
    let settings: Settings
    let bookmarkStore: BookmarkStore
    let historyStore: HistoryStore
    let siteSettingsStore: SiteSettingsStore
    let searchHistoryStore: SearchHistoryStore
    let elementBlockStore: ElementBlockStore
    let devToolsStore: DevToolsStore
    /// Needed by session restore and fresh-tab creation (both thread the
    /// blockers into every new tab's webview configuration).
    let contentBlocker: ContentBlockerStore
    let videoAdBlocker: VideoAdBlocker
    let downloadStore: DownloadStore

    // MARK: - Published results (observed by ContentView)

    /// Find-in-page state published here so ContentView doesn't need separate
    /// @State for it.
    @Published var findHasMatch = false
    @Published var findMatchCount = 0
    @Published var findCurrentIndex = 0

    /// Toast messages surfaced for ContentView's overlay rendering.
    @Published var screenshotToast: String?
    @Published var undoRule: BlockedElementRule?
    @Published var undoCssSelector = ""
    @Published var undoXpath: String?

    init(
        tabManager: TabManager,
        settings: Settings,
        bookmarkStore: BookmarkStore,
        historyStore: HistoryStore,
        siteSettingsStore: SiteSettingsStore,
        searchHistoryStore: SearchHistoryStore,
        elementBlockStore: ElementBlockStore,
        devToolsStore: DevToolsStore,
        contentBlocker: ContentBlockerStore,
        videoAdBlocker: VideoAdBlocker,
        downloadStore: DownloadStore
    ) {
        self.tabManager = tabManager
        self.settings = settings
        self.bookmarkStore = bookmarkStore
        self.historyStore = historyStore
        self.siteSettingsStore = siteSettingsStore
        self.searchHistoryStore = searchHistoryStore
        self.elementBlockStore = elementBlockStore
        self.devToolsStore = devToolsStore
        self.contentBlocker = contentBlocker
        self.videoAdBlocker = videoAdBlocker
        self.downloadStore = downloadStore
    }

    // MARK: - Launch tabs

    /// Opens a single fresh tab with the current settings.
    func openFreshTab() {
        tabManager.addTab(
            javaScriptEnabled: settings.isJavaScriptEnabled,
            contentBlocker: contentBlocker,
            videoAdBlocker: videoAdBlocker,
            autoPlayPolicy: settings.autoPlayPolicy,
            newTabPosition: settings.newTabPosition
        )
    }
}

// MARK: - Navigation & bookmarks

extension BrowsingActions {
    /// Navigates a tab based on raw address-bar text. Resolution goes through
    /// `URLResolution` — the SAME layer the suggestion preview uses, so the
    /// dropdown's promise is exactly what happens here. A failed URL parse
    /// falls back to search instead of silently doing nothing; searches are
    /// recorded to history (unless incognito) only when they actually run.
    func navigateToURL(_ input: String, for tab: Tab) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // 内置页面（v0.8.27）：desire://tools[/<tool>] 在标签内渲染工具集合。
        if let destination = InternalPages.parse(text) {
            InternalPages.open(destination, in: tabManager.selectedTab ?? tab)
            return
        }
        // 本地路径直通（v0.8.12）：输入是磁盘上存在的文件路径 → 直接进
        // openLocalFileInTab（查看器路由），不再被 URL 启发式当搜索词。
        // 拖入与 Remote 打开不走这里（它们拿到的已是 URL）。
        if text.hasPrefix("/") || text.hasPrefix("~/") {
            let expanded = (text as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir),
               !isDir.boolValue, let fileURL = URL(string: "file://" + expanded) {
                openLocalFileInTab(fileURL, for: tab)
                return
            }
        }
        guard let destination = URLResolution.resolve(text, settings: settings) else { return }

        // Always target the ACTIVE window's selected tab — never a stale
        // captured reference (fixes multi-tab navigation to the wrong tab).
        let target = tabManager.selectedTab ?? tab

        let urlString: String
        switch destination {
        case .url(let resolved):
            urlString = resolved
        case .search(let query, let engine):
            guard let searchURL = URLResolution.searchURL(query: query, target: engine) else { return }
            if !target.isIncognito {
                searchHistoryStore.add(query: query, engine: engine.displayName)
            }
            urlString = searchURL.absoluteString
        }
        guard let url = URL(string: urlString) else { return }
        // 本地媒体/PDF 走专用查看器（AVPlayer/PDFKit）——WKWebView 对
        // file:// 媒体不渲染，直接 load 会落"插件处理的加载"错误页
        //（用户实测：地址栏输入 mp4 路径回车）。
        if url.isFileURL, SelectedTabContent.isOpenableFile(url) {
            openLocalFileInTab(url, for: target)
            return
        }
        target.isOnNewTabPage = false
        target.isOnToolsPage = false
        target.browser.internalPage = nil
        target.urlString = urlString
        target.browser.webView.load(URLRequest(url: url))
    }

    /// 悬浮球「快捷搜索」：与地址栏共用 URLResolution；当前标签或新标签打开。
    func submitQuickSearch(_ input: String, newTab: Bool) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard newTab else {
            if let tab = tabManager.selectedTab {
                navigateToURL(text, for: tab)
            }
            return
        }
        openQuickSearchInNewTab(text)
    }

    private func openQuickSearchInNewTab(_ text: String) {
        if let destination = InternalPages.parse(text) {
            openFreshTab()
            if let tab = tabManager.selectedTab {
                InternalPages.open(destination, in: tab)
            }
            return
        }
        if text.hasPrefix("/") || text.hasPrefix("~/") {
            let expanded = (text as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir),
               !isDir.boolValue, let fileURL = URL(string: "file://" + expanded) {
                openLocalFileInNewTab(fileURL)
                return
            }
        }
        guard let destination = URLResolution.resolve(text, settings: settings) else { return }
        let urlString: String
        switch destination {
        case .url(let resolved):
            urlString = resolved
        case .search(let query, let engine):
            guard let searchURL = URLResolution.searchURL(query: query, target: engine) else { return }
            if !(tabManager.selectedTab?.isIncognito ?? false) {
                searchHistoryStore.add(query: query, engine: engine.displayName)
            }
            urlString = searchURL.absoluteString
        }
        guard let url = URL(string: urlString) else { return }
        if url.isFileURL, SelectedTabContent.isOpenableFile(url) {
            openLocalFileInNewTab(url)
            return
        }
        openFreshTab()
        guard let tab = tabManager.selectedTab else { return }
        tab.isOnNewTabPage = false
        tab.isOnToolsPage = false
        tab.browser.internalPage = nil
        tab.urlString = urlString
        tab.browser.webView.load(URLRequest(url: url))
    }

    /// 本地文件在标签页内打开（地址栏/拖入共用）：pdf → PDF 查看器、
    /// 音视频 → AVPlayer 查看器、其余可渲染类型 → file:// 导航。
    /// 表格类型（v0.8.12 旗舰 A）：拖入/本地打开进表格查看器。
    static let tableExtensions: Set<String> = ["csv", "tsv", "xlsx"]
    /// 图片类型（v0.8.12 旗舰 D）：拖入/本地打开进图片编辑器。
    /// `psd` 走 ImageIO 的合成图（v0.8.87 spike 实测像素正确）；图层不进编辑器。
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff",
                                               "gif", "psd", "ora"]
    /// JSON 家族（v0.8.26）：JSON 查看器（格式化/树形着色/导出）。
    static let jsonExtensions: Set<String> = ["json", "jsonl", "ndjson", "jsonlines", "geojson"]
    /// 演示文稿（v0.8.26）：pptx 解析大纲；ppt 给"另存为 pptx"提示。
    static let presentationExtensions: Set<String> = ["pptx", "ppt"]

    /// 拖入文件的**新标签**打开（v0.8.22）：先建空标签（继承容器/隐私），
    /// 再走 `openLocalFileInTab` 的查看器路由——`addTab(url:)` 只把 URL 交给
    /// webview，PDF/表格/图片/压缩包/文档的查看器状态都不会设置。
    func openLocalFileInNewTab(_ url: URL, incognito: Bool = false,
                               containerID: UUID? = nil, makeActive: Bool = true) {
        let existing = Set(tabManager.tabs.map(\.id))
        tabManager.addTab(incognito: incognito,
                          javaScriptEnabled: settings.isJavaScriptEnabled,
                          contentBlocker: contentBlocker,
                          videoAdBlocker: videoAdBlocker,
                          autoPlayPolicy: settings.autoPlayPolicy,
                          newTabPosition: settings.newTabPosition,
                          containerID: containerID,
                          makeActive: makeActive)
        guard let created = tabManager.tabs.first(where: { !existing.contains($0.id) }) else { return }
        openLocalFileInTab(url, for: created)
    }

    func openLocalFileInTab(_ url: URL, for tab: Tab) {
        RecentLocalFiles.record(url: url)
        if Self.routeLocalFile(url, to: tab) { return }
        tab.isOnNewTabPage = false
        tab.urlString = url.absoluteString
        tab.browser.webView.load(URLRequest(url: url))
    }

    /// 进查看器前先把标签上的查看器/内页状态清干净（路由与"等结果的大图打开"共用）。
    static func clearViewers(for tab: Tab) {
        tab.browser.closeAllViewers()
        tab.isOnToolsPage = false
        tab.toolsPageSelection = nil
        tab.browser.internalPage = nil
    }

    /// 查看器路由（v0.8.26 抽出）：只负责把文件类型映射到标签的查看器状态位。
    /// 返回 false = 不是查看器类型（调用方按普通文件加载）。拖入/地址栏/
    /// "用 Desire 打开"（系统 open URLs）与桥 `/open-file` 共用同一份映射。
    static func routeLocalFile(_ url: URL, to tab: Tab) -> Bool {
        clearViewers(for: tab)
        let ext = url.pathExtension.lowercased()
        // Markdown 工作台（v0.9.3 件 7-3）：.md 不再进只读阅读器。
        if ["md", "markdown"].contains(ext) {
            tab.browser.markdownViewerFileName = url.lastPathComponent
            tab.browser.markdownViewerURL = url
            return true
        }
        if ["epub", "txt", "cbz", "mobi", "azw3", "fb2"].contains(ext) {
            tab.browser.ebookViewerFileName = url.lastPathComponent
            tab.browser.ebookViewerFileURL = url
            return true
        }
        if ext == "pdf" {
            tab.browser.pdfViewerFileName = url.lastPathComponent
            tab.browser.pdfViewerReturnURL = tab.browser.webView.url
            tab.browser.pdfViewerURL = url
            return true
        }
        if tableExtensions.contains(ext) {
            tab.browser.spreadsheetViewerFileName = url.lastPathComponent
            tab.browser.spreadsheetViewerURL = url
            return true
        }
        if imageExtensions.contains(ext) {
            tab.browser.openImageEditor(url: url, fileName: url.lastPathComponent)
            return true
        }
        if ext == "zip" {
            tab.browser.archiveViewerFileName = url.lastPathComponent
            tab.browser.archiveViewerURL = url
            return true
        }
        if jsonExtensions.contains(ext) {
            tab.browser.jsonViewerFileName = url.lastPathComponent
            tab.browser.jsonViewerURL = url
            return true
        }
        if presentationExtensions.contains(ext) {
            tab.browser.presentationViewerFileName = url.lastPathComponent
            tab.browser.presentationViewerURL = url
            return true
        }
        if ["docx", "doc", "rtf", "rtfd", "odt"].contains(ext) {
            tab.browser.documentViewerFileName = url.lastPathComponent
            tab.browser.documentViewerURL = url
            return true
        }
        if SelectedTabContent.mediaExtensions.contains(ext) {
            tab.browser.mediaViewerFileName = url.lastPathComponent
            tab.browser.mediaViewerURL = url
            return true
        }
        return false
    }

    func loadHome(for tab: Tab) {
        guard let url = URL(string: settings.homePage) else { return }
        tab.isOnNewTabPage = false
        tab.urlString = settings.homePage
        tab.browser.webView.load(URLRequest(url: url))
    }

    /// Adds or removes the current page's bookmark. Returns whether the
    /// bookmark was added (`true`) or removed (`false`); nil when there was
    /// nothing to toggle (new-tab page, no URL).
    @discardableResult
    func toggleBookmark() -> Bool? {
        guard let tab = tabManager.selectedTab,
              let url = tab.browser.webView.url,
              !tab.isOnNewTabPage else { return nil }
        let urlString = url.absoluteString
        if let existing = bookmarkStore.find(url: urlString) {
            bookmarkStore.remove(existing)
            return false
        } else {
            bookmarkStore.add(title: tab.browser.pageTitle, url: urlString)
            return true
        }
    }
}

// MARK: - Zoom

extension BrowsingActions {
    func zoom(by delta: Double) {
        guard let tab = tabManager.selectedTab else { return }
        tab.applyPageZoom(tab.browser.pageZoom + delta, rememberIn: siteSettingsStore)
    }

    func zoom(to value: Double) {
        guard let tab = tabManager.selectedTab else { return }
        tab.applyPageZoom(value, rememberIn: siteSettingsStore)
    }
}

// MARK: - Print & screenshot

extension BrowsingActions {
    func printPage() {
        guard let tab = tabManager.selectedTab, !tab.isOnNewTabPage else { return }
        let printInfo = NSPrintInfo.shared
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        printInfo.topMargin = 20
        printInfo.bottomMargin = 20
        printInfo.leftMargin = 20
        printInfo.rightMargin = 20
        let target = ReaderTargetCore.printTarget(
            isReadingMode: tab.browser.isReadingMode,
            isLoading: tab.browser.isReaderLoading,
            readerReady: tab.browser.readerController.isReady,
            hasPage: true)
        switch target {
        case .reader:
            tab.browser.readerController.printOperation(with: printInfo)?.run()
        case .page:
            let operation = tab.browser.webView.printOperation(with: printInfo)
            operation.run()
        case .none:
            return
        }
    }

    func startScreenshot(saveFolder: URL) {
        ScreenshotSession.start(saveFolder: saveFolder) { [weak self] result in
            Task { @MainActor [weak self] in
                self?.handleScreenshotResult(result)
            }
        }
    }

    /// 截取窗口（v0.8.91 件 3）：拾取器悬停高亮 → 单窗口截图 → 进同一个标注 overlay。
    func startWindowScreenshot(saveFolder: URL) {
        ScreenshotSession.startWindow(saveFolder: saveFolder) { [weak self] result in
            Task { @MainActor [weak self] in
                self?.handleScreenshotResult(result)
            }
        }
    }

    private func handleScreenshotResult(_ result: ScreenshotResult) {
        switch result {
        case .cancelled: break
        case .saved(let url):
            screenshotToast = String(format: String(localized: "Saved to %@"), url.lastPathComponent)
            // 截图直通编辑器（v0.8.13 基础件 3）：保存的 PNG 自动在
            // 当前标签打开（查看器路由），可立刻标注/裁剪。
            if let tab = tabManager.selectedTab {
                openLocalFileInTab(url, for: tab)
            }
        case .copied:
            screenshotToast = String(localized: "Copied to clipboard")
        case .pinned:
            screenshotToast = String(localized: "Pinned to screen")
        case .handedOff:
            // 去向菜单自己做完了并提示过（素材互通），这里只收尾。
            break
        case .failed(let message):
            screenshotToast = "⚠️ " + message
        }
        dismissScreenshotToastAfterDelay()
    }

    private func dismissScreenshotToastAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.screenshotToast = nil
        }
    }

    /// 录制 GIF（v0.8.91 件 4）：选窗口或框选区域 → 录制悬浮条 → 产物存下载目录。
    func startGIFRecording(fps: Int) {
        let downloads = StorageRoot.requiredDownloadsDirectory
        GIFRecordingSession.start(fps: fps, outputDirectory: downloads) { [weak self] result in
            Task { @MainActor [weak self] in self?.handleGIFResult(result) }
        }
    }

    private func handleGIFResult(_ result: Result<GIFRecorder.Output, any Error>) {
        switch result {
        case .success(let output):
            screenshotToast = String(format: String(localized: "GIF saved: %@"), output.url.lastPathComponent)
        case .failure(let error):
            // 用户自己取消的不提示。
            if error is GIFRecordingSession.Cancelled { return }
            screenshotToast = "⚠️ " + error.localizedDescription
        }
        dismissScreenshotToastAfterDelay()
    }

    /// 暂停某标签里正在播放的媒体（v0.8.91 件 6 出声标签中心）。
    func pauseAudio(in tab: Tab) {
        tab.pausePlayingMedia()
    }

    /// 暂停所有出声标签（扬声器菜单「全部暂停」= Media 菜单「暂停全部标签」）。
    func pauseAllAudio() {
        for tab in tabManager.tabs where tab.isPlayingAudio { pauseAudio(in: tab) }
    }

    /// 把剪贴板里的图片贴到屏幕（v0.8.91 件 2）：落在鼠标所在屏幕的中央；
    /// 剪贴板没有图片走 toast 报告。
    func pinClipboardImage() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if PinStore.shared.pinClipboardImage(at: screen.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }) != nil {
            screenshotToast = String(localized: "Pinned to screen")
        } else {
            screenshotToast = "⚠️ " + String(localized: "No image in the clipboard.")
        }
        dismissScreenshotToastAfterDelay()
    }

    func refreshMediaQueries(for tab: Tab, completion: @escaping ([MediaQueryItem]) -> Void) {
        tab.browser.webView.evaluateJavaScript(mediaQueryExtractorJS) { result, _ in
            if let rules = result as? [[String: Any]] {
                let items = rules.map {
                    MediaQueryItem(query: $0["query"] as? String ?? "", isActive: $0["active"] as? Bool ?? false)
                }
                completion(items)
            }
        }
    }

    func captureResponsiveScreenshot(for tab: Tab) {
        let snapConfig = WKSnapshotConfiguration()
        snapConfig.rect = CGRect(origin: .zero, size: tab.responsiveConfig.effectiveSize)
        tab.browser.webView.takeSnapshot(with: snapConfig) { image, error in
            guard let image, error == nil else { return }
            let panel = NSSavePanel()
            panel.title = String(localized: "Save Responsive Screenshot")
            panel.nameFieldStringValue = "responsive-\(Int(tab.responsiveConfig.effectiveSize.width))x\(Int(tab.responsiveConfig.effectiveSize.height)).png"
            panel.allowedContentTypes = [.png]
            panel.begin { response in
                if response == .OK, let url = panel.url,
                   let tiffData = image.tiffRepresentation,
                   let bitmap = NSBitmapImageRep(data: tiffData) {
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
                }
            }
        }
    }

    func captureFullPage() {
        guard let tab = tabManager.selectedTab, !tab.isOnNewTabPage else { return }
        let config = WKPDFConfiguration()
        tab.browser.webView.createPDF(configuration: config) { result in
            switch result {
            case .success(let pdfData):
                let panel = NSSavePanel()
                panel.title = String(localized: "Save Full Page PDF")
                panel.nameFieldStringValue = "\(tab.displayTitle).pdf"
                panel.allowedContentTypes = [.pdf]
                panel.begin { response in
                    if response == .OK, let url = panel.url {
                        try? pdfData.write(to: url)
                    }
                }
            case .failure: break
            }
        }
    }

    /// 整页截图 PNG 长图（v0.8.91 件 1）：整页 PDF → 按 `LongImagePolicy` 渲染落盘。
    /// 与区域截图同口径：存进截图目录、首张自动在当前标签打开（可继续标注/裁剪）。
    func captureFullPagePNG(saveFolder: URL) {
        guard let tab = tabManager.selectedTab, !tab.isOnNewTabPage else { return }
        screenshotToast = String(localized: "Capturing full page…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let stamp = FullPageCapture.stampFormatter.string(from: Date())
                let output = try await FullPageCapture.captureToFile(
                    webView: tab.browser.webView, directory: saveFolder,
                    baseName: "FullPage_\(stamp)")
                self.screenshotToast = Self.fullPageToast(output)
                if let first = output.files.first {
                    self.openLocalFileInTab(first.url, for: tab)
                }
            } catch {
                self.screenshotToast = "⚠️ " + error.localizedDescription
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.screenshotToast = nil
            }
        }
    }

    /// 整页截图的结果提示：分段数 / 降到 1× 的原因都要说清，不让用户以为截糊了。
    static func fullPageToast(_ output: FullPageCapture.Output) -> String {
        if output.split {
            return String(format: String(localized: "Saved %lld full-page images (1× — the page is too long for one)"),
                          output.files.count)
        }
        let name = output.files.first?.url.lastPathComponent ?? ""
        if output.downgraded {
            return String(format: String(localized: "Saved %@ (1× — the page is too tall for 2×)"), name)
        }
        return String(format: String(localized: "Saved to %@"), name)
    }

    // MARK: Feeds（v0.8.45）

    /// 订阅 feed（工具栏"订阅此站点"/面板入口）：先入库（标题抓取后回填），
    /// 立即首抓；结果在随后打开的订阅面板里可见。
    func subscribeToFeed(_ urlString: String) {
        guard URL(string: urlString) != nil else { return }
        FeedFetcher.shared.subscribeAndFetch(url: urlString)
    }

    /// 打开 feed 文章：当前标签导航到文章页并进入阅读模式（与工具栏
    /// toggleReader 同路径；无正文的源自动回退原页）。
    func openFeedArticle(_ urlString: String) {
        guard let tab = tabManager.selectedTab else { return }
        navigateToURL(urlString, for: tab)
        tab.browser.isReadingMode = true
        tab.browser.webView.evaluateJavaScript("window._desireReader()", completionHandler: nil)
    }

    /// 整页 PDF 一键入书架（v0.8.44）：createPDF 产物写临时文件 →
    /// EbookLibraryStore.importBook（SHA-256 去重，重复入架自动 touch）。
    /// 与 captureFullPage 的区别：不弹保存面板，直接进书架。
    func captureFullPageToBooks() {
        guard let tab = tabManager.selectedTab, !tab.isOnNewTabPage else { return }
        let config = WKPDFConfiguration()
        tab.browser.webView.createPDF(configuration: config) { result in
            switch result {
            case .success(let pdfData):
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("desire-page-\(UUID().uuidString).pdf")
                do {
                    try pdfData.write(to: temp)
                    Task { @MainActor in
                        defer { try? FileManager.default.removeItem(at: temp) }
                        _ = try? await EbookLibraryStore.shared.importBook(at: temp)
                    }
                } catch {
                    // 写临时文件失败 = 磁盘问题，静默（与 captureFullPage 同口径）
                }
            case .failure: break
            }
        }
    }

    func togglePictureInPicture() {
        guard let tab = tabManager.selectedTab, !tab.isOnNewTabPage else { return }
        let js = """
        (function() {
            var v = document.querySelector('video');
            if (!v) return;
            if (document.pictureInPictureElement) {
                document.exitPictureInPicture();
            } else if (v.readyState >= 2) {
                v.requestPictureInPicture();
            }
        })();
        """
        tab.browser.webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Toggles dark-mode override for the current page via per-site CSS
    /// injection and `siteSettingsStore`.
    func toggleDarkMode(for tab: Tab) {
        guard let host = tab.browser.webView.url?.host else { return }
        let enabled = !siteSettingsStore.darkModeEnabled(for: host)
        siteSettingsStore.setDarkMode(enabled, for: host)
        let js = """
        (function() {
            var el = document.getElementById('desire-dark-mode');
            if (\(enabled)) {
                if (!el) {
                    var css = 'html{filter:invert(0.9)hue-rotate(180deg)}img,video,canvas,svg,[style*="background-image"]{filter:invert(1)hue-rotate(180deg)}';
                    var s = document.createElement('style');
                    s.id = 'desire-dark-mode';
                    s.textContent = css;
                    document.head.appendChild(s);
                }
            } else {
                if (el) el.remove();
            }
        })();
        """
        tab.browser.webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// 一键按站点整理当前窗口的未分组标签（v0.8.0）。
    @discardableResult
    func organizeTabs() -> Int {
        guard let store = AppState.live?.tabGroupStore else { return 0 }
        return TabOrganizer.shared.organize(tabs: tabManager.tabs, store: store)
    }

    func undoOrganizeTabs() {
        guard let store = AppState.live?.tabGroupStore else { return }
        TabOrganizer.shared.undo(store: store)
    }

    /// 按主题整理（v0.8.1）：一次模型调用把未分组标签聚类成语义分组。
    @discardableResult
    func organizeTabsByTopic() async -> Int {
        guard let app = AppState.live else { return 0 }
        return await TabOrganizer.shared.organizeByTopic(
            tabs: tabManager.tabs, store: app.tabGroupStore,
            preference: app.aiPreference)
    }

    /// 当前站点是否**生效**为允许自动播放（工具栏菜单勾选态）。
    /// 视频平台默认豁免也要算进来，否则菜单显示 Off 而实际能播。
    func isSiteAutoPlayAllowed(for tab: Tab) -> Bool {
        guard let host = tab.browser.webView.url?.host else { return false }
        return siteSettingsStore.isAutoPlayAllowed(for: host, global: settings.autoPlayPolicy)
    }

    /// 站点自动播放切换：允许 ↔ 阻断。生效点在 Tab 构造（公开 API 只在
    /// webview 创建期可配播放策略），所以**授予**时把当前标签原 URL 重开
    /// 一遍（新 webview 带新策略、旧标签随即关闭）——用户视角是"点了立即
    /// 生效"，不用自己摸索"要重开标签"。阻断不需要重开（当前页继续播，
    /// 新标签不再自动播放）。想回到"跟随全局 / 视频平台默认"，走站点控制
    /// 中心的 Clear Site Overrides。
    func toggleSiteAutoPlay(for tab: Tab) {
        guard let host = tab.browser.webView.url?.host, !host.isEmpty else { return }
        if isSiteAutoPlayAllowed(for: tab) {
            siteSettingsStore.setAutoPlay(.block, for: host)
            return
        }
        siteSettingsStore.setAutoPlay(.allow, for: host)
        guard let urlString = tab.browser.webView.url?.absoluteString else { return }
        let stale = tab
        tabManager.addTab(
            url: urlString,
            incognito: stale.isIncognito,
            javaScriptEnabled: settings.isJavaScriptEnabled,
            contentBlocker: contentBlocker,
            videoAdBlocker: videoAdBlocker,
            containerID: stale.containerID
        )
        // 关旧标签：按 id 实时查 index（增删后下标会漂，勿捕获快照）。
        if let index = tabManager.tabs.firstIndex(where: { $0.id == stale.id }) {
            tabManager.closeTab(at: index)
        }
    }

    /// 清除本站全部覆盖（站点控制中心的"Clear Site Overrides"）：缩放/暗色/
    /// 自动播放/字体一次还原（**拦截规则不动**——那是内容级决定，走拦截面板
    /// 单独管理），页面就地生效（暗色样式与字体注入当场撤销、缩放复位）。
    func clearSiteControls(for tab: Tab) {
        guard let host = tab.browser.webView.url?.host, !host.isEmpty else { return }
        siteSettingsStore.clearOverrides(for: host)
        tab.browser.webView.evaluateJavaScript(
            "(function(){var el=document.getElementById('desire-dark-mode');if(el)el.remove();})();",
            completionHandler: nil)
        tab.applyPageZoom(1.0, rememberIn: siteSettingsStore)
        SiteFontApplier.apply(to: tab.browser.webView, host: host, store: siteSettingsStore)
    }

    /// 双语对照开关（工具栏菜单/桥/工具共用）：状态按标签记在
    /// BilingualReadingService，翻译流水线也在那边跑。
    func toggleBilingual(for tab: Tab) {
        guard !tab.isOnNewTabPage else { return }
        // v0.8.87：默认引擎 = 端上 → 本机双语；AI → 既有管线。
        if SystemPageTranslationService.shared.isOn(tabID: tab.id) {
            SystemPageTranslationService.shared.stop(webView: tab.browser.webView,
                                                     tabID: tab.id)
            return
        }
        if TranslationEnginePreference.current == TranslationEnginePreference.ai {
            BilingualReadingService.shared.toggle(
                webView: tab.browser.webView,
                tabID: tab.id,
                preference: AppState.live?.aiPreference)
        } else {
            SystemPageTranslationService.shared.toggle(
                webView: tab.browser.webView, tabID: tab.id, mode: .interlinear)
        }
    }
}

// MARK: - Find in page

extension BrowsingActions {
    /// ⌘S 存页（从 ContentView 组合根搬入——写盘/落库归动作层，View 只剩
    /// 把结果映射成 toast；ARCH-3）。
    enum PageSaveOutcome {
        case saved
        case failed(String)
    }

    func savePage(for tab: Tab?, completion: @escaping (PageSaveOutcome) -> Void) {
        guard let tab,
              let url = tab.browser.webView.url,
              !tab.isOnNewTabPage else { return }
        tab.browser.webView.createWebArchiveData { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let data):
                let rawTitle = tab.browser.webView.title ?? tab.browser.pageTitle
                let sanitized = rawTitle
                    .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
                    .joined(separator: "-")
                    .trimmingCharacters(in: .whitespaces)
                let destination = self.downloadStore.uniqueURL(
                    for: (sanitized.isEmpty ? "page" : sanitized) + ".webarchive"
                )
                do {
                    try data.write(to: destination)
                    let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int64)
                        ?? Int64(data.count)
                    self.downloadStore.add(item: DownloadItem(
                        id: UUID(), filename: destination.lastPathComponent, fileURL: destination,
                        totalBytes: size, downloadedBytes: size, state: .completed,
                        error: nil, cancel: nil, sourceURL: url
                    ))
                    completion(.saved)
                } catch {
                    completion(.failed(error.localizedDescription))
                }
            case .failure(let error):
                completion(.failed(error.localizedDescription))
            }
        }
    }

    func findAll(query: String, in tab: Tab) {
        let config = WKFindConfiguration()
        config.wraps = false
        tab.browser.webView.find(query, configuration: config) { [weak self] result in
            guard let self else { return }
            self.findHasMatch = result.matchFound
            if result.matchFound { self.findCurrentIndex = 0 }
        }
        // 共享的计数 JS（WebView.findCountJS）：这里曾有一份手抄副本，用的还是
        // `walk.nodeValue`（抛错 → 计数恒为 0）的旧写法——修复只落在了一份上。
        tab.browser.webView.evaluateJavaScript(WebView.findCountJS(query: query)) { [weak self] value, _ in
            if let count = value as? Int {
                DispatchQueue.main.async {
                    self?.findMatchCount = count
                }
            }
        }
    }

    func findNext(query: String, in tab: Tab) {
        let config = WKFindConfiguration()
        config.wraps = true
        tab.browser.webView.find(query, configuration: config) { [weak self] result in
            guard let self else { return }
            self.findHasMatch = result.matchFound
            if result.matchFound && self.findMatchCount > 0 {
                self.findCurrentIndex = (self.findCurrentIndex + 1) % self.findMatchCount
            }
        }
    }

    func findPrevious(query: String, in tab: Tab) {
        let config = WKFindConfiguration()
        config.backwards = true
        config.wraps = true
        tab.browser.webView.find(query, configuration: config) { [weak self] result in
            guard let self else { return }
            self.findHasMatch = result.matchFound
            if result.matchFound && self.findMatchCount > 0 {
                self.findCurrentIndex = (self.findCurrentIndex - 1 + self.findMatchCount) % self.findMatchCount
            }
        }
    }
}

// MARK: - Element blocking

extension BrowsingActions {
    func handleElementPicked(cssSelector: String, xpath: String?, in tab: Tab) {
        guard let host = tab.browser.webView.url?.host else {
            tab.browser.isPickingElement = false
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Block this element?")
        alert.informativeText = "CSS: \(cssSelector)"
        if let xp = xpath { alert.informativeText += "\nXPath: \(xp)" }
        alert.alertStyle = .informational
        alert.addButton(withTitle: String(localized: "Block"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            let rule = BlockedElementRule(urlPattern: host, cssSelector: cssSelector, xpath: xpath)
            elementBlockStore.add(cssSelector: cssSelector, xpath: xpath, urlPattern: host)
            tab.browser.webView.evaluateJavaScript("""
            (function() {
                var s = document.createElement('style');
                s.id = 'desire-blocked-\(rule.id.uuidString)';
                s.textContent = \(JSString.literal("\(cssSelector) { display: none !important; }"));
                document.head.appendChild(s);
            })();
            """, completionHandler: nil)
            undoRule = rule
            undoCssSelector = cssSelector
            undoXpath = xpath
        }
        tab.browser.isPickingElement = false
    }
}

// MARK: - Dev tools

extension BrowsingActions {
    func toggleDevMode() {
        devToolsStore.toggleDevMode()
    }

    func inspectElement() {
        if let tab = tabManager.selectedTab, !tab.isOnNewTabPage {
            tab.browser.webView.requestInspector()
        }
    }
}

// MARK: - Make webview

extension BrowsingActions {
    /// Constructs the `WebView` for `tab`, wiring all store callbacks.
    /// Kept here (not in a View builder) because the callbacks touch
    /// multiple stores.
    func makeWebView(
        for tab: Tab,
        downloadStore: DownloadStore,
        passwordStore: PasswordStore,
        formAutofillStore: FormAutofillStore,
        permissionStore: PermissionStore,
        pluginStore: PluginStore,
        videoAdBlocker: VideoAdBlocker,
        contentBlocker: ContentBlockerStore,
        settings: Settings,
        aiSession: AgentSessionStore,
        devToolsStore: DevToolsStore,
        elementBlockStore: ElementBlockStore,
        onElementPicked: @escaping (String, String?, Tab) -> Void
    ) -> WebView {
        tab.browser.onAIElementPicked = { selector, html in
            aiSession.addContext(html: html, selector: selector)
        }
        aiSession.setWebView(tab.browser.webView)
        return WebView(
            state: tab.browser,
            downloadStore: downloadStore,
            passwordStore: passwordStore,
            formAutofillStore: formAutofillStore,
            permissionStore: permissionStore,
            siteSettingsStore: siteSettingsStore,
            devToolsStore: devToolsStore,
            tabID: tab.id,
            urlString: Binding(get: { tab.urlString }, set: { tab.urlString = $0 }),
            isLoading: Binding(get: { tab.isLoading }, set: { tab.isLoading = $0 }),
            canGoBack: Binding(get: { tab.canGoBack }, set: { tab.canGoBack = $0 }),
            canGoForward: Binding(get: { tab.canGoForward }, set: { tab.canGoForward = $0 }),
            httpsUpgradeEnabled: settings.httpsUpgradeEnabled,
            httpsOnlyMode: settings.httpsOnlyMode,
            onOpenLinkInNewTab: { [weak self] url in
                self?.tabManager.addTab(url: url.absoluteString,
                                        javaScriptEnabled: settings.isJavaScriptEnabled,
                                        contentBlocker: contentBlocker,
                                        videoAdBlocker: videoAdBlocker,
                                        autoPlayPolicy: settings.autoPlayPolicy,
                                        newTabPosition: settings.newTabPosition,
                                        makeActive: !settings.openLinksInBackground)
            },
            onOpenInternalURL: { destination in
                InternalPages.open(destination, in: tab)
            },
            onOpenLinkInIncognito: { [weak self] url in
                self?.tabManager.addTab(url: url.absoluteString,
                                        incognito: true,
                                        javaScriptEnabled: settings.isJavaScriptEnabled,
                                        contentBlocker: contentBlocker,
                                        videoAdBlocker: videoAdBlocker,
                                        autoPlayPolicy: settings.autoPlayPolicy,
                                        newTabPosition: settings.newTabPosition,
                                        makeActive: true)
            },
            onSearchTextWithEngine: { [weak self] text, engine in
                guard let self else { return }
                let target = URLResolution.SearchTarget(displayName: engine.rawValue,
                                                        searchTemplate: engine.searchURL)
                guard let url = URLResolution.searchURL(query: text, target: target)?
                    .absoluteString else { return }
                self.tabManager.addTab(url: url,
                                       javaScriptEnabled: settings.isJavaScriptEnabled,
                                       contentBlocker: contentBlocker,
                                       videoAdBlocker: videoAdBlocker,
                                       autoPlayPolicy: settings.autoPlayPolicy,
                                       newTabPosition: settings.newTabPosition)
            },
            onSearchText: { [weak self] text in
                guard let self else { return }
                // Route through the shared resolver so a "Search …" menu pick
                // on URL-looking text navigates instead of searching.
                let target: String
                switch URLResolution.resolve(text, settings: self.settings) {
                case .url(let urlString):
                    target = urlString
                case .search(let query, let engine):
                    target = URLResolution.searchURL(query: query, target: engine)?.absoluteString ?? text
                case nil:
                    return
                }
                self.tabManager.addTab(url: target,
                                       javaScriptEnabled: settings.isJavaScriptEnabled,
                                       contentBlocker: contentBlocker,
                                       videoAdBlocker: videoAdBlocker,
                                       autoPlayPolicy: settings.autoPlayPolicy,
                                       newTabPosition: settings.newTabPosition)
            },
            onPageFinished: { [weak self] url, title in
                videoAdBlocker.resetCount()
                if tab.suppressHistoryOnce {
                    tab.suppressHistoryOnce = false
                } else if !tab.isIncognito {
                    self?.historyStore.addEntry(url: url.absoluteString, title: title)
                }
                pluginStore.inject(into: tab.browser.webView, for: url, tabID: tab.id)
            },
            onElementPicked: { cssSelector, xpath in
                onElementPicked(cssSelector, xpath, tab)
            },
            onVideoAdBlocked: { count, site, action in
                // Toast handled in ContentView (UI-local state)
            },
            onInspectedElement: { element in
                devToolsStore.setInspectedElement(element)
            },
            elementBlockStore: elementBlockStore
        )
    }
}
