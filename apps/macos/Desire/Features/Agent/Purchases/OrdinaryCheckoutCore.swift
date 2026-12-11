import Foundation

/// 普通页面（非 DPP）消费意图识别（v0.9.17 ③-1，Foundation-only）。
///
/// 边界：只在“支付类按钮 + 可解析的订单总额”同时命中时返回候选；金额只从
/// 页面标注为 total/合计/应付… 的文本里读，**不从任意数字猜**。币种按符号/
/// 代码做 best-effort 推断（`$`→USD、`¥/￥`→CNY），推断不到就留 nil，由
/// `PurchaseCore` 给出“币种未声明”的审批理由。候选只用于**强制审批与限额**，
/// 永远不自动放行购买。
nonisolated enum OrdinaryCheckoutCore {
    struct Total: Equatable, Sendable {
        /// 元素的自有标签（aria-label/class/id），与 text 一起参与关键词匹配。
        var label: String
        var text: String

        init(label: String = "", text: String) {
            self.label = label
            self.text = text
        }
    }

    struct Candidate: Equatable, Sendable {
        var merchant: String
        var amount: Decimal
        /// 大写 ISO-4217；nil = 无法从页面推断。
        var currency: String?
        var orderID: String?
        var buttonText: String
        var evidence: String
        var confidence: Double
    }

    static let enabledKey = "purchases.ordinaryCheckoutEnabled"
    static let allowHostsKey = "purchases.ordinaryCheckoutAllowHosts"

    // MARK: - 按钮词表

    /// 英文按词匹配（避免 "paypal" 命中 "pay"）；中文按短语包含。
    static let englishPhrases: [String] = [
        "pay now", "pay", "buy now", "buy", "place order", "place your order",
        "complete order", "complete purchase", "checkout", "check out",
        "confirm payment", "confirm order", "submit order", "order now",
        "subscribe", "purchase", "pay securely",
    ]

    static let chinesePhrases: [String] = [
        "立即支付", "马上支付", "去支付", "确认支付", "支付", "付款", "确认付款",
        "立即购买", "马上购买", "购买", "提交订单", "确认订单", "确认下单", "下单",
        "立即订阅", "订阅", "结账", "结算", "去结算", "立即结算",
    ]

    static let totalKeywords: [String] = [
        "total", "order total", "grand total", "amount due", "payable",
        "order amount", "total amount", "amount to pay",
        "合计", "总计", "应付", "实付", "订单金额", "支付金额", "需支付", "应付款",
        "金额合计",
    ]

    static func normalize(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isCheckoutButton(_ raw: String) -> Bool {
        let text = normalize(raw)
        guard !text.isEmpty else { return false }
        for phrase in chinesePhrases where text.contains(phrase) {
            return true
        }
        let tokens = text.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        guard !tokens.isEmpty else { return false }
        let joined = " " + tokens.joined(separator: " ") + " "
        for phrase in englishPhrases {
            if joined.contains(" \(phrase) ") { return true }
        }
        return false
    }

    // MARK: - 币种

    static func currency(in raw: String) -> String? {
        let text = raw
        let upper = text.uppercased()
        if upper.contains("CNY") || upper.contains("RMB")
            || text.contains("人民币") || text.contains("￥") || text.contains("¥") {
            return "CNY"
        }
        if upper.contains("USD") || text.contains("$") || text.contains("＄") {
            return "USD"
        }
        if upper.contains("EUR") || text.contains("€") {
            return "EUR"
        }
        if upper.contains("GBP") || text.contains("£") {
            return "GBP"
        }
        if upper.contains("JPY") || text.contains("円") {
            return "JPY"
        }
        return nil
    }

    // MARK: - 金额

    /// 只看标注为 total/合计/应付… 的行；多条不同金额视为歧义（不猜）。
    /// 英文关键词按词匹配（`Subtotal` 不能命中 `total`）；中文按短语包含。
    static func matchesTotalKeyword(_ haystack: String) -> Bool {
        let tokens = haystack.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        let joined = " " + tokens.joined(separator: " ") + " "
        for keyword in totalKeywords {
            if keyword.unicodeScalars.contains(where: {
                (0x4E00...0x9FFF).contains($0.value)
            }) {
                if haystack.contains(keyword) { return true }
            } else if joined.contains(" \(keyword) ") {
                return true
            }
        }
        return false
    }

    static func orderTotal(from totals: [Total]) -> (amount: Decimal, label: String,
                                                     raw: String, currency: String?)? {
        var matches: [(Decimal, String, String)] = []
        for total in totals {
            let haystack = normalize(total.label + " " + total.text)
            guard matchesTotalKeyword(haystack) else { continue }
            guard let amount = PurchaseCore.parseAmountString(total.text) else { continue }
            matches.append((amount, total.label, total.text))
        }
        guard !matches.isEmpty else { return nil }
        let distinct = Set(matches.map { $0.0 })
        guard distinct.count == 1, let first = matches.first else { return nil }
        let currency = currency(in: matches.map { $0.1 + " " + $0.2 }.joined(separator: " "))
        return (first.0, first.1, first.2, currency)
    }

    // MARK: - 商户

    static func merchant(siteName: String?, pageTitle: String?, host: String) -> String {
        if let site = siteName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !site.isEmpty {
            return String(site.prefix(80))
        }
        if let title = pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            var head = title
            for separator in [" - ", " | ", " — ", " · ", " – "] {
                if let range = head.range(of: separator) {
                    head = String(head[..<range.lowerBound])
                    break
                }
            }
            head = head.trimmingCharacters(in: .whitespacesAndNewlines)
            if !head.isEmpty { return String(head.prefix(80)) }
        }
        return host
    }

    // MARK: - 识别

    static func detect(buttonText: String, pageTitle: String?, siteName: String?,
                       host: String, totals: [Total],
                       formText: String? = nil) -> Candidate? {
        guard isCheckoutButton(buttonText) else { return nil }
        guard let total = orderTotal(from: totals) else { return nil }
        let name = merchant(siteName: siteName, pageTitle: pageTitle, host: host)
        guard !name.isEmpty else { return nil }

        let formCurrency = formText.flatMap(currency(in:))
        let resolvedCurrency = total.currency ?? formCurrency
        let confidence: Double = resolvedCurrency == nil ? 0.7 : 0.95
        let evidence = "button=\(String(buttonText.prefix(60))) · "
            + "\(total.label.isEmpty ? "total" : total.label)=\(String(total.raw.prefix(80)))"
        return Candidate(merchant: name, amount: total.amount,
                         currency: resolvedCurrency, orderID: nil,
                         buttonText: String(buttonText.prefix(120)),
                         evidence: evidence, confidence: confidence)
    }

    static func intent(_ candidate: Candidate, host: String, pageURL: String,
                       actionName: String) -> PurchaseCore.Intent {
        PurchaseCore.makeIntent(
            merchant: candidate.merchant,
            total: candidate.amount,
            currency: candidate.currency,
            orderID: candidate.orderID,
            items: [],
            host: host,
            pageURL: pageURL,
            actionName: actionName)
    }

    // MARK: - 站点允许清单

    static func hostAllowed(_ host: String, allow: [String]) -> Bool {
        let candidate = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !candidate.isEmpty else { return false }
        return allow.contains { entry in
            let value = entry.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !value.isEmpty else { return false }
            return candidate == value || candidate.hasSuffix("." + value)
        }
    }
}
