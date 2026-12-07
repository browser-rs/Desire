import Foundation

/// 页面监视的变化区域提取与变更留痕（v0.7.5 智能监视 / v0.9.1 件 5）。
/// 剥掉公共前缀/后缀取变化核心，并给 panel/桥提供轻量的增删计数与摘录。
/// 纯 Foundation（tests/run.sh 覆盖）。
nonisolated enum PageWatchDiff {
    struct Change: Equatable {
        var addedLines: Int
        var removedLines: Int
        var addedChars: Int
        var removedChars: Int
        var excerpt: String
    }

    /// 单条摘录的上限（超出截断并加省略号）。
    static let excerptLimit = 4_096
    /// 每 watch 保留的变更条数。
    static let historyCap = 12
    /// 首处差异前后各保留的上下文字符数。
    static let contextChars = 60
    /// 单侧差异片段上限（防止整页重写把摘录撑爆）。
    static let spanLimit = 1_500

    /// v0.7.5：AI 分析用的变化区域（只取新文本一侧 + 上下文）。
    static func extractChangedRegion(old: String, new: String, context: Int) -> String {
        let o = Array(old), n = Array(new)
        var prefix = 0
        while prefix < o.count, prefix < n.count, o[prefix] == n[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < o.count - prefix, suffix < n.count - prefix,
              o[o.count - 1 - suffix] == n[n.count - 1 - suffix] {
            suffix += 1
        }
        if prefix >= n.count - suffix { return old }
        let ctxStart = max(0, prefix - context)
        let ctxEnd = min(n.count, n.count - suffix + context)
        var region = String(n[ctxStart..<ctxEnd])
        if ctxStart > 0 { region = "…" + region }
        if ctxEnd < n.count { region += "…" }
        return region
    }

    /// nil = 文本没有变化。行数/字符数按"剥掉公共前后缀"的核心计算；
    /// 摘录用字符级首处差异（单行长段落也能定位到真正改动处）。
    static func diff(baseline: String, current: String) -> Change? {
        guard baseline != current else { return nil }

        let oldLines = lines(baseline)
        let newLines = lines(current)
        var prefix = 0
        while prefix < oldLines.count, prefix < newLines.count,
              oldLines[prefix] == newLines[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < oldLines.count - prefix, suffix < newLines.count - prefix,
              oldLines[oldLines.count - 1 - suffix] == newLines[newLines.count - 1 - suffix] {
            suffix += 1
        }
        let removed = oldLines[prefix..<(oldLines.count - suffix)]
        let added = newLines[prefix..<(newLines.count - suffix)]

        return Change(addedLines: added.count,
                      removedLines: removed.count,
                      addedChars: added.reduce(0) { $0 + $1.count },
                      removedChars: removed.reduce(0) { $0 + $1.count },
                      excerpt: excerpt(baseline: baseline, current: current))
    }

    /// 字符级首处差异摘录：`- 旧片段` / `+ 新片段`，两侧各带 60 字符上文。
    static func excerpt(baseline: String, current: String) -> String {
        let old = Array(baseline)
        let new = Array(current)
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }

        let oldStart = max(0, prefix - contextChars)
        let newStart = max(0, prefix - contextChars)
        let oldEnd = min(old.count, old.count - suffix + contextChars)
        let newEnd = min(new.count, new.count - suffix + contextChars)

        var oldSpan = String(old[oldStart..<oldEnd])
        var newSpan = String(new[newStart..<newEnd])
        if oldSpan.count > spanLimit { oldSpan = String(oldSpan.prefix(spanLimit)) + "…" }
        if newSpan.count > spanLimit { newSpan = String(newSpan.prefix(spanLimit)) + "…" }

        let oldMarker = (oldStart > 0 ? "…" : "") + oldSpan + (oldEnd < old.count ? "…" : "")
        let newMarker = (newStart > 0 ? "…" : "") + newSpan + (newEnd < new.count ? "…" : "")
        var out = "- \(oldMarker)\n+ \(newMarker)"
        if out.count > excerptLimit { out = String(out.prefix(excerptLimit)) + "…" }
        return out
    }

    /// 追加一条历史并裁旧（保留最近 `cap` 条）。
    static func appending(_ record: PageWatch.ChangeRecord,
                          to history: [PageWatch.ChangeRecord]?,
                          cap: Int = historyCap) -> [PageWatch.ChangeRecord] {
        var out = history ?? []
        out.append(record)
        if out.count > cap { out.removeFirst(out.count - cap) }
        return out
    }

    private static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
}
