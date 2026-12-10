import Foundation

/// 出站账本只读工具（v0.9.12 ②-1）。不返回正文/附件内容。
extension BrowserToolProvider {
    func outboundHistoryTool(_ args: [String: Any]) -> String {
        let period = (args["period"] as? String ?? "month").lowercased()
        let limit = max(1, min(args["limit"] as? Int ?? 20, 100))
        let now = Date()
        let calendar = Calendar.current
        let start: Date?
        switch period {
        case "today": start = calendar.startOfDay(for: now)
        case "week": start = calendar.date(byAdding: .day, value: -7, to: now)
        case "month": start = calendar.dateInterval(of: .month, for: now)?.start
        case "all": start = nil
        default: return Self.fail("period must be today|week|month|all")
        }
        let all = OutboundStore.shared.records
        let filtered = all.filter { record in
            guard let start else { return true }
            return record.createdAt >= start
        }
        let summary = OutboundCore.summary(records: filtered, now: now, calendar: calendar)
        var lines = [
            "Outbound (\(period)): \(summary.sent) sent, \(summary.denied) denied, \(summary.blocked) blocked, \(summary.failed) failed, \(summary.unknown) unknown; \(summary.hourSent) in the last hour, \(summary.daySent) today.",
        ]
        let recent = Array(filtered.prefix(limit))
        if recent.isEmpty {
            lines.append("No outbound records in this period.")
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            for record in recent {
                let subject = record.subject.map { " · \($0.prefix(80))" } ?? ""
                let action = record.actionName.map { " · \($0)" } ?? ""
                lines.append("- \(formatter.string(from: record.createdAt)) · \(record.channel.rawValue) · \(record.recipients.prefix(3).joined(separator: ", "))\(subject)\(action) · \(record.status.rawValue)")
            }
        }
        if !OutboundStore.shared.policy.enabled {
            lines.append("Note: outbound rate limits are off; every send still asks for confirmation.")
        }
        return lines.joined(separator: "\n")
    }
}
