import Foundation

nonisolated enum PromotionSessionCore {
    /// Exact web origin; non-TLS HTTP is allowed only on loopback fixtures/local forums.
    static func origin(_ raw: String) -> String? {
        guard let c = URLComponents(string: raw),
              let scheme = c.scheme?.lowercased(), let host = c.host?.lowercased(),
              !host.isEmpty, c.user == nil, c.password == nil,
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)),
              c.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        let defaultPort = scheme == "https" ? 443 : 80
        let bracketed = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return "\(scheme)://\(bracketed)" + (c.port.flatMap { $0 == defaultPort ? nil : ":\($0)" } ?? "")
    }

    static func validationError(composerURL: String, selector: String,
                                attribute: String?, identity: String) -> String? {
        guard composerURL.count <= 2048, origin(composerURL) != nil else { return "invalid-composer-origin" }
        guard !selector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              selector.count <= 500 else { return "invalid-identity-selector" }
        if let attribute, !attribute.isEmpty,
           attribute.range(of: "^[A-Za-z_][-A-Za-z0-9_:.]*$", options: .regularExpression) == nil {
            return "invalid-identity-attribute"
        }
        guard !identity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              identity.count <= 256 else { return "invalid-expected-identity" }
        return nil
    }

    static func sameOrigin(_ first: String, _ second: String) -> Bool {
        guard let a = origin(first), let b = origin(second) else { return false }
        return a == b
    }

    static func samePlatform(_ first: String, _ second: String) -> Bool {
        first.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            == second.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
