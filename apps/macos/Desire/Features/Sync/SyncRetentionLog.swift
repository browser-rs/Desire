import Foundation

/// 客户端墓碑裁剪的累计审计（v0.8.94 件 5）：按域把"至今裁掉了多少条"记进偏好，
/// 桥 `/sync/status` 的 `prunedDeletions` 与诊断读它。
///
/// 注意：这是**累计**数（只增），不是当前待删数——后者看 `pendingDeletions`。
nonisolated enum SyncRetentionLog {
    static let prefix = "sync.retention.pruned."

    /// 启动时由 SyncStore 调一次：把裁剪事件记进偏好。
    static func install() {
        SyncRetention.onPrune = { domain, dropped in
            let key = prefix + domain
            let total = AppPrefs.defaults.integer(forKey: key) + dropped
            AppPrefs.defaults.set(total, forKey: key)
        }
    }

    /// 各域的累计裁剪数（只列非零的域）。
    static func counts() -> [String: Int] {
        var out: [String: Int] = [:]
        for domain in SyncDomain.allCases {
            let value = AppPrefs.defaults.integer(forKey: prefix + domain.rawValue)
            if value > 0 { out[domain.rawValue] = value }
        }
        return out
    }
}
