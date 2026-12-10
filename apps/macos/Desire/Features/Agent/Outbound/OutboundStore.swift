import Combine
import Foundation

/// 出站政策/账本持久化（v0.9.12 ②-1）。正文不入账；记录最多 500 条。
@MainActor
final class OutboundStore: ObservableObject {
    static let shared = OutboundStore()

    @Published private(set) var policy: OutboundCore.Policy
    @Published private(set) var records: [OutboundCore.Record]

    private static let policyKey = "outbound-policy-v1"
    private static let recordsKey = "outbound-records-v1"
    private static let cap = 500

    init() {
        policy = DiskStore.load(OutboundCore.Policy.self, key: Self.policyKey)
            ?? OutboundCore.Policy()
        records = DiskStore.load([OutboundCore.Record].self, key: Self.recordsKey) ?? []
    }

    var summary: OutboundCore.Summary {
        OutboundCore.summary(records: records)
    }

    func updatePolicy(_ next: OutboundCore.Policy) {
        var clean = next
        clean.emailHourlyLimit = max(1, min(1000, clean.emailHourlyLimit))
        clean.emailDailyLimit = max(1, min(10_000, clean.emailDailyLimit))
        clean.dppHourlyLimit = max(1, min(1000, clean.dppHourlyLimit))
        clean.dppDailyLimit = max(1, min(10_000, clean.dppDailyLimit))
        clean.blockedRecipients = cleanList(clean.blockedRecipients)
        clean.blockedDomains = cleanList(clean.blockedDomains)
        policy = clean
        DiskStore.save(clean, key: Self.policyKey)
    }

    @discardableResult
    func record(_ request: OutboundCore.Request, status: OutboundCore.Status,
                errorCode: String? = nil) -> OutboundCore.Record {
        let item = OutboundCore.Record(
            channel: request.channel,
            recipients: request.recipients,
            subject: request.subject,
            host: request.host,
            actionName: request.actionName,
            status: status,
            contentHash: request.contentHash,
            errorCode: errorCode)
        records.insert(item, at: 0)
        if records.count > Self.cap {
            records.removeLast(records.count - Self.cap)
        }
        DiskStore.save(records, key: Self.recordsKey)
        return item
    }

    func clear() {
        records = []
        DiskStore.save(records, key: Self.recordsKey)
    }

    func exportCSV(to url: URL) throws {
        try OutboundCore.csv(records).write(to: url, atomically: true, encoding: .utf8)
    }

    private func cleanList(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0.lowercased()).inserted }
    }
}

extension OutboundCore.Policy {
    private enum CodingKeys: String, CodingKey {
        case enabled, emailHourlyLimit, emailDailyLimit
        case dppHourlyLimit, dppDailyLimit
        case blockedRecipients, blockedDomains
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        emailHourlyLimit = try c.decodeIfPresent(Int.self, forKey: .emailHourlyLimit) ?? 20
        emailDailyLimit = try c.decodeIfPresent(Int.self, forKey: .emailDailyLimit) ?? 100
        dppHourlyLimit = try c.decodeIfPresent(Int.self, forKey: .dppHourlyLimit) ?? 20
        dppDailyLimit = try c.decodeIfPresent(Int.self, forKey: .dppDailyLimit) ?? 100
        blockedRecipients = try c.decodeIfPresent([String].self, forKey: .blockedRecipients) ?? []
        blockedDomains = try c.decodeIfPresent([String].self, forKey: .blockedDomains) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(emailHourlyLimit, forKey: .emailHourlyLimit)
        try c.encode(emailDailyLimit, forKey: .emailDailyLimit)
        try c.encode(dppHourlyLimit, forKey: .dppHourlyLimit)
        try c.encode(dppDailyLimit, forKey: .dppDailyLimit)
        try c.encode(blockedRecipients, forKey: .blockedRecipients)
        try c.encode(blockedDomains, forKey: .blockedDomains)
    }
}
