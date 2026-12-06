import Foundation

/// 上游代理凭据（v0.8.100）：用户名随设置走，密码只在钥匙串。
///
/// 只有**本地代理链路上游**会用到它（Rust 侧发 Proxy-Authorization / SOCKS5
/// 认证）。WebKit 直连代理时 Network.framework 没有凭据 API——设置页会说明。
nonisolated enum ProxyCredentialsStore {
    static let account = "proxy-upstream-v1"

    static var password: String? {
        KeychainService.readString(account: account)
    }

    static func save(_ password: String) {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete()
        } else {
            KeychainService.write(trimmed, account: account)
        }
    }

    static func delete() {
        KeychainService.delete(account: account)
    }
}
