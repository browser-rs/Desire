import Foundation
@preconcurrency import UserNotifications
import WebKit

/// 页面通知桥的宿主端（v0.9.8 件 ①-1）。
///
/// WebKit 不给嵌入方任何 Web Push / 通知授权 API，所以授权、限流与投递都在
/// 这里：页面脚本（`web-notifications.js`，page world）把
/// `Notification.requestPermission()` 与 `new Notification()` 转成消息；
/// 宿主按站点规则（`PermissionType.notifications`）决定，允许时记录并在
/// Desire 运行期间投递本地通知。**不实现后台推送**：页面/SW 不在运行时没有
/// 任何投递路径。
@MainActor
final class WebNotificationBridge: NSObject, WKScriptMessageHandler {
    static let shared = WebNotificationBridge()

    /// 用户选了"允许/拒绝"但没勾"记住"时的进程内状态（站点级）。
    private var transientAllow: Set<String> = []
    private var transientDeny: Set<String> = []

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == "desireNotify",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        let webView = message.webView
        let pageURL = (body["url"] as? String) ?? webView?.url?.absoluteString ?? ""
        let host = URL(string: pageURL)?.host ?? webView?.url?.host ?? ""
        switch type {
        case "permission":
            reply(webView, state: permissionState(host: host))
        case "request":
            request(host: host, webView: webView)
        case "show":
            show(host: host, body: body, pageURL: pageURL, webView: webView)
        case "close":
            if let id = body["id"] as? String, !id.isEmpty {
                WebNotificationCenter.shared.close(id: id)
            }
        default:
            break
        }
    }

    // MARK: - Permission

    private func permissionState(host: String) -> String {
        guard !host.isEmpty else { return "denied" }
        let transient: PermissionDecision? =
            transientAllow.contains(host) ? .allow
            : (transientDeny.contains(host) ? .deny : nil)
        return WebNotificationCore.permissionState(
            rule: store().decision(for: host, type: .notifications),
            transient: transient,
            enabled: WebNotificationSettings.isEnabled)
    }

    private func request(host: String, webView: WKWebView?) {
        guard !host.isEmpty else {
            reply(webView, state: "denied")
            return
        }
        let state = permissionState(host: host)
        if state != "default" {
            reply(webView, state: state)
            return
        }
        // 自动化实例无人点弹窗：没预置规则时直接拒绝，避免 e2e 永久挂起。
        if CommandLine.arguments.contains("--automation") {
            reply(webView, state: "denied")
            return
        }
        WebPermissionPrompts.notifications(host: host, window: webView?.window,
                                           store: store()) { [weak self, weak webView] allowed, remembered in
            guard let self else { return }
            if remembered {
                self.store().set(host: host, type: .notifications,
                                 decision: allowed ? .allow : .deny)
            } else if allowed {
                self.transientAllow.insert(host)
            } else {
                self.transientDeny.insert(host)
            }
            if allowed {
                self.requestSystemAuthorizationIfNeeded()
            }
            self.reply(webView, state: allowed ? "granted" : "denied")
        }
    }

    // MARK: - Show

    private func show(host: String, body: [String: Any], pageURL: String, webView: WKWebView?) {
        guard permissionState(host: host) == "granted" else { return }
        let title = (body["title"] as? String) ?? ""
        let text = (body["body"] as? String) ?? ""
        let tag = (body["tag"] as? String) ?? ""
        let id = (body["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty else { return }
        WebNotificationCenter.shared.show(host: host, title: title, body: text,
                                          tag: tag, url: pageURL, id: id,
                                          tabID: tabID(for: webView))
    }

    private func requestSystemAuthorizationIfNeeded() {
        guard !StorageRoot.isOverridden,
              !CommandLine.arguments.contains("--automation") else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    // MARK: - Helpers

    private func tabID(for webView: WKWebView?) -> String {
        guard let webView,
              let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = manager.tabs.first(where: { $0.browser.webView === webView }) else {
            return ""
        }
        return tab.id.uuidString
    }

    private func store() -> PermissionStore {
        AppState.live?.permissionStore ?? PermissionStore()
    }

    private func reply(_ webView: WKWebView?, state: String) {
        webView?.evaluateJavaScript(
            "window.__desireNotifyResolve && window.__desireNotifyResolve(\(JSString.literal(state)))",
            completionHandler: nil)
    }
}
