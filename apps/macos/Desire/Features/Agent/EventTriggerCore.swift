import Foundation

/// 事件触发的纯逻辑（v0.9.19 ④-1，进 harness）。
///
/// 定时任务此前只能按时间触发；这一版加两类事件：文件夹变化与
/// `desire://task/<name>` 深链。去抖/节流/深链解析都在这里，调度器与桥只消费。
nonisolated enum EventTriggerCore {
    enum TriggerKind: String, Equatable {
        case folder
        case deeplink
        case manual
    }

    /// `desire://task/<name>` → 触发名；其他 URL 返回 nil。
    static func parseDeeplink(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == "desire",
              url.host?.lowercased() == "task" else { return nil }
        let raw = url.pathComponents.dropFirst().joined(separator: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return raw.removingPercentEncoding ?? raw
    }

    /// 目录事件很密：去抖后再触发（默认 5s，钳 0–60）。
    static func debounceSeconds(_ configured: Int?) -> TimeInterval {
        TimeInterval(min(60, max(0, configured ?? 5)))
    }

    /// 最小触发间隔（默认 60s，钳 0–86400）：文件夹在持续写入时不刷爆模型。
    static func minIntervalSeconds(_ configured: Int?) -> TimeInterval {
        TimeInterval(min(86_400, max(0, configured ?? 60)))
    }

    static func shouldFire(lastTriggeredAt: Date?, now: Date,
                           minInterval: TimeInterval) -> Bool {
        guard let last = lastTriggeredAt else { return true }
        return now.timeIntervalSince(last) >= minInterval
    }
}
