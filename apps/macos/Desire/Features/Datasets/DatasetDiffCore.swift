import Foundation

/// 数据集快照差异（v0.9.3 件 4-1）：两次采集之间新增/移除了哪些行。
/// 纯逻辑、Foundation-only，进 `tests/run.sh`。
///
/// 身份：有 `dedupeKey` 用该列的值；否则整行用不可见分隔符拼接。
/// 差异按集合语义：重排行不算变化；同一身份重复出现只算一次。
/// 键集有上限（`maxKeys`），超过上限时标记 truncated 并放弃差异（宁可不报，
/// 不报错的数字）。
nonisolated enum DatasetDiffCore {
    static let maxKeys = 5000
    private static let separator = "\u{1F}"

    struct Snapshot: Codable, Equatable {
        var path: String
        var rowCount: Int
        var at: Date
        /// 用于下一次比较的身份集合（去重、有序、≤maxKeys）。
        var keys: [String]
        /// 行数超过键集上限：keys 不完整，下一次不做差异。
        var truncated: Bool
        /// 上一次比较结果（给 `GET /dataset/diff`）。
        var added: Int?
        var removed: Int?
    }

    /// 单行身份。`headers` 与行对齐；dedupeKey 不在表头时退回整行。
    static func identity(row: [String], headers: [String], dedupeKey: String?) -> String {
        if let key = dedupeKey,
           let index = headers.firstIndex(of: key),
           index < row.count {
            return row[index]
        }
        return row.joined(separator: separator)
    }

    /// 行数组 → 去重身份序列（保持首次出现顺序），超限截断。
    static func identities(rows: [[String]], headers: [String], dedupeKey: String?,
                           limit: Int = maxKeys) -> (keys: [String], truncated: Bool) {
        var seen = Set<String>()
        var keys: [String] = []
        for row in rows {
            let id = identity(row: row, headers: headers, dedupeKey: dedupeKey)
            if seen.insert(id).inserted {
                keys.append(id)
                if keys.count >= limit {
                    return (keys, rows.count > keys.count)
                }
            }
        }
        return (keys, false)
    }

    /// 集合差异：重排不算变化。
    static func diff(previous: [String], current: [String]) -> (added: Int, removed: Int) {
        let before = Set(previous)
        let after = Set(current)
        return (added: after.subtracting(before).count,
                removed: before.subtracting(after).count)
    }

    /// 对比文案："+3/-1"；无基线 "no baseline"；任一侧截断 "diff unavailable (too large)"。
    static func summary(previous: Snapshot?, currentKeys: [String],
                        currentTruncated: Bool) -> String {
        guard let previous, !previous.truncated, !currentTruncated else {
            return previous == nil ? "no baseline" : "diff unavailable (too large)"
        }
        let result = diff(previous: previous.keys, current: currentKeys)
        return "+\(result.added)/-\(result.removed)"
    }
}
