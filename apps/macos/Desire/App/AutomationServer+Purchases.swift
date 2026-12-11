import Foundation

/// 消费授权桥端点（v0.9.11 ②-1/③-1）。
/// `/purchases/check` 是只读判定，不执行 place-order；真实执行仍走 Agent 审批。
extension AutomationServer {
    static func purchasesPayload() -> [String: Any] {
        let store = PurchaseStore.shared
        let summary = store.summary
        return [
            "ok": true,
            "policy": policyDict(store.policy),
            "summary": [
                "todayTotal": amountString(summary.todayTotal) ?? "0",
                "monthTotal": amountString(summary.monthTotal) ?? "0",
                "todayCount": summary.todayCount,
                "monthCount": summary.monthCount,
                "monthUnknownAmountCount": summary.monthUnknownAmountCount,
                "monthOtherCurrencyCount": summary.monthOtherCurrencyCount,
            ],
            "records": store.records.map(recordDict),
        ]
    }

    static func purchaseIntentPayload() async -> [String: Any] {
        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab else {
            return ["ok": false, "error": "no selected tab"]
        }
        guard let intent = await PurchaseIntentReader.read(from: tab) else {
            return ["ok": false, "error": "no checkout orderSummary on this page"]
        }
        return ["ok": true, "intent": intentDict(intent)]
    }

    static func updatePurchasePolicy(_ body: [String: Any]) throws -> [String: Any] {
        var policy = PurchaseStore.shared.policy
        if let enabled = body["enabled"] as? Bool { policy.enabled = enabled }
        if let currency = Self.string(body, "currency") {
            guard let normalized = PurchaseCore.normalizeCurrency(currency) else {
                return ["ok": false, "error": "currency must be a three-letter ISO code"]
            }
            policy.currency = normalized
        }
        policy.perPurchaseLimit = decimalOrNil(body["perPurchaseLimit"], current: policy.perPurchaseLimit)
        policy.dailyLimit = decimalOrNil(body["dailyLimit"], current: policy.dailyLimit)
        policy.monthlyLimit = decimalOrNil(body["monthlyLimit"], current: policy.monthlyLimit)
        if let blocked = body["blockedMerchants"] as? [String] { policy.blockedMerchants = blocked }
        if let trusted = body["trustedMerchants"] as? [String] { policy.trustedMerchants = trusted }
        PurchaseStore.shared.updatePolicy(policy)
        return ["ok": true, "policy": policyDict(policy)]
    }

    static func checkPurchase(_ body: [String: Any]) -> [String: Any] {
        let merchant = body["merchant"] as? String
        let total = body["total"]
        let currency = body["currency"]
        let host = (body["host"] as? String) ?? ""
        let pageURL = (body["pageURL"] as? String) ?? ""
        let intent = PurchaseCore.makeIntent(
            merchant: merchant, total: total, currency: currency,
            orderID: body["orderID"], host: host, pageURL: pageURL)
        let profile = (body["profile"] as? String) ?? "checkout"
        let action = (body["actionName"] as? String) ?? "place-order"
        let origin: PurchaseCore.Origin =
            (body["origin"] as? String)?.lowercased() == "background" ? .background : .user
        let decision = PurchaseCore.decide(
            intent: intent, profile: profile, actionName: action,
            policy: PurchaseStore.shared.policy,
            records: PurchaseStore.shared.records, origin: origin)
        switch decision {
        case .notApplicable:
            return ["ok": true, "decision": "notApplicable"]
        case .deny(let reason):
            return ["ok": true, "decision": "deny", "reason": reason]
        case .requireApproval(let reasons):
            return ["ok": true, "decision": "requireApproval", "reasons": reasons]
        }
    }

