import Foundation

/// 支付卡 CSV 导入的纯逻辑（v0.9.15 ①-1，Foundation-only）。
///
/// 只解析带表头的 CSV；卡号留在内存供 Store 写 Keychain，预览必须用
/// `redactedNumber`。CVV/cvc 列不读取值，只计数并警告。
nonisolated enum PaymentCardImportCore {
    struct CardRow: Equatable, Sendable {
        var line: Int
        var number: String
        var holder: String
        var month: Int
        var year: Int
        var label: String
        var brand: String
        var last4: String

        var redactedNumber: String { "•••• \(last4)" }
    }

    struct Issue: Equatable, Sendable {
        var line: Int
        var reason: String
    }

    struct Preview: Equatable, Sendable {
        var cards: [CardRow]
        var issues: [Issue]
        var duplicateCount: Int
        var ignoredCVVCount: Int
    }

    private static let numberAliases = ["number", "card number", "card_number", "cardnumber", "pan"]
    private static let holderAliases = ["holder", "cardholder", "card holder", "cardholder name", "name"]
    private static let expiryAliases = ["expiry", "expires", "expiration", "expiration date",
                                        "exp date", "expiry date", "exp"]
    private static let monthAliases = ["month", "exp month", "expiry month", "exp_month"]
    private static let yearAliases = ["year", "exp year", "expiry year", "exp_year"]
    private static let labelAliases = ["label", "nickname", "title"]
    private static let cvvAliases = ["cvv", "cvc", "cvv2", "security code", "securitycode"]

    static func preview(_ table: CSVTableCore.Table,
                        now: Date = Date()) -> Preview {
        let numberColumn = CSVTableCore.column(table, aliases: numberAliases)
        let holderColumn = CSVTableCore.column(table, aliases: holderAliases)
        let expiryColumn = CSVTableCore.column(table, aliases: expiryAliases)
        let monthColumn = CSVTableCore.column(table, aliases: monthAliases)
        let yearColumn = CSVTableCore.column(table, aliases: yearAliases)
        let labelColumn = CSVTableCore.column(table, aliases: labelAliases)
        let cvvColumn = CSVTableCore.column(table, aliases: cvvAliases)

        var cards: [CardRow] = []
        var issues: [Issue] = []
        var seen = Set<String>()
        var duplicates = 0
        var ignoredCVV = 0

        for (offset, row) in table.rows.enumerated() {
            let line = offset + 2
            let rawNumber = CSVTableCore.value(row, numberColumn)
            let number = PaymentCardNumber.digits(rawNumber)
            guard !number.isEmpty else {
                issues.append(Issue(line: line, reason: "Missing card number"))
                continue
            }
            guard PaymentCardNumber.luhnValid(number) else {
                issues.append(Issue(line: line, reason: "Card number failed the Luhn check"))
                continue
            }
            let holder = CSVTableCore.value(row, holderColumn)
            guard !holder.isEmpty else {
                issues.append(Issue(line: line, reason: "Missing cardholder name"))
                continue
            }
            let expiry = parseExpiry(expiry: CSVTableCore.value(row, expiryColumn),
                                     month: CSVTableCore.value(row, monthColumn),
                                     year: CSVTableCore.value(row, yearColumn))
            guard let expiry else {
                issues.append(Issue(line: line, reason: "Missing or invalid expiry (use MM/YY or month + year)"))
                continue
            }
            guard PaymentCardNumber.expiryValid(month: expiry.month,
                                                year: expiry.year, now: now) else {
                issues.append(Issue(line: line, reason: "Card is expired"))
                continue
            }
            let brand = PaymentCardNumber.brand(number)
            let last4 = PaymentCardNumber.last4(number)
            let key = "\(brand)|\(last4)|\(expiry.month)|\(expiry.year)"
            guard seen.insert(key).inserted else {
                duplicates += 1
                continue
            }
            if cvvColumn != nil, !CSVTableCore.value(row, cvvColumn).isEmpty {
                ignoredCVV += 1
            }
            cards.append(CardRow(
                line: line, number: number, holder: holder,
                month: expiry.month, year: expiry.year,
                label: CSVTableCore.value(row, labelColumn),
                brand: brand, last4: last4))
        }
        return Preview(cards: cards, issues: issues,
                       duplicateCount: duplicates, ignoredCVVCount: ignoredCVV)
    }

    /// 单列 `MM/YY` / `MM/YYYY` / `MM-YY`，或 month + year 两列。
    static func parseExpiry(expiry: String, month: String,
                            year: String) -> (month: Int, year: Int)? {
        if !expiry.isEmpty {
            let parts = expiry
                .replacingOccurrences(of: "-", with: "/")
                .split(separator: "/", omittingEmptySubsequences: true)
            guard parts.count == 2,
                  let monthValue = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                  let yearValue = Int(parts[1].trimmingCharacters(in: .whitespaces)) else {
                return nil
            }
            return normalized(month: monthValue, year: yearValue)
        }
        guard let monthValue = Int(month), let yearValue = Int(year) else { return nil }
        return normalized(month: monthValue, year: yearValue)
    }

    private static func normalized(month: Int, year: Int) -> (month: Int, year: Int)? {
        guard (1...12).contains(month), year >= 0 else { return nil }
        let fullYear = year < 100 ? 2000 + year : year
        guard (2000...2100).contains(fullYear) else { return nil }
        return (month, fullYear)
    }
}
