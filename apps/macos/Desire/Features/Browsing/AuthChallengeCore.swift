import Foundation

/// HTTP 认证质询策略（v0.9.19 ①-2，纯逻辑进 harness）。
///
/// 此前非证书质询一律 `.performDefaultHandling`：Basic/Digest 站点（路由器、
/// 内网 Git、NAS、预发环境）直接显示 401 错误页，用户没有输入账号密码的机会。
nonisolated enum AuthChallengeCore {
    enum Method: String, Equatable {
        case httpBasic = "NSURLAuthenticationMethodHTTPBasic"
        case httpDigest = "NSURLAuthenticationMethodHTTPDigest"
        case ntlm = "NSURLAuthenticationMethodNTLM"
        case serverTrust = "NSURLAuthenticationMethodServerTrust"
        case clientCertificate = "NSURLAuthenticationMethodClientCertificate"
        case other
    }

    enum Decision: Equatable {
        /// 弹账号密码栏（同一保护空间只弹一次，子资源挑战共用一次输入）。
        case prompt
        /// 用会话里已缓存的凭据直接重试。
        case useCached
        /// 交给系统默认处理（证书 / 客户端证书 / NTLM / 未知）。
        case defaultHandling
    }

    static func method(_ raw: String) -> Method {
        Method(rawValue: raw) ?? .other
    }

    static func decision(method raw: String, hasCachedCredential: Bool) -> Decision {
        switch method(raw) {
        case .httpBasic, .httpDigest:
            return hasCachedCredential ? .useCached : .prompt
        case .ntlm:
            // NTLM 要域凭据/Kerberos，系统面板比自制栏可靠——保持默认处理。
            return .defaultHandling
        case .serverTrust, .clientCertificate, .other:
            return .defaultHandling
        }
    }
}
