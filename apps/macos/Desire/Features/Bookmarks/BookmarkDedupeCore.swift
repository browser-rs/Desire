import Foundation

/// 书签库内的重复扫描/合并（v0.9.5）：与"导入去重"不同——这里扫描**已有**
/// 书签树，按 URL 结构等价分组（复用 `BookmarkImportDedupe.normalize` 的保守
/// 口径：scheme/host 小写、去 fragment、去尾斜杠/默认端口；不同路径/查询不合并）。
/// 纯逻辑（Foundation-only，进 harness），真正删除/合并由 BookmarkStore 执行。
nonisolated enum BookmarkDedupeCore {
    struct Entry: Equatable, Identifiable {
        var id: UUID
        var title: String
        var url: String
        var tags: [String]
        /// 显示用路径（"收藏夹 / 工作"；根为 "Bookmarks"）。
        var folderPath: String
    }

    struct Group: Equatable, Identifiable {
        var key: String
        var folderPath: String
        var keep: Entry
        var duplicates: [Entry]
        /// 合并后保留项应拥有的标签（并集，保持首次出现顺序）。
        var mergedTags: [String]

        var id: String { key }
        var duplicateCount: Int { duplicates.count }
    }

    struct Plan: Equatable {
        var groups: [Group]
        var leaves: Int
        var duplicateCount: Int

        var hasDuplicates: Bool { duplicateCount > 0 }
    }

    /// `crossFolder == false` 时只有同一父文件夹内的重复会合并；true 时同一 URL
    /// 跨文件夹也只保留第一条（标签并集并入保留项）。
    static func plan(_ bookmarks: [Bookmark], crossFolder: Bool) -> Plan {
        struct Bucket {
            var key: String
            var folderPath: String
            var entries: [Entry]
        }
        var order: [String] = []
        var buckets: [String: Bucket] = [:]
        var leaves = 0

        func walk(_ nodes: [Bookmark], parentID: UUID?, path: [String]) {
            for node in nodes {
                if let url = node.url {
                    leaves += 1
                    let normalized = BookmarkImportDedupe.normalize(url)
                    let folderKey = parentID?.uuidString ?? "root"
                    let key = crossFolder ? normalized : "\(folderKey)|\(normalized)"
                    let folderPath = path.isEmpty
                        ? "Bookmarks"
                        : (["Bookmarks"] + path).joined(separator: " / ")
                    let entry = Entry(id: node.id, title: node.title, url: url,
                                      tags: node.tags ?? [], folderPath: folderPath)
                    if buckets[key] == nil {
                        order.append(key)
                        buckets[key] = Bucket(key: key, folderPath: folderPath, entries: [entry])
                    } else {
                        buckets[key]?.entries.append(entry)
                    }
                } else {
                    let nextPath = path + [node.title]
                    walk(node.children, parentID: node.id, path: nextPath)
                }
            }
        }
        walk(bookmarks, parentID: nil, path: [])

        var groups: [Group] = []
        for key in order {
            guard let bucket = buckets[key], bucket.entries.count > 1 else { continue }
            let keep = bucket.entries[0]
            let duplicates = Array(bucket.entries.dropFirst())
            var tags: [String] = []
            var seen = Set<String>()
            for entry in bucket.entries {
                for tag in entry.tags where seen.insert(tag).inserted {
                    tags.append(tag)
                }
            }
            groups.append(Group(key: key, folderPath: bucket.folderPath,
                                keep: keep, duplicates: duplicates,
                                mergedTags: tags))
        }
        return Plan(groups: groups, leaves: leaves,
                    duplicateCount: groups.reduce(0) { $0 + $1.duplicateCount })
    }
}
