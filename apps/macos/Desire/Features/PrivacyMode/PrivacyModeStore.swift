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
                    // v0.9.17 ①-2：媒体捕获也拦（摄像头/麦克风/屏幕共享）。
                    // 顶层框架的 navigator.mediaDevices 可能在脚本执行时还没挂载，
                    // 且可能是按访问新建的对象；在 Navigator.prototype 的 getter 上
                    // 补丁每次取到的对象（不可配置，页面删不掉）。仍是 JS 层，
                    // 不是网络层 kill switch。
                    function denied() {
                        return Promise.reject(new DOMException(
                            "WebRTC is disabled in Desire", "NotAllowedError"));
                    }
                    function patchDevices(devices) {
                        if (!devices) return;
                        ["getUserMedia", "getDisplayMedia"].forEach(function(name) {
                            try {
                                if (!Object.prototype.hasOwnProperty.call(devices, name)) {
                                    Object.defineProperty(devices, name, {
                                        value: denied, configurable: false, writable: false
                                    });
                                }
                            } catch (e) {}
                        });
                        try {
                            if (!Object.prototype.hasOwnProperty.call(devices, "enumerateDevices")) {
                                Object.defineProperty(devices, "enumerateDevices", {
                                    value: function () { return Promise.resolve([]); },
                                    configurable: false, writable: false
                                });
                            }
                        } catch (e) {}
                    }
                    try {
                        var proto = Object.getPrototypeOf(navigator);
                        var desc = Object.getOwnPropertyDescriptor(proto, "mediaDevices");
                        if (desc && desc.get) {
                            Object.defineProperty(proto, "mediaDevices", {
                                configurable: false,
                                get: function () {
                                    var devices = desc.get.call(this);
                                    patchDevices(devices);
                                    return devices;
                                }
                            });
                        }
                    } catch (e) {}
                    try { patchDevices(navigator.mediaDevices); } catch (e) {}
                    try {
                        if (navigator.getUserMedia) {
                            Object.defineProperty(navigator, "getUserMedia", {
                                value: function (constraints, success, error) {
                                    if (error) error(new DOMException(
                                        "WebRTC is disabled in Desire", "NotAllowedError"));
                                },
                                configurable: false, writable: false
                            });
                        }
                    } catch (e) {}
                })();
                """,
                injectionTime: .atDocumentStart,
                // v0.9.16 ①-3：iframe 也要覆盖（主框架单注可绕过）。
                forMainFrameOnly: false
            )
            configuration.userContentController.addUserScript(script)
            // v0.9.17 ①-2：主框架在 documentStart 时 navigator.mediaDevices 可能
            // 尚未挂载（实测主框架漏拦、iframe 拦到）；文档结束时再补一次。
            configuration.userContentController.addUserScript(WKUserScript(
                source: script.source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false))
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
