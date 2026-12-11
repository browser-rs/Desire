import Combine
import Foundation
import Security

/// 支付卡保险库（v0.8.82）：
/// - 卡号存 Keychain（account `payment-card-<uuid>`），元数据存 DiskStore；
/// - **CVV 没有字段、不读取、不写入**；
/// - 只在用户点“填充卡”时读卡号，列表/设置不读机密；
/// - 不做导出。跨设备走同步域 `payment_cards`（v0.8.92，默认关）：卡号只在
///   端到端加密的载荷里，秘密由 SyncStore 在后台线程预取（见 `prefetchNumbers`）。
@MainActor
final class PaymentCardStore: ObservableObject {
    static let shared = PaymentCardStore()
    @Published private(set) var cards: [PaymentCard] = []
    /// 待删墓碑：卡片 UUID → 删除时间（同步 push 被采纳后由 SyncStore 清掉）。
    @Published private(set) var pendingDeletions: [String: Date] = [:]

    private let key = "paymentCardsMeta"
    private static let deletionsKey = "paymentCardsMeta.pendingDeletions"
    private let service = "me.siwi.Desire"

    private init() {
        cards = DiskStore.load([PaymentCard].self, key: key) ?? []
        // 这个版本之前存的卡没有修改戳：补一次，否则它们在同步里永远输给任何远端版本。
        var stamped = false
        for index in cards.indices where cards[index].updatedAt == nil {
            cards[index].updatedAt = Date()
            stamped = true
        }
        pendingDeletions = SyncRetention.prune(
            DiskStore.load([String: Date].self, key: Self.deletionsKey) ?? [:], domain: SyncDomain.paymentCards.rawValue).kept
        if stamped { save() }
    }

