import Foundation

/// 历史"清除今天/昨天/本周/本月"的区间计算（v0.9.1 件 9）。
///
/// Foundation-only（进 tests/run.sh）：面板只负责把结果交给
/// `HistoryStore.removeAll(from:to:)`，避免再把"起点"当成 `before` 用反方向
/// （旧实现把"清除今天"变成"删除今天以前的全部"）。
nonisolated enum HistoryClearRange {
    enum Period {
        case today, yesterday, thisWeek, thisMonth
    }

    /// 返回 `[start, end)`；end 为 nil = 从 start 到现在（今天/本周/本月）。
    static func bounds(for period: Period, now: Date = Date(),
                       calendar: Calendar = .current) -> (start: Date, end: Date?) {
        let startOfToday = calendar.startOfDay(for: now)
        switch period {
        case .today:
            return (startOfToday, nil)
        case .yesterday:
            let start = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
            return (start, startOfToday)
        case .thisWeek:
            let start = calendar.date(from: calendar.dateComponents(
                [.yearForWeekOfYear, .weekOfYear], from: now)) ?? startOfToday
            return (start, nil)
        case .thisMonth:
            let start = calendar.date(from: calendar.dateComponents(
                [.year, .month], from: now)) ?? startOfToday
            return (start, nil)
        }
    }
}
