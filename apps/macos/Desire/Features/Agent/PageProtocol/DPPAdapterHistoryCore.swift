import CryptoKit
import Foundation

/// DPP 适配包更新前快照/回滚纯逻辑（v0.9.39 F-10，Foundation-only 进 harness）。
nonisolated enum DPPAdapterHistoryCore {
    static let schemaVersion = 1
    static let maxHistory = 8
    static let maxEntryBytes = 2_000_000

    enum Reason: String, Codable, Equatable, Sendable {
        case update
        case draftReplace = "draft-replace"
        case preRestore = "pre-restore"
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var adapterName: String
        var savedAt: Date
        var reason: String
        var adapterVersion: Int?
        var packageHash: String
        var bytes: Int
        var sourceFile: String

        init(schemaVersion: Int = DPPAdapterHistoryCore.schemaVersion,
             adapterName: String, savedAt: Date, reason: Reason,
             adapterVersion: Int?, packageHash: String, bytes: Int, sourceFile: String) {
            self.schemaVersion = schemaVersion
            self.adapterName = adapterName
            self.savedAt = savedAt
            self.reason = reason.rawValue
            self.adapterVersion = adapterVersion
            self.packageHash = packageHash
            self.bytes = bytes
            self.sourceFile = sourceFile
        }

        private enum CodingKeys: String, CodingKey {
            case schemaVersion, adapterName, savedAt, reason, adapterVersion,
                 packageHash, bytes, sourceFile
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion)
                ?? DPPAdapterHistoryCore.schemaVersion
            adapterName = try c.decodeIfPresent(String.self, forKey: .adapterName) ?? ""
            savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date.distantPast
            reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
            adapterVersion = try c.decodeIfPresent(Int.self, forKey: .adapterVersion)
            packageHash = try c.decodeIfPresent(String.self, forKey: .packageHash) ?? ""
            bytes = try c.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            sourceFile = try c.decodeIfPresent(String.self, forKey: .sourceFile) ?? ""
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(schemaVersion, forKey: .schemaVersion)
            try c.encode(adapterName, forKey: .adapterName)
            try c.encode(savedAt, forKey: .savedAt)
            try c.encode(reason, forKey: .reason)
            try c.encodeIfPresent(adapterVersion, forKey: .adapterVersion)
            try c.encode(packageHash, forKey: .packageHash)
            try c.encode(bytes, forKey: .bytes)
            try c.encode(sourceFile, forKey: .sourceFile)
        }
    }

    struct EntryInfo: Equatable, Sendable {
        var id: String
        var savedAt: Date
        var reason: String
        var adapterVersion: Int?
        var bytes: Int
        var packageHash: String
        var valid: Bool
        var invalidReason: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id,
                "savedAt": savedAt.timeIntervalSince1970,
                "savedAtISO": ISO8601DateFormatter().string(from: savedAt),
                "reason": reason,
                "bytes": bytes,
                "packageHash": packageHash,
                "valid": valid,
            ]
            if let adapterVersion { out["version"] = adapterVersion }
            if let invalidReason { out["invalidReason"] = invalidReason }
            return out
        }
    }

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f
    }

    static func entryID(date: Date = Date(), uuid: UUID = UUID()) -> String {
        let stamp = formatter().string(from: date)
        let suffix = uuid.uuidString.replacingOccurrences(of: "-", with: "")
            .prefix(8).lowercased()
        return "backup-\(stamp)-\(suffix)"
    }

    static func validateEntryID(_ id: String) -> Bool {
        guard id.count == 35, id.hasPrefix("backup-") else { return false }
        let start = id.index(id.startIndex, offsetBy: 7)
        let end = id.index(start, offsetBy: 19)
        let stamp = String(id[start..<end])
        let after = id.index(end, offsetBy: 1)
        guard id[id.index(before: after)] == "-" else { return false }
        let suffix = id[after...]
        guard suffix.count == 8,
              suffix.unicodeScalars.allSatisfy({
                  ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
              }) else { return false }
        let parts = stamp.split(separator: "-")
        guard parts.count == 3, parts[0].count == 8, parts[1].count == 6,
              parts[2].count == 3,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return false }
        return formatter().date(from: stamp) != nil
    }

    static func parseDate(_ id: String) -> Date? {
        guard validateEntryID(id) else { return nil }
        let start = id.index(id.startIndex, offsetBy: 7)
        let end = id.index(start, offsetBy: 19)
        return formatter().date(from: String(id[start..<end]))
    }

    static func validName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed == name && !name.contains("/") && !name.contains("\\")
            && name != "." && name != ".." && !name.contains("\0")
    }

    static func normalizedDigest(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count == 64,
              value.unicodeScalars.allSatisfy({
                  ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
              }) else { return nil }
        return value
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func validateManifest(_ manifest: Manifest) -> String? {
        guard manifest.schemaVersion == schemaVersion else { return "unsupported-schema" }
        guard validName(manifest.adapterName) else { return "invalid-name" }
        guard !manifest.reason.isEmpty else { return "invalid-reason" }
        guard manifest.bytes > 0, manifest.bytes <= maxEntryBytes else { return "invalid-size" }
        guard let digest = normalizedDigest(manifest.packageHash),
              digest == manifest.packageHash else { return "invalid-digest" }
        guard validName(manifest.sourceFile) else { return "invalid-source-file" }
        if let version = manifest.adapterVersion, version <= 0 { return "invalid-version" }
        return nil
    }

    /// 返回超出最近 keep 份、应删除的最旧 id（先旧后新）。
    static func pruned(_ entries: [(id: String, date: Date)],
                       keep: Int = maxHistory) -> [String] {
        let sorted = entries.sorted { a, b in
            a.date != b.date ? a.date > b.date : a.id > b.id
        }
        guard sorted.count > max(0, keep) else { return [] }
        return sorted.dropFirst(max(0, keep)).map(\.id).reversed()
    }
}
