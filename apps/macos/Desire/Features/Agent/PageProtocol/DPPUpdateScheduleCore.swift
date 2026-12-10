import Foundation

/// DPP 自动检查的纯调度逻辑（v0.9.10 ③-1，Foundation-only）：
/// 24 小时 due 判定、按名称+来源去重的“今日已通知”键。网络/通知在 Monitor。
nonisolated enum DPPUpdateScheduleCore {
    static let interval: TimeInterval = 24 * 3600

    static func due(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    static func dayKey(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func notificationKey(name: String, sourceURL: String) -> String {
        "\(name)|\(sourceURL)"
    }

    static func shouldNotify(notified: [String: String], key: String,
                             day: String) -> Bool {
        notified[key] != day
    }
}
