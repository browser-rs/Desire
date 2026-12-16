import Foundation

/// 恢复会话/标签生命周期状态（v0.9.33 B-01，Foundation-only 进 harness）。
/// 只从现有只读属性派生，绝不触发懒建 WebView；状态分开表达，不压成一个 loaded 布尔。
nonisolated enum TabLifecycleCore {
    enum Stage: String, Codable, CaseIterable, Sendable {
        case active
        case activeLoading
        case backgroundLoaded
        case backgroundLoading
        case waitingActivation
        case waitingNewTab
        case crashed
    }

    struct Input: Equatable, Sendable {
        var id: UUID
        var isSelected: Bool
        var isSuspended: Bool
        var hasLiveWebView: Bool
        var isLoading: Bool
        var isOnNewTabPage: Bool
        var hasSavedState: Bool
        var savedURL: String?
        var urlString: String
        var crashed: Bool

        init(id: UUID = UUID(), isSelected: Bool = false, isSuspended: Bool = false,
             hasLiveWebView: Bool = false, isLoading: Bool = false,
             isOnNewTabPage: Bool = true, hasSavedState: Bool = false,
             savedURL: String? = nil, urlString: String = "", crashed: Bool = false) {
            self.id = id
            self.isSelected = isSelected
            self.isSuspended = isSuspended
            self.hasLiveWebView = hasLiveWebView
            self.isLoading = isLoading
            self.isOnNewTabPage = isOnNewTabPage
            self.hasSavedState = hasSavedState
            self.savedURL = savedURL
            self.urlString = urlString
            self.crashed = crashed
        }
    }

    struct Row: Codable, Equatable, Sendable {
        var id: String
        var index: Int
        var title: String
        var url: String
        var host: String
        var stage: Stage
        var selected: Bool
        var suspended: Bool
        var hasLiveWebView: Bool
        var hasSavedState: Bool
        var loading: Bool
        var pinned: Bool
        var incognito: Bool
    }

    struct Counts: Codable, Equatable, Sendable {
        var total: Int
        var loaded: Int
        var active: Int
        var background: Int
        var waiting: Int
        var waitingActivation: Int
        var waitingNewTab: Int
        var crashed: Int
    }

    struct Report: Codable, Equatable, Sendable {
        var generatedAt: Date
        var selectedIndex: Int
        var summary: Counts
        var tabs: [Row]
    }

    private static func meaningfulURL(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.lowercased() != "about:blank"
    }

    static func decide(_ input: Input) -> Stage {
        if input.crashed { return .crashed }
        if input.isSuspended || !input.hasLiveWebView {
            let savedURL = meaningfulURL(input.savedURL)
            let currentURL = meaningfulURL(input.urlString)
            if input.isOnNewTabPage && !savedURL && !currentURL {
                return .waitingNewTab
            }
            let hasPage = input.hasSavedState || savedURL
                || (!input.isOnNewTabPage && currentURL)
            return hasPage ? .waitingActivation : .waitingNewTab
        }
        if input.isSelected {
            return input.isLoading ? .activeLoading : .active
        }
        return input.isLoading ? .backgroundLoading : .backgroundLoaded
    }

    struct RowInput: Equatable, Sendable {
        var input: Input
        var title: String
        var url: String
        var pinned: Bool = false
        var incognito: Bool = false

        init(_ input: Input, title: String, url: String,
             pinned: Bool = false, incognito: Bool = false) {
            self.input = input
            self.title = title
            self.url = url
            self.pinned = pinned
            self.incognito = incognito
        }
    }

    static func report(inputs: [RowInput], selectedIndex: Int,
                       now: Date = Date()) -> Report {
        var rows: [Row] = []
        var seen = Set<UUID>()
        var counts = Counts(total: 0, loaded: 0, active: 0, background: 0,
                            waiting: 0, waitingActivation: 0, waitingNewTab: 0,
                            crashed: 0)
        for (index, entry) in inputs.enumerated() {
            guard seen.insert(entry.input.id).inserted else { continue }
            let stage = decide(entry.input)
            let row = Row(
                id: entry.input.id.uuidString, index: index,
                title: entry.title, url: entry.url,
                host: URL(string: entry.url)?.host?.lowercased() ?? "",
                stage: stage,
                selected: entry.input.isSelected,
                suspended: entry.input.isSuspended,
                hasLiveWebView: entry.input.hasLiveWebView,
                hasSavedState: entry.input.hasSavedState,
                loading: entry.input.isLoading,
                pinned: entry.pinned, incognito: entry.incognito)
            rows.append(row)
            counts.total += 1
            switch stage {
            case .active, .activeLoading:
                counts.active += 1
                counts.loaded += 1
            case .backgroundLoaded, .backgroundLoading:
                counts.background += 1
                counts.loaded += 1
            case .waitingActivation:
                counts.waiting += 1
                counts.waitingActivation += 1
            case .waitingNewTab:
                counts.waiting += 1
                counts.waitingNewTab += 1
            case .crashed:
                counts.crashed += 1
            }
        }
        return Report(generatedAt: now, selectedIndex: selectedIndex,
                      summary: counts, tabs: rows)
    }

    static func bridgeJSON(_ report: Report) -> [String: Any] {
        [
            "ok": true,
            "selectedIndex": report.selectedIndex,
            "summary": [
                "total": report.summary.total,
                "loaded": report.summary.loaded,
                "active": report.summary.active,
                "background": report.summary.background,
                "waiting": report.summary.waiting,
                "waitingActivation": report.summary.waitingActivation,
                "waitingNewTab": report.summary.waitingNewTab,
                "crashed": report.summary.crashed,
            ],
            "tabs": report.tabs.map { row -> [String: Any] in
                [
                    "id": row.id,
                    "index": row.index,
                    "title": row.title,
                    "url": row.url,
                    "host": row.host,
                    "stage": row.stage.rawValue,
                    "selected": row.selected,
                    "suspended": row.suspended,
                    "hasLiveWebView": row.hasLiveWebView,
                    "hasSavedState": row.hasSavedState,
                    "loading": row.loading,
                    "pinned": row.pinned,
                    "incognito": row.incognito,
                ]
            },
        ]
    }
}
