import Combine
import Foundation
import WebKit

/// 打开中的网页应用窗口（v0.8.95 件 2）：管理器与桥用它回答"这个应用现在开着吗"。
/// 只记 id，不持有视图——窗口生命周期仍由 SwiftUI 场景管。
///
/// v0.8.96 件 1 起另外登记**弱引用**的 webview：桥的 `/webapps/window` 与
/// `/webapps/eval` 要能在应用窗里驱动与观察（E2E 与排障用）。弱引用不延长
/// webview 的生命周期，窗口关掉后自然失效。
@MainActor
final class WebAppWindowRegistry: ObservableObject {
    static let shared = WebAppWindowRegistry()

    @Published private(set) var open: Set<UUID> = []

    private final class WeakWebView {
        weak var value: WKWebView?
        init(_ value: WKWebView) { self.value = value }
    }

    /// 应用窗最近一次网页权限请求的决定（v0.8.96 件 1）：E2E / 排障用——
    /// WebKit 侧的错误名随设备环境变（没有麦克风时报 OverconstrainedError），
    /// "委托收到了什么、回了什么"才是可断言的直接证据。
    struct PermissionEvent {
        let host: String
        let type: String
        let decision: String
        let at: Date
    }

    private var webViews: [UUID: WeakWebView] = [:]
    private var lastPermissions: [UUID: PermissionEvent] = [:]

    private init() {}

    func noteOpened(_ id: UUID) { open.insert(id) }
    func noteClosed(_ id: UUID) {
        open.remove(id)
        webViews.removeValue(forKey: id)
        lastPermissions.removeValue(forKey: id)
    }

    func notePermission(for id: UUID, host: String, type: String, decision: String) {
        lastPermissions[id] = PermissionEvent(host: host, type: type,
                                              decision: decision, at: Date())
    }

    func lastPermission(for id: UUID) -> PermissionEvent? { lastPermissions[id] }

    func noteWebView(_ webView: WKWebView?, for id: UUID) {
        if let webView {
            webViews[id] = WeakWebView(webView)
        } else {
            webViews.removeValue(forKey: id)
        }
    }

    func webView(for id: UUID) -> WKWebView? {
        guard let entry = webViews[id] else { return nil }
        guard entry.value != nil else {
            webViews.removeValue(forKey: id)
            return nil
        }
        return entry.value
    }
}
