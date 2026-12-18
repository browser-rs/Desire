import Foundation

/// `.desimage` 多代备份历史纯逻辑（v0.9.38 I-09，Foundation-only 进 harness）。
///
/// 在既有固定 `.bak` 之外保留最多 3 份更早备份（隐藏目录
/// `.<targetName>.history/backup-<UTC时间>-<uuid8>/`）；entry 名称安全校验、
/// 排序保留与恢复选择均无 I/O。
nonisolated enum ImageProjectBackupHistoryCore {
    static let maxHistory = 3

    struct EntryInfo: Equatable, Sendable {
        var id: String
        var savedAt: Date
        var valid: Bool
        var bytes: Int?
        var fileCount: Int?
        var layerCount: Int?
    }

    private static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }

    static func historyDirectory(for target: URL) -> URL {
        target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).history", isDirectory: true)
    }

    static func entryID(date: Date = Date(), uuid: UUID = UUID()) -> String {
        let stamp = formatter().string(from: date)
        let suffix = uuid.uuidString.replacingOccurrences(of: "-", with: "")
            .prefix(8).lowercased()
        return "backup-\(stamp)-\(suffix)"
    }

    static func validateEntryID(_ id: String) -> Bool {
        guard id.count == 35, id.hasPrefix("backup-") else { return false }
        let stampStart = id.index(id.startIndex, offsetBy: 7)
        let stampEnd = id.index(stampStart, offsetBy: 19)
        let stamp = String(id[stampStart..<stampEnd])
        let afterStamp = id.index(stampEnd, offsetBy: 1)
        guard id[id.index(before: afterStamp)] == "-" else { return false }
        let suffix = id[afterStamp...]
        guard suffix.count == 8,
              suffix.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 102)
              }) else { return false }
        let parts = stamp.split(separator: "-")
        guard parts.count == 3, parts[0].count == 8, parts[1].count == 6,
              parts[2].count == 3 else { return false }
        return formatter().date(from: stamp) != nil
    }

    static func parseDate(_ id: String) -> Date? {
        guard validateEntryID(id) else { return nil }
        let start = id.index(id.startIndex, offsetBy: 7)
        let end = id.index(start, offsetBy: 19)
        return formatter().date(from: String(id[start..<end]))
    }

    static func entryURL(target: URL, id: String) -> URL? {
        guard validateEntryID(id) else { return nil }
        return historyDirectory(for: target).appendingPathComponent(id, isDirectory: true)
    }

    /// 返回超出最近 `keep` 份、应删除的最旧 id（先旧后新）。
    static func pruned(_ entries: [(id: String, date: Date)],
                       keep: Int = maxHistory) -> [String] {
        let sorted = entries.sorted { a, b in
            a.date != b.date ? a.date > b.date : a.id > b.id
        }
        guard sorted.count > max(0, keep) else { return [] }
        return sorted.dropFirst(max(0, keep)).map(\.id).reversed()
    }

    static func selectEntry(_ entries: [EntryInfo], id: String) -> EntryInfo? {
        entries.first(where: { $0.id == id && $0.valid })
    }

    struct Summary: Equatable, Sendable {
        var validCount: Int
        var invalidCount: Int
        var totalBytes: Int64
    }

    static func summary(_ entries: [EntryInfo]) -> Summary {
        let valid = entries.filter(\.valid)
        let total = valid.reduce(Int64(0)) { $0 + Int64($1.bytes ?? 0) }
        return Summary(validCount: valid.count, invalidCount: entries.count - valid.count,
                       totalBytes: total)
    }

    static func invalidEntries(_ entries: [EntryInfo]) -> [EntryInfo] {
        entries.filter { !$0.valid }
    }

    static func canDelete(_ entries: [EntryInfo], id: String) -> Bool {
        validateEntryID(id) && entries.contains { $0.id == id }
    }

    /// 检查历史版本另存输出路径：不能是当前工程/.bak，也不能落在历史目录内。
    static func validateOutputPath(target: URL, backup: URL, historyDirectory: URL,
                                   output raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return "invalid-input" }
        let output = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL
        let t = target.standardizedFileURL.path
        let b = backup.standardizedFileURL.path
        let h = historyDirectory.standardizedFileURL.path
        let o = output.path
        if o == t || o == b { return "invalid-output" }
        if o == h || o.hasPrefix(h + "/") { return "invalid-output" }
        return nil
    }
}
