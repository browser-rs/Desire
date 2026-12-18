import AppKit
import os
import Security
import SwiftUI
import WebKit

/// App Mode 窗口（v0.8.0）：无地址栏/标签栏的最小窗口，独立或共享登录。
///
/// 窗口 chrome 只保留系统原生标题栏（红绿灯 + 页面标题），不再自绘
/// 浏览器式工具条——布局与 Chrome 安装的 Web App 一致。返回/前进/刷新
/// 走触控板手势与菜单快捷键（⌘[ / ⌘] / ⌘R），由 `handleCommand` 接住。
struct WebAppWindowView: View {
    let appID: UUID
    @Environment(\.dismissWindow) private var dismissWindow
    @ObservedObject private var store = WebAppStore.shared
    @ObservedObject private var windows = WebAppWindowRegistry.shared
    @State private var title = ""

    var body: some View {
        if let app = store.app(id: appID) {
            let background = PWADisplayCore.backgroundColor(
                themeColor: app.themeColor, backgroundColor: app.backgroundColor)
            WebAppWebView(
                app: app,
                dataStore: store.dataStore(for: app),
                title: $title
            )
            .frame(minWidth: 520, minHeight: 380)
            .background(background.flatMap { Color(hex: $0) }
                        ?? Color(nsColor: .windowBackgroundColor))
            .navigationTitle(title.isEmpty ? app.name : title)
            .overlay {
                if let warning = windows.warning(for: appID) {
                    SafeBrowsingWarningView(warning: warning) {
                        windows.resolveWarning(for: appID, proceed: false)
                    } onProceed: {
                        windows.resolveWarning(for: appID, proceed: true)
                    }
                }
            }
            .onReceive(CommandBus.shared.publisher) { command in
                handleCommand(command)
            }
            .onAppear { WebAppWindowRegistry.shared.noteOpened(appID) }
            .onDisappear { WebAppWindowRegistry.shared.noteClosed(appID) }
            .onReceive(NotificationCenter.default.publisher(for: .closeWebApp)) { note in
                if let id = note.userInfo?["id"] as? String, id == appID.uuidString {
                    dismissWindow(id: "webapp", value: appID)
                }
            }
        } else {
            VStack(spacing: 10) {
                Text("Web App Not Found")
                    .font(.headline)
                Button("Close") { NSApp.keyWindow?.close() }
            }
            .frame(width: 320, height: 160)
        }
    }

    /// 菜单快捷键落到当前 key 的 Web App 窗口（主窗口的 ContentView 有各自
    /// 的 key 守卫，不会误作用到别的窗口）。
    private func handleCommand(_ command: BrowserCommand) {
        guard let webView = WebAppWindowRegistry.shared.webView(for: appID),
              let window = webView.window,
              window === NSApp.keyWindow else { return }
        switch command {
        case .goBack:
            if webView.canGoBack { webView.goBack() }
        case .goForward:
            if webView.canGoForward { webView.goForward() }
        case .reload:
            if webView.url != nil { webView.reload() }
        case .forceReload:
            if webView.url != nil { webView.reloadFromOrigin() }
        case .stopLoading:
            webView.stopLoading()
        case .zoomIn:
            webView.pageZoom = min(3, webView.pageZoom + 0.1)
        case .zoomOut:
            webView.pageZoom = max(0.5, webView.pageZoom - 0.1)
        case .actualSize:
            webView.pageZoom = 1
        case .closeTab, .closeWindow:
            window.performClose(nil)
        default:
            break
        }
    }
}

