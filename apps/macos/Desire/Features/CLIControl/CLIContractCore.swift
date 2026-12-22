import CryptoKit
import Darwin
import Foundation
import Security

/// `desire` CLI 与 app 共享的无业务核心（v0.9.47 B-21）。
/// Foundation-only：同时编进 app target（经同步组）与 CLI helper（脚本编译）。
nonisolated enum CLIContractCore {
    static let schemaVersion = 1
    static let capabilitySchemaVersion = 2
    static let guideResourcePath = "Contents/Resources/CLI/desire-skill.md"
    static let preferenceKey = "cli.control.enabled"
    static let maxRequestBytes = 16 * 1024
    static let maxResponseBytes = 256 * 1024
    static let maxQueryCharacters = 2048
    static let toolVersion = "0.1"

    /// 与 `InternalPageKind.all` 对齐的安全内置页白名单（不含 task/webapp 等副作用入口）。
    static let allowedInternalPages: [String] = [
        "tools", "apidebug", "videopro", "books", "about", "newtab", "settings",
        "history", "bookmarks", "downloads", "passwords", "plugins", "agent",
        "whiteboard", "whatsnew", "search", "sync", "research", "artifacts",
        "performance", "capabilities",
    ]

    struct Capability: Equatable, Sendable {
        let name: String
        let usage: String
        let summary: String
        let requiresControl: Bool
        let launchesApp: Bool
    }

    /// 只读命令/能力 schema（v0.9.50 B-23）：不读 socket/token/页面，供 help --json 使用。
    static let capabilities: [Capability] = [
        Capability(name: "open", usage: "desire open <url|path>",
                   summary: "Open a URL or existing local file in Desire.",
                   requiresControl: false, launchesApp: true),
        Capability(name: "search", usage: "desire search <query...>",
                   summary: "Open Desire search with the given query.",
                   requiresControl: false, launchesApp: true),
        Capability(name: "internal", usage: "desire internal <page>",
                   summary: "Open an allowlisted built-in desire:// page.",
                   requiresControl: false, launchesApp: true),
        Capability(name: "status", usage: "desire status [--json]",
                   summary: "Report app and optional local-control status.",
                   requiresControl: false, launchesApp: false),
        Capability(name: "tabs", usage: "desire tabs [--json]",
                   summary: "List windows and tabs through opt-in local control.",
                   requiresControl: true, launchesApp: false),
        Capability(name: "navigate", usage: "desire navigate <url|path> [--tab <uuid>] [--window <session-key>] [--json]",
                   summary: "Navigate a tab through opt-in local control.",
                   requiresControl: true, launchesApp: false),
        Capability(name: "install-cli", usage: "desire install-cli [--dir <dir>] [--force] [--json]",
                   summary: "Create or repair the desire symlink without changing PATH.",
                   requiresControl: false, launchesApp: false),
        Capability(name: "version", usage: "desire version [--json]",
                   summary: "Print CLI/app version and build metadata.",
                   requiresControl: false, launchesApp: false),
        Capability(name: "skill", usage: "desire skill [--json]",
                   summary: "Print the bundled version-matched CLI guide or JSON metadata.",
                   requiresControl: false, launchesApp: false),
        Capability(name: "help", usage: "desire help [--json]",
                   summary: "Print human usage or this read-only capability schema.",
                   requiresControl: false, launchesApp: false),
    ]

    struct ControlPaths: Equatable {
        var dataDirectory: URL
        var tokenDirectory: URL
        var tokenURL: URL
        var socketDirectory: URL
        var socketURL: URL
    }

    struct Request: Codable, Equatable {
        var v: Int
        var token: String
        var command: String
        var params: [String: String]?

        init(v: Int = CLIContractCore.schemaVersion,
             token: String,
             command: String,
             params: [String: String]? = nil) {
            self.v = v
            self.token = token
            self.command = command
            self.params = params
        }
    }

    enum Failure: Error, Equatable {
        case usage(String)
        case invalidURL
        case invalidQuery
        case appNotFound
        case controlDisabled
        case controlUnreachable
        case unauthorized
        case tabNotFound
        case noActiveWindow
        case navigateFailed(String)
        case installConflict(String)
        case guideMissing
        case io(String)
    }

    static func exitCode(for failure: Failure) -> Int32 {
        switch failure {
        case .usage: return 2
        case .appNotFound, .invalidURL, .invalidQuery, .navigateFailed, .guideMissing, .io: return 1
        case .controlUnreachable: return 3
        case .controlDisabled, .unauthorized: return 4
        case .tabNotFound, .noActiveWindow, .installConflict: return 5
        }
    }

    static func code(for failure: Failure) -> String {
        switch failure {
        case .usage: return "usage"
        case .invalidURL: return "invalid-url"
        case .invalidQuery: return "invalid-query"
        case .appNotFound: return "app-not-found"
        case .controlDisabled: return "control-disabled"
        case .controlUnreachable: return "control-unreachable"
        case .unauthorized: return "unauthorized"
        case .tabNotFound: return "tab-not-found"
        case .noActiveWindow: return "no-active-window"
        case .navigateFailed: return "navigate-failed"
        case .installConflict: return "install-conflict"
        case .guideMissing: return "guide-missing"
        case .io: return "io-error"
        }
    }

    static func message(for failure: Failure) -> String {
        switch failure {
        case .usage(let message): return message.isEmpty ? "invalid usage — run 'desire --help'" : message
        case .invalidURL: return "open needs an http(s) URL, existing file path, or local file"
        case .invalidQuery: return "search needs a non-empty query (max \(maxQueryCharacters) characters)"
        case .appNotFound: return "desire CLI is not inside a Desire.app bundle (install-cli creates a symlink to the bundled binary)"
        case .controlDisabled: return "local control is disabled — enable it in Desire Settings → General → Command Line"
        case .controlUnreachable: return "Desire app is not running or its local control socket is unavailable"
        case .unauthorized: return "local control rejected the token — rotate it in Settings → General → Command Line"
        case .tabNotFound: return "no tab matches that id"
        case .noActiveWindow: return "no active Desire window/tab"
        case .navigateFailed(let detail): return detail.isEmpty ? "navigation failed" : detail
        case .installConflict(let path): return "\(path) already exists and is not a desire symlink; pass --force to replace it"
        case .guideMissing: return "the bundled CLI guide is missing — reinstall Desire or update the helper"
        case .io(let detail): return detail.isEmpty ? "I/O failed" : detail
        }
    }

    // MARK: - Paths / token

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func shortHash(_ value: String) -> String {
        String(sha256Hex(Data(value.utf8)).prefix(16))
    }

    static func paths(bundleID: String, dataDir: URL, uid: uid_t = getuid()) -> ControlPaths {
        let normalized = dataDir.standardizedFileURL
        let tokenDir = normalized.appendingPathComponent("cli", isDirectory: true)
        let tokenName = shortHash(bundleID) + ".token"
        let socketDir = URL(fileURLWithPath: "/tmp/desire-cli-\(uid)", isDirectory: true)
        let socketKey = shortHash(bundleID + "|" + normalized.path)
        return ControlPaths(
            dataDirectory: normalized,
            tokenDirectory: tokenDir,
            tokenURL: tokenDir.appendingPathComponent(tokenName, isDirectory: false),
            socketDirectory: socketDir,
            socketURL: socketDir.appendingPathComponent(socketKey + ".sock", isDirectory: false))
    }

    static func generateToken() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return nil
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8)
        let y = Array(b.utf8)
        guard !x.isEmpty, x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    static func readToken(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let raw = String(data: data, encoding: .utf8) else { return nil }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    // MARK: - Bundled guide (v0.9.50 B-23)

    static func guideURL(forAppBundle appBundleURL: URL) -> URL {
        appBundleURL.appendingPathComponent(guideResourcePath, isDirectory: false)
    }

    static func readGuide(forAppBundle appBundleURL: URL) -> Data? {
        let url = guideURL(forAppBundle: appBundleURL)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: - Input validation / deep links

    static func hasControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }

    static func normalizedQuery(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= maxQueryCharacters,
              !hasControlCharacters(trimmed) else { return nil }
        return trimmed
    }

    static func searchLink(query raw: String) -> URL? {
        guard let query = normalizedQuery(raw) else { return nil }
        var components = URLComponents()
        components.scheme = "desire"
        components.host = "cli"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url
    }

    static func searchQuery(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "desire",
              url.host?.lowercased() == "cli",
              url.path == "/search" || url.path == "/search/",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = components.queryItems?.first(where: { $0.name == "q" })?.value
        else { return nil }
        return normalizedQuery(raw)
    }

    static func openURL(from raw: String) -> Result<URL, Failure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !hasControlCharacters(trimmed) else { return .failure(.invalidURL) }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") {
            let expanded = (trimmed as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir),
                  !isDir.boolValue else { return .failure(.invalidURL) }
            return .success(URL(fileURLWithPath: expanded, isDirectory: false))
        }
        let candidate: String
        if let scheme = URLComponents(string: trimmed)?.scheme, !scheme.isEmpty {
            candidate = trimmed
        } else {
            guard !trimmed.contains(" ") else { return .failure(.invalidURL) }
            candidate = "https://" + trimmed
        }
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              let url = components.url else { return .failure(.invalidURL) }
        return .success(url)
    }

    static func internalLink(page raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard allowedInternalPages.contains(trimmed) else { return nil }
        return URL(string: "desire://" + trimmed)
    }

    // MARK: - JSON line / symlink install

    static func encodeLine(_ object: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.sortedKeys]) else { return nil }
        return data + Data([0x0A])
    }

    static func encodeRequest(_ request: Request) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(request) else { return nil }
        return data + Data([0x0A])
    }

    static func decodeRequest(_ data: Data) -> Request? {
        let decoder = JSONDecoder()
        guard let request = try? decoder.decode(Request.self, from: data) else { return nil }
        guard request.v == schemaVersion else { return nil }
        return request
    }

    static func installSymlink(cliURL: URL, directory: URL, force: Bool,
                               fileManager: FileManager = .default) throws -> URL {
        let target = cliURL.resolvingSymlinksInPath().standardizedFileURL
        guard fileManager.isExecutableFile(atPath: target.path) else {
            throw Failure.appNotFound
        }
        let dir = directory.standardizedFileURL
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o755])
        } catch {
            throw Failure.io(error.localizedDescription)
        }
        let link = dir.appendingPathComponent("desire", isDirectory: false)
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: link.path, isDirectory: &isDir)
        let existingTarget: String? = try? fileManager.destinationOfSymbolicLink(atPath: link.path)
        if exists || existingTarget != nil {
            if let existingTarget {
                let resolved = URL(fileURLWithPath: existingTarget, relativeTo: dir)
                    .standardizedFileURL
                if resolved.path == target.path { return link }
            } else if isDir.boolValue {
                throw Failure.installConflict(link.path)
            }
            guard force else { throw Failure.installConflict(link.path) }
            do {
                try fileManager.removeItem(at: link)
            } catch {
                throw Failure.io(error.localizedDescription)
            }
        }
        do {
            try fileManager.createSymbolicLink(at: link, withDestinationURL: target)
        } catch {
            throw Failure.io(error.localizedDescription)
        }
        return link
    }
}
