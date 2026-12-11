import Foundation

/// 消费授权纯逻辑（v0.9.11 ②-1/③-1，Foundation-only）。
///
/// 边界：只处理 DPP `checkout` profile 的 `place-order`。金额/币种/商户来自
/// 页面声明的 `orderSummary` 视图，**不从文本猜**、不接受模型自报。政策只用于
/// 拒绝与提示，永远不自动放行购买。
nonisolated enum PurchaseCore {
    struct Line: Codable, Equatable, Sendable {
        var name: String
        var quantity: String?
        var amount: Decimal?
    }

    struct Intent: Codable, Equatable, Sendable {
        var merchant: String
        /// nil = 页面未声明/不可解析；不得当成 0。
        var amount: Decimal?
        /// 大写 ISO-4217；nil = 未声明。
        var currency: String?
        var orderID: String?
        var items: [Line] = []
        var host: String
        var pageURL: String
        var actionName: String = "place-order"
        /// 原始展示值，仅供排查/审批卡辅助，不参与限额判定。
        var rawTotal: String?
    }

    struct Policy: Codable, Equatable, Sendable {
        var enabled: Bool = false
        var currency: String = "USD"
        var perPurchaseLimit: Decimal?
        var dailyLimit: Decimal?
        var monthlyLimit: Decimal?
        /// 大小写不敏感的精确或包含匹配；命中即拒绝。
        var blockedMerchants: [String] = []
        /// 只消除“陌生商户”提示，不自动放行。
        var trustedMerchants: [String] = []
    }

    enum Origin: Equatable, Sendable {
        case user
        case background
    }

    enum Status: String, Codable, Equatable, Sendable {
        case completed
        case denied
        case failed
    }

    struct Record: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var createdAt: Date = Date()
        var merchant: String
        var host: String
        var amount: Decimal?
        var currency: String?
        var orderID: String?
        var status: Status
        var conversationID: UUID?
        var taskName: String?
        var pageURL: String
    }

    enum Decision: Equatable, Sendable {
        case notApplicable
        case requireApproval([String])
        case deny(String)
    }

    struct Summary: Equatable, Sendable {
        var todayTotal: Decimal = 0
        var monthTotal: Decimal = 0
        var todayCount: Int = 0
        var monthCount: Int = 0
        var monthUnknownAmountCount: Int = 0
        var monthOtherCurrencyCount: Int = 0
    }

    // MARK: - 解析

    private static let maxIntegerDigits = 9
    private static let maxFractionDigits = 2

    /// 金额解析：接受 number 或带货币符号/千分位的字符串；不猜、不四舍五入
    /// 到限额以外的精度，解析失败返回 nil。
    static func parseAmount(_ raw: Any?) -> Decimal? {
        if let raw = raw as? NSNumber {
            return parseAmountString(raw.stringValue)
        }
        if let raw = raw as? Decimal {
            return parseAmountString("\(raw)")
        }
        if let raw = raw as? String {
            return parseAmountString(raw)
        }
        return nil
    }

    static func parseAmountString(_ raw: String) -> Decimal? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // 去掉常见货币符号/空格/不可见字符；保留数字、逗号、点、正负号。
        text = text.replacingOccurrences(of: "\u{00a0}", with: " ")
        text = text.filter { ch in
            ch.isNumber || ch == "." || ch == "," || ch == "-" || ch == "+" || ch == " "
        }
        text = text.replacingOccurrences(of: " ", with: "")
        guard !text.isEmpty else { return nil }

        let hasComma = text.contains(",")
        let hasDot = text.contains(".")
        if hasComma && hasDot {
            // 最后一个分隔符是小数点：1.299,00 → 1299.00；1,299.00 → 1299.00。
            if let lastComma = text.lastIndex(of: ","),
               let lastDot = text.lastIndex(of: ".") {
                if lastComma > lastDot {
                    text = text.replacingOccurrences(of: ".", with: "")
                    text = text.replacingOccurrences(of: ",", with: ".")
                } else {
                    text = text.replacingOccurrences(of: ",", with: "")
                }
            }
        } else if hasComma {
            // 只有逗号：1,299 视为千分位；1,29 视为小数逗号。
            let parts = text.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2, parts[1].count <= maxFractionDigits,
               parts[1].allSatisfy(\.isNumber) {
                text = parts[0] + "." + parts[1]
            } else {
                text = text.replacingOccurrences(of: ",", with: "")
            }
        }

        // 只允许一个符号、一个点。
        if text.filter({ $0 == "." }).count > 1 { return nil }
        if text.filter({ $0 == "-" }).count > 1 || text.filter({ $0 == "+" }).count > 1 {
            return nil
        }
        if text.hasPrefix("-") { return nil }
        if text.hasPrefix("+") { text.removeFirst() }
        guard !text.isEmpty else { return nil }

        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2,
              !parts[0].isEmpty,
              parts[0].count <= maxIntegerDigits,
              parts[0].allSatisfy(\.isNumber) else { return nil }
        if parts.count == 2 {
            guard !parts[1].isEmpty, parts[1].count <= maxFractionDigits,
                  parts[1].allSatisfy(\.isNumber) else { return nil }
        }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func normalizeCurrency(_ raw: Any?) -> String? {
        guard let raw = raw as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard value.count == 3,
              value.unicodeScalars.allSatisfy({ CharacterSet.uppercaseLetters.contains($0) })
        else { return nil }
        return value
    }

    static func makeIntent(merchant: Any?, total: Any?, currency: Any?,
                           orderID: Any?, items: [[String: Any]] = [],
                           host: String, pageURL: String,
                           actionName: String = "place-order") -> Intent {
        let merchantText = (merchant as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawTotal = total.map { "\($0)" }
        let lines = items.map { item in
            Line(name: (item["name"] as? String) ?? "",
                 quantity: item["qty"].map { "\($0)" },
                 amount: parseAmount(item["amount"]))
        }
        return Intent(
            merchant: merchantText.isEmpty ? host : merchantText,
            amount: parseAmount(total),
            currency: normalizeCurrency(currency),
            orderID: (orderID as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            items: lines,
            host: host,
            pageURL: pageURL,
            actionName: actionName,
            rawTotal: rawTotal)
    }

    // MARK: - 判定

    static func decide(intent: Intent?, profile: String?, actionName: String,
                       policy: Policy, records: [Record], origin: Origin,
                       now: Date = Date(), calendar: Calendar = .current) -> Decision {
        let profileName = (profile ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard profileName == "checkout", actionName == "place-order" else {
            return .notApplicable
        }
        return decideLimits(intent: intent, policy: policy, records: records,
                            origin: origin, now: now, calendar: calendar)
    }

    /// 限额/商户/来源判定（v0.9.17 ③-1 抽出）：DPP checkout 与普通页面消费共用。
    /// 不检查 profile/action；调用方负责场景门槛（DPP 或普通支付按钮）。
    static func decideLimits(intent: Intent?, policy: Policy, records: [Record],
                             origin: Origin, now: Date = Date(),
                             calendar: Calendar = .current) -> Decision {
        guard origin == .user else {
            return .deny("Scheduled or background turns cannot place orders; ask the user to approve interactively.")
        }
        guard let intent else {
            return .requireApproval(["Order summary is not declared on this page."])
        }

        let merchant = normalizedMerchant(intent.merchant)
        if policy.enabled, matches(merchant, any: policy.blockedMerchants) {
            return .deny("Merchant '\(intent.merchant)' is on your blocked list.")
        }

        var reasons: [String] = []
        if !policy.enabled {
            reasons.append("Purchase limits are off.")
        } else if let amount = intent.amount,
                  let currency = intent.currency,
                  currency == policy.currency {
            if let limit = policy.perPurchaseLimit, amount > limit {
                return .deny("Amount \(formatted(amount, currency: currency)) exceeds your per-purchase limit \(formatted(limit, currency: currency)).")
            }
            let summary = summary(records: records, currency: currency,
                                  now: now, calendar: calendar)
            if let limit = policy.dailyLimit, summary.todayTotal + amount > limit {
                return .deny("This order would exceed your daily limit \(formatted(limit, currency: currency)) (already \(formatted(summary.todayTotal, currency: currency)) today).")
            }
            if let limit = policy.monthlyLimit, summary.monthTotal + amount > limit {
                return .deny("This order would exceed your monthly limit \(formatted(limit, currency: currency)) (already \(formatted(summary.monthTotal, currency: currency)) this month).")
            }
        } else {
            if intent.amount == nil {
                reasons.append("The page did not declare a total.")
            }
            if intent.currency == nil {
                reasons.append("The page did not declare a currency.")
            } else if intent.currency != policy.currency {
                reasons.append("Currency \(intent.currency ?? "?") differs from your limit currency \(policy.currency); limits were not applied.")
            }
        }

        if !matches(merchant, any: policy.trustedMerchants) {
            reasons.append("Merchant is not in your trusted list.")
        }
        return .requireApproval(reasons)
    }

    static func matches(_ merchant: String, any list: [String]) -> Bool {
        let candidate = normalizedMerchant(merchant)
        guard !candidate.isEmpty else { return false }
        return list.contains { entry in
            let value = normalizedMerchant(entry)
            guard !value.isEmpty else { return false }
            return candidate == value || candidate.contains(value)
        }
    }

    static func normalizedMerchant(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func formatted(_ amount: Decimal, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = maxFractionDigits
        formatter.minimumFractionDigits = maxFractionDigits
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let number = formatter.string(from: amount as NSDecimalNumber) ?? "\(amount)"
        return "\(currency) \(number)"
    }

    // MARK: - 汇总

    static func summary(records: [Record], currency: String,
                        now: Date = Date(), calendar: Calendar = .current) -> Summary {
        let code = currency.uppercased()
        let dayStart = calendar.startOfDay(for: now)
        guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start else {
            return Summary()
        }
        var out = Summary()
        for record in records where record.status == .completed {
            guard let recordCurrency = record.currency?.uppercased(), recordCurrency == code,
                  let amount = record.amount else {
                if calendar.isDate(record.createdAt, equalTo: now, toGranularity: .month) {
                    if record.amount == nil { out.monthUnknownAmountCount += 1 }
                    else if record.currency?.uppercased() != code { out.monthOtherCurrencyCount += 1 }
                }
                continue
            }
            if record.createdAt >= dayStart {
                out.todayTotal += amount
                out.todayCount += 1
            }
            if record.createdAt >= monthStart {
                out.monthTotal += amount
                out.monthCount += 1
            }
        }
        return out
    }

    // MARK: - 导出

    static func csv(_ records: [Record]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        var lines = ["createdAt,merchant,host,amount,currency,orderID,status,pageURL"]
        for record in records {
            let fields = [
                formatter.string(from: record.createdAt),
                record.merchant,
                record.host,
                record.amount.map { "\($0)" } ?? "",
                record.currency ?? "",
                record.orderID ?? "",
                record.status.rawValue,
                record.pageURL,
            ]
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
