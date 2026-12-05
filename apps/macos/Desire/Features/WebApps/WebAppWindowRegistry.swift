import Combine
import Foundation
import WebKit

/// 打开中的网页应用窗口（v0.8.95 件 2）：管理器与桥用它回答"这个应用现在开着吗"。
/// 只记 id，不持有视图——窗口生命周期仍由 SwiftUI 场景管。
///
/// v0.8.96 件 1 起另外登记**弱引用**的 webview：桥的 `/webapps/window` 与
/// `/webapps/eval` 要能在应用窗里驱动与观察（E2E 与排障用）。弱引用不延长
/// webview 的生命周期，窗口关掉后自然失效。
///
/// v0.8.96 件 2 再加三样：钓鱼警告（按应用）、JS 对话框的自动化策略（E2E 用）、
/// 窗口位置（读写当前 NSWindow 的 frame）。
@MainActor
final class WebAppWindowRegistry: ObservableObject {
    static let shared = WebAppWindowRegistry()

    /// JS 对话框的自动化答案（v0.8.96 件 2）：E2E / 排障用——alert / confirm /
    /// prompt 是模态的（不答就卡住页面脚本），自动化必须能替用户答。
    enum DialogPolicy: Equatable {
        case ok
        case cancel
        case text(String)
    }

    @Published private(set) var open: Set<UUID> = []
    /// 应用窗当前显示的钓鱼警告（SwiftUI 覆盖层读它）。
    @Published private(set) var warnings: [UUID: PhishingWarning] = [:]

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
    private var dialogPolicies: [UUID: DialogPolicy] = [:]

    private init() {}

    func noteOpened(_ id: UUID) { open.insert(id) }
    func noteClosed(_ id: UUID) {
        open.remove(id)
        webViews.removeValue(forKey: id)
        lastPermissions.removeValue(forKey: id)
        warnings.removeValue(forKey: id)
        dialogPolicies.removeValue(forKey: id)
    }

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

    // MARK: - 权限决定（件 1）

    func notePermission(for id: UUID, host: String, type: String, decision: String) {
        lastPermissions[id] = PermissionEvent(host: host, type: type,
                                              decision: decision, at: Date())
    }

    func lastPermission(for id: UUID) -> PermissionEvent? { lastPermissions[id] }

    // MARK: - 钓鱼警告（件 2）

    func noteWarning(_ warning: PhishingWarning, for id: UUID) { warnings[id] = warning }
    func warning(for id: UUID) -> PhishingWarning? { warnings[id] }
    func clearWarning(for id: UUID) { warnings.removeValue(forKey: id) }

    /// 警告页上的两个动作（覆盖层与桥共用）：返回上一页 / 回起始页，或记下
    /// 7 天白名单后继续访问。
    func resolveWarning(for id: UUID, proceed: Bool) {
        guard let warning = warnings[id], let webView = webView(for: id) else { return }
        warnings.removeValue(forKey: id)
        if proceed {
            SafeBrowsingStore.shared.proceed(with: warning)
            webView.load(URLRequest(url: warning.url))
        } else if webView.canGoBack {
            webView.goBack()
        } else if let raw = WebAppStore.shared.app(id: id)?.startURL,
                  let url = URL(string: raw) {
            webView.load(URLRequest(url: url))
        }
    }

    // MARK: - 对话框策略（件 2，E2E）

    func setDialogPolicy(_ policy: DialogPolicy?, for id: UUID) {
        if let policy { dialogPolicies[id] = policy } else { dialogPolicies.removeValue(forKey: id) }
    }

    func dialogPolicy(for id: UUID) -> DialogPolicy? { dialogPolicies[id] }

    // MARK: - 窗口位置（件 2）

    func windowFrame(for id: UUID) -> CGRect? { webView(for: id)?.window?.frame }

    /// 桥用：直接设当前窗口 frame（移动/缩放会走协调器的保存路径）。
    @discardableResult
    func setWindowFrame(_ frame: CGRect, for id: UUID) -> Bool {
        guard let window = webView(for: id)?.window else { return false }
        window.setFrame(frame, display: true)
        return true
    }
}
