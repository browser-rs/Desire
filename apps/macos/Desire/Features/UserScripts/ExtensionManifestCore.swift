import Foundation

/// 扩展 manifest 的纯逻辑（v0.9.16 ①-1/①-2，Foundation-only）。
///
/// 只解析与归一化本版新增的字段：options 页、web_accessible_resources、
/// 逐块 content_scripts（matches/exclude/run_at/all_frames）。安装器负责把
/// 文件读进来，这里不碰磁盘。
nonisolated enum ExtensionManifestCore {
    struct OptionsUI: Codable, Equatable, Sendable {
        var page: String
        var openInTab: Bool
    }

    struct WAREntry: Codable, Equatable, Sendable {
        var resources: [String]
        var matches: [String]
    }

    struct ContentScript: Codable, Equatable, Sendable {
        enum RunAt: String, Codable, Equatable, Sendable {
            case documentStart = "document_start"
            case documentEnd = "document_end"
            case documentIdle = "document_idle"
        }

        var matches: [String]
        var excludeMatches: [String]
        var runAt: RunAt
        var allFrames: Bool
        var js: [String]
        var css: [String]
    }

    struct Manifest: Equatable, Sendable {
        var optionsPage: String?
        var optionsUI: OptionsUI?
        var webAccessibleResources: [WAREntry]
        var contentScripts: [ContentScript]
        var commands: [ExtensionCommandsCore.Command]
    }

    static func parse(_ raw: [String: Any]) -> Manifest {
        var optionsPage = normalizePath(raw["options_page"] as? String)
        var optionsUI: OptionsUI?
        if let dict = raw["options_ui"] as? [String: Any],
           let page = normalizePath(dict["page"] as? String) {
            optionsUI = OptionsUI(page: page,
                                  openInTab: (dict["open_in_tab"] as? Bool) ?? true)
            if optionsPage == nil { optionsPage = page }
        }

        var war: [WAREntry] = []
        if let list = raw["web_accessible_resources"] as? [Any] {
            for item in list {
                if let path = item as? String, let normalized = normalizeResourcePattern(path) {
                    war.append(WAREntry(resources: [normalized], matches: ["<all_urls>"]))
                } else if let dict = item as? [String: Any] {
                    let resources = (dict["resources"] as? [String] ?? [])
                        .compactMap(normalizeResourcePattern)
                    guard !resources.isEmpty else { continue }
                    let matches = (dict["matches"] as? [String] ?? [])
                        .filter { !$0.isEmpty }
                    war.append(WAREntry(resources: resources,
                                        matches: matches.isEmpty ? ["<all_urls>"] : matches))
                }
            }
        }

        var scripts: [ContentScript] = []
        if let blocks = raw["content_scripts"] as? [[String: Any]] {
            for block in blocks {
                let matches = (block["matches"] as? [String] ?? [])
                    .filter { !$0.isEmpty }
                let excludes = (block["exclude_matches"] as? [String] ?? [])
                    .filter { !$0.isEmpty }
                let runAt = ContentScript.RunAt(
                    rawValue: (block["run_at"] as? String) ?? "") ?? .documentEnd
                let allFrames = (block["all_frames"] as? Bool) ?? false
                let js = (block["js"] as? [String] ?? []).compactMap(normalizePath)
                let css = (block["css"] as? [String] ?? []).compactMap(normalizePath)
                guard !matches.isEmpty, !(js.isEmpty && css.isEmpty) else { continue }
                scripts.append(ContentScript(
                    matches: matches, excludeMatches: excludes,
                    runAt: runAt, allFrames: allFrames, js: js, css: css))
            }
        }

        let commands = ExtensionCommandsCore.parse(manifest: raw)
        return Manifest(optionsPage: optionsPage, optionsUI: optionsUI,
                        webAccessibleResources: war, contentScripts: scripts,
                        commands: commands)
    }

    /// 包内相对路径：去掉前导 `/`，拒绝空段/`.`/`..`/反斜杠。
    static func normalizePath(_ raw: String?) -> String? {
        guard var path = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else { return nil }
        while path.hasPrefix("/") { path.removeFirst() }
        guard !path.isEmpty, !path.contains("\\") else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return nil
        }
        return parts.joined(separator: "/")
    }

    /// WAR 资源模式允许 `*` 通配，但仍拒绝穿越。
    static func normalizeResourcePattern(_ raw: String) -> String? {
        var path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, !path.contains("\\") else { return nil }
        while path.hasPrefix("/") { path.removeFirst() }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return nil
        }
        return parts.joined(separator: "/")
    }

    /// Chrome match pattern（子集）：`<all_urls>`、`*://host/path`、
    /// `https://*.example.com/*`。不支持 include_globs。
    static func matches(url: String, pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "<all_urls>" {
            guard let scheme = URLComponents(string: url)?.scheme?.lowercased() else {
                return false
            }
            return scheme == "http" || scheme == "https" || scheme == "file"
        }
        guard let split = splitPattern(trimmed) else { return false }
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased() else { return false }
        if split.scheme != "*" && split.scheme != scheme { return false }
        if split.scheme == "*" && scheme != "http" && scheme != "https" { return false }
        guard hostMatches(host: host, pattern: split.host) else { return false }
        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        return wildcardMatch(path, pattern: split.path)
    }

    static func isWebAccessible(path: String, pageURL: String?,
                                entries: [WAREntry]) -> Bool {
        guard let normalized = normalizePath(path) else { return false }
        for entry in entries {
            guard entry.resources.contains(where: { wildcardMatch(normalized, pattern: $0) })
            else { continue }
            if let pageURL,
               !entry.matches.contains(where: { matches(url: pageURL, pattern: $0) }) {
                continue
            }
            return true
        }
        return false
    }

    static func isExcluded(url: String, patterns: [String]) -> Bool {
        patterns.contains { matches(url: url, pattern: $0) }
    }

    // MARK: - 内部

    private static func splitPattern(_ pattern: String)
        -> (scheme: String, host: String, path: String)? {
        guard let schemeEnd = pattern.range(of: "://") else { return nil }
        let scheme = String(pattern[..<schemeEnd.lowerBound]).lowercased()
        let rest = String(pattern[schemeEnd.upperBound...])
        guard let slash = rest.firstIndex(of: "/") else {
            return (scheme, rest.lowercased(), "/")
        }
        let host = String(rest[..<slash]).lowercased()
        let path = String(rest[slash...])
        guard !host.isEmpty else { return nil }
        return (scheme, host, path.isEmpty ? "/" : path)
    }

    private static func hostMatches(host: String, pattern: String) -> Bool {
        if pattern == "*" { return true }
        if pattern.hasPrefix("*.") {
            let base = String(pattern.dropFirst(2))
            return host == base || host.hasSuffix("." + base)
        }
        return host == pattern
    }

    /// `*` 通配（大小写敏感，路径/资源名用）。
    private static func wildcardMatch(_ text: String, pattern: String) -> Bool {
        if pattern == "*" { return true }
        let parts = pattern.split(separator: "*", omittingEmptySubsequences: false)
        if parts.count == 1 { return text == pattern }
        var cursor = text.startIndex
        for (index, part) in parts.enumerated() {
            let piece = String(part)
            if piece.isEmpty { continue }
            if index == 0 {
                guard text[cursor...].hasPrefix(piece) else { return false }
                cursor = text.index(cursor, offsetBy: piece.count)
            } else if index == parts.count - 1 {
                guard text[cursor...].hasSuffix(piece) else { return false }
                return true
            } else if let range = text.range(of: piece, range: cursor..<text.endIndex) {
                cursor = range.upperBound
            } else {
                return false
            }
        }
        return true
    }
}
