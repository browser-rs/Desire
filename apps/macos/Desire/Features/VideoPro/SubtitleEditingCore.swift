import Foundation

/// 字幕列表的一行（v0.8.96 件 3）：来自文字轨上的文字片段，`id` = 片段 id。
nonisolated struct SubtitleRow: Identifiable, Equatable {
    let id: UUID
    var start: TimeInterval
    var end: TimeInterval
    var text: String
}

/// 导入目标（v0.8.96 件 3）：第一条文字轨 / 指定轨 / 新建一条文字轨。
nonisolated enum SubtitleImportTarget: Equatable {
    case firstTextTrack
    case track(UUID)
    case newTrack(named: String?)
}

/// 字幕列表的编辑运算（v0.8.96 件 3，纯逻辑进 tests/run.sh）。
///
/// 只算「一行 / 相邻两行」的时间与文字；落轨（片段样式、撤销、落盘）由 store 负责。
nonisolated enum SubtitleEditingCore {
    /// 合并相邻两行：起点取前、终点取后，文字拼接（CJK 之间不加空格）。
    static func merge(_ rows: [SubtitleRow], at index: Int) -> [SubtitleRow]? {
        let ordered = sorted(rows)
        guard ordered.indices.contains(index), index + 1 < ordered.count else { return nil }
        var out = ordered
        let first = out[index]
        let second = out[index + 1]
        out[index] = SubtitleRow(id: first.id,
                                 start: first.start,
                                 end: max(second.end, first.start + 0.2),
                                 text: join(first.text, second.text))
        out.remove(at: index + 1)
        return out
    }

    /// 拆一行：文字与时间都按 `ratio`（钳到 0.05…0.95）分；新行用 `newID`。
    /// 单字行无法拆（返回 nil）。
    static func split(_ rows: [SubtitleRow], at index: Int, ratio: Double = 0.5,
                      newID: UUID = UUID()) -> [SubtitleRow]? {
        let ordered = sorted(rows)
        guard ordered.indices.contains(index) else { return nil }
        let row = ordered[index]
        let chars = Array(row.text)
        guard chars.count >= 2 else { return nil }
        let r = ratio.isFinite ? min(0.95, max(0.05, ratio)) : 0.5
        let cut = min(chars.count - 1, max(1, Int((Double(chars.count) * r).rounded())))
        let left = String(chars[..<cut]).trimmingCharacters(in: .whitespaces)
        let right = String(chars[cut...]).trimmingCharacters(in: .whitespaces)
        guard !left.isEmpty, !right.isEmpty else { return nil }
        let mid = row.start + (row.end - row.start) * r
        var out = ordered
        out[index] = SubtitleRow(id: row.id, start: row.start, end: mid, text: left)
        out.insert(SubtitleRow(id: newID,
                               start: mid + 0.05,
                               end: max(row.end, mid + 0.25),
                               text: right),
                   at: index + 1)
        return out
    }

    /// 改一行的入点 / 出点：start ≥ 0、end ≥ start + 0.2；非法返回 nil。
    static func retime(_ rows: [SubtitleRow], at index: Int,
                       start: TimeInterval, end: TimeInterval) -> [SubtitleRow]? {
        let ordered = sorted(rows)
        guard ordered.indices.contains(index), start.isFinite, end.isFinite else { return nil }
        let s = max(0, start)
        guard end > s else { return nil }
        var out = ordered
        out[index].start = s
        out[index].end = max(end, s + 0.2)
        return sorted(out)
    }

    static func sorted(_ rows: [SubtitleRow]) -> [SubtitleRow] {
        rows.sorted { $0.start < $1.start }
    }

    /// 拼接两段文字：任一侧是 CJK 就不加空格（与自动字幕同一口径）。
    static func join(_ left: String, _ right: String) -> String {
        let cjk: ClosedRange<UInt32> = 0x3400...0x9FFF
        let leftCJK = left.unicodeScalars.last.map { cjk.contains($0.value) } ?? false
        let rightCJK = right.unicodeScalars.first.map { cjk.contains($0.value) } ?? false
        let l = left.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = right.trimmingCharacters(in: .whitespacesAndNewlines)
        if leftCJK || rightCJK { return l + r }
        if l.isEmpty { return r }
        if r.isEmpty { return l }
        return l + " " + r
    }
}
