import Foundation

/// 技能版本历史与行级 diff 的纯逻辑（v0.9.25 ②-1，Foundation-only，进 harness）。
/// 快照命名/保留上限/diff 都在这里；落盘、恢复与 SkillStore 写入路径接线在
/// `SkillHistoryStore`。
nonisolated enum SkillHistoryCore {
    static let keepCount = 10
    static let maxDiffInputLines = 1_500
    static let maxDiffOutputLines = 2_000

    enum Failure: String, Error, Equatable {
        case invalidName = "invalid skill name"
        case invalidVersion = "invalid version id"
        case versionNotFound = "version not found"
        case emptyContent = "skill content is empty"
        case skillNotFound = "skill not found"
        case writeFailed = "could not write skill file"
        case unsafeEntry = "unsafe-entry"
        case tooManyFiles = "too-many-files"
        case tooLarge = "package-too-large"
        case backupFailed = "backup-failed"
        case restoreFailed = "restore-failed"
        case verifyFailed = "verify-failed"
    }

    /// 文件系统安全的名字（保留中文/字母数字/._-；其余换 '-'；去首尾点/空白）。
    static func safeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        for ch in trimmed {
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == "." {
                out.append(ch)
            } else {
                out.append("-")
            }
        }
        while out.hasPrefix(".") { out.removeFirst() }
        while out.hasSuffix(".") { out.removeLast() }
        return out.isEmpty ? "skill" : String(out.prefix(80))
    }

    /// 版本文件名：`<UTC yyyyMMdd-HHmmss-SSS>.md`；existing 冲突时追加 `-2`/`-3`。
    static func versionFileName(date: Date, existing: Set<String>) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let base = formatter.string(from: date)
        var candidate = base + ".md"
        var suffix = 2
        while existing.contains(candidate) {
            candidate = "\(base)-\(suffix).md"
            suffix += 1
        }
        return candidate
    }

    /// 从版本文件名解析时间（UTC）；失败回 nil（调用方可退回文件 mtime）。
    static func date(fromVersionFileName name: String) -> Date? {
        let stem = (name as NSString).deletingPathExtension
        let parts = stem.split(separator: "-")
        guard parts.count >= 3 else { return nil }
        let stamp = "\(parts[0])-\(parts[1])-\(parts[2])"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.date(from: stamp)
    }

    /// 只保留最新 `limit` 份（按文件名/时间倒序，保留前面 limit 个；返回要删除的）。
    static func pruned(_ files: [(name: String, date: Date)], keep: Int = keepCount) -> [String] {
        let sorted = files.sorted { a, b in
            a.date != b.date ? a.date > b.date : a.name > b.name
        }
        guard sorted.count > max(0, keep) else { return [] }
        return sorted.dropFirst(max(0, keep)).map(\.name)
    }

    enum DiffKind: String, Equatable, Sendable {
        case equal, insert, delete
    }

    struct DiffLine: Equatable, Sendable {
        let kind: DiffKind
        let oldLine: Int?
        let newLine: Int?
        let text: String
    }

    struct DiffResult: Equatable, Sendable {
        let lines: [DiffLine]
        let truncated: Bool
        let added: Int
        let removed: Int
    }

    /// 行级 diff（LCS）：大输入封顶行数并标 truncated；超过 LCS 预算时退化为
    /// 整段删+插（仍诚实标 truncated）。
    static func lineDiff(old: String, new: String) -> DiffResult {
        let oldLines = splitLines(old)
        let newLines = splitLines(new)
        let oldCap = Array(oldLines.prefix(maxDiffInputLines))
        let newCap = Array(newLines.prefix(maxDiffInputLines))
        let inputTruncated = oldLines.count > oldCap.count || newLines.count > newCap.count
        let n = oldCap.count, m = newCap.count
        let budget = 1_200_000
        if n == 0 && m == 0 {
            return DiffResult(lines: [], truncated: inputTruncated, added: 0, removed: 0)
        }
        if n * m > budget {
            var out: [DiffLine] = []
            for (i, line) in oldCap.enumerated() {
                out.append(DiffLine(kind: .delete, oldLine: i + 1, newLine: nil, text: line))
            }
            for (j, line) in newCap.enumerated() {
                out.append(DiffLine(kind: .insert, oldLine: nil, newLine: j + 1, text: line))
            }
            return finish(out, truncated: true)
        }
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = oldCap[i] == newCap[j]
                        ? dp[i + 1][j + 1] + 1
                        : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var out: [DiffLine] = []
        var i = 0, j = 0
        while i < n && j < m {
            if oldCap[i] == newCap[j] {
                out.append(DiffLine(kind: .equal, oldLine: i + 1, newLine: j + 1, text: oldCap[i]))
                i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                out.append(DiffLine(kind: .delete, oldLine: i + 1, newLine: nil, text: oldCap[i]))
                i += 1
            } else {
                out.append(DiffLine(kind: .insert, oldLine: nil, newLine: j + 1, text: newCap[j]))
                j += 1
            }
        }
        while i < n {
            out.append(DiffLine(kind: .delete, oldLine: i + 1, newLine: nil, text: oldCap[i]))
            i += 1
        }
        while j < m {
            out.append(DiffLine(kind: .insert, oldLine: nil, newLine: j + 1, text: newCap[j]))
            j += 1
        }
        return finish(out, truncated: inputTruncated)
    }

    private static func finish(_ lines: [DiffLine], truncated: Bool) -> DiffResult {
        let added = lines.filter { $0.kind == .insert }.count
        let removed = lines.filter { $0.kind == .delete }.count
        let capped = Array(lines.prefix(maxDiffOutputLines))
        return DiffResult(lines: capped,
                          truncated: truncated || capped.count < lines.count,
                          added: added, removed: removed)
    }

    static func splitLines(_ text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if normalized.isEmpty { return [] }
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// 校验恢复目标：version id 只能是安全文件名且属于该技能目录。
    static func validateRestore(skillName: String, versionID: String) -> Failure? {
        guard !safeName(skillName).isEmpty, skillName == skillName.trimmingCharacters(in: .whitespacesAndNewlines),
              !skillName.isEmpty else { return .invalidName }
        guard versionID == (versionID as NSString).lastPathComponent,
              !versionID.contains("/"), !versionID.contains(".."),
              versionID.hasSuffix(".md"), versionID.count > 3 else {
            return .invalidVersion
        }
        return nil
    }
}