    func add(label: String, cardholder: String, number: String,
             expiryMonth: Int, expiryYear: Int) throws -> PaymentCard {
        let raw = PaymentCardNumber.digits(number)
        guard PaymentCardNumber.luhnValid(raw) else {
            throw CardError.invalidNumber
        }
        guard !cardholder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CardError.missingName
        }
        guard PaymentCardNumber.expiryValid(month: expiryMonth, year: expiryYear) else {
            throw CardError.invalidExpiry
        }
        let now = Date()
        let card = PaymentCard(
            id: UUID(),
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            cardholder: cardholder.trimmingCharacters(in: .whitespacesAndNewlines),
            brand: PaymentCardNumber.brand(raw),
            last4: PaymentCardNumber.last4(raw),
            expiryMonth: expiryMonth,
            expiryYear: expiryYear < 100 ? 2000 + expiryYear : expiryYear,
            createdAt: now, updatedAt: now)
        let status = KeychainService.write(raw, account: account(card.id), service: service)
        guard status == errSecSuccess else { throw CardError.keychain(status) }
        cards.insert(card, at: 0)
        save()
        return card
    }

    func delete(_ card: PaymentCard) {
        KeychainService.delete(account: account(card.id), service: service)
        cards.removeAll { $0.id == card.id }
        numberCache.removeValue(forKey: card.id.uuidString)
        pendingDeletions[card.id.uuidString] = Date()
        save()
        saveDeletions()
    }

    /// 编辑/续期（v0.8.83）：保留卡片 id 与 createdAt；`number` 为 nil 表示
    /// 只改元数据。换卡号时先写新值，失败则不改任何元数据（原子语义）。
    @discardableResult
    func update(_ card: PaymentCard, label: String, cardholder: String,
                number: String?, expiryMonth: Int, expiryYear: Int) throws -> PaymentCard {
        guard let index = cards.firstIndex(where: { $0.id == card.id }) else {
            throw CardError.missingCard
        }
        let holder = cardholder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !holder.isEmpty else { throw CardError.missingName }
        guard PaymentCardNumber.expiryValid(month: expiryMonth, year: expiryYear) else {
            throw CardError.invalidExpiry
        }
        var updated = cards[index]
        updated.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.cardholder = holder
        updated.expiryMonth = expiryMonth
        updated.expiryYear = expiryYear < 100 ? 2000 + expiryYear : expiryYear
        if let number, !number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let raw = PaymentCardNumber.digits(number)
            guard PaymentCardNumber.luhnValid(raw) else { throw CardError.invalidNumber }
            let status = KeychainService.write(raw, account: account(card.id), service: service)
            guard status == errSecSuccess else { throw CardError.keychain(status) }
            updated.brand = PaymentCardNumber.brand(raw)
            updated.last4 = PaymentCardNumber.last4(raw)
            numberCache[card.id.uuidString] = raw
        }
        updated.updatedAt = Date()
        cards[index] = updated
        save()
        return updated
    }

    /// 显式填充动作才读卡号（一次一条）。读到的值记进内存缓存，同步收集时不再读。
    func number(for card: PaymentCard, interactive: Bool = true) -> String? {
        if let cached = numberCache[card.id.uuidString] { return cached }
        let number = KeychainService.readString(account: account(card.id), service: service,
                                                interactive: interactive)
        if let number { numberCache[card.id.uuidString] = number }
        return number
    }

    /// dom-tools.js 的 `__desireFillCard(card)` 页面脚本；读不到卡号返回 nil。
    func fillScript(for cardID: UUID) -> String? {
        guard let card = cards.first(where: { $0.id == cardID }),
              let number = number(for: card) else { return nil }
        let exp = String(format: "%02d/%02d", card.expiryMonth, card.expiryYear % 100)
        let payload = "{number:\(JSString.literal(number)),holder:\(JSString.literal(card.cardholder)),"
            + "exp:\(JSString.literal(exp)),month:\(JSString.literal(String(format: "%02d", card.expiryMonth))),"
            + "year:\(JSString.literal(String(format: "%02d", card.expiryYear % 100)))}"
        return """
        (function() {
            var card = \(payload);
            if (typeof __desireFillCard === 'function') {
                __desireFillCard(card);
            }
        })();
        """
    }

    // MARK: - 同步（v0.8.92：payment_cards 域，默认关）

    /// 把还没读进内存的卡号在**后台线程**上读进来（非交互）。不在主线程读钥匙串：
    /// 应用的签名身份一变，系统会对每条条目弹"允许访问"，读操作卡在主线程上就是
    /// 整个应用冻住（2026-10-22 的教训）。只在这个域被打开后由 SyncStore 调用。
    /// 返回 false = 超时：本轮不带这些卡上送，下轮再试；读线程不取消，读到后照常回填。
    func prefetchNumbers(timeout: TimeInterval = 20) async -> Bool {
        let missing = cards.filter { (numberCache[$0.id.uuidString] ?? "").isEmpty }
        guard !missing.isEmpty else { return true }
        let service = self.service
        let queries = missing.map { (id: $0.id.uuidString, account: account($0.id)) }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let gate = OnceGate()
            DispatchQueue.global(qos: .utility).async {
                var loaded: [String: String] = [:]
                for query in queries {
                    if let number = KeychainService.readString(account: query.account, service: service) {
                        loaded[query.id] = number
                    }
                }
                let prefetched = loaded
                Task { @MainActor in
                    self.numberCache.merge(prefetched) { _, new in new }
                    gate.fire { continuation.resume(returning: true) }
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                gate.fire { continuation.resume(returning: false) }
            }
        }
    }

    /// 同步视图：元数据 + 已读进内存的卡号（空 = 还没读到，不上送但参与裁决）。
    func syncRecords() -> [PaymentCardSyncRecord] {
        cards.map { PaymentCardSyncRecord(card: $0, number: numberCache[$0.id.uuidString] ?? "") }
    }

    /// 同步落地（pull / push 冲突的胜者）：合并结果与本机做差。多出来的删
    /// （钥匙串 + 列表），新增或变更的写钥匙串——写不进去就跳过这条，不留
    /// "列表里有、卡号没有"的空壳。
    func applySyncMerge(_ remote: [SyncWireItem<PaymentCardSyncPayload>]) {
        guard !remote.isEmpty else { return }
        let local = syncRecords()
        let merged = CredentialSync.mergeCards(base: local, remote: remote)
        let before = Dictionary(local.map { ($0.card.id.uuidString, $0) },
                                uniquingKeysWith: { first, _ in first })
        let after = Dictionary(merged.map { ($0.card.id.uuidString, $0) },
                               uniquingKeysWith: { first, _ in first })
        for (id, record) in before where after[id] == nil {
            KeychainService.delete(account: account(record.card.id), service: service)
            cards.removeAll { $0.id.uuidString == id }
            numberCache.removeValue(forKey: id)
        }
        for (id, record) in after {
            if let existing = before[id], existing.card == record.card, existing.number == record.number {
                continue
            }
            if before[id]?.number != record.number {
                let status = KeychainService.write(record.number, account: account(record.card.id),
                                                   service: service)
                guard status == errSecSuccess else { continue }
                numberCache[id] = record.number
            }
            if let index = cards.firstIndex(where: { $0.id.uuidString == id }) {
                cards[index] = record.card
            } else {
                cards.append(record.card)
            }
            pendingDeletions.removeValue(forKey: id)
        }
        save()
        saveDeletions()
    }

    /// push 被服务端采纳后清掉对应的待删墓碑。
    func clearPendingDeletions(ids: Set<UUID>) {
        let hits = pendingDeletions.keys.filter { ids.contains(UUID(uuidString: $0) ?? UUID()) }
        guard !hits.isEmpty else { return }
        for id in hits { pendingDeletions.removeValue(forKey: id) }
        saveDeletions()
    }

    private func saveDeletions() {
        DiskStore.save(pendingDeletions, key: Self.deletionsKey)
    }

    struct ImportReport: Equatable {
        var added: Int
        var skipped: Int
        var duplicates: Int
        var ignoredCVV: Int
        var issues: [PaymentCardImportCore.Issue]
    }

    /// v0.9.15 ①-1：先全量校验，再逐张写 Keychain；失败只跳该行。
    func importCSV(from url: URL) throws -> ImportReport {
        let text = try String(contentsOf: url, encoding: .utf8)
        let table = try CSVTableCore.parse(text)
        let preview = PaymentCardImportCore.preview(table)
        var added = 0
        var issues = preview.issues
        for row in preview.cards {
            do {
                _ = try add(label: row.label, cardholder: row.holder,
                            number: row.number, expiryMonth: row.month,
                            expiryYear: row.year)
                added += 1
            } catch {
                issues.append(.init(line: row.line,
                                    reason: error.localizedDescription))
            }
        }
        return ImportReport(added: added, skipped: issues.count,
                            duplicates: preview.duplicateCount,
                            ignoredCVV: preview.ignoredCVVCount,
                            issues: issues)
    }

    /// 已读进内存的卡号（卡片 UUID → 数字串）。填充动作读到的值也记在这里，
    /// 同步收集时就不用再读一遍。
    private var numberCache: [String: String] = [:]

    private func account(_ id: UUID) -> String { "payment-card-\(id.uuidString)" }

    private func save() {
        DiskStore.save(cards, key: key)
    }

    enum CardError: LocalizedError {
        case invalidNumber
        case missingName
        case invalidExpiry
        case missingCard
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidNumber: String(localized: "Card number is invalid.")
            case .missingName: String(localized: "Cardholder name is required.")
            case .invalidExpiry: String(localized: "Expiry date is invalid or already past.")
            case .missingCard: String(localized: "This card no longer exists.")
            case .keychain: String(localized: "Could not save the card number to the keychain.")
            }
        }
    }
}
