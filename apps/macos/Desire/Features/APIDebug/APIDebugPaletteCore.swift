import Foundation

/// Pure entry builder and matcher for the API debugger command palette:
/// commands, open request tabs, saved collections, history and environments.
nonisolated enum APIDebugPaletteAction: Equatable, Sendable {
    case newRequest
    case saveRequest
    case importCurl
    case copyCurl
    case openCodeSheet
    case manageEnvironments
    case toggleAI
    case clearHistory
    case selectTab(UUID)
    case duplicateTab(UUID)
    case closeTab(UUID)
    case openSaved(UUID)
    case loadHistory(UUID)
    case selectEnvironment(UUID)
}

nonisolated struct APIDebugPaletteItem: Identifiable, Equatable, Sendable {
    enum Group: String, CaseIterable, Sendable {
        case command
        case openTabs
        case collections
        case history
        case environments
    }

    var id: String
    var group: Group
    var title: String
    var subtitle: String
    var icon: String
    var keywords: [String]
    var action: APIDebugPaletteAction
}

nonisolated struct APIDebugPaletteSection: Identifiable, Equatable, Sendable {
    var id: String { group.rawValue }
    var group: APIDebugPaletteItem.Group
    var items: [APIDebugPaletteItem]
}

nonisolated enum APIDebugPaletteCore {
    static let maxResults = 40
    static let maxHistoryItems = 30

    static func buildItems(tabs: [APIDebugWorkspaceTab], activeTabID: UUID,
                           saved: [APIDebugSavedRequest], history: [APIDebugHistoryEntry],
                           environments: [APIDebugEnvironment]) -> [APIDebugPaletteItem] {
        var items: [APIDebugPaletteItem] = []

        items.append(APIDebugPaletteItem(
            id: "command.new", group: .command,
            title: String(localized: "New Request"),
            subtitle: String(localized: "Open a blank request tab"),
            icon: "plus.square.on.square",
            keywords: ["new", "tab", "request", "create"],
            action: .newRequest))
        items.append(APIDebugPaletteItem(
            id: "command.save", group: .command,
            title: String(localized: "Save Request"),
            subtitle: String(localized: "Save to Collections"),
            icon: "square.and.arrow.down",
            keywords: ["save", "collection", "folder"],
            action: .saveRequest))
        items.append(APIDebugPaletteItem(
            id: "command.code", group: .command,
            title: String(localized: "Code Snippet"),
            subtitle: String(localized: "Generate cURL, JavaScript, Swift or Python"),
            icon: "chevron.left.forwardslash.chevron.right",
            keywords: ["code", "snippet", "fetch", "python", "swift", "curl"],
            action: .openCodeSheet))
        items.append(APIDebugPaletteItem(
            id: "command.importCurl", group: .command,
            title: String(localized: "Import cURL"),
            subtitle: String(localized: "Paste a cURL command into a request"),
            icon: "square.and.arrow.down.on.square",
            keywords: ["import", "curl", "paste"],
            action: .importCurl))
        items.append(APIDebugPaletteItem(
            id: "command.copyCurl", group: .command,
            title: String(localized: "Copy cURL"),
            subtitle: String(localized: "Copy the active request as a cURL command"),
            icon: "doc.on.doc",
            keywords: ["copy", "curl", "export"],
            action: .copyCurl))
        items.append(APIDebugPaletteItem(
            id: "command.environments", group: .command,
            title: String(localized: "Manage Environments"),
            subtitle: String(localized: "Edit environment variables"),
            icon: "slider.horizontal.3",
            keywords: ["environment", "variables", "secret", "manage"],
            action: .manageEnvironments))
        items.append(APIDebugPaletteItem(
            id: "command.ai", group: .command,
            title: String(localized: "Toggle AI Assistant"),
            subtitle: String(localized: "Show or hide the AI rail"),
            icon: "sparkles",
            keywords: ["ai", "assistant", "generate", "explain"],
            action: .toggleAI))
        if !history.isEmpty {
            items.append(APIDebugPaletteItem(
                id: "command.clearHistory", group: .command,
                title: String(localized: "Clear History"),
                subtitle: String(localized: "Remove all request history entries"),
                icon: "trash",
                keywords: ["clear", "history", "delete"],
                action: .clearHistory))
        }

        for tab in tabs {
            let name = tab.request.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = name.isEmpty ? String(localized: "Untitled Request") : name
            let method = tab.request.protocolKind == .websocket
                ? "WS" : tab.request.method.rawValue.uppercased()
            var subtitle = "\(method) · \(tab.request.url)"
            if tab.id == activeTabID { subtitle = "\(String(localized: "Active")) · \(subtitle)" }
            items.append(APIDebugPaletteItem(
                id: "tab.\(tab.id.uuidString)", group: .openTabs,
                title: title, subtitle: subtitle, icon: "rectangle.stack",
                keywords: ["tab", "request", method, tab.request.url, tab.request.protocolKind.rawValue],
                action: .selectTab(tab.id)))
        }

        for entry in saved {
            let folder = entry.folder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let method = entry.request.protocolKind == .websocket
                ? "WS" : entry.request.method.rawValue.uppercased()
            let subtitle = folder.isEmpty
                ? "\(method) · \(entry.request.url)"
                : "\(folder) · \(method) · \(entry.request.url)"
            items.append(APIDebugPaletteItem(
                id: "saved.\(entry.id.uuidString)", group: .collections,
                title: entry.name.isEmpty ? String(localized: "Untitled Request") : entry.name,
                subtitle: subtitle, icon: "folder",
                keywords: ["collection", "saved", folder, method, entry.request.url],
                action: .openSaved(entry.id)))
        }

        for entry in history.prefix(maxHistoryItems) {
            let method = entry.request.method.rawValue.uppercased()
            var parts: [String] = [method]
            if let status = entry.statusCode { parts.append(String(status)) }
            if let ms = entry.durationMs { parts.append("\(Int(ms.rounded())) ms") }
            parts.append(entry.request.url)
            let title = entry.request.name.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(APIDebugPaletteItem(
                id: "history.\(entry.id.uuidString)", group: .history,
                title: title.isEmpty ? entry.request.url : title,
                subtitle: parts.joined(separator: " · "),
                icon: "clock.arrow.circlepath",
                keywords: ["history", "recent", method, entry.request.url],
                action: .loadHistory(entry.id)))
        }

        for env in environments {
            items.append(APIDebugPaletteItem(
                id: "env.\(env.id.uuidString)", group: .environments,
                title: env.name.isEmpty ? "—" : env.name,
                subtitle: String(format: String(localized: "%lld variables"), env.variables.count),
                icon: "globe",
                keywords: ["environment", "variables", env.name],
                action: .selectEnvironment(env.id)))
        }
        return items
    }

    static func search(_ query: String, items: [APIDebugPaletteItem]) -> [APIDebugPaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return Array(items.prefix(maxResults)) }
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return Array(items.prefix(maxResults)) }
        var scored: [(item: APIDebugPaletteItem, score: Int, order: Int)] = []
        for (index, item) in items.enumerated() {
            let title = item.title.lowercased()
            let subtitle = item.subtitle.lowercased()
            let keywords = item.keywords.joined(separator: " ").lowercased()
            let haystack = "\(title) \(subtitle) \(keywords)"
            guard tokens.allSatisfy({ haystack.contains($0) }) else { continue }
            var score = 0
            if title == trimmed { score += 140 }
            else if title.hasPrefix(trimmed) { score += 100 }
            else if title.contains(trimmed) { score += 75 }
            if subtitle.contains(trimmed) { score += 35 }
            if keywords.contains(trimmed) { score += 20 }
            for token in tokens {
                if title.contains(token) { score += 14 }
                if keywords.contains(token) { score += 6 }
            }
            scored.append((item, score, index))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.order < rhs.order
        }
        return Array(scored.prefix(maxResults).map { $0.item })
    }

    static func grouped(_ items: [APIDebugPaletteItem]) -> [APIDebugPaletteSection] {
        APIDebugPaletteItem.Group.allCases.compactMap { group in
            let groupItems = items.filter { $0.group == group }
            guard !groupItems.isEmpty else { return nil }
            return APIDebugPaletteSection(group: group, items: groupItems)
        }
    }
}
