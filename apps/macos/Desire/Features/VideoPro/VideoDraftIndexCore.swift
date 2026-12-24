import CryptoKit
import Foundation

/// VideoPro 草稿清单索引纯逻辑（v0.9.52 V-24，Foundation-only 进 harness）。
///
/// 草稿文件按 `sourceKey` 的 FNV-1a 64 位 hash 命名（`<16hex>.dtl`）；
/// 索引只是旁路元数据（keyHash → sourceKey/title/projectPath/modified），
/// 损坏/缺失可忽略并以目录扫描为准；不含工程正文。
nonisolated enum VideoDraftIndexCore {
    static let schema = "desire-video-draft-index/1"
    static let maxEntries = 500

    enum Failure: Error, Equatable, Sendable {
        case invalidSchema
        case tooLarge
        case invalidInput
    }

    struct Entry: Codable, Equatable, Sendable {
        var keyHash: String
        var sourceKey: String
        var title: String
        var projectPath: String?
        var modified: Date?
        var bytes: Int?
    }

    struct IndexFile: Codable, Equatable, Sendable {
        var schema: String = VideoDraftIndexCore.schema
        var entries: [Entry] = []
    }

    struct DraftItem: Equatable, Sendable {
        var keyHash: String
        var title: String
        var projectPath: String?
        var modified: Date?
        var bytes: Int
        var isCurrent: Bool
        var corrupt: Bool
    }

    static func keyHash(for sourceKey: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in sourceKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(format: "%016llx", hash)
    }

    static func isUntitledKey(_ sourceKey: String) -> Bool {
        sourceKey == "untitled" || sourceKey.hasPrefix("untitled-")
    }

    static func sessionKey(sessionID: UUID) -> String {
        "untitled-\(sessionID.uuidString)"
    }

    static func validKeyHash(_ raw: String) -> Bool {
        raw.count == 16 && raw.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    static func makeEntry(sourceKey: String, title: String, projectPath: String?,
                          modified: Date?, bytes: Int?) -> Entry {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return Entry(keyHash: keyHash(for: sourceKey), sourceKey: sourceKey,
                     title: cleanTitle.isEmpty ? String(localized: "Untitled") : String(cleanTitle.prefix(200)),
                     projectPath: projectPath, modified: modified, bytes: bytes)
    }

    /// 合并/更新索引（同 keyHash 取更新 modified 的一条；超上限裁最旧）。
    static func merged(_ existing: [Entry], adding entry: Entry) -> [Entry] {
        var out = existing.filter { $0.keyHash != entry.keyHash }
        out.append(entry)
        out.sort { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        if out.count > maxEntries { out.removeLast(out.count - maxEntries) }
        return out
    }

    static func encode(_ index: IndexFile) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try? encoder.encode(index)
        guard let data, data.count <= 512 * 1024 else { return nil }
        return data
    }

    static func decode(_ data: Data) -> IndexFile? {
        guard data.count <= 512 * 1024 else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(IndexFile.self, from: data),
              file.schema == schema else { return nil }
        var seen = Set<String>()
        let entries = file.entries.filter { entry in
            validKeyHash(entry.keyHash) && seen.insert(entry.keyHash).inserted
        }
        return IndexFile(schema: schema, entries: Array(entries.prefix(maxEntries)))
    }

    /// 合并目录扫描到的 .dtl 文件与索引：扫描结果为准（存在/大小/修改时间），
    /// 索引补充 sourceKey/title/projectPath；corrupt = 目录中无法解码的 .dtl。
    /// 排序：modified 倒序；当前会话键置顶标记 `isCurrent`（不改变排序）。
    static func buildList(scanned: [(keyHash: String, modified: Date?, bytes: Int, corrupt: Bool)],
                          index: [Entry], currentKeyHash: String?) -> [DraftItem] {
        let byHash = Dictionary(index.map { ($0.keyHash, $0) }, uniquingKeysWith: { _, new in new })
        var items: [DraftItem] = []
        for file in scanned {
            let meta = byHash[file.keyHash]
            let title: String
            if file.corrupt {
                title = String(localized: "Corrupt draft")
            } else if let meta, !meta.title.isEmpty {
                title = meta.title
            } else if let meta, let projectPath = meta.projectPath, !projectPath.isEmpty {
                title = (projectPath as NSString).lastPathComponent
            } else if let meta, meta.sourceKey.hasPrefix("untitled-") {
                title = String(localized: "Untitled")
            } else if let meta, !meta.sourceKey.isEmpty {
                title = (meta.sourceKey as NSString).lastPathComponent
            } else {
                title = String(localized: "Untitled")
            }
            items.append(DraftItem(
                keyHash: file.keyHash,
                title: title,
                projectPath: meta?.projectPath,
                modified: file.modified,
                bytes: file.bytes,
                isCurrent: file.keyHash == currentKeyHash,
                corrupt: file.corrupt))
        }
        // 索引里有但目录没有的条目被忽略（草稿已被删/清理）。
        items.sort { a, b in
            if a.corrupt != b.corrupt { return a.corrupt }
            return (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
        }
        return items
    }
}
