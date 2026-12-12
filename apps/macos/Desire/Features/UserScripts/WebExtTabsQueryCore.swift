import Foundation

/// `chrome.tabs.query` 的过滤逻辑（v0.9.19 ①-4，纯逻辑进 harness）。
///
/// Chrome 语义：`queryInfo` 的每个已声明条件都要同时满足；`url` 是 match
/// pattern 列表（任一命中即可），`title` 是大小写不敏感子串；`active`/
/// `pinned`/`windowId`/`index`/`status` 精确匹配。`currentWindow` /
/// `lastFocusedWindow` 由宿主传入当前窗口 id 解析（本应用只有一个活动窗口
/// 的标签清单进入快照，但保留这两个键避免扩展误判）。
nonisolated enum WebExtTabsQueryCore {
    struct Snapshot: Equatable, Sendable {
        var id: String
        var index: Int
        var windowId: Int
        var url: String
        var title: String
        var active: Bool
        var pinned: Bool
        var incognito: Bool
        /// "loading" | "complete"（Chrome 同名字段）。
        var status: String
    }

    struct Query: Equatable, Sendable {
        var active: Bool?
        var pinned: Bool?
        var currentWindow: Bool?
        var lastFocusedWindow: Bool?
        var windowId: Int?
        var index: Int?
        var status: String?
        var title: String?
        var url: [String]?
        /// 宿主解析 currentWindow/lastFocusedWindow 用（不来自 queryInfo）。
        var currentWindowId: Int?
        var lastFocusedWindowId: Int?
    }

    /// 宽松解析 queryInfo（未知键忽略，类型不对的条件丢弃）。
    static func parse(_ raw: [String: Any]?) -> Query {
        guard let raw else { return Query() }
        var query = Query()
        func bool(_ key: String) -> Bool? {
            if let value = raw[key] as? Bool { return value }
            if let number = raw[key] as? NSNumber { return number.boolValue }
            return nil
        }
        func int(_ key: String) -> Int? {
            if let value = raw[key] as? Int { return value }
            if let number = raw[key] as? NSNumber { return number.intValue }
            if let text = raw[key] as? String { return Int(text) }
            return nil
        }
        query.active = bool("active")
        query.pinned = bool("pinned")
        query.currentWindow = bool("currentWindow")
        query.lastFocusedWindow = bool("lastFocusedWindow")
        query.windowId = int("windowId")
        query.index = int("index")
        query.status = (raw["status"] as? String)?.lowercased()
        query.title = raw["title"] as? String
        if let urls = raw["url"] as? [String] {
            query.url = urls.isEmpty ? nil : urls
        } else if let single = raw["url"] as? String, !single.isEmpty {
            query.url = [single]
        }
        return query
    }

    static func filter(_ tabs: [Snapshot], _ query: Query) -> [Snapshot] {
        tabs.filter { tab in
            if let active = query.active, tab.active != active { return false }
            if let pinned = query.pinned, tab.pinned != pinned { return false }
            if let windowId = query.windowId, tab.windowId != windowId { return false }
            if let index = query.index, tab.index != index { return false }
            if let status = query.status, tab.status != status { return false }
            if let currentWindow = query.currentWindow, currentWindow,
               let currentWindowId = query.currentWindowId,
               tab.windowId != currentWindowId { return false }
            if let lastFocused = query.lastFocusedWindow, lastFocused,
               let lastFocusedId = query.lastFocusedWindowId,
               tab.windowId != lastFocusedId { return false }
            if let title = query.title, !title.isEmpty,
               !tab.title.localizedCaseInsensitiveContains(title) { return false }
            if let patterns = query.url, !patterns.isEmpty {
                guard patterns.contains(where: { matchPattern($0, tab.url) }) else {
                    return false
                }
            }
            return true
        }
    }

    /// match pattern / glob：`*` 任意串，其余字面量。支持 `<all_urls>`。
    static func matchPattern(_ pattern: String, _ value: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed == "<all_urls>" || trimmed == "*://*/*" { return true }
        if !trimmed.contains("*") { return value == trimmed }
        let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            .replacingOccurrences(of: "\\*", with: ".*")
        return value.range(of: "^" + escaped + "$", options: .regularExpression) != nil
    }
}