    static func clearPurchases(_ body: [String: Any]) -> [String: Any] {
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "error": "confirm:true is required"]
        }
        PurchaseStore.shared.clear()
        return ["ok": true]
    }

    // MARK: - Ordinary checkout (v0.9.17 ③-1)

    static func ordinaryCheckoutPayload() -> [String: Any] {
        [
            "ok": true,
            "enabled": OrdinaryCheckoutSettings.enabled,
            "allowHosts": OrdinaryCheckoutSettings.allowHosts,
        ]
    }

    static func updateOrdinaryCheckout(_ body: [String: Any]) -> [String: Any] {
        if let enabled = body["enabled"] as? Bool {
            OrdinaryCheckoutSettings.setEnabled(enabled)
        }
        if let hosts = body["allowHosts"] as? [String] {
            OrdinaryCheckoutSettings.setAllowHosts(hosts)
        }
        return ordinaryCheckoutPayload()
    }

    static func detectOrdinaryCheckout(_ body: [String: Any]) async -> [String: Any] {
        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab else {
            return ["ok": false, "error": "no selected tab"]
        }
        let selector = Self.string(body, "selector")
        let ref = Self.string(body, "ref")
        let text = Self.string(body, "text")
        let x = body["x"] as? Double
        let y = body["y"] as? Double
        guard let candidate = await CheckoutDetector.read(
            tab: tab, selector: selector, ref: ref, text: text, x: x, y: y) else {
            var out: [String: Any] = [
                "ok": true, "detected": false,
                "reason": "no checkout button with a labeled total",
            ]
            if body["debug"] as? Bool == true,
               let raw = await CheckoutDetector.readRaw(
                   tab: tab, selector: selector, ref: ref, text: text, x: x, y: y) {
                out["raw"] = raw
            }
            return out
        }
        var out: [String: Any] = [
            "detected": true,
            "merchant": candidate.merchant,
            "buttonText": candidate.buttonText,
            "evidence": candidate.evidence,
            "confidence": candidate.confidence,
        ]
        out["amount"] = "\(candidate.amount)"
        out["currency"] = candidate.currency ?? NSNull()
        return ["ok": true, "candidate": out]
    }

    // MARK: - Encoding

    static func policyDict(_ policy: PurchaseCore.Policy) -> [String: Any] {
        var out: [String: Any] = [
            "enabled": policy.enabled,
            "currency": policy.currency,
            "blockedMerchants": policy.blockedMerchants,
            "trustedMerchants": policy.trustedMerchants,
        ]
        out["perPurchaseLimit"] = amountString(policy.perPurchaseLimit) ?? NSNull()
        out["dailyLimit"] = amountString(policy.dailyLimit) ?? NSNull()
        out["monthlyLimit"] = amountString(policy.monthlyLimit) ?? NSNull()
        return out
    }

    static func intentDict(_ intent: PurchaseCore.Intent) -> [String: Any] {
        var out: [String: Any] = [
            "merchant": intent.merchant,
            "host": intent.host,
            "pageURL": intent.pageURL,
            "actionName": intent.actionName,
        ]
        out["amount"] = amountString(intent.amount) ?? NSNull()
        out["currency"] = intent.currency ?? NSNull()
        out["orderID"] = intent.orderID ?? NSNull()
        out["rawTotal"] = intent.rawTotal ?? NSNull()
        return out
    }

    static func recordDict(_ record: PurchaseCore.Record) -> [String: Any] {
        var out: [String: Any] = [
            "id": record.id.uuidString,
            "createdAt": ISO8601DateFormatter().string(from: record.createdAt),
            "merchant": record.merchant,
            "host": record.host,
            "status": record.status.rawValue,
            "pageURL": record.pageURL,
        ]
        out["amount"] = amountString(record.amount) ?? NSNull()
        out["currency"] = record.currency ?? NSNull()
        out["orderID"] = record.orderID ?? NSNull()
        out["conversationID"] = record.conversationID?.uuidString ?? NSNull()
        out["taskName"] = record.taskName ?? NSNull()
        return out
    }

    private static func amountString(_ value: Decimal?) -> String? {
        value.map { "\($0)" }
    }

    private static func decimalOrNil(_ raw: Any?, current: Decimal?) -> Decimal? {
        guard let raw else { return current }
        if raw is NSNull { return nil }
        return PurchaseCore.parseAmount(raw)
    }
}
