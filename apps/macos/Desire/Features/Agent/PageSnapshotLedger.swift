import Foundation
import WebKit

/// 页面快照代际账本 + JS ref 失效钩子（v0.9.50 F-22）。
/// generation 每个 WebView 单调递增（不因导航重置），ref token 形如 `e12@g7`；
/// JS 侧在解析 ref 时核对当前 generation，Swift 侧负责分配与失效广播。
@MainActor
final class PageSnapshotLedger {
    static let shared = PageSnapshotLedger()
    private var counters: [ObjectIdentifier: Int] = [:]
    private var lastURL: [ObjectIdentifier: String] = [:]

    private init() {}

    func nextGeneration(for webView: WKWebView) -> String {
        let id = ObjectIdentifier(webView)
        let next = (counters[id] ?? 0) + 1
        counters[id] = next
        lastURL[id] = webView.url?.absoluteString ?? ""
        return "g\(next)"
    }

    func invalidate(webView: WKWebView, cause: String) {
        let id = ObjectIdentifier(webView)
        lastURL[id] = webView.url?.absoluteString ?? ""
        let safeCause = cause.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        Task { @MainActor in
            _ = try? await webView.callAsyncJavaScript(
                "return typeof __desireInvalidateRefs === 'function' ? __desireInvalidateRefs(cause) : null;",
                arguments: ["cause": safeCause.isEmpty ? "invalidated" : safeCause],
                in: nil, contentWorld: WebView.agentToolWorld)
        }
    }
}
