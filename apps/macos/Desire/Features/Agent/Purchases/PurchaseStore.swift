import Combine
import Foundation

/// 消费政策与账本的持久化 Store（v0.9.11 ②-1）。
/// 只存本地；不参与同步/诊断包。账本最多 500 条，写入走 DiskStore 防抖。
@MainActor
final class PurchaseStore: ObservableObject {
    static let shared = PurchaseStore()

    @Published private(set) var policy: PurchaseCore.Policy
    @Published private(set) var records: [PurchaseCore.Record]

    private static let policyKey = "purchase-policy-v1"
    private static let recordsKey = "purchase-records-v1"
    private static let recordCap = 500

    init() {
        if let saved = DiskStore.load(PurchaseCore.Policy.self, key: Self.policyKey) {
            policy = saved
        } else {
            var defaults = PurchaseCore.Policy()
            defaults.currency = Locale.current.currency?.identifier ?? "USD"
            policy = defaults
        }
        records = DiskStore.load([PurchaseCore.Record].self, key: Self.recordsKey) ?? []
    }

    var summary: PurchaseCore.Summary {
        PurchaseCore.summary(records: records, currency: policy.currency)
    }

    func updatePolicy(_ next: PurchaseCore.Policy) {
        var clean = next
        clean.currency = PurchaseCore.normalizeCurrency(clean.currency) ?? "USD"
        clean.blockedMerchants = Self.cleanList(clean.blockedMerchants)
        clean.trustedMerchants = Self.cleanList(clean.trustedMerchants)
        policy = clean
        DiskStore.save(clean, key: Self.policyKey)
    }

    @discardableResult
    func record(intent: PurchaseCore.Intent, status: PurchaseCore.Status,
                conversationID: UUID? = nil, taskName: String? = nil) -> PurchaseCore.Record {
        let record = PurchaseCore.Record(
            merchant: intent.merchant,
            host: intent.host,
            amount: intent.amount,
            currency: intent.currency,
            orderID: intent.orderID,
            status: status,
            conversationID: conversationID,
            taskName: taskName,
            pageURL: Self.scrubbedURL(intent.pageURL))
        records.insert(record, at: 0)
        if records.count > Self.recordCap {
            records.removeLast(records.count - Self.recordCap)
        }
        DiskStore.save(records, key: Self.recordsKey)
        return record
    }

    func clear() {
        records = []
        DiskStore.save(records, key: Self.recordsKey)
    }

    func exportCSV(to url: URL) throws {
        try PurchaseCore.csv(records).write(to: url, atomically: true, encoding: .utf8)
    }

    /// 账本只留 scheme+host+path，避免把 token/查询参数写进本地账本。
    nonisolated static func scrubbedURL(_ raw: String) -> String {
        guard var components = URLComponents(string: raw) else { return "" }
        components.query = nil
        components.fragment = nil
        return components.string ?? ""
    }

    private static func cleanList(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0.lowercased()).inserted }
    }
}

extension PurchaseCore.Policy {
    private enum CodingKeys: String, CodingKey {
        case enabled, currency, perPurchaseLimit, dailyLimit, monthlyLimit
        case blockedMerchants, trustedMerchants
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? "USD"
        perPurchaseLimit = try c.decodeIfPresent(Decimal.self, forKey: .perPurchaseLimit)
        dailyLimit = try c.decodeIfPresent(Decimal.self, forKey: .dailyLimit)
        monthlyLimit = try c.decodeIfPresent(Decimal.self, forKey: .monthlyLimit)
        blockedMerchants = try c.decodeIfPresent([String].self, forKey: .blockedMerchants) ?? []
        trustedMerchants = try c.decodeIfPresent([String].self, forKey: .trustedMerchants) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(currency, forKey: .currency)
        try c.encodeIfPresent(perPurchaseLimit, forKey: .perPurchaseLimit)
        try c.encodeIfPresent(dailyLimit, forKey: .dailyLimit)
        try c.encodeIfPresent(monthlyLimit, forKey: .monthlyLimit)
        try c.encode(blockedMerchants, forKey: .blockedMerchants)
        try c.encode(trustedMerchants, forKey: .trustedMerchants)
    }
}
