import Foundation
import SwiftUI
import WebKit

/// Maps raw `URLError` codes to the human-friendly strings Desire shows in
/// the inline error page. We don't just print `error.localizedDescription`
/// because Apple's stock strings are sometimes too terse to be useful, and
/// because the user explicitly reported that the bare "TLS错误导致安全连接失败"
/// is unhelpful — they need to know *what* to try next.
enum BrowserErrorTranslator {
    /// Title for the error page (e.g. "Cannot Load Page").
    static func title(for error: Error) -> String {
        guard let urlError = error as? URLError else { return String(localized: "Cannot Load Page") }
        switch urlError.code {
        case .serverCertificateUntrusted,
             .secureConnectionFailed,
             .clientCertificateRequired:
            return String(localized: "Secure Connection Failed")
        case .notConnectedToInternet,
             .networkConnectionLost,
             .dataNotAllowed,
             .internationalRoamingOff:
            return String(localized: "No Internet Connection")
        case .timedOut,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed:
            return String(localized: "Server Unreachable")
        case .fileDoesNotExist,
             .fileIsDirectory,
             .noPermissionsToReadFile:
            return String(localized: "File Not Found")
        case .cancelled:
            // `.cancelled` fires every time the user navigates away (back,
            // forward, address-bar load), so it's not really an error —
            // don't show a page for it.
            return ""
        default:
            return String(localized: "Cannot Load Page")
        }
    }

    /// Body text — explains what happened and what to try.
    static func message(for error: Error) -> String {
        let base = error.localizedDescription
        guard let urlError = error as? URLError else { return base }
        switch urlError.code {
        case .serverCertificateUntrusted:
            return String(localized: "The site's certificate is not trusted by macOS. This often means your system clock is wrong, or a corporate / security product is intercepting the connection. Check Date & Time in System Settings, then reload.")
        case .secureConnectionFailed:
            return String(localized: "macOS could not complete the TLS handshake. Common causes: incorrect system date/time, outdated root certificates (run Software Update), or a firewall/VPN rewriting TLS. Try reloading in a few seconds.")
        case .clientCertificateRequired,
             .clientCertificateRejected:
            return String(localized: "The site requires a client certificate. Open Settings → Privacy → Certificates to manage installed client certs.")
        case .notConnectedToInternet,
             .dataNotAllowed,
             .networkConnectionLost,
             .internationalRoamingOff:
            return String(localized: "Desire can't reach the network. Check that Wi-Fi or Ethernet is on, and that no app is in Airplane Mode.")
        case .timedOut,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed:
            return String(localized: "The server didn't respond. The site may be down, or a firewall is blocking the connection. Try reloading, or open the same URL in Safari to test.")
        case .fileDoesNotExist,
             .fileIsDirectory,
             .noPermissionsToReadFile:
            // 拖入/地址栏打开的本地文件被移动、删除或改名后刷新的场景。
            return String(localized: "The local file doesn't exist (or can't be read). It may have been moved, renamed, or deleted since it was opened.")
        default:
            return base
        }
    }

    /// SF Symbol to render next to the title.
    static func symbol(for error: Error) -> String {
        guard let urlError = error as? URLError else { return "exclamationmark.triangle" }
        switch urlError.code {
        case .serverCertificateUntrusted,
             .secureConnectionFailed,
             .clientCertificateRequired:
            return "lock.trianglebadge.exclamationmark"
        case .notConnectedToInternet,
             .networkConnectionLost,
             .dataNotAllowed,
             .internationalRoamingOff:
            return "wifi.slash"
        case .timedOut,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed:
            return "antenna.radiowaves.left.and.right.slash"
        case .fileDoesNotExist,
             .fileIsDirectory,
             .noPermissionsToReadFile:
            return "doc.questionmark"
        default:
            return "exclamationmark.triangle"
        }
    }
}

struct ErrorPageView: View {
    let error: Error
    let tab: Tab

    @ViewBuilder
    var body: some View {
        if let warning = error as? PhishingWarning {
            // 钓鱼警告页（v0.8.92 件 5）：三动作与错误页不同，也不给"重新载入 / 在 Safari 打开"。
            SafeBrowsingWarningView(warning: warning) {
                // 返回上一页；没有上一页（新标签页直接输入网址）就回新标签页。
                tab.browser.lastError = nil
                if tab.browser.webView.canGoBack {
                    tab.browser.webView.goBack()
                } else if let destination = InternalPages.parse("desire://newtab") {
                    InternalPages.open(destination, in: tab)
                }
            } onProceed: {
                SafeBrowsingStore.shared.proceed(with: warning)
                tab.browser.lastError = nil
                tab.urlString = warning.url.absoluteString
                tab.browser.webView.load(URLRequest(url: warning.url))
            }
        } else {
            genericBody
        }
    }

    private var genericBody: some View {
        VStack(spacing: 16) {
            Image(systemName: BrowserErrorTranslator.symbol(for: error))
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text(BrowserErrorTranslator.title(for: error))
                .font(.title2)

            Text(BrowserErrorTranslator.message(for: error))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(6)
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)

            // 严格 HTTPS-only（v0.8.80）：升级失败没有自动回退——明说原因，
            // 并给一个显式的"继续访问"按钮（不替用户做降级决定）。
            if let insecure = tab.browser.insecureFallbackURL {
                Text(String(localized: "HTTPS-Only mode blocked the fallback to the insecure HTTP address."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Continue to the HTTP address")) {
                    tab.browser.lastError = nil
                    // 不清 insecureFallbackURL：导航策略靠它识别"这一次不升级"，
                    // 页面加载成功后由 didFinish 清空。
                    tab.browser.webView.load(URLRequest(url: insecure))
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 12) {
                Button("Reload") {
                    tab.browser.lastError = nil
                    tab.browser.insecureFallbackURL = nil
                    if let url = URL(string: tab.urlString) {
                        tab.browser.webView.load(URLRequest(url: url))
                    }
                }
                .buttonStyle(.borderedProminent)

                // 返回上一页：跳转链中途失败的场景（验证/重定向链），
                // 只有 Reload 会把用户钉死在错误页。
                if !tab.browser.webView.backForwardList.backList.isEmpty {
                    Button("Go Back") {
                        tab.browser.lastError = nil
                        tab.browser.webView.goBack()
                    }
                    .buttonStyle(.bordered)
                }

                Button("Open in Safari") {
                    if let url = URL(string: tab.urlString) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
