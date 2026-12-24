import CryptoKit
import Foundation

/// 阅读列表迁移/导入导出纯逻辑（v0.9.52 B-25，Foundation-only 进 harness）。
///
/// 只搬运标题、链接、保存/已读状态、摘要文字与标签；
/// 永不包含离线 `.webarchive`、阅读进度、内部 id 或任何站点数据。
nonisolated enum ReadingListPortableCore {
    static let schema = "desire-readinglist/1"
    static let fileExtension = "desire-readinglist"
    static let htmlExtension = "html"
    static let maxItems = 5000
    static let maxBytes = 2_000_000
    static let maxTitleChars = 300
    static let maxURLLength = 2048
    static let maxSummaryChars = 2000
    static let maxTagCount = 30
    static let maxTagChars = 40

    enum Failure: Error, Equatable, Sendable {
        case invalidSchema
        case unsupportedVersion
        case packTooLarge
        case tooManyItems
        case emptyPack
        case checksumMismatch
        case duplicateInPack
        case invalidURL
        case urlCredentials
        case invalidTitle
        case tooLong
        case readFailed
        case pathInvalid
        case writeFailed
        case fileExists
        case confirmRequired
        case planNotFound
        case stalePlan
        case invalidResolution
        case nothingToApply
        case undoUnavailable
        case applyFailed

        var code: String {
            switch self {
            case .invalidSchema: return "invalid-schema"
            case .unsupportedVersion: return "unsupported-version"
            case .packTooLarge: return "pack-too-large"
            case .tooManyItems: return "too-many-items"
            case .emptyPack: return "empty-pack"
            case .checksumMismatch: return "checksum-mismatch"
            case .duplicateInPack: return "duplicate-in-pack"
            case .invalidURL: return "invalid-url"
            case .urlCredentials: return "url-credentials"
            case .invalidTitle: return "invalid-title"
            case .tooLong: return "too-long"
            case .readFailed: return "read-failed"
            case .pathInvalid: return "path-invalid"
            case .writeFailed: return "write-failed"
            case .fileExists: return "file-exists"
            case .confirmRequired: return "confirm-required"
            case .planNotFound: return "plan-not-found"
            case .stalePlan: return "stale-plan"
            case .invalidResolution: return "invalid-resolution"
            case .nothingToApply: return "nothing-to-apply"
            case .undoUnavailable: return "undo-unavailable"
            case .applyFailed: return "apply-failed"
            }
        }

        var message: String {
            switch self {
            case .invalidSchema: return String(localized: "This file is not a Desire reading-list pack.")
            case .unsupportedVersion: return String(localized: "This reading-list pack was created by a newer version.")
            case .packTooLarge: return String(localized: "The reading-list pack is too large.")
            case .tooManyItems: return String(localized: "The reading-list pack has too many items.")
            case .emptyPack: return String(localized: "The reading-list pack has no items.")
            case .checksumMismatch: return String(localized: "The reading-list pack failed its checksum check.")
            case .duplicateInPack: return String(localized: "The reading-list pack lists the same link twice.")
            case .invalidURL: return String(localized: "The reading-list pack contains an invalid link.")
            case .urlCredentials: return String(localized: "Links with embedded credentials are not allowed.")
            case .invalidTitle: return String(localized: "The reading-list pack contains an invalid title.")
            case .tooLong: return String(localized: "A reading-list item is too long.")
            case .readFailed: return String(localized: "Could not read the reading-list file.")
            case .pathInvalid: return String(localized: "That path is not allowed.")
            case .writeFailed: return String(localized: "Could not write the reading-list file.")
            case .fileExists: return String(localized: "A file already exists at that path.")
            case .confirmRequired: return String(localized: "Confirmation is required.")
            case .planNotFound: return String(localized: "Preview the import again before applying.")
            case .stalePlan: return String(localized: "The import preview expired or the list changed. Preview again.")
            case .invalidResolution: return String(localized: "The conflict choices are invalid.")
            case .nothingToApply: return String(localized: "Nothing to import.")
            case .undoUnavailable: return String(localized: "There is no import to undo.")
            case .applyFailed: return String(localized: "Could not apply the reading-list import.")
            }
        }
    }

    enum Format: String, Equatable, Sendable {
        case json
        case html
    }

    enum Scope: String, Equatable, Sendable {
        case all
        case filtered
        case unread
    }

    struct Entry: Codable, Equatable, Sendable {
        var title: String
        var url: String
        var savedDate: Date? = nil
        var isRead: Bool = false
        var summary: String? = nil
        var tags: [String] = []
        var urlHash: String? = nil
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String = ReadingListPortableCore.schema
        var createdAt: Date
        var appVersion: String
        var count: Int
        var items: [Entry]
        var checksum: String
    }

    struct ExistingItem: Equatable, Sendable {
        var id: UUID
        var title: String
        var url: String
        var isRead: Bool
        var summary: String?
        var tags: [String]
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
        var status: PlanStatus
        var code: String? = nil
        var existingID: UUID? = nil
        var existingTitle: String? = nil
        var differences: [String] = []
    }

    struct PlanCounts: Equatable, Sendable {
        var new = 0
        var duplicate = 0
        var conflict = 0
        var invalid = 0
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var packHash: String
        var storeFingerprint: String
        var createdAt: Date
        var entries: [PlanEntry]
        var counts: PlanCounts
    }

    enum Resolution: String, Equatable, Sendable {
        case skip, replace
    }

    struct Update: Equatable, Sendable {
        var index: Int
        var action: String // add | replace
        var entry: Entry
        var existingID: UUID?
    }

    // MARK: - Hashing / canonical encoding

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalData<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // 与 pack 编码同一日期口径（ISO-8601 秒级）：否则带亚秒的 savedDate 在
        // 编码时被截断，decode 重算 checksum 对不上。
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(value)
    }

    static func checksum(for items: [Entry]) -> String? {
        guard let data = canonicalData(items) else { return nil }
        return sha256Hex(data)
    }

    // MARK: - URL / title / tags validation

    static func cleanTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 规范化比较/去重 URL：scheme/host 小写、去默认端口、去 fragment；
    /// 保留 query（不同 query 视为不同链接）。非法返回 nil。
    static func normalizedURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxURLLength,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        components.host = host
        components.fragment = nil
        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        if components.path.isEmpty { components.path = "/" }
        return components.string
    }

    static func validateEntry(_ entry: Entry) -> Failure? {
        let url = entry.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard url == entry.url else { return .invalidURL }
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return .invalidURL
        }
        if components.user != nil || components.password != nil { return .urlCredentials }
        guard normalizedURL(url) != nil else { return .invalidURL }
        let title = cleanTitle(entry.title)
        if title.count > maxTitleChars { return .invalidTitle }
        if let summary = entry.summary, summary.count > maxSummaryChars { return .tooLong }
        if entry.tags.count > maxTagCount { return .tooLong }
        if entry.tags.contains(where: { $0.count > maxTagChars }) { return .tooLong }
        return nil
    }

    /// 归一化条目：标题空回退 host、截断；标签归一去重；摘要 trim。
    static func sanitizedEntry(_ raw: Entry) -> Entry {
        var out = raw
        if let date = raw.savedDate {
            out.savedDate = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        }
        let title = cleanTitle(raw.title)
        if title.isEmpty {
            let host = normalizedURL(raw.url).flatMap { URLComponents(string: $0)?.host }
            out.title = (host ?? URLComponents(string: raw.url)?.host ?? raw.url).lowercased()
        } else {
            out.title = String(title.prefix(maxTitleChars))
        }
        out.summary = raw.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.summary?.isEmpty == true { out.summary = nil }
        if let summary = out.summary, summary.count > maxSummaryChars {
            out.summary = String(summary.prefix(maxSummaryChars))
        }
        out.tags = normalizedTags(raw.tags)
        if let norm = normalizedURL(raw.url) {
            out.urlHash = sha256Hex(Data(norm.utf8))
        }
        return out
    }

    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for value in raw {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let clipped = String(trimmed.prefix(maxTagChars))
            let key = clipped.lowercased()
            guard seen.insert(key).inserted else { continue }
            out.append(clipped)
            if out.count >= maxTagCount { break }
        }
        return out
    }

    // MARK: - Pack make / encode / decode

    static func makePack(items rawItems: [Entry], appVersion: String,
                         now: Date = Date()) -> Result<Pack, Failure> {
        guard !rawItems.isEmpty else { return .failure(.emptyPack) }
        guard rawItems.count <= maxItems else { return .failure(.tooManyItems) }
        var entries: [Entry] = []
        var seen = Set<String>()
        for raw in rawItems {
            if let comps = URLComponents(string: raw.url.trimmingCharacters(in: .whitespacesAndNewlines)),
               comps.user != nil || comps.password != nil {
                return .failure(.urlCredentials)
            }
            guard let norm = normalizedURL(raw.url) else {
                return .failure(.invalidURL)
            }
            guard seen.insert(norm).inserted else { return .failure(.duplicateInPack) }
            var entry = sanitizedEntry(raw)
            entry.urlHash = sha256Hex(Data(norm.utf8))
            entries.append(entry)
        }
        guard let sum = checksum(for: entries) else { return .failure(.writeFailed) }
        let pack = Pack(createdAt: now, appVersion: appVersion, count: entries.count,
                        items: entries, checksum: sum)
        guard let data = encode(pack), data.count <= maxBytes else { return .failure(.packTooLarge) }
        return .success(pack)
    }

    static func encode(_ pack: Pack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(pack)
    }

    static func decode(data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxBytes else { return .failure(.packTooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let pack = try? decoder.decode(Pack.self, from: data) else {
            return .failure(.invalidSchema)
        }
        guard pack.schema == schema else {
            if pack.schema.hasPrefix("desire-readinglist/") { return .failure(.unsupportedVersion) }
            return .failure(.invalidSchema)
        }
        guard pack.appVersion.count <= 64 else { return .failure(.invalidSchema) }
        guard pack.count == pack.items.count else { return .failure(.invalidSchema) }
        guard !pack.items.isEmpty else { return .failure(.emptyPack) }
        guard pack.items.count <= maxItems else { return .failure(.tooManyItems) }
        guard let expected = checksum(for: pack.items), expected == pack.checksum else {
            return .failure(.checksumMismatch)
        }
        var seen = Set<String>()
        for entry in pack.items {
            if let norm = normalizedURL(entry.url) {
                guard seen.insert(norm).inserted else { return .failure(.duplicateInPack) }
            }
        }
        return .success(pack)
    }

    // MARK: - Plan

    static func storeFingerprint(_ existing: [ExistingItem]) -> String {
        let parts = existing
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { item in
                let norm = normalizedURL(item.url) ?? item.url
                let summaryHash = sha256Hex(Data((item.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines).utf8))
                return "\(item.id.uuidString)|\(norm)|\(item.title)|\(item.isRead ? 1 : 0)|\(item.tags.joined(separator: ",").lowercased())|\(summaryHash)"
            }
            .joined(separator: "\n")
        return sha256Hex(Data(parts.utf8))
    }

    static func makePlan(pack: Pack, packHash: String, existing: [ExistingItem],
                         now: Date = Date()) -> Plan {
        var entries: [PlanEntry] = []
        var counts = PlanCounts()
        var existingByURL: [String: ExistingItem] = [:]
        for item in existing {
            if let norm = normalizedURL(item.url), existingByURL[norm] == nil {
                existingByURL[norm] = item
            }
        }
        for (index, raw) in pack.items.enumerated() {
            if let failure = validateEntry(raw) {
                entries.append(PlanEntry(index: index, title: raw.title, url: raw.url,
                                         status: .invalid, code: failure.code))
                counts.invalid += 1
                continue
            }
            let entry = sanitizedEntry(raw)
            guard let norm = normalizedURL(entry.url), let match = existingByURL[norm] else {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         status: .new))
                counts.new += 1
                continue
            }
            var differences: [String] = []
            if match.title != entry.title { differences.append("title") }
            if normalizedTags(match.tags) != entry.tags { differences.append("tags") }
            let matchSummary = match.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
            let entrySummary = entry.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
            if (matchSummary ?? "") != (entrySummary ?? "") { differences.append("summary") }
            if differences.isEmpty {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         status: .duplicate, existingID: match.id,
                                         existingTitle: match.title))
                counts.duplicate += 1
            } else {
                entries.append(PlanEntry(index: index, title: entry.title, url: entry.url,
                                         status: .conflict, existingID: match.id,
                                         existingTitle: match.title, differences: differences))
                counts.conflict += 1
            }
        }
        return Plan(planID: UUID(), packHash: packHash,
                    storeFingerprint: storeFingerprint(existing),
                    createdAt: now, entries: entries, counts: counts)
    }

    static func parseResolutions(_ raw: [Int: String], plan: Plan) -> Result<[Int: Resolution], Failure> {
        var out: [Int: Resolution] = [:]
        for (index, action) in raw {
            guard plan.entries.contains(where: { $0.index == index }),
                  let resolution = Resolution(rawValue: action) else {
                return .failure(.invalidResolution)
            }
            out[index] = resolution
        }
        return .success(out)
    }

    static func updates(plan: Plan, pack: Pack,
                        resolutions: [Int: Resolution]) -> Result<[Update], Failure> {
        guard plan.entries.count == pack.items.count else { return .failure(.stalePlan) }
        var updates: [Update] = []
        for entry in plan.entries {
            guard pack.items.indices.contains(entry.index) else { return .failure(.stalePlan) }
            let source = pack.items[entry.index]
            switch entry.status {
            case .new:
                updates.append(Update(index: entry.index, action: "add", entry: source, existingID: nil))
            case .conflict:
                let action = resolutions[entry.index] ?? .skip
                if action == .replace, let existingID = entry.existingID {
                    updates.append(Update(index: entry.index, action: "replace", entry: source,
                                          existingID: existingID))
                }
            case .duplicate, .invalid:
                continue
            }
        }
        guard !updates.isEmpty else { return .failure(.nothingToApply) }
        return .success(updates)
    }

    // MARK: - HTML (Netscape bookmarks) encode / parse

    static func encodeHTML(_ entries: [Entry]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        var lines: [String] = [
            "<!DOCTYPE NETSCAPE-Bookmark-file-1>",
            "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">",
            "<TITLE>Reading List</TITLE>",
            "<H1>Reading List</H1>",
            "<DL><p>",
        ]
        for entry in entries {
            let title = htmlEscape(entry.title)
            var attrs = "HREF=\"\(htmlEscape(entry.url))\""
            if let date = entry.savedDate {
                attrs += " ADD_DATE=\"\(Int(date.timeIntervalSince1970))\""
            }
            if !entry.tags.isEmpty {
                attrs += " TAGS=\"\(htmlEscape(entry.tags.joined(separator: ",")))\""
            }
            if entry.isRead {
                attrs += " DESIRE_READ=\"1\""
            }
            if let summary = entry.summary, !summary.isEmpty {
                attrs += " DESIRE_SUMMARY=\"\(htmlEscape(summary))\""
            }
            lines.append("    <DT><A \(attrs)>\(title)</A>")
        }
        lines.append("</DL><p>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func parseHTML(_ raw: String) -> [Entry] {
        var out: [Entry] = []
        var seen = Set<String>()
        let pattern = #"<A\s+([^>]*)>(.*?)</A>"#
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let ns = raw as NSString
        for match in regex.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges >= 3 else { continue }
            let attrs = ns.substring(with: match.range(at: 1))
            let text = htmlUnescape(ns.substring(with: match.range(at: 2)))
            guard let href = attribute("HREF", in: attrs) else { continue }
            guard let norm = normalizedURL(href) else { continue }
            guard seen.insert(norm).inserted else { continue }
            var entry = Entry(title: cleanTitle(text), url: href)
            if let add = attribute("ADD_DATE", in: attrs), let seconds = TimeInterval(add) {
                entry.savedDate = Date(timeIntervalSince1970: seconds)
            }
            if let tags = attribute("TAGS", in: attrs) {
                entry.tags = normalizedTags(tags.components(separatedBy: ","))
            }
            if attribute("DESIRE_READ", in: attrs) == "1" { entry.isRead = true }
            if let summary = attribute("DESIRE_SUMMARY", in: attrs) {
                let decoded = htmlUnescape(summary)
                entry.summary = decoded.isEmpty ? nil : decoded
            }
            entry = sanitizedEntry(entry)
            out.append(entry)
            if out.count >= maxItems { break }
        }
        return out
    }

    private static func attribute(_ name: String, in attrs: String) -> String? {
        let pattern = "(?i)\\b" + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*"([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        return htmlUnescape(ns.substring(with: match.range(at: 1)))
    }

    static func htmlEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "&#10;")
    }

    static func htmlUnescape(_ raw: String) -> String {
        var out = raw
        let map = ["&amp;": "&", "&quot;": "\"", "&lt;": "<", "&gt;": ">",
                   "&#10;": "\n", "&#39;": "'", "&apos;": "'", "&nbsp;": " "]
        for (key, value) in map {
            out = out.replacingOccurrences(of: key, with: value, options: .caseInsensitive)
        }
        return out
    }
}
