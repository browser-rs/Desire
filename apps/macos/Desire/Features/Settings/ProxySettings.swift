import Foundation

/// **应用内代理**（v0.8.95 件 9，Foundation-only 进 tests/run.sh）。
///
/// 一份设置同时喂两条网络栈：网页侧 `WKWebsiteDataStore.proxyConfigurations`
/// （`ProxyEnvironment`/`ProxyWebStores`）与应用侧 `URLSession` 的
/// `connectionProxyDictionary`。局域网远程控制与媒体导出保持直连（那两处
/// 刻意绕过系统代理，见代码注释）。
nonisolated struct ProxySettings: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        /// HTTP CONNECT（WKWebView 的 `httpCONNECTProxy`）。
        case http
        case socks5
    }

    var enabled: Bool = false
    var kind: Kind = .http
    var host: String = ""
    var port: Int = 0
    /// 上游代理用户名（v0.8.100；密码在钥匙串，不进偏好文件）。
    var username: String? = nil

    var trimmedHost: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isValid: Bool {
        enabled && !trimmedHost.isEmpty && (1...65535).contains(port)
    }

    /// `URLSessionConfiguration.connectionProxyDictionary`（键是 CFNetwork 的
    /// 公开字符串；纯逻辑，harness 断言键值）。
    var sessionProxyDictionary: [AnyHashable: Any] {
        let h = trimmedHost
        switch kind {
        case .http:
            return ["HTTPEnable": 1, "HTTPProxy": h, "HTTPPort": port,
                    "HTTPSEnable": 1, "HTTPSProxy": h, "HTTPSPort": port]
        case .socks5:
            return ["SOCKSEnable": 1, "SOCKSProxy": h, "SOCKSPort": port]
        }
    }

    /// ffmpeg 只认小写的 `http_proxy`/`https_proxy` 环境变量（SOCKS 用 socks5://）。
    var ffmpegEnvironment: [String: String] {
        guard isValid else { return [:] }
        let url: String
        switch kind {
        case .http: url = "http://\(trimmedHost):\(port)"
        case .socks5: url = "socks5://\(trimmedHost):\(port)"
        }
        return ["http_proxy": url, "https_proxy": url]
    }
}
