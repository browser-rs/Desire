import CryptoKit
import Foundation

/// 书签健康报告纯逻辑（v0.9.49 B-22，Foundation-only 进 harness）。
/// 只收异常条目（死链/跨站重定向）+ 汇总；不导出健康书签清单/cookies/HTML。
nonisolated enum BookmarkHealthReportCore {
    static let schema = "desire-bookmark-health/1"
    static let maxEntries = 500
    static let maxTitleChars = 200
    static let maxURLChars = 2048

    enum Status: String, Codable, Equatable, Sendable {
        case dead
        case redirected
    }

    struct Entry: Codable, Equatable, Sendable {
        var bookmarkID: UUID?
        var title: String
        var url: String
        var status: Status
        var reason: String?
        var destination: String?

        private enum CodingKeys: String, CodingKey {
            case bookmarkID, title, url, status, reason, destination
        }
    }

    struct Report: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var checked: Int
        var deadCount: Int
        var redirectedCount: Int
        var limit: Int
        var entries: [Entry]
        var contentHash: String

        private enum CodingKeys: String, CodingKey {
            case schema, generatedAt, checked, deadCount, redirectedCount, limit, entries, contentHash
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidReport
        case unsupportedSchema
        case tooManyEntries
        case hashMismatch

        var code: String {
            switch self {
            case .invalidReport: return "invalid-report"
            case .unsupportedSchema: return "unsupported-schema"
            case .tooManyEntries: return "too-many-entries"
            case .hashMismatch: return "hash-mismatch"
            }
        }
    }

    private static func clipped(_ raw: String, _ max: Int) -> String {
        raw.count <= max ? raw : String(raw.prefix(max))
    }

    private static func hashPayload(_ report: Report) -> String {
        var copy = report
        copy.contentHash = ""
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(copy) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func validate(_ report: Report) -> Failure? {
        if report.schema != schema { return .unsupportedSchema }
        if report.entries.count > maxEntries { return .tooManyEntries }
        if report.checked < 0 || report.deadCount < 0 || report.redirectedCount < 0 || report.limit <= 0 {
            return .invalidReport
        }
        for entry in report.entries {
            if entry.url.isEmpty || entry.url.count > maxURLChars || entry.title.count > maxTitleChars {
                return .invalidReport
            }
            if entry.status == .redirected, (entry.destination ?? "").isEmpty { return .invalidReport }
        }
        if hashPayload(report) != report.contentHash { return .hashMismatch }
        return nil
    }

    static func make(checked: Int, dead: [(bookmarkID: UUID?, title: String, url: String, reason: String)],
                     redirected: [(bookmarkID: UUID?, title: String, url: String, destination: String)],
                     limit: Int, generatedAt: Date = Date()) -> Report? {
        let safeChecked = max(0, checked)
        let safeLimit = max(1, limit)
        var entries: [Entry] = []
        for d in dead {
            entries.append(Entry(bookmarkID: d.bookmarkID, title: clipped(d.title, maxTitleChars),
                                 url: clipped(d.url, maxURLChars), status: .dead,
                                 reason: clipped(d.reason, 120), destination: nil))
            if entries.count >= maxEntries { break }
        }
        if entries.count < maxEntries {
            for r in redirected {
                entries.append(Entry(bookmarkID: r.bookmarkID, title: clipped(r.title, maxTitleChars),
                                     url: clipped(r.url, maxURLChars), status: .redirected,
                                     reason: nil, destination: clipped(r.destination, maxURLChars)))
                if entries.count >= maxEntries { break }
            }
        }
        guard entries.count <= maxEntries else { return nil }
        var report = Report(schema: schema, generatedAt: generatedAt, checked: safeChecked,
                            deadCount: dead.count, redirectedCount: redirected.count,
                            limit: safeLimit, entries: entries, contentHash: "")
        report.contentHash = hashPayload(report)
        return report
    }

    static func encode(_ report: Report) -> Data? {
        guard validate(report) == nil else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(report)
    }

    static func decode(_ data: Data) -> Result<Report, Failure> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let report = try? decoder.decode(Report.self, from: data) else {
            return .failure(.invalidReport)
        }
        if report.schema != schema { return .failure(.unsupportedSchema) }
        if report.entries.count > maxEntries { return .failure(.tooManyEntries) }
        if let failure = validate(report) { return .failure(failure) }
        return .success(report)
    }
}
