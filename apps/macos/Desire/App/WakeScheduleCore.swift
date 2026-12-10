import Foundation

/// 定时唤醒纯逻辑（v0.9.9 ④-1，Foundation-only）。
///
/// 只算“下一次应唤醒时刻”并生成 LaunchAgent plist；不启动进程、不读用户
/// 数据。实际写 plist/launchctl 在 `ScheduledWakeController`。
nonisolated enum WakeScheduleCore {
    struct TaskSpec: Equatable, Sendable {
        var rule: ScheduleDue.Rule
        var createdAt: Date
        var lastFiredAt: Date?
        var enabled: Bool
    }

    struct WatchSpec: Equatable, Sendable {
        var createdAt: Date
        var lastCheckedAt: Date?
        var intervalMinutes: Int
        var enabled: Bool
    }

    static let label = "me.siwi.Desire.wake"
    static let minimumWatchSeconds: TimeInterval = 300

    /// 最近的唤醒时刻：已 due 的任务/监视返回 now+30s（立即唤醒），否则取
    /// 各自下一次。没有启用项返回 nil。
    static func nextFire(tasks: [TaskSpec], watches: [WatchSpec],
                         resumeAt: Date? = nil,
                         now: Date, calendar: Calendar = .current) -> Date? {
        var candidates: [Date] = []
        if let resumeAt { candidates.append(resumeAt) }
        for task in tasks where task.enabled {
            let decision = ScheduleDue.evaluate(
                rule: task.rule, createdAt: task.createdAt,
                lastFiredAt: task.lastFiredAt, now: now,
                calendar: calendar, catchUpEnabled: true)
            if decision.isDue {
                candidates.append(now.addingTimeInterval(30))
            } else if let next = TaskCalendar.upcoming(
                rule: task.rule, after: now, count: 1, calendar: calendar).first {
                candidates.append(next)
            }
        }
        for watch in watches where watch.enabled {
            let last = watch.lastCheckedAt ?? watch.createdAt
            let interval = max(minimumWatchSeconds,
                               Double(max(5, watch.intervalMinutes)) * 60)
            let next = last.addingTimeInterval(interval)
            guard next > now else {
                candidates.append(now.addingTimeInterval(30))
                continue
            }
            candidates.append(next)
        }
        return candidates.min()
    }

    /// 只允许正式安装位置；开发/DerivedData 不注册系统 LaunchAgent。
    static func isEligibleBundlePath(_ path: String) -> Bool {
        path.hasPrefix("/Applications/") && path.hasSuffix(".app")
    }

    /// LaunchAgent plist（PropertyListSerialization，转义由系统处理）。
    ///
    /// `requestPath` 非 nil 时先由 `/bin/sh` 落一个 `wake-request` 文件再
    /// `open`：已有前台实例会轮询并消费它，避免 `open --args` 被静默忽略。
    static func plist(bundlePath: String, fireAt: Date,
                      requestPath: String? = nil,
                      calendar: Calendar = .current) -> Data? {
        guard isEligibleBundlePath(bundlePath) else { return nil }
        // Calendar 精确到分钟；秒归零。
        let comps = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute], from: fireAt)
        var interval: [String: Any] = [:]
        if let y = comps.year { interval["Year"] = y }
        if let m = comps.month { interval["Month"] = m }
        if let d = comps.day { interval["Day"] = d }
        if let h = comps.hour { interval["Hour"] = h }
        if let mi = comps.minute { interval["Minute"] = mi }
        let arguments: [String]
        if let requestPath {
            let directory = (requestPath as NSString).deletingLastPathComponent
            let script = "/bin/mkdir -p \(shellQuoted(directory))"
                + " && /usr/bin/touch \(shellQuoted(requestPath))"
                + " && /usr/bin/open -gj -a \(shellQuoted(bundlePath))"
                + " --args --background --wake-due --exit-after-tasks"
            arguments = ["/bin/sh", "-c", script]
        } else {
            arguments = ["/usr/bin/open", "-gj", "-a", bundlePath,
                         "--args", "--background", "--wake-due",
                         "--exit-after-tasks"]
        }
        let payload: [String: Any] = [
            "Label": label,
            "ProgramArguments": arguments,
            "StartCalendarInterval": interval,
            "RunAtLoad": false,
            "ProcessType": "Background",
        ]
        return try? PropertyListSerialization.data(
            fromPropertyList: payload, format: .xml, options: 0)
    }

    /// sh 单引号参数：路径可能含空格（用户主目录不是我们能假设的）。
    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 把 fireAt 向上取整到下一分钟（launchd 的日历精度）。
    static func nextMinute(after date: Date, calendar: Calendar = .current) -> Date {
        let seconds = calendar.component(.second, from: date)
        let nanos = calendar.component(.nanosecond, from: date)
        guard seconds != 0 || nanos != 0 else { return date }
        return calendar.date(bySetting: .second, value: 0,
                             of: date.addingTimeInterval(60)) ?? date.addingTimeInterval(60)
    }
}
