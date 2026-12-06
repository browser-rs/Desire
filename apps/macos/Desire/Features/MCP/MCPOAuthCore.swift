import Foundation

/// MCP 远程服务器的 OAuth 2.1 纯逻辑（v0.8.99）：元数据解析、授权 URL、过期判定。
/// Foundation-only，进 tests/run.sh。
nonisolated enum MCPOAuthCore {
    struct ProtectedResource: Equatable {
        var authorizationServers: [String]
    }

    struct AuthorizationServer: Equatable {
        var authorizationEndpoint: String
        var tokenEndpoint: String
        var registrationEndpoint: String?
    }

    struct Tokens: Codable, Equatable {
        var accessToken: String
        var refreshToken: String?
        var tokenType: String
        var expiresAt: Date?
        var clientID: String
        /// 刷新时要用（旧记录没有这个键）。
        var tokenEndpoint: String? = nil
    }

    static func protectedResource(from json: [String: Any]) -> ProtectedResource? {
        let servers = (json["authorization_servers"] as? [String] ?? [])
            .filter { !$0.isEmpty }
        guard !servers.isEmpty else { return nil }
        return ProtectedResource(authorizationServers: servers)
    }

    static func authorizationServer(from json: [String: Any]) -> AuthorizationServer? {
        guard let authorization = json["authorization_endpoint"] as? String,
              let token = json["token_endpoint"] as? String,
              !authorization.isEmpty, !token.isEmpty else { return nil }
        return AuthorizationServer(
            authorizationEndpoint: authorization,
            tokenEndpoint: token,
            registrationEndpoint: (json["registration_endpoint"] as? String)
                .flatMap { $0.isEmpty ? nil : $0 })
    }

    /// 从 401 的 `WWW-Authenticate` 里取 `resource_metadata="…"`。
    static func resourceMetadataURL(fromChallenge challenge: String?) -> String? {
        guard let challenge else { return nil }
        let lower = challenge.lowercased()
        guard let range = lower.range(of: "resource_metadata=\"") else { return nil }
        let rest = challenge[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let value = String(rest[..<end])
        return value.isEmpty ? nil : value
    }

    static func authorizationURL(base: String, clientID: String, redirectURI: String,
                                 challenge: String, state: String, resource: String) -> String? {
        guard var components = URLComponents(string: base) else { return nil }
        var items = components.queryItems ?? []
        items += [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "resource", value: resource),
        ]
        components.queryItems = items
        return components.url?.absoluteString
    }

    static func isExpired(_ tokens: Tokens, now: Date = Date()) -> Bool {
        guard let expiresAt = tokens.expiresAt else { return false }
        return expiresAt <= now.addingTimeInterval(30)
    }
}
