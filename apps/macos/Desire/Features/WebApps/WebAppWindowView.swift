import AppKit
import os
import SwiftUI
import WebKit

/// App Mode 窗口（v0.8.0）：无地址栏/标签栏的最小 chrome，独立或共享登录。
struct WebAppWindowView: View {
    let appID: UUID
    @Environment(\.dismissWindow) private var dismissWindow
    @ObservedObject private var store = WebAppStore.shared
    @State private var title = ""
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var reloadToken = 0
    @State private var currentURL: String?

    var body: some View {
        if let app = store.app(id: appID) {
            VStack(spacing: 0) {
                chrome(for: app)
                WebAppWebView(
                    app: app,
                    dataStore: store.dataStore(for: app),
                    title: $title,
                    canGoBack: $canGoBack,
                    canGoForward: $canGoForward,
                    currentURL: $currentURL,
                    reloadToken: reloadToken
                )
            }
            .frame(minWidth: 520, minHeight: 380)
            .navigationTitle(app.name)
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

    private func chrome(for app: WebApp) -> some View {
        HStack(spacing: 8) {
            Button { post(.goBack) } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!canGoBack)
            Button { post(.goForward) } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!canGoForward)
            Button { reloadToken += 1 } label: {
                Image(systemName: "arrow.clockwise")
            }
            Text(title.isEmpty ? app.name : title)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if let url = URL(string: currentURL ?? app.resumeURL ?? app.startURL) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Image(systemName: "safari")
            }
            .help("Open the current page in the default browser")
            Button { NSApp.keyWindow?.close() } label: {
                Image(systemName: "xmark")
            }
            .help("Close")
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .padding(.leading, 78)
        .padding(.trailing, 12)
        .frame(height: 38)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private func post(_ action: WebAppNavigationAction) {
        NotificationCenter.default.post(name: .webAppNavigate, object: nil,
                                        userInfo: ["appID": appID, "action": action.rawValue])
    }
}

enum WebAppNavigationAction: String {
    case goBack
    case goForward
}

extension Notification.Name {
    static let webAppNavigate = Notification.Name("desire.webApp.navigate")
}

/// 最小 WKWebView 封装：App Mode 复用主浏览器的 UA / 内容过滤 / 内置脚本。
///
/// 委托能力（v0.8.96 件 1）：下载、选文件、摄像头 / 麦克风 / 定位——与主窗口共用
/// `DownloadStore` / `PermissionStore` / `WebFilePicker` / `WebPermissionPrompts`。
private struct WebAppWebView: NSViewRepresentable {
    let app: WebApp
    let dataStore: WKWebsiteDataStore
    @Binding var title: String
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    @Binding var currentURL: String?
    let reloadToken: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = prefs
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        AppState.live?.contentBlocker.apply(to: config)
        for script in UserScriptLoader.builtinScripts() {
            config.userContentController.addUserScript(script)
        }
        let webView = WKWebView(frame: .zero, configuration: config)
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
        return webView
    }

    func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        WebAppWindowRegistry.shared.noteWebView(nil, for: app.id)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            if webView.url != nil { webView.reload() }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        var parent: WebAppWebView
        weak var webView: WKWebView?
        var lastReloadToken = 0
        private var observations: [NSKeyValueObservation] = []
        private var navObserver: NSObjectProtocol?

        private struct DownloadInfo {
            let id: UUID
            let progressObservation: NSKeyValueObservation
        }

        private var activeDownloads: [ObjectIdentifier: DownloadInfo] = [:]
        private var resumeDestinations: [ObjectIdentifier: URL] = [:]

        /// 应用窗与主浏览器共用一份下载台账（下载面板、排队、暂停恢复都照旧）。
        private var downloadStore: DownloadStore? { AppState.live?.downloadStore }
        /// 站点权限决定与隐私矩阵同源。
        private var permissionStore: PermissionStore? { AppState.live?.privacy.permissionStore }

        init(_ parent: WebAppWebView) {
            self.parent = parent
            super.init()
            navObserver = NotificationCenter.default.addObserver(
                forName: .webAppNavigate, object: nil, queue: .main
            ) { [weak self] note in
                guard let self,
                      let appID = note.userInfo?["appID"] as? UUID,
                      appID == self.parent.app.id,
                      let raw = note.userInfo?["action"] as? String,
                      let action = WebAppNavigationAction(rawValue: raw),
                      let webView = self.webView else { return }
                switch action {
                case .goBack: if webView.canGoBack { webView.goBack() }
                case .goForward: if webView.canGoForward { webView.goForward() }
                }
            }
        }

        func observeNavigation(_ webView: WKWebView) {
            observations.append(webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                let value = wv.canGoBack
                Task { @MainActor [weak self] in self?.parent.canGoBack = value }
            })
            observations.append(webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                let value = wv.canGoForward
                Task { @MainActor [weak self] in self?.parent.canGoForward = value }
            })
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
            parent.canGoBack = webView.canGoBack
            parent.canGoForward = webView.canGoForward
            parent.currentURL = webView.url?.absoluteString
            WebAppStore.shared.recordVisit(id: parent.app.id,
                                           url: webView.url?.absoluteString)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            parent.canGoBack = webView.canGoBack
            parent.canGoForward = webView.canGoForward
            parent.currentURL = webView.url?.absoluteString
        }

        /// App Mode 里 target=_blank 默认留在同一窗口（独立应用不需要再开
        /// 浏览器标签；OAuth 需要真弹窗的站点可先用主浏览器登录后共享会话）。
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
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
            if let navObserver { NotificationCenter.default.removeObserver(navObserver) }
        }
    }
}
