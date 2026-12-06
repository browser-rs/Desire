import AuthenticationServices
import CryptoKit
import Foundation

/// MCP 远程服务器的 OAuth 2.1 客户端（v0.8.99）。
///
/// 流程：401 → 受保护资源元数据（RFC 9728）→ 授权服务器元数据（RFC 8414）→
/// 动态客户端注册（RFC 7591）→ PKCE S256 → `ASWebAuthenticationSession` →
/// 换 token → 存钥匙串。交互式登录需要用户点按；桥提供 start/complete 供测试。
@MainActor
final class MCPOAuthClient: NSObject {
    static let shared = MCPOAuthClient()

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Pending {
        let verifier: String
        let state: String
        let redirectURI: String
        let clientID: String
        let tokenEndpoint: String
        let resource: String
    }

    static let redirectURI = "desire-mcp://oauth"
    static let callbackScheme = "desire-mcp"

    private var pending: [UUID: Pending] = [:]
    private var session: ASWebAuthenticationSession?

    /// 发现 + 动态注册 + PKCE；返回要打开的授权 URL（不弹系统浏览器）。
    func start(server: MCPServer) async throws -> URL {
        guard let endpoint = URL(string: server.url) else {
            throw Failure(message: "Invalid MCP endpoint")
        }
        let metadataURL = try await resourceMetadataURL(endpoint: endpoint)
        let resourceJSON = try await fetchJSON(metadataURL)
        guard let resource = MCPOAuthCore.protectedResource(from: resourceJSON),
              let issuer = resource.authorizationServers.first,
              let issuerURL = URL(string: issuer) else {
            throw Failure(message: "No authorization server in the protected-resource metadata")
        }
        let asJSON = try await authorizationServerMetadata(issuer: issuerURL)
        guard let authorizationServer = MCPOAuthCore.authorizationServer(from: asJSON) else {
            throw Failure(message: "Authorization server metadata is incomplete")
        }
        let clientID: String
        if let registration = authorizationServer.registrationEndpoint,
           let registrationURL = URL(string: registration) {
            clientID = try await registerClient(at: registrationURL)
        } else {
            throw Failure(message: "The authorization server does not support dynamic registration")
        }
        let verifier = Self.randomVerifier()
        let challenge = Self.challenge(for: verifier)
        let state = UUID().uuidString
        guard let url = MCPOAuthCore.authorizationURL(
            base: authorizationServer.authorizationEndpoint,
            clientID: clientID,
            redirectURI: Self.redirectURI,
            challenge: challenge,
            state: state,
            resource: server.url) else {
            throw Failure(message: "Could not build the authorization URL")
        }
        pending[server.id] = Pending(
            verifier: verifier, state: state, redirectURI: Self.redirectURI,
            clientID: clientID, tokenEndpoint: authorizationServer.tokenEndpoint,
            resource: server.url)
        guard let authorizationURL = URL(string: url) else {
            throw Failure(message: "Could not build the authorization URL")
        }
        return authorizationURL
    }

