import Foundation

/// 消费账本只读工具（v0.9.11 ②-1）。
/// 返回本地记录；不含页面 URL 查询参数、支付字段或任何卡片数据。
extension BrowserToolProvider {
    @MainActor
    func purchaseHistoryTool(_ args: [String: Any]) -> String {
        let rawPeriod = (args["period"] as? String ?? "month").lowercased()
        let limit = max(1, min(args["limit"] as? Int ?? 20, 100))
        let now = Date()
        let calendar = Calendar.current
        let start: Date?
        switch rawPeriod {
        case "today": start = calendar.startOfDay(for: now)
        case "week": start = calendar.date(byAdding: .day, value: -7, to: now)
        case "month": start = calendar.dateInterval(of: .month, for: now)?.start
        case "all": start = nil
        default:
            return Self.fail("period must be today|week|month|all")
        }
        let all = PurchaseStore.shared.records
        let filtered = all.filter { record in
            guard let start else { return true }
            return record.createdAt >= start
        }
        let recent = Array(filtered.prefix(limit))
        let currency = PurchaseStore.shared.policy.currency
        let completed = filtered.filter { $0.status == .completed }
        let known = completed.filter { $0.amount != nil && $0.currency?.uppercased() == currency }
        let total = known.compactMap(\.amount).reduce(Decimal(0), +)
        let unknown = completed.filter { $0.amount == nil }.count
        let other = completed.filter {
            $0.amount != nil && $0.currency?.uppercased() != currency
        }.count
        var lines = [
            "Purchases (\(rawPeriod)): \(completed.count) completed, \(filtered.count) total records; " +
                "\(PurchaseCore.formatted(total, currency: currency)) in \(currency)" +
                (unknown > 0 ? ", \(unknown) with unknown amount (not counted)" : "") +
                (other > 0 ? ", \(other) in another currency (not merged)" : ""),
        ]
        if recent.isEmpty {
            lines.append("No records in this period.")
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            for record in recent {
                let amount = record.amount.flatMap { value in
                    record.currency.map { PurchaseCore.formatted(value, currency: $0) }
                } ?? "amount unknown"
                lines.append("- \(formatter.string(from: record.createdAt)) · \(record.merchant) " +
                             "(\(record.host)) · \(amount) · \(record.status.rawValue)" +
                             (record.orderID.map { " · order \($0)" } ?? ""))
            }
        }
        if !PurchaseStore.shared.policy.enabled {
            lines.append("Note: purchase limits are off; every place-order still asks for confirmation.")
        }
        return lines.joined(separator: "\n")
    }
}
