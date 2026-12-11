import Combine
import Foundation
import os
import WebKit

@MainActor
class PrivacyModeStore: ObservableObject {
    /// Single canonical instance — BrowserState's webview builder applies
    /// the policy at creation, Settings mutates it live; both must hit the
    /// same object.
    static let shared = PrivacyModeStore()

    @Published var state: PrivacyModeState {
        didSet {
            saveState()
        }
    }

    @Published var cookieAcceptPolicy: CookieAcceptPolicy {
        didSet {
            AppPrefs.defaults.set(cookieAcceptPolicy.rawValue, forKey: "cookieAcceptPolicy")
            applyCookiePolicy()
        }
    }

    /// DiskStore key for the state blob. Also reused as the legacy
    /// UserDefaults key for the one-time migration.
    private let stateKey = "privacyModeState"
    private var registeredWebViews: [WeakWebViewBox] = []
    init() {
        // Load saved state (DiskStore, with one-time legacy migration).
        if let savedState = DiskStore.load(PrivacyModeState.self, key: stateKey) {
            state = savedState
        } else if let data = AppPrefs.defaults.data(forKey: stateKey),
                  let savedState = try? JSONDecoder().decode(PrivacyModeState.self, from: data) {
            state = savedState
            DiskStore.save(savedState, key: stateKey)
            AppPrefs.defaults.removeObject(forKey: stateKey)
        } else {
            state = PrivacyModeState()
        }

        // Load cookie policy (scalar — stays on UserDefaults).
        if let policyRaw = AppPrefs.defaults.string(forKey: "cookieAcceptPolicy"),
           let policy = CookieAcceptPolicy(rawValue: policyRaw) {
            cookieAcceptPolicy = policy
        } else {
            cookieAcceptPolicy = .onlyFromMainDocumentDomain
        }
    }

    private func saveState() {
        DiskStore.save(state, key: stateKey)
    }

    /// Register a WKWebView configuration to apply privacy settings
    func register(_ configuration: WKWebViewConfiguration) {
        applyPrivacySettingsStore(to: configuration)
    }

    /// Registers an OPEN webview so a policy change (didSet →
    /// applyCookiePolicy) reaches already-running pages, not just new tabs.
    func registerWebView(_ webView: WKWebView) {
        registeredWebViews.append(WeakWebViewBox(webView: webView))
        webView.configuration.websiteDataStore.httpCookieStore.setCookiePolicy(cookiePolicyForWKWebView())
    }

    /// Apply privacy settings to a WKWebView configuration
    func applyPrivacySettingsStore(to configuration: WKWebViewConfiguration) {
        // Apply cookie policy
        configuration.websiteDataStore.httpCookieStore.setCookiePolicy(cookiePolicyForWKWebView())


        // Apply tracking prevention
        if state.preventCrossSiteTracking {
            // This is handled by ContentBlockerStore's tracking rules
        }

        // Apply WebRTC settings
        if state.disableWebRTC {
            // Disable WebRTC by preventing peer connection
            let script = WKUserScript(
                source: """
                (function() {
                    ["RTCPeerConnection", "webkitRTCPeerConnection",
                     "RTCDataChannel"].forEach(function(name) {
                        try { Object.defineProperty(window, name,
                              { value: undefined, configurable: false }); }
                        catch (e) { window[name] = undefined; }
                    });
                })();
                """,
                injectionTime: .atDocumentStart,
                // v0.9.16 ①-3：iframe 也要覆盖（主框架单注可绕过）。
                forMainFrameOnly: false
            )
            configuration.userContentController.addUserScript(script)
        }
    }

    /// Convert CookieAcceptPolicy to WKHTTPCookieStore policy
    private func cookiePolicyForWKWebView() -> WKHTTPCookieStore.CookiePolicy {
        // WKHTTPCookieStore.CookiePolicy 只有 allow/disallow；WebKit 本身默认
        // 阻止第三方 Cookie，所以 `.onlyFromMainDocumentDomain` 与 `.always`
        // 对第三方都不放行。设置页文案必须如实说明这一点。
        switch cookieAcceptPolicy {
        case .always:
            return .allow
        case .never:
            return .disallow
        case .onlyFromMainDocumentDomain:
            // 第三方由 WebKit 默认拦截；这里只允许第一方 Cookie。
            return .allow
        }
    }

    /// Apply cookie policy to all registered web views
    private func applyCookiePolicy() {
        registeredWebViews.removeAll { $0.webView == nil }
        for box in registeredWebViews {
            guard let webView = box.webView else { continue }
            webView.configuration.websiteDataStore.httpCookieStore.setCookiePolicy(cookiePolicyForWKWebView())
        }
    }

    /// Create a non-persistent data store for privacy/incognito tabs
    static func createIncognitoDataStore() -> WKWebsiteDataStore {
        return WKWebsiteDataStore.nonPersistent()
    }

    /// Clear all privacy-sensitive data
    func clearPrivacyData() {
        let types: Set<String> = [
            WKWebsiteDataTypeCookies,
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeSessionStorage,
            WKWebsiteDataTypeIndexedDBDatabases,
            WKWebsiteDataTypeWebSQLDatabases
        ]

        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
            Log.privacy.info("privacy data cleared")
        }
    }

    /// Enable or disable privacy mode
    func togglePrivacyMode() {
        state.isEnabled.toggle()
    }
}

private final class WeakWebViewBox {
    weak var webView: WKWebView?
    init(webView: WKWebView) {
        self.webView = webView
    }
}
