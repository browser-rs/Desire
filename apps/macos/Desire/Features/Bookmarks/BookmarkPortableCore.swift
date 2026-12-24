import CryptoKit
import Foundation

/// 书签可移植导出/导入纯逻辑（v0.9.53 B-26，Foundation-only 进 harness）。
///
/// 导出格式：`desire-bookmarks/1`（JSON，字段白名单 title/url/folder/tags/added + checksum）、
/// CSV 5 列（title,url,folder,added,tags）、Netscape HTML（TAGS + ADD_DATE）。
/// 导入兼容旧 JSON/CSV（4 列）/HTML（无 ADD_DATE）；预览分类 new/duplicate/conflict/invalid；
/// 冲突默认 skip、可选 merge（标签并集 + 非空标题覆盖，保留既有 id/文件夹）。
/// 不联网、不执行 HTML/JS、不移动既有书签、不自动覆盖。
nonisolated enum BookmarkPortableCore {
    static let schema = "desire-bookmarks/1"
    static let maxEntries = 20_000
    static let maxBytes = 4_000_000
    static let maxTitleChars = 500
    static let maxURLLength = 4_096
    static let maxFolderSegments = 20
    static let maxFolderSegmentChars = 255
    static let maxTagCount = 50
    static let maxTagChars = 40
    static let planTTL: TimeInterval = 600

    enum Failure: Error, Equatable, Sendable {
        case invalidInput
        case invalidEntry
        case invalidPack
        case checksumMismatch
        case tooLarge
        case tooMany
        case emptyPack
        case pathInvalid
        case fileExists
        case readFailed
        case writeFailed
        case confirmRequired
        case planNotFound
        case stalePlan
        case invalidResolution
        case nothingToApply
        case undoUnavailable
        case undoConflict

        var code: String {
            switch self {
            case .invalidInput: return "invalid-input"
            case .invalidEntry: return "invalid-entry"
            case .invalidPack: return "invalid-pack"
            case .checksumMismatch: return "checksum-mismatch"
            case .tooLarge: return "too-large"
            case .tooMany: return "too-many"
            case .emptyPack: return "empty-pack"
            case .pathInvalid: return "path-invalid"
            case .fileExists: return "file-exists"
            case .readFailed: return "read-failed"
            case .writeFailed: return "write-failed"
            case .confirmRequired: return "confirm-required"
            case .planNotFound: return "plan-not-found"
            case .stalePlan: return "stale-plan"
            case .invalidResolution: return "invalid-resolution"
            case .nothingToApply: return "nothing-to-apply"
            case .undoUnavailable: return "undo-unavailable"
            case .undoConflict: return "undo-conflict"
            }
        }

        var message: String {
            switch self {
            case .invalidInput: return String(localized: "The bookmark file is invalid.")
            case .invalidEntry: return String(localized: "The bookmark file contains an invalid bookmark.")
            case .invalidPack: return String(localized: "This file is not a Desire bookmark backup.")
            case .checksumMismatch: return String(localized: "The bookmark backup failed its checksum check.")
            case .tooLarge: return String(localized: "The bookmark file is too large.")
            case .tooMany: return String(localized: "The bookmark file has too many entries.")
            case .emptyPack: return String(localized: "The bookmark file has no bookmarks.")
            case .pathInvalid: return String(localized: "That path is not allowed.")
            case .fileExists: return String(localized: "A file already exists at that path.")
            case .readFailed: return String(localized: "Could not read the bookmark file.")
            case .writeFailed: return String(localized: "Could not write the bookmark file.")
            case .confirmRequired: return String(localized: "Confirmation is required.")
            case .planNotFound: return String(localized: "Preview the import again before applying.")
            case .stalePlan: return String(localized: "The import preview expired or bookmarks changed. Preview again.")
            case .invalidResolution: return String(localized: "The conflict choices are invalid.")
            case .nothingToApply: return String(localized: "Nothing to import.")
            case .undoUnavailable: return String(localized: "There is no import to undo.")
            case .undoConflict: return String(localized: "Bookmarks changed after the import; undo is no longer safe.")
            }
        }
    }

    enum Format: String, Equatable, Sendable, CaseIterable {
        case json
        case csv
        case html

        var fileExtension: String { rawValue }
    }

    struct Entry: Codable, Equatable, Sendable {
        var title: String
        var url: String
        var folder: [String] = []
        var tags: [String] = []
        var added: Date? = nil

        init(title: String, url: String, folder: [String] = [],
             tags: [String] = [], added: Date? = nil) {
            self.title = title
            self.url = url
            self.folder = folder
            self.tags = tags
            self.added = added
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String = BookmarkPortableCore.schema
        var exportedAt: Date
        var appVersion: String
        var count: Int
        var bookmarks: [Entry]
        var checksum: String

        private enum CodingKeys: String, CodingKey {
            case schema, exportedAt, appVersion, count, bookmarks, checksum
        }

        init(schema: String = BookmarkPortableCore.schema, exportedAt: Date,
             appVersion: String, count: Int, bookmarks: [Entry], checksum: String) {
            self.schema = schema
            self.exportedAt = exportedAt
            self.appVersion = appVersion
            self.count = count
            self.bookmarks = bookmarks
            self.checksum = checksum
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = (try? c.decodeIfPresent(String.self, forKey: .schema)) ?? ""
            exportedAt = (try? c.decodeIfPresent(Date.self, forKey: .exportedAt))
                ?? Date(timeIntervalSince1970: 0)
            appVersion = (try? c.decodeIfPresent(String.self, forKey: .appVersion)) ?? ""
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
            bookmarks = (try? c.decodeIfPresent([Entry].self, forKey: .bookmarks)) ?? []
            checksum = (try? c.decodeIfPresent(String.self, forKey: .checksum)) ?? ""
        }
    }

    struct ExistingBookmark: Equatable, Sendable {
        var id: UUID
        var title: String
        var url: String
        var folder: [String]
        var tags: [String]

        init(id: UUID, title: String, url: String, folder: [String], tags: [String]) {
            self.id = id
            self.title = title
            self.url = url
            self.folder = folder
            self.tags = tags
        }
    }

    enum PlanStatus: String, Codable, Equatable, Sendable {
        case new
        case duplicate
        case conflict
        case invalid
    }

    struct PlanEntry: Equatable, Sendable {
        var index: Int
        var title: String
        var url: String
        var folder: [String]
        var tags: [String]
        var added: Date?
        var status: PlanStatus
        var code: String? = nil
        var existingID: UUID? = nil
        var existingTitle: String? = nil
        var differences: [String] = []
        var withinFile: Bool = false
    }

    struct PlanCounts: Equatable, Sendable {
        var new = 0
        var duplicate = 0
        var conflict = 0
        var invalid = 0
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var sourceFormat: String
        var packHash: String
        var storeFingerprint: String
        var createdAt: Date
        var expiresAt: Date
        var entries: [PlanEntry]
        var counts: PlanCounts
        var warnings: [String]
    }

    enum Resolution: String, Equatable, Sendable {
        case skip, merge
    }

    struct Update: Equatable, Sendable {
        var index: Int
        var action: String // add | merge
        var entry: Entry
        var existingID: UUID?
    }

    struct ApplyResult: Equatable {
        var tree: [Bookmark]
        var added: Int
        var merged: Int
        var skipped: Int
        var invalid: Int
    }

    // MARK: - Canonical / hashing helpers

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalData<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(value)
    }

    static func checksum(for entries: [Entry]) -> String? {
        guard let data = canonicalData(entries) else { return nil }
        return sha256Hex(data)
    }

    // MARK: - Sanitize / validate

    static func normalizedURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxURLLength,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              URLComponents(string: trimmed) != nil else { return nil }
        return BookmarkImportDedupe.normalize(trimmed)
    }

    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for value in raw {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let clipped = String(trimmed.prefix(maxTagChars))
            guard seen.insert(clipped.lowercased()).inserted else { continue }
            out.append(clipped)
            if out.count >= maxTagCount { break }
        }
        return out
    }

    static func normalizedFolder(_ raw: [String]) -> [String] {
        var out: [String] = []
        for segment in raw {
            let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            out.append(String(trimmed.prefix(maxFolderSegmentChars)))
            if out.count >= maxFolderSegments { break }
        }
        return out
    }

    /// 校验原始条目（导入预览逐行）：nil = 合法。
    static func validateEntry(_ raw: Entry) -> Failure? {
        let url = raw.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty, url == raw.url, url.count <= maxURLLength else { return .invalidEntry }
        guard URLComponents(string: url) != nil else { return .invalidEntry }
        if raw.title.count > maxTitleChars { return .invalidEntry }
        if raw.folder.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).count > maxFolderSegmentChars }) {
            return .invalidEntry
        }
        if raw.tags.count > maxTagCount || raw.tags.contains(where: { $0.count > maxTagChars }) {
            return .invalidEntry
        }
        return nil
    }

    static func sanitizedEntry(_ raw: Entry) -> Entry {
        var out = raw
        let url = raw.url.trimmingCharacters(in: .whitespacesAndNewlines)
        out.url = url
        let title = raw.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty {
            let host = URLComponents(string: url)?.host?.lowercased() ?? url
            out.title = String(host.prefix(maxTitleChars))
        } else {
            out.title = String(title.prefix(maxTitleChars))
        }
        out.folder = normalizedFolder(raw.folder)
        out.tags = normalizedTags(raw.tags)
        if let added = raw.added {
            out.added = Date(timeIntervalSince1970: added.timeIntervalSince1970.rounded(.down))
        }
        return out
    }

    // MARK: - Pack make / encode / decode

    static func makePack(entries rawEntries: [Entry], appVersion: String,
                         now: Date = Date()) -> Result<Pack, Failure> {
        guard !rawEntries.isEmpty else { return .failure(.emptyPack) }
        guard rawEntries.count <= maxEntries else { return .failure(.tooMany) }
        var entries: [Entry] = []
        entries.reserveCapacity(rawEntries.count)
        for (index, raw) in rawEntries.enumerated() {
            if validateEntry(raw) != nil {
                if raw.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return .failure(.invalidEntry)
                }
                // 超长标题/标签/文件夹：导出时截断而不是拒绝整份文件。
            }
            var entry = sanitizedEntry(raw)
            if entry.url.isEmpty { return .failure(.invalidEntry) }
            if index == 0 || entry.added == nil {
                entry.added = entry.added.map { Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded(.down)) }
            }
            entries.append(entry)
        }
        guard let sum = checksum(for: entries) else { return .failure(.writeFailed) }
        let pack = Pack(exportedAt: now, appVersion: String(appVersion.prefix(64)),
                        count: entries.count, bookmarks: entries, checksum: sum)
        guard let data = encode(pack), data.count <= maxBytes else { return .failure(.tooLarge) }
        return .success(pack)
    }

    static func encode(_ pack: Pack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(pack)
    }

    static func decode(data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let pack = try? decoder.decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard pack.schema == schema else { return .failure(.invalidPack) }
        guard pack.count == pack.bookmarks.count else { return .failure(.invalidPack) }
        guard pack.bookmarks.count <= maxEntries else { return .failure(.tooMany) }
        guard let expected = checksum(for: pack.bookmarks), expected == pack.checksum else {
            return .failure(.checksumMismatch)
        }
        return .success(pack)
    }

    // MARK: - Parsing (JSON / CSV / HTML / legacy)

    static func parseJSON(_ data: Data) -> Result<[Entry], Failure> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return .failure(.invalidPack)
        }
        if let dict = object as? [String: Any], dict["schema"] != nil {
            // 带 schema 的包走严格校验（checksum/count/schema 不符一律拒绝，绝不回退当旧格式）。
            switch decode(data: data) {
            case .success(let pack): return .success(pack.bookmarks)
            case .failure(let failure): return .failure(failure)
            }
        }
        if case .success(let pack) = decode(data: data) {
            return .success(pack.bookmarks)
        }
        if let dict = object as? [String: Any], let list = dict["bookmarks"] as? [[String: Any]] {
            // 旧导出：{"bookmarks":[{title,url,folder:"A/B",added}]}
            return .success(rowsFrom(dicts: list))
        }
        if let list = object as? [[String: Any]] {
            return .success(rowsFrom(dicts: list))
        }
        return .failure(.invalidPack)
    }

    private static func rowsFrom(dicts: [[String: Any]]) -> [Entry] {
        var out: [Entry] = []
        for row in dicts {
            guard let url = row["url"] as? String else { continue }
            let title = row["title"] as? String ?? ""
            var folder: [String] = []
            if let segments = row["folder"] as? [String] {
                folder = segments
            } else if let path = row["folder"] as? String, !path.isEmpty {
                folder = path.split(separator: "/").map(String.init)
            }
            var tags: [String] = []
            if let list = row["tags"] as? [String] {
                tags = list
            } else if let raw = row["tags"] as? String {
                tags = raw.split(separator: ";").map(String.init)
            }
            var added: Date? = nil
            if let text = row["added"] as? String, !text.isEmpty {
                added = parseISO(text)
            }
            out.append(Entry(title: title, url: url, folder: folder, tags: tags, added: added))
            if out.count >= maxEntries { break }
        }
        return out
    }

    static func parseISO(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let seconds = TimeInterval(trimmed), seconds > 0, seconds < 32_503_680_000 {
            return Date(timeIntervalSince1970: seconds.rounded(.down))
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: trimmed) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: trimmed)
    }

    static func formatISO(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)))
    }

    static func parseCSV(_ text: String) -> Result<[Entry], Failure> {
        guard text.utf8.count <= maxBytes else { return .failure(.tooLarge) }
        let table = SpreadsheetReader.parseDelimited(text, delimiter: ",")
        guard let header = table.first, !header.isEmpty else { return .failure(.emptyPack) }
        let columns = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func index(_ names: [String]) -> Int? {
            for name in names {
                if let idx = columns.firstIndex(of: name) { return idx }
            }
            return nil
        }
        guard let urlCol = index(["url", "link", "href"]) else { return .failure(.invalidPack) }
        let titleCol = index(["title", "name"])
        let folderCol = index(["folder", "path"])
        let addedCol = index(["added", "addedat", "date"])
        let tagsCol = index(["tags", "tag"])
        var out: [Entry] = []
        for row in table.dropFirst() {
            guard row.indices.contains(urlCol) else { continue }
            func value(_ idx: Int?) -> String {
                guard let idx, row.indices.contains(idx) else { return "" }
                return row[idx]
            }
            let url = value(urlCol).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { continue }
            let folder = value(folderCol).split(separator: "/").map(String.init)
            let tags = value(tagsCol).split(separator: ";").map(String.init)
            out.append(Entry(title: value(titleCol), url: url, folder: folder,
                             tags: tags, added: parseISO(value(addedCol))))
            if out.count >= maxEntries { break }
        }
        return out.isEmpty ? .failure(.emptyPack) : .success(out)
    }

    static func parseHTML(_ text: String) -> Result<[Entry], Failure> {
        guard text.utf8.count <= maxBytes else { return .failure(.tooLarge) }
        let flat = BookmarkHTMLParser.flatEntries(text)
        guard !flat.isEmpty else { return .failure(.emptyPack) }
        let entries: [Entry] = flat.prefix(maxEntries).map { item in
            Entry(title: item.title, url: item.url, folder: item.folder,
                  tags: item.tags, added: item.added)
        }
        return .success(entries)
    }

    static func parse(data: Data, format: Format) -> Result<[Entry], Failure> {
        switch format {
        case .json:
            return parseJSON(data)
        case .csv:
            guard let text = String(data: data, encoding: .utf8) else { return .failure(.readFailed) }
            return parseCSV(text)
        case .html:
            guard let text = String(data: data, encoding: .utf8) else { return .failure(.readFailed) }
            return parseHTML(text)
        }
    }

    /// 按扩展名/首字符猜测格式（Service 与测试用）。
    static func guessFormat(fileName: String, data: Data) -> Format {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "html" || ext == "htm" { return .html }
        if ext == "csv" { return .csv }
        if ext == "json" { return .json }
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("<!DOCTYPE") || trimmed.hasPrefix("<DL") || trimmed.lowercased().hasPrefix("<dt") {
                return .html
            }
            if trimmed.hasPrefix("title,") || trimmed.hasPrefix("\"title\",") { return .csv }
        }
        return .json
    }

    // MARK: - Encoding helpers

    static func encodeJSON(_ pack: Pack) -> Data? {
        encode(pack)
    }

    static func encodeCSV(_ entries: [Entry]) -> String {
        var lines = ["title,url,folder,added,tags"]
        for entry in entries {
            let folder = entry.folder.joined(separator: "/")
            let added = entry.added.map { formatISO($0) } ?? ""
            let tags = entry.tags.joined(separator: ";")
            lines.append(SpreadsheetBuffer.csvLine([entry.title, entry.url, folder, added, tags]))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func htmlEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Netscape HTML（TAGS + ADD_DATE），按 folder 路径嵌套 DL。
    static func encodeHTML(_ entries: [Entry]) -> String {
        final class FolderNode {
            var name: String
            var children: [FolderNode] = []
            var leaves: [Entry] = []
            init(name: String) { self.name = name }
        }
        let root = FolderNode(name: "")
        func node(for path: [String]) -> FolderNode {
            var cur = root
            for segment in path {
                if let hit = cur.children.first(where: { $0.name == segment }) {
                    cur = hit
                } else {
                    let next = FolderNode(name: segment)
                    cur.children.append(next)
                    cur = next
                }
            }
            return cur
        }
        for entry in entries {
            node(for: normalizedFolder(entry.folder)).leaves.append(entry)
        }
        var lines: [String] = [
            "<!DOCTYPE NETSCAPE-Bookmark-file-1>",
            "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">",
            "<TITLE>Bookmarks</TITLE>",
            "<H1>Bookmarks</H1>",
            "<DL><p>",
        ]
        func emitLeaf(_ entry: Entry, indent: String) {
            var attrs = "HREF=\"\(htmlEscape(entry.url))\""
            if let added = entry.added {
                attrs += " ADD_DATE=\"\(Int(added.timeIntervalSince1970))\""
            }
            if !entry.tags.isEmpty {
                attrs += " TAGS=\"\(htmlEscape(entry.tags.joined(separator: ",")))\""
            }
            lines.append("\(indent)<DT><A \(attrs)>\(htmlEscape(entry.title))</A>")
        }
        func emit(_ node: FolderNode, indent: String) {
            for leaf in node.leaves { emitLeaf(leaf, indent: indent) }
            for child in node.children {
                lines.append("\(indent)<DT><H3>\(htmlEscape(child.name))</H3>")
                lines.append("\(indent)<DL><p>")
                emit(child, indent: indent + "    ")
                lines.append("\(indent)</DL><p>")
            }
        }
        emit(root, indent: "    ")
        lines.append("</DL><p>")
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Plan

    static func storeFingerprint(_ existing: [ExistingBookmark]) -> String {
        let parts = existing
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { item in
                let norm = normalizedURL(item.url) ?? item.url
                let folder = normalizedFolder(item.folder).joined(separator: "/").lowercased()
                let tags = normalizedTags(item.tags).map { $0.lowercased() }.joined(separator: ",")
                return "\(item.id.uuidString)|\(norm)|\(item.title)|\(folder)|\(tags)"
            }
            .joined(separator: "\n")
        return sha256Hex(Data(parts.utf8))
    }

    private static func planHash(storeFingerprint: String, entries: [PlanEntry]) -> String {
        struct HashEntry: Codable {
            var index: Int
            var title: String
            var url: String
            var folder: [String]
            var tags: [String]
            var status: String
            var existingID: String?
            var differences: [String]
            var withinFile: Bool
        }
        let hashEntries = entries.map {
            HashEntry(index: $0.index, title: $0.title, url: $0.url, folder: $0.folder,
                      tags: $0.tags, status: $0.status.rawValue,
                      existingID: $0.existingID?.uuidString.lowercased(),
                      differences: $0.differences, withinFile: $0.withinFile)
        }
        struct Input: Codable {
            var storeFingerprint: String
            var entries: [HashEntry]
        }
        guard let data = canonicalData(Input(storeFingerprint: storeFingerprint, entries: hashEntries)) else {
            return ""
        }
        return sha256Hex(data)
    }

    static func makePlan(entries rawEntries: [Entry], existing: [ExistingBookmark],
                         sourceFormat: String, now: Date = Date()) -> Plan {
        var existingByURL: [String: ExistingBookmark] = [:]
        for item in existing {
            if let norm = normalizedURL(item.url), existingByURL[norm] == nil {
                existingByURL[norm] = item
            }
        }
        var seenWithin = Set<String>()
        var entries: [PlanEntry] = []
        var counts = PlanCounts()
        var warnings: [String] = []
        let limited = Array(rawEntries.prefix(maxEntries))
        if rawEntries.count > maxEntries { warnings.append("entries-truncated") }
        for (index, raw) in limited.enumerated() {
            if let failure = validateEntry(raw) {
                entries.append(PlanEntry(index: index, title: raw.title, url: raw.url,
                                         folder: raw.folder, tags: raw.tags, added: raw.added,
                                         status: .invalid, code: failure.code))
                counts.invalid += 1
                continue
            }
            let entry = sanitizedEntry(raw)
            guard let norm = normalizedURL(entry.url) else {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         folder: entry.folder, tags: entry.tags, added: entry.added,
                                         status: .invalid, code: Failure.invalidEntry.code))
                counts.invalid += 1
                continue
            }
            guard seenWithin.insert(norm).inserted else {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         folder: entry.folder, tags: entry.tags, added: entry.added,
                                         status: .duplicate, differences: ["within-file"],
                                         withinFile: true))
                counts.duplicate += 1
                continue
            }
            guard let match = existingByURL[norm] else {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         folder: entry.folder, tags: entry.tags, added: entry.added,
                                         status: .new))
                counts.new += 1
                continue
            }
            var differences: [String] = []
            if match.title != entry.title { differences.append("title") }
            if normalizedFolder(match.folder) != entry.folder { differences.append("folder") }
            if normalizedTags(match.tags).map({ $0.lowercased() }) != entry.tags.map({ $0.lowercased() }) {
                differences.append("tags")
            }
            if differences.isEmpty {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         folder: entry.folder, tags: entry.tags, added: entry.added,
                                         status: .duplicate, existingID: match.id,
                                         existingTitle: match.title))
                counts.duplicate += 1
            } else {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         folder: entry.folder, tags: entry.tags, added: entry.added,
                                         status: .conflict, existingID: match.id,
                                         existingTitle: match.title, differences: differences))
                counts.conflict += 1
            }
        }
        if counts.duplicate > 0 { warnings.append("duplicates-skipped") }
        if counts.conflict > 0 { warnings.append("conflicts-default-skip") }
        if counts.invalid > 0 { warnings.append("invalid-skipped") }
        let fp = storeFingerprint(existing)
        return Plan(planID: UUID(), sourceFormat: sourceFormat, packHash: "",
                    storeFingerprint: fp, createdAt: now, expiresAt: now.addingTimeInterval(planTTL),
                    entries: entries, counts: counts, warnings: warnings)
    }

    nonisolated final class PlanStore {
        private var plans: [UUID: (plan: Plan, entries: [Entry])] = [:]
        private var order: [UUID] = []

        func insert(plan: Plan, entries: [Entry]) {
            plans[plan.planID] = (plan, entries)
            order.append(plan.planID)
            while order.count > 8, let first = order.first {
                order.removeFirst()
                plans.removeValue(forKey: first)
            }
        }

        func get(_ id: UUID, now: Date) -> (plan: Plan, entries: [Entry])? {
            guard let hit = plans[id] else { return nil }
            if now >= hit.plan.expiresAt {
                plans.removeValue(forKey: id)
                order.removeAll { $0 == id }
                return nil
            }
            return hit
        }

        func remove(_ id: UUID) {
            plans.removeValue(forKey: id)
            order.removeAll { $0 == id }
        }

        func clear() {
            plans.removeAll()
            order.removeAll()
        }
    }

    static func parseResolutions(_ raw: [Int: String], plan: Plan) -> Result<[Int: Resolution], Failure> {
        var out: [Int: Resolution] = [:]
        for (index, action) in raw {
            guard let entry = plan.entries.first(where: { $0.index == index }),
                  let resolution = Resolution(rawValue: action) else {
                return .failure(.invalidResolution)
            }
            if resolution == .merge && entry.status != .conflict {
                return .failure(.invalidResolution)
            }
            out[index] = resolution
        }
        return .success(out)
    }

    static func updates(plan: Plan, entries: [Entry],
                        resolutions: [Int: Resolution]) -> Result<[Update], Failure> {
        var updates: [Update] = []
        for entry in plan.entries {
            guard entries.indices.contains(entry.index) else { return .failure(.stalePlan) }
            let source = sanitizedEntry(entries[entry.index])
            switch entry.status {
            case .new:
                updates.append(Update(index: entry.index, action: "add", entry: source, existingID: nil))
            case .conflict:
                let action = resolutions[entry.index] ?? .skip
                if action == .merge, let existingID = entry.existingID {
                    updates.append(Update(index: entry.index, action: "merge",
                                          entry: source, existingID: existingID))
                }
            case .duplicate, .invalid:
                continue
            }
        }
        guard !updates.isEmpty else { return .failure(.nothingToApply) }
        return .success(updates)
    }

    // MARK: - Apply (pure tree transform)

    private static func mergeTags(_ existing: [String], _ incoming: [String]) -> [String] {
        var out = normalizedTags(existing)
        var seen = Set(out.map { $0.lowercased() })
        for tag in normalizedTags(incoming) where seen.insert(tag.lowercased()).inserted {
            out.append(tag)
        }
        return Array(out.prefix(maxTagCount))
    }

    static func apply(existing: [Bookmark], updates: [Update], now: Date = Date()) -> ApplyResult {
        var tree = existing
        var added = 0, merged = 0, skipped = 0

        func mergeLeaf(_ nodes: inout [Bookmark], targetID: UUID, entry: Entry) -> Bool {
            for idx in nodes.indices {
                if nodes[idx].url != nil, nodes[idx].id == targetID {
                    nodes[idx].tags = mergeTags(nodes[idx].tags ?? [], entry.tags)
                    if !entry.title.isEmpty { nodes[idx].title = entry.title }
                    nodes[idx].updatedAt = now
                    return true
                }
                if nodes[idx].url == nil,
                   mergeLeaf(&nodes[idx].children, targetID: targetID, entry: entry) {
                    return true
                }
            }
            return false
        }

        func insertLeaf(_ nodes: inout [Bookmark], path: [String], entry: Entry) {
            guard let head = path.first else {
                nodes.append(Bookmark.leaf(title: entry.title, url: entry.url,
                                           tags: entry.tags.isEmpty ? nil : entry.tags))
                if let lastIndex = nodes.indices.last {
                    nodes[lastIndex].updatedAt = now
                }
                added += 1
                return
            }
            if let idx = nodes.firstIndex(where: { $0.url == nil && $0.title == head }) {
                insertLeaf(&nodes[idx].children, path: Array(path.dropFirst()), entry: entry)
            } else {
                var folder = Bookmark.folder(title: head, children: [])
                folder.updatedAt = now
                nodes.append(folder)
                let idx = nodes.count - 1
                insertLeaf(&nodes[idx].children, path: Array(path.dropFirst()), entry: entry)
            }
        }

        for update in updates {
            switch update.action {
            case "add":
                if update.entry.folder.isEmpty {
                    tree.append(Bookmark.leaf(title: update.entry.title, url: update.entry.url,
                                              tags: update.entry.tags.isEmpty ? nil : update.entry.tags))
                    if let lastIndex = tree.indices.last { tree[lastIndex].updatedAt = now }
                    added += 1
                } else {
                    insertLeaf(&tree, path: update.entry.folder, entry: update.entry)
                }
            case "merge":
                guard let id = update.existingID, mergeLeaf(&tree, targetID: id, entry: update.entry) else {
                    skipped += 1
                    continue
                }
                merged += 1
            default:
                skipped += 1
            }
        }
        return ApplyResult(tree: tree, added: added, merged: merged, skipped: skipped, invalid: 0)
    }
}