/// 最小 WKWebView 封装：App Mode 复用主浏览器的 UA / 内容过滤 / 内置脚本。
///
/// 委托能力（v0.8.96 件 1）：下载、选文件、摄像头 / 麦克风 / 定位——与主窗口共用
/// `DownloadStore` / `PermissionStore` / `WebFilePicker` / `WebPermissionPrompts`。
private struct WebAppWebView: NSViewRepresentable {
    let app: WebApp
    let dataStore: WKWebsiteDataStore
    @Binding var title: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        // GPC 请求头（v0.8.96 件 9）：应用窗没有 per-navigation 的 preferences 钩子
        //（只实现新版策略时定位/媒体权限委托不再被调用，实测挂住）——在创建时把
        // 默认 preferences 带上；改设置后重开应用窗生效（文案已写明"新标签页"）。
        if #available(macOS 27.0, *), AppState.live?.settings.sendGlobalPrivacyControl == true {
            prefs.globalPrivacyControlEnabled = true
        }
        config.defaultWebpagePreferences = prefs
        config.mediaTypesRequiringUserActionForPlayback = []
        // 无手势的 window.open 放不放行（v0.9.21 ①-1）：与主窗口同一份 PopupPolicyCore；
        // 应用窗一律允许自动播放，没有「从不」档。提交后按站点规则再对齐。
        config.preferences.javaScriptCanOpenWindowsAutomatically = PopupPolicyCore.allowsGestureless(
            setting: AppState.live?.settings.blockGesturelessPopups ?? false,
            autoplayNever: false, rule: nil)
        // 页面通知（v0.9.14 ①-3）：App Mode 与主 WebView 共用同一桥/站点权限；
        // web-notifications.js 已随 builtinScripts 注入，这里补宿主 handler。
        config.userContentController.add(WebNotificationBridge.shared,
                                         contentWorld: .page, name: "desireNotify")
        AppState.live?.contentBlocker.apply(to: config)
        for script in UserScriptLoader.builtinScripts() {
            config.userContentController.addUserScript(script)
        }
        // 隐私策略（v0.9.32 B-03）：WebApp 属用户浏览上下文，接同一 Cookie 策略/
        // WebRTC JS 限制；注册后 Cookie 策略变化也即时到达已打开应用窗。
        PrivacyModeStore.shared.applyPrivacySettingsStore(to: config)
        let webView = WKWebView(frame: .zero, configuration: config)
        PrivacyModeStore.shared.registerWebView(webView)
        webView.customUserAgent = BrowserState._desktopSafariUA
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        WebAppWindowRegistry.shared.noteWebView(webView, for: app.id)
        if let url = URL(string: app.resumeURL ?? app.startURL) {
            webView.load(URLRequest(url: url))
        }
        context.coordinator.webView = webView
        context.coordinator.observeNavigation(webView)
        context.coordinator.attachWindowIfNeeded()
        return webView
    }

    func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.saveFrameNow()
        WebAppWindowRegistry.shared.noteWebView(nil, for: app.id)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        var parent: WebAppWebView
        weak var webView: WKWebView?
        private var observations: [NSKeyValueObservation] = []

        private struct DownloadInfo {
            let id: UUID
            let progressObservation: NSKeyValueObservation
        }

        private var activeDownloads: [ObjectIdentifier: DownloadInfo] = [:]
        /// 弹窗策略输入变化的观察句柄（v0.9.21 ①-1）。
        private var popupPolicyObserver: NSObjectProtocol?
        private var resumeDestinations: [ObjectIdentifier: URL] = [:]
        // 窗口位置（v0.8.96 件 2）：移动 / 缩放结束写回，重开恢复。
        private var frameObservers: [NSObjectProtocol] = []
        private var frameSaveWork: DispatchWorkItem?
        private var appliedInitialFrame = false

        /// 应用窗与主浏览器共用一份下载台账（下载面板、排队、暂停恢复都照旧）。
        private var downloadStore: DownloadStore? { AppState.live?.downloadStore }
        /// 站点权限决定与隐私矩阵同源。
        private var permissionStore: PermissionStore? { AppState.live?.privacy.permissionStore }

        init(_ parent: WebAppWebView) {
            self.parent = parent
            super.init()
            // 弹窗策略的输入变了（设置开关 / 站点弹窗规则）：重新同步引擎偏好，不用重开。
            popupPolicyObserver = NotificationCenter.default.addObserver(
                forName: .popupPolicyChanged, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let webView = self.webView else { return }
                    self.syncPopupPreference(webView)
                }
            }
        }

        /// 把"无手势放不放行"按当前 host 同步给引擎偏好（视图创建之后改仍然生效）。
        func syncPopupPreference(_ webView: WKWebView) {
            let host = webView.url?.host ?? ""
            let rule = host.isEmpty ? nil : permissionStore?.decision(for: host, type: .popups)
            let allowed = PopupPolicyCore.allowsGestureless(
                setting: AppState.live?.settings.blockGesturelessPopups ?? false,
                autoplayNever: false, rule: rule)
            if webView.configuration.preferences.javaScriptCanOpenWindowsAutomatically != allowed {
                webView.configuration.preferences.javaScriptCanOpenWindowsAutomatically = allowed
            }
        }

        func observeNavigation(_ webView: WKWebView) {
            observations.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                let value = wv.title
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.parent.title = value ?? self.parent.app.name
                }
            })
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.title = webView.title ?? parent.app.name
            WebAppStore.shared.recordVisit(id: parent.app.id,
                                           url: webView.url?.absoluteString)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            syncPopupPreference(webView)
        }

        // MARK: - 弹窗 / 外链（v0.8.96 件 2）

        /// 与主窗口同一棵决策树：非 http(s) 交给系统应用；站点弹窗权限；
        /// 脚本文档开的窗口给真弹窗（OAuth 靠 window.opener 回跳）；站内链接
        /// 留窗内，站外链接交给默认浏览器——应用窗不被带走。
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               !["http", "https", "about", "data", "blob", "desire"].contains(scheme) {
                WebExternalLink.confirmAndOpen(url, window: webView.window)
                return nil
            }
            let sourceHost = navigationAction.sourceFrame.securityOrigin.host
            if !sourceHost.isEmpty, let store = permissionStore,
               PopupPolicyCore.siteBlocks(store.decision(for: sourceHost, type: .popups)) {
                store.notePopupBlocked()
                Log.privacy.info("webapp popup blocked by site rule: \(sourceHost, privacy: .public)")
                return nil
            }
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
                if isSameSite(url) {
                    webView.load(navigationAction.request)
                } else {
                    Log.tabs.info("webapp external link handed to the default browser: \(url.absoluteString, privacy: .public)")
                    NSWorkspace.shared.open(url)
                }
            }
            return nil
        }

        /// 与应用域名（含子域）同站？
        private func isSameSite(_ url: URL) -> Bool {
            parent.app.isInScope(url)
        }

        // MARK: - 钓鱼防护（v0.8.96 件 2）

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.targetFrame?.isMainFrame == true,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
               let app = AppState.live, app.safeBrowsingStore.enabled,
               case .warn(let warning) = app.safeBrowsingStore.verdict(for: url) {
                decisionHandler(.cancel)
                app.safeBrowsingStore.noteWarning(warning)
                WebAppWindowRegistry.shared.noteWarning(warning, for: parent.app.id)
                return
            }
            decisionHandler(.allow)
        }

        /// 响应决策：不能展示的 MIME（附件 / 二进制）显式转下载。实现 action 侧
        /// 策略之后 WebKit 不再替我们做这个默认转换（实测：不实现它，附件导航被
        /// 静默丢弃、didBecome 永远不来）。
        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
            } else {
                decisionHandler(.allow)
            }
        }

        // MARK: - 证书质询（v0.8.96 件 2，与主窗口同一套会话级例外）

        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                     completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  let serverTrust = challenge.protectionSpace.serverTrust else {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            var error: CFError?
            if SecTrustEvaluateWithError(serverTrust, &error) {
                completionHandler(.useCredential, URLCredential(trust: serverTrust))
                return
            }
            let host = challenge.protectionSpace.host
            DispatchQueue.main.async {
                if ServerTrustExceptions.shared.isGranted(host) {
                    completionHandler(.useCredential, URLCredential(trust: serverTrust))
                    return
                }
                if ServerTrustExceptions.shared.claimPresentation(host) {
                    ServerTrustExceptions.shared.queue(
                        host: host, trust: serverTrust,
                        completionHandler: { disp, cred in completionHandler(disp, cred) })
                    return
                }
                let alert = NSAlert()
                alert.messageText = String(localized: "Invalid Certificate")
                let errDesc = error?.localizedDescription ?? String(localized: "Unknown Error")
                alert.informativeText = String(localized: "The certificate for \(host) is not trusted.\n\n\(errDesc)")
                alert.alertStyle = .critical
                alert.addButton(withTitle: String(localized: "Continue Anyway"))
                alert.addButton(withTitle: String(localized: "Cancel"))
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

        // MARK: - JavaScript 对话框（v0.8.96 件 2）

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo) async {
            if WebAppWindowRegistry.shared.dialogPolicy(for: parent.app.id) != nil { return }
            let alert = NSAlert()
            alert.messageText = webView.url?.host ?? ""
            alert.informativeText = message
            alert.addButton(withTitle: String(localized: "OK"))
            guard let window = webView.window else { return }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                alert.beginSheetModal(for: window) { _ in continuation.resume() }
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo) async -> Bool {
            if let policy = WebAppWindowRegistry.shared.dialogPolicy(for: parent.app.id) {
                switch policy {
                case .ok, .text: return true
                case .cancel: return false
                }
            }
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

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
            if let policy = WebAppWindowRegistry.shared.dialogPolicy(for: parent.app.id) {
                switch policy {
                case .text(let value): return value
                case .ok: return defaultText ?? ""
                case .cancel: return nil
                }
            }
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

        /// 元素全屏的系统确认（与主窗口一致：自动同意；全屏窗口由 WebKit 自己建）。
        @objc func webView(_ webView: WKWebView, runJavaScriptFullScreenPromptForUserWithMessage message: String,
                           completionHandler: @escaping (Bool) -> Void) {
            completionHandler(true)
        }

        // MARK: - 窗口位置（v0.8.96 件 2）

        /// 窗口挂上之后：装移动 / 缩放观察者，并恢复上次的大小位置（只做一次）。
        func attachWindowIfNeeded(attempt: Int = 0) {
            guard let window = webView?.window else {
                guard attempt < 25 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.attachWindowIfNeeded(attempt: attempt + 1)
                }
                return
            }
            if frameObservers.isEmpty {
                for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                    frameObservers.append(NotificationCenter.default.addObserver(
                        forName: name, object: window, queue: .main
                    ) { [weak self] _ in
                        Task { @MainActor [weak self] in self?.scheduleFrameSave() }
                    })
                }
            }
            guard !appliedInitialFrame else { return }
            appliedInitialFrame = true
            applySavedFrame(window)
        }

        private func applySavedFrame(_ window: NSWindow) {
            guard let saved = parent.app.windowFrame else { return }
            var rect = CGRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
            let screen = NSScreen.screens.first { $0.visibleFrame.intersects(rect) } ?? NSScreen.main
            guard let visible = screen?.visibleFrame else { return }
            rect.size.width = min(max(rect.width, 520), visible.width)
            rect.size.height = min(max(rect.height, 380), visible.height)
            rect.origin.x = min(max(rect.minX, visible.minX), visible.maxX - rect.width)
            rect.origin.y = min(max(rect.minY, visible.minY), visible.maxY - rect.height)
            window.setFrame(rect, display: true)
        }

        private func scheduleFrameSave() {
            frameSaveWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, let window = self.webView?.window else { return }
                let frame = window.frame
                WebAppStore.shared.setWindowFrame(id: self.parent.app.id,
                                                  x: frame.origin.x, y: frame.origin.y,
                                                  width: frame.size.width, height: frame.size.height)
            }
            frameSaveWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }

        /// 关窗时立即落一次（防抖窗口内关掉会丢最后一次移动）。
        func saveFrameNow() {
            frameSaveWork?.cancel()
            frameSaveWork = nil
            guard let window = webView?.window else { return }
            let frame = window.frame
            WebAppStore.shared.setWindowFrame(id: parent.app.id,
                                              x: frame.origin.x, y: frame.origin.y,
                                              width: frame.size.width, height: frame.size.height)
        }

        // MARK: - 下载（v0.8.96 件 1）

        // 两个回调都要接：属性型下载（<a download> / shouldPerformDownload）走
        // action 侧；附件头 / 不可展示类型走 response 侧。WebKit 找不到 delegate
        // 就没人给 destination，下载几毫秒内失败（主窗口 2026-10-14 实测）。
        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            adoptWebDownload(download)
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            adoptWebDownload(download)
        }

        private func adoptWebDownload(_ download: WKDownload) {
            guard let store = downloadStore else {
                download.cancel { _ in }
                return
            }
            download.delegate = self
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
                cancel: { [weak download, weak store] in
                    download?.cancel { resumeData in
                        Task { @MainActor [weak store] in
                            store?.storeResumeData(resumeData, for: id)
                        }
                    }
                },
                sourceURL: sourceURL
            )
            // 应用窗没有无痕模式；暂停 = 取消并留 resumeData（WKDownload 不能挂起）。
            item.pauseAction = { [weak download, weak store] in
                download?.cancel { resumeData in
                    Task { @MainActor [weak store] in
                        store?.storeResumeData(resumeData, for: id)
                    }
                }
            }
            item.resumeAction = { [weak self] data in
                Task { await self?.resumeDownload(data, itemID: id) }
            }
            store.add(item: item)
            // 超并发 / 资源退避 / 下载时段窗：按既有暂停机制排队；名额空出由
            // DownloadStore 自己的 .downloadSlotFreed 观察者回泵。
            if !store.beginTransferIfAllowed(excluding: id) {
                store.pauseForQueue(id: id)
            }
            let observation = download.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                Task { @MainActor [weak self] in
                    self?.downloadStore?.updateProgress(
                        id: id,
                        totalBytes: progress.totalUnitCount,
                        downloadedBytes: progress.completedUnitCount
                    )
                }
            }
            activeDownloads[ObjectIdentifier(download)] = DownloadInfo(id: id, progressObservation: observation)
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            guard let store = downloadStore else {
                completionHandler(nil)
                return
            }
            let destination: URL
            if let partial = resumeDestinations[ObjectIdentifier(download)] {
                destination = partial
            } else {
                destination = store.uniqueURL(for: suggestedFilename)
            }
            resumeDestinations.removeValue(forKey: ObjectIdentifier(download))
            if let info = activeDownloads[ObjectIdentifier(download)] {
                store.setDestination(
                    id: info.id,
                    filename: suggestedFilename,
                    fileURL: destination,
                    totalBytes: response.expectedContentLength
                )
            }
            completionHandler(destination)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let info = activeDownloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
            downloadStore?.complete(id: info.id)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            guard let info = activeDownloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
            guard let store = downloadStore else { return }
            // 暂停会以 cancel 的形态走到这里——保留暂停态与 resumeData。
            // 标志要在 storeResumeData 之前读（它可能触发回泵并清掉 isPaused）。
            let wasPaused = store.downloads.first(where: { $0.id == info.id })?.isPaused == true
            store.storeResumeData(resumeData, for: info.id)
            if wasPaused { return }
            store.fail(id: info.id, message: DownloadStore.DownloadFailure.describe(error))
        }

        /// 从 resumeData 恢复：同一个 item id、同一个半截文件。
        private func resumeDownload(_ resumeData: Data?, itemID: UUID) async {
            guard let resumeData, !resumeData.isEmpty, let webView else { return }
            let download = await webView.resumeDownload(fromResumeData: resumeData)
            download.delegate = self
            let destination = downloadStore?.downloads.first(where: { $0.id == itemID })?.fileURL
            resumeDestinations[ObjectIdentifier(download)] = destination
            let observation = download.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                Task { @MainActor [weak self] in
                    self?.downloadStore?.updateProgress(
                        id: itemID,
                        totalBytes: progress.totalUnitCount,
                        downloadedBytes: progress.completedUnitCount
                    )
                }
            }
            activeDownloads[ObjectIdentifier(download)] = DownloadInfo(id: itemID, progressObservation: observation)
        }

        // MARK: - 权限（v0.8.96 件 1）

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            guard let store = permissionStore else {
                decisionHandler(.deny)
                return
            }
            let appID = parent.app.id
            let typeName: String = switch type {
            case .camera: "camera"
            case .microphone: "microphone"
            case .cameraAndMicrophone: "cameraAndMicrophone"
            @unknown default: "unknown"
            }
            Log.privacy.info("webapp media capture request host=\(origin.host, privacy: .public) type=\(typeName, privacy: .public)")
            WebPermissionPrompts.mediaCapture(origin: origin, type: type,
                                              window: webView.window,
                                              store: store) { decision in
                Log.privacy.info("webapp media capture decision host=\(origin.host, privacy: .public) type=\(typeName, privacy: .public) grant=\(decision == .grant, privacy: .public)")
                WebAppWindowRegistry.shared.notePermission(
                    for: appID, host: origin.host, type: typeName,
                    decision: decision == .grant ? "grant" : "deny")
                decisionHandler(decision)
            }
        }

        func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            guard let store = permissionStore else {
                decisionHandler(.deny)
                return
            }
            let appID = parent.app.id
            Log.privacy.info("webapp geolocation request host=\(origin.host, privacy: .public)")
            WebPermissionPrompts.geolocation(origin: origin, window: webView.window,
                                             store: store) { decision in
                Log.privacy.info("webapp geolocation decision host=\(origin.host, privacy: .public) grant=\(decision == .grant, privacy: .public)")
                WebAppWindowRegistry.shared.notePermission(
                    for: appID, host: origin.host, type: "geolocation",
                    decision: decision == .grant ? "grant" : "deny")
                decisionHandler(decision)
            }
        }

        // MARK: - 选文件（v0.8.96 件 1）

        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            WebFilePicker.present(parameters: parameters, window: webView.window,
                                  completionHandler: completionHandler)
        }

        deinit {
            observations.forEach { $0.invalidate() }
            frameObservers.forEach { NotificationCenter.default.removeObserver($0) }
            if let popupPolicyObserver { NotificationCenter.default.removeObserver(popupPolicyObserver) }
        }
    }
}
