import Foundation

/// Safari `Bookmarks.plist` 解析。
///
/// 结构：根 dict 的 `WebBookmarks` 是 list；节点用 `WebBookmarkType` 区分
/// `WebBookmarkTypeList`（`Children`）与 `WebBookmarkTypeLeaf`
/// （`URLString` + `URIDictionary.title`）。只保留 http/https。
nonisolated enum SafariBookmarksParser {
    static func parse(plist data: Data) throws -> [Bookmark] {
        guard let root = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil
        ) as? [String: Any] else {
            throw BrowserImportError.malformed("Bookmarks.plist is not a property list")
        }
        let top = (root["WebBookmarks"] as? [[String: Any]]) ?? []
        var result: [Bookmark] = []
        for node in top {
            let title = (node["Title"] as? String) ?? ""
            // v0.9.52 B-25：Safari Reading List 由 `parseReadingList` 单独导入阅读列表，
            // 不再混进书签树（否则导入后多一个重复文件夹）。
            if title == "com.apple.ReadingList" { continue }
            let friendly: String = switch title {
            case "BookmarksBar": "Bookmarks Bar"
            case "BookmarksMenu": "Bookmarks Menu"
            default: title
            }
            if let list = parseList(node, fallbackTitle: friendly) {
                result.append(list)
            } else if let leaf = parseLeaf(node) {
                result.append(leaf)
            }
        }
        return result
    }

    struct ReadingEntry: Equatable, Sendable {
        var title: String
        var url: String
    }

    /// 抽取 Safari `com.apple.ReadingList` 子树（v0.9.52 B-25）为阅读列表条目。
    /// 只取 http/https 叶子；标题取 `URIDictionary.title` 回退 `Title`。
    static func parseReadingList(plist data: Data) -> [ReadingEntry] {
        guard let root = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil
        ) as? [String: Any] else { return [] }
        let top = (root["WebBookmarks"] as? [[String: Any]]) ?? []
        guard let node = top.first(where: { ($0["Title"] as? String) == "com.apple.ReadingList" }) else {
            return []
        }
        let children = (node["Children"] as? [[String: Any]]) ?? []
        var out: [ReadingEntry] = []
        func walk(_ items: [[String: Any]]) {
            for child in items {
                if let leaf = leafEntry(child) {
                    out.append(leaf)
                } else if let nested = child["Children"] as? [[String: Any]] {
                    walk(nested)
                }
            }
        }
        walk(children)
        return out
    }

    private static func leafEntry(_ node: [String: Any]) -> ReadingEntry? {
        let type = (node["WebBookmarkType"] as? String) ?? ""
        guard type == "WebBookmarkTypeLeaf" else { return nil }
        guard let raw = (node["URLString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            let scheme = URLComponents(string: raw)?.scheme?.lowercased(),
            scheme == "http" || scheme == "https" else { return nil }
        let uri = node["URIDictionary"] as? [String: Any]
        let title = ((uri?["title"] as? String) ?? (node["Title"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ReadingEntry(title: title.isEmpty ? raw : title, url: raw)
    }

    private static func parseList(_ node: [String: Any], fallbackTitle: String) -> Bookmark? {
        let type = (node["WebBookmarkType"] as? String) ?? ""
        guard type == "WebBookmarkTypeList" || type == "WebBookmarkTypeProxy" else { return nil }
        let children = ((node["Children"] as? [[String: Any]]) ?? []).compactMap { child in
            parseList(child, fallbackTitle: (child["Title"] as? String) ?? "Folder")
                ?? parseLeaf(child)
        }
        guard !children.isEmpty else { return nil }
        let title = ((node["Title"] as? String) ?? fallbackTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Bookmark.folder(title: title.isEmpty ? fallbackTitle : title, children: children)
    }

    private static func parseLeaf(_ node: [String: Any]) -> Bookmark? {
        let type = (node["WebBookmarkType"] as? String) ?? ""
        guard type == "WebBookmarkTypeLeaf" else { return nil }
        guard let raw = (node["URLString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            let scheme = URLComponents(string: raw)?.scheme?.lowercased(),
            scheme == "http" || scheme == "https" else { return nil }
        let uri = node["URIDictionary"] as? [String: Any]
        let title = ((uri?["title"] as? String) ?? (node["Title"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Bookmark.leaf(title: title.isEmpty ? raw : title, url: raw)
    }
}
