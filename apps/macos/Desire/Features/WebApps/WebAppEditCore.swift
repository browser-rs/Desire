import Foundation

/// Validation for editing an existing Web App's display name and start URL.
nonisolated enum WebAppEditFailure: Error, Equatable, Sendable {
    case notFound
    case invalidURL
    case duplicateURL

    var code: String {
        switch self {
        case .notFound: return "webapp-not-found"
        case .invalidURL: return "invalid-url"
        case .duplicateURL: return "duplicate-url"
        }
    }

    var message: String {
        switch self {
        case .notFound: return String(localized: "This Web App no longer exists.")
        case .invalidURL: return String(localized: "Enter a valid http(s) URL.")
        case .duplicateURL: return String(localized: "Another Web App already uses this URL.")
        }
    }
}

nonisolated enum WebAppEditCore {
    struct Draft: Equatable, Sendable {
        var name: String
        var startURL: String
        var host: String
    }

    static func normalized(name: String?, urlString: String) -> Result<Draft, WebAppEditFailure> {
        var raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .failure(.invalidURL) }
        if !raw.contains("://") { raw = "https://" + raw }
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return .failure(.invalidURL)
        }
        let trimmedName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(Draft(name: trimmedName.isEmpty ? host : trimmedName,
                              startURL: url.absoluteString,
                              host: host))
    }

    /// True when changing to `newStartURL` invalidates the cached manifest snapshot/icon.
    static func manifestMustReset(previousHost: String, previousStartURL: String,
                                  previousScope: String?, newStartURL: String) -> Bool {
        guard let old = URL(string: previousStartURL),
              let new = URL(string: newStartURL) else { return true }
        if old.scheme?.lowercased() != new.scheme?.lowercased()
            || old.host?.lowercased() != new.host?.lowercased()
            || old.port != new.port {
            return true
        }
        guard let previousScope, let scope = URL(string: previousScope) else { return false }
        return !(WebAppManifestCore.isSameOrigin(new, scope)
            && WebAppManifestCore.path(scope: scope, contains: new))
    }
}
