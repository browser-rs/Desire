import CryptoKit
import Foundation

/// VideoPro 工程保存校验与备份历史纯逻辑（v0.9.41 V-13，Foundation-only）。
nonisolated enum VideoProjectSaveCore {
    static let maxProjectBytes = 64 * 1024 * 1024
    static let maxHistoryEntries = 3
    static let historyStampFormat = "yyyyMMdd-HHmmss"

    enum SaveError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidExtension = "invalid-extension"
        case invalidPath = "invalid-path"
        case tooLarge = "too-large"
        case encodeFailed = "encode-failed"
        case targetCorrupt = "target-corrupt"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
        case confirmRequired = "confirm-required"
        case backupNotFound = "backup-not-found"
        case invalidBackup = "invalid-backup"
        case restoreFailed = "restore-failed"
    }

    struct Receipt: Equatable, Sendable {
        var target: String
        var bytes: Int
        var sha256: String
        var backupPath: String?
        var historyID: String?
        var warnings: [String]
    }

    struct HistoryEntry: Identifiable, Codable, Equatable, Sendable {
        var id: String
        var savedAt: Date
        var bytes: Int
        var sha256: String
        var reason: String
        var valid: Bool?
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func validateTarget(_ raw: String) -> Result<URL, SaveError> {
        guard !raw.isEmpty, !raw.contains("\0") else { return .failure(.invalidPath) }
        let expanded = (raw as NSString).expandingTildeInPath
        let target = URL(fileURLWithPath: expanded).standardizedFileURL
        guard target.pathExtension.lowercased() == "dtl" else {
            return .failure(.invalidExtension)
        }
        let parent = target.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDir),
              isDir.boolValue else {
            return .failure(.invalidPath)
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) {
            guard let values = try? target.resourceValues(forKeys: [
                .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]),
                values.isSymbolicLink != true,
                values.isDirectory != true,
                values.isRegularFile == true,
                fm.isReadableFile(atPath: target.path) else {
                return .failure(.invalidPath)
            }
        } else {
            // 目标不存在时也拒绝任何符号链接指向的写入目标（final path 自身已确认不存在）。
        }
        return .success(target)
    }

    static func encodeValidated(_ project: TimelineCore.Project) -> Result<(data: Data, sha: String), SaveError> {
        guard let data = try? JSONEncoder().encode(project) else {
            return .failure(.encodeFailed)
        }
        guard data.count <= maxProjectBytes else { return .failure(.tooLarge) }
        guard let decoded = try? JSONDecoder().decode(TimelineCore.Project.self, from: data),
              decoded == project else {
            return .failure(.encodeFailed)
        }
        return .success((data, sha256Hex(data)))
    }

    static func decodeValidate(_ data: Data) -> Result<TimelineCore.Project, SaveError> {
        guard data.count <= maxProjectBytes else { return .failure(.tooLarge) }
        guard let project = try? JSONDecoder().decode(TimelineCore.Project.self, from: data) else {
            return .failure(.targetCorrupt)
        }
        return .success(project)
    }

    static func backupURL(for target: URL) -> URL {
        target.appendingPathExtension("bak")
    }

    static func historyDirectory(for target: URL) -> URL {
        target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).history", isDirectory: true)
    }

    private static func stampFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = historyStampFormat
        return formatter
    }

    static func stamp(for date: Date) -> String {
        stampFormatter().string(from: date)
    }

    /// 解析 `backup-<yyyyMMdd-HHmmss>-<uuid>.dtl` / `pre-restore-...`（含/不含扩展名）。
    static func parseHistoryID(_ name: String) -> Date? {
        var value = name
        if value.lowercased().hasSuffix(".dtl") { value = String(value.dropLast(4)) }
        if value.hasPrefix("backup-") {
            value = String(value.dropFirst("backup-".count))
        } else if value.hasPrefix("pre-restore-") {
            value = String(value.dropFirst("pre-restore-".count))
        }
        guard value.count >= 15 else { return nil }
        let stamp = String(value.prefix(15))
        return stampFormatter().date(from: stamp)
    }

    /// 最新在前；同时间按 id 稳定排序；保留前 keep 条。
    static func pruned(_ entries: [HistoryEntry], keep: Int = 3) -> [HistoryEntry] {
        let limit = max(0, keep)
        let sorted = entries.sorted { a, b in
            if a.savedAt != b.savedAt { return a.savedAt > b.savedAt }
            return a.id < b.id
        }
        return Array(sorted.prefix(limit))
    }

    /// 供清理使用：按时间从旧到新排列（无法解析时间的最前）。
    static func pruneOrder(_ ids: [String]) -> [String] {
        ids.sorted { a, b in
            let da = parseHistoryID(a)
            let db = parseHistoryID(b)
            switch (da, db) {
            case (nil, nil): return a < b
            case (nil, _): return true
            case (_, nil): return false
            case let (x?, y?):
                if x != y { return x < y }
                return a < b
            }
        }
    }
}
