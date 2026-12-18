import CryptoKit
import Foundation

/// 技能目录整树版本快照纯逻辑（v0.9.38 A-09，Foundation-only 进 harness）。
///
/// 树版本 = `manifest.json` + `files/` 镜像；安全限制沿用 A-08（200 文件/
/// 4MB 单文件/16MB 总量/10 版），只接受普通相对路径，拒绝符号链接/越界。
nonisolated enum SkillTreeHistoryCore {
    static let schemaVersion = 1
    static let maxFiles = 200
    static let maxFileBytes = 4 * 1024 * 1024
    static let maxTotalBytes = 16 * 1024 * 1024
    static let keepCount = 10

    struct FileEntry: Codable, Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var skillName: String
        var savedAt: Date
        var files: [FileEntry]
        var contentSHA256: String
    }

    enum ChangeKind: String, Codable, Equatable, Sendable {
        case added, removed, changed, unchanged
    }

    struct FileChange: Codable, Equatable, Sendable {
        var path: String
        var kind: ChangeKind
        var oldBytes: Int?
        var newBytes: Int?
        var oldSHA256: String?
        var newSHA256: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["path": path, "kind": kind.rawValue]
            if let oldBytes { out["oldBytes"] = oldBytes }
            if let newBytes { out["newBytes"] = newBytes }
            if let oldSHA256 { out["oldSHA256"] = oldSHA256 }
            if let newSHA256 { out["newSHA256"] = newSHA256 }
            return out
        }
    }

    enum SnapshotError: String, Error, Equatable, Sendable {
        case notDirectory = "skill-not-a-directory"
        case unsafeEntry = "unsafe-entry"
        case tooManyFiles = "too-many-files"
        case tooLarge = "package-too-large"
        case ioFailed = "snapshot-failed"
    }

    struct TreeVersion: Equatable, Sendable {
        var id: String
        var skillName: String
        var savedAt: Date
        var bytes: Int
        var fileCount: Int
        var sha256: String
        var manifest: Manifest
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func normalizedDigest(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count == 64,
              value.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 102)
              }) else { return nil }
        return value
    }

    static func validateRelativePath(_ raw: String) -> Bool {
        guard !raw.isEmpty, !raw.hasPrefix("/"), !raw.contains("\\"),
              !raw.contains("\0") else { return false }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// 按 path 排序后的 `path|bytes|sha256\n` 的 SHA-256。
    static func contentHash(files: [FileEntry]) -> String {
        let text = files.sorted { $0.path < $1.path }
            .map { "\($0.path)|\($0.bytes)|\($0.sha256)\n" }
            .joined()
        return sha256Hex(Data(text.utf8))
    }

    static func validateManifest(_ manifest: Manifest) -> String? {
        guard manifest.schemaVersion == schemaVersion else { return "unsupported-schema" }
        guard !manifest.skillName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "invalid-manifest"
        }
        guard manifest.files.count <= maxFiles else { return "too-many-files" }
        var seen = Set<String>()
        var total = 0
        for file in manifest.files {
            guard validateRelativePath(file.path) else { return "unsafe-entry" }
            guard seen.insert(file.path).inserted else { return "invalid-manifest" }
            guard file.bytes >= 0, file.bytes <= maxFileBytes else {
                return file.bytes > maxFileBytes ? "package-too-large" : "invalid-manifest"
            }
            guard let digest = normalizedDigest(file.sha256), digest == file.sha256 else {
                return "invalid-manifest"
            }
            total += file.bytes
            guard total <= maxTotalBytes else { return "package-too-large" }
        }
        guard let expected = normalizedDigest(manifest.contentSHA256),
              expected == contentHash(files: manifest.files) else { return "hash-mismatch" }
        return nil
    }

    private static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }

    static func versionID(date: Date = Date(), uuid: UUID = UUID()) -> String {
        let stamp = formatter().string(from: date)
        let suffix = uuid.uuidString.replacingOccurrences(of: "-", with: "")
            .prefix(8).lowercased()
        return "tree-\(stamp)-\(suffix)"
    }

    static func parseVersionDate(_ id: String) -> Date? {
        guard validateVersionID(id) else { return nil }
        let start = id.index(id.startIndex, offsetBy: 5)
        let end = id.index(start, offsetBy: 19)
        return formatter().date(from: String(id[start..<end]))
    }

    static func validateVersionID(_ id: String) -> Bool {
        guard id.count == 33, id.hasPrefix("tree-") else { return false }
        let stampStart = id.index(id.startIndex, offsetBy: 5)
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
        // 形如 yyyyMMdd-HHmmss-SSS
        let parts = stamp.split(separator: "-")
        guard parts.count == 3, parts[0].count == 8, parts[1].count == 6,
              parts[2].count == 3,
              parts.allSatisfy({ $0.allSatisfy { $0.isNumber } }) else { return false }
        return formatter().date(from: stamp) != nil
    }

    static func diffFiles(previous: [FileEntry], current: [FileEntry]) -> [FileChange] {
        let old = Dictionary(uniqueKeysWithValues: previous.map { ($0.path, $0) })
        let new = Dictionary(uniqueKeysWithValues: current.map { ($0.path, $0) })
        var changes: [FileChange] = []
        for path in Set(old.keys).union(new.keys).sorted() {
            let before = old[path]
            let after = new[path]
            let kind: ChangeKind
            if before == nil { kind = .added }
            else if after == nil { kind = .removed }
            else if before?.bytes != after?.bytes || before?.sha256 != after?.sha256 {
                kind = .changed
            } else { kind = .unchanged }
            changes.append(FileChange(
                path: path, kind: kind,
                oldBytes: before?.bytes, newBytes: after?.bytes,
                oldSHA256: before?.sha256, newSHA256: after?.sha256))
        }
        return changes
    }

    static func pruned(_ entries: [(id: String, date: Date)],
                       keep: Int = keepCount) -> [String] {
        let sorted = entries.sorted { a, b in
            a.date != b.date ? a.date > b.date : a.id > b.id
        }
        guard sorted.count > max(0, keep) else { return [] }
        return sorted.dropFirst(max(0, keep)).map(\.id).reversed()
    }
}
