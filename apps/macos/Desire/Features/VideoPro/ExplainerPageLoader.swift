//
//  ExplainerPageLoader.swift
//  Desire
//
//  批量成片的页面来源（v0.8.91 件 13）：一个**非持久会话**的 WKWebView（不共享用户
//  cookie——登录墙站点取不到正文，这一源如实判失败），挂在可见窗口内容的最底层。
//  不能 isHidden、也不能放到屏幕外：合成层页面的 takeSnapshot 会拍出空白
//  （BoardRenderService 的实测注释）；挂在可见窗口内容之下，合成管线才是活跃的。
//  一源一实例，用完即拆——不进用户标签、不留进程。
//

import AppKit
import Foundation
import WebKit

@MainActor
final class ExplainerPageLoader: NSObject, WKNavigationDelegate {

    enum LoadError: Error, LocalizedError {
        case timedOut
        case failed(String)

        /// 英文直出：只进 manifest 的失败原因与任务备注（给模型和测试看）。
        var errorDescription: String? {
            switch self {
            case .timedOut:
                "the page did not finish loading in time"
            case .failed(let reason):
                reason
            }
        }
    }

    struct PageText {
        var title: String
        var text: String
    }

    let webView: WKWebView
    private var pending: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?

    /// 页面视口按成片画布取整（16:9 / 9:16），整屏快照正好铺满一帧。
    static func frame(vertical: Bool) -> CGRect {
        vertical ? CGRect(x: 0, y: 0, width: 720, height: 1280) : CGRect(x: 0, y: 0, width: 1280, height: 720)
    }

    init(vertical: Bool) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // 桌面 Safari 基线 UA（反爬）；VisionKit 图像分析必须保持关闭（见 WebView 内注释）。
        config.applicationNameForUserAgent = "Version/26.5 Safari/605.1.15"
        config.setValue(false, forKey: "systemTextExtractionEnabled")
        webView = WKWebView(frame: Self.frame(vertical: vertical), configuration: config)
        super.init()
        webView.navigationDelegate = self
        // 主窗口优先；挂到内容视图最底层（被页面内容盖住，用户看不见）。
        let host = NSApp.mainWindow?.isVisible == true
            ? NSApp.mainWindow : NSApp.windows.first(where: { $0.isVisible })
        if let content = host?.contentView {
            content.addSubview(webView, positioned: .below, relativeTo: nil)
        }
    }

    func load(_ url: URL, timeout: TimeInterval) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                timeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(timeout))
                    self?.finish(.failure(LoadError.timedOut))
                }
                webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                        timeoutInterval: timeout))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.failure(CancellationError())) }
        }
    }

    /// 分镜定了画布之后再对齐视口（参数没给 canvas 时，竖屏与否取决于生成的分镜）。
    func resize(vertical: Bool) {
        let frame = Self.frame(vertical: vertical)
        guard webView.frame.size != frame.size else { return }
        webView.frame = frame
    }

    /// 标题与正文：阅读模式同款启发式（最长的一块 article/main/…，退回 body）。
    func readText() async throws -> PageText {
        // 给 SPA / 懒加载一点时间把正文渲染出来（不无限等）。
        try await Task.sleep(for: .milliseconds(700))
        let script = """
            const clean = (el) => ((el && (el.innerText || el.textContent)) || "").replace(/\\s+/g, " ").trim();
            const nodes = document.querySelectorAll("article, main, [role=main], #content, .post-content, .article-body, .entry-content");
            let best = "";
            for (const node of nodes) { const t = clean(node); if (t.length > best.length) best = t; }
            const body = best.length > 200 ? best : clean(document.body);
            return {title: document.title || "", text: body.slice(0, 20000)};
            """
        let raw = try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
        let dict = raw as? [String: Any]
        let title = (dict?["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = (dict?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty == false || text.isEmpty == false else {
            throw LoadError.failed("the page has no readable content")
        }
        return PageText(title: title, text: text)
    }

    func close() {
        finish(.failure(LoadError.failed("page closed")))
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.removeFromSuperview()
    }

    // MARK: - 一次导航的三条路径（成功 / 失败 / 超时）只放行一次

    private func finish(_ result: Result<Void, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let continuation = pending else { return }
        pending = nil
        switch result {
        case .success:
            continuation.resume()
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(LoadError.failed(Self.reason(error))))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        finish(.failure(LoadError.failed(Self.reason(error))))
    }

    private static func reason(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return "the page load was cancelled"
        }
        return "the page failed to load: " + error.localizedDescription
    }
}