    /// 用授权码换 token（桥的测试钩子与交互式回调共用）。
    func complete(server: MCPServer, code: String, state: String) async throws -> MCPOAuthCore.Tokens {
        guard let flow = pending[server.id] else {
            throw Failure(message: "No pending OAuth flow; start one first")
        }
        guard state == flow.state else {
            throw Failure(message: "OAuth state mismatch")
        }
        let json = try await postForm(flow.tokenEndpoint, fields: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": flow.redirectURI,
            "client_id": flow.clientID,
            "code_verifier": flow.verifier,
            "resource": flow.resource,
        ])
        let tokens = try Self.tokens(from: json, clientID: flow.clientID,
                                     tokenEndpoint: flow.tokenEndpoint)
        pending[server.id] = nil
        return tokens
    }

    func refresh(server: MCPServer, tokens: MCPOAuthCore.Tokens) async throws -> MCPOAuthCore.Tokens {
        guard let refreshToken = tokens.refreshToken else {
            throw Failure(message: "No refresh token")
        }
        guard let tokenURL = pending[server.id]?.tokenEndpoint ?? tokens.tokenEndpoint else {
            throw Failure(message: "No token endpoint for refresh")
        }
        let json = try await postForm(tokenURL, fields: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": tokens.clientID,
            "resource": server.url,
        ])
        return try Self.tokens(from: json, clientID: tokens.clientID,
                               tokenEndpoint: tokenURL, fallbackRefresh: refreshToken)
    }

    /// 交互式登录（设置页按钮）：start → ASWebAuthenticationSession → complete。
    func authorizeInteractively(server: MCPServer) async throws -> MCPOAuthCore.Tokens {
        let url = try await start(server: server)
        let callback = try await present(url)
        return try await complete(server: server, code: callback.code, state: callback.state)
    }

    func signOut(serverID: UUID) {
        pending[serverID] = nil
        MCPOAuthStore.delete(serverID)
    }

    // MARK: - Discovery

    private func resourceMetadataURL(endpoint: URL) async throws -> URL {
        // 先无授权探测一次，优先用 401 的 resource_metadata 指向的地址。
        var probe = URLRequest(url: endpoint)
        probe.httpMethod = "POST"
        probe.timeoutInterval = 10
        probe.setValue("application/json", forHTTPHeaderField: "Content-Type")
        probe.httpBody = try? JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 0, "method": "initialize",
            "params": ["protocolVersion": "2025-06-18", "capabilities": [String: Any](),
                       "clientInfo": ["name": "Desire", "version": "0.1"]],
        ])
        if let (_, response) = try? await URLSession.shared.data(for: probe),
           let http = response as? HTTPURLResponse,
           let challenge = http.value(forHTTPHeaderField: "WWW-Authenticate"),
           let raw = MCPOAuthCore.resourceMetadataURL(fromChallenge: challenge),
           let url = URL(string: raw) {
            return url
        }
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw Failure(message: "Invalid MCP endpoint")
        }
        components.path = "/.well-known/oauth-protected-resource"
        components.query = nil
        guard let url = components.url else {
            throw Failure(message: "Could not build the resource metadata URL")
        }
        return url
    }

    private func authorizationServerMetadata(issuer: URL) async throws -> [String: Any] {
        var candidates: [URL] = []
        if var components = URLComponents(url: issuer, resolvingAgainstBaseURL: false) {
            components.path = "/.well-known/oauth-authorization-server"
            components.query = nil
            if let url = components.url { candidates.append(url) }
            components.path = "/.well-known/openid-configuration"
            if let url = components.url { candidates.append(url) }
        }
        for candidate in candidates {
            if let json = try? await fetchJSON(candidate) {
                return json
            }
        }
        throw Failure(message: "Could not fetch authorization server metadata")
    }

    private func registerClient(at url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_name": "Desire",
            "redirect_uris": [Self.redirectURI],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let clientID = json["client_id"] as? String, !clientID.isEmpty else {
            throw Failure(message: "Dynamic client registration failed")
        }
        return clientID
    }

    // MARK: - HTTP + tokens

    private func fetchJSON(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "Metadata request failed: \(url.absoluteString)")
        }
        return json
    }

    private func postForm(_ endpoint: String, fields: [String: String]) async throws -> [String: Any] {
        guard let url = URL(string: endpoint) else {
            throw Failure(message: "Invalid token endpoint")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = fields
            .map { "\(Self.formEscape($0.key))=\(Self.formEscape($0.value))" }
            .sorted()
            .joined(separator: "&")
        request.httpBody = Data(body.utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "Token request failed")
        }
        return json
    }

    private static func tokens(from json: [String: Any], clientID: String,
                               tokenEndpoint: String,
                               fallbackRefresh: String? = nil) throws -> MCPOAuthCore.Tokens {
        guard let access = json["access_token"] as? String, !access.isEmpty else {
            throw Failure(message: "Token response has no access_token")
        }
        let expiresIn = (json["expires_in"] as? NSNumber)?.doubleValue
        return MCPOAuthCore.Tokens(
            accessToken: access,
            refreshToken: (json["refresh_token"] as? String) ?? fallbackRefresh,
            tokenType: (json["token_type"] as? String) ?? "Bearer",
            expiresAt: expiresIn.map { Date().addingTimeInterval($0) },
            clientID: clientID,
            tokenEndpoint: tokenEndpoint)
    }

    // MARK: - PKCE + presentation

    private static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }

    private static func formEscape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func present(_ url: URL) async throws -> (code: String, state: String) {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url, callbackURLScheme: Self.callbackScheme) { [weak self] callback, error in
                self?.session = nil
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let callback,
                      let components = URLComponents(url: callback, resolvingAgainstBaseURL: false) else {
                    continuation.resume(throwing: Failure(message: "OAuth callback was empty"))
                    return
                }
                let items = components.queryItems ?? []
                if let failure = items.first(where: { $0.name == "error" })?.value {
                    let description = items.first(where: { $0.name == "error_description" })?.value
                    continuation.resume(throwing: Failure(message: description ?? failure))
                    return
                }
                guard let code = items.first(where: { $0.name == "code" })?.value else {
                    continuation.resume(throwing: Failure(message: "OAuth callback had no code"))
                    return
                }
                let state = items.first(where: { $0.name == "state" })?.value ?? ""
                continuation.resume(returning: (code, state))
            }
            session.presentationContextProvider = PresentationContext.shared
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            guard session.start() else {
                self.session = nil
                continuation.resume(throwing: Failure(message: "Could not start the sign-in session"))
                return
            }
        }
    }

    private final class PresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
        static let shared = PresentationContext()
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            NSApp.keyWindow ?? NSApp.mainWindow ?? ASPresentationAnchor()
        }
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
