import Foundation

/// 侧栏会话时间的紧凑单单位格式（2026-12-23 用户要求）：
/// 按距离远近只显示一个单位——秒 / 分钟 / 小时 / 天 / 周 / 月 / 年。
/// 例：1s、19分钟、21小时、2天、3周、5月、1年。未来时间钳到 1s。
enum AgentRelativeTimeCore {
    static func compact(_ date: Date, relativeTo now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "\(max(1, seconds))s" }
        if seconds < 3_600 { return "\(seconds / 60)分钟" }
        if seconds < 86_400 { return "\(seconds / 3_600)小时" }
        let days = seconds / 86_400
        if days < 7 { return "\(days)天" }
        if days < 30 { return "\(days / 7)周" }
        if days < 360 { return "\(days / 30)月" }
        return "\(max(1, days / 365))年"
    }
}
