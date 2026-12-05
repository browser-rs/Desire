import Foundation

/// **客户端同步删除记录（墓碑）的清理口径**（v0.8.93 件 3，Foundation-only 进
/// tests/run.sh）。
///
/// 背景：服务端墓碑由 `sync_gc` 按游标 + 30 天宽限清理；客户端各 Store 的
/// `pendingDeletions` 只增不减——长期多设备反复增删后，同步状态与偏好文件持续变大
/// （History 在 0.6.8 自己加了上限，其余域没有）。
///
/// 口径：**90 天** 与 **每域 2000 条** 双上限。
/// - 90 天远大于服务端 30 天宽限：已同步的删除在服务端早已清掉，客户端留着只为
///   "尚未上推"的删除与冲突重放；裁剪不会让**已收敛**的删除在别的设备复活。
/// - 已知窗口：某台设备 90 天没上线、且它还没上推过自己的删除——裁剪后那条删除
///   不会重推，别的设备若仍留着该条目会把它带回来。服务端 30 天宽限 + 90 天客户端
///   裁剪把这个窗口压到极小（写进设置页同步类目说明）。
nonisolated enum SyncRetention {
    static let maxAgeDays = 90
    static let maxEntries = 2000

    /// 裁剪记录回调（v0.8.94 件 5）：应用启动时由 `SyncRetentionLog` 注册，把
    /// "本轮裁掉了多少条"累计进偏好；harness 不注册 → 不写任何偏好。
    nonisolated(unsafe) static var onPrune: ((String, Int) -> Void)?

    /// 裁剪一组墓碑：先按时间（早于 cutoff 的丢），再按条数（保留最新的 N 条）。
    /// `now` 可注入，便于测试。并列时刻按 id 字符串倒序保留（确定性）。
    static func prune<ID: Hashable>(
        _ deletions: [ID: Date],
        now: Date = Date(),
        maxAgeDays: Int = maxAgeDays,
        maxEntries: Int = maxEntries,
        domain: String? = nil
    ) -> (kept: [ID: Date], droppedCount: Int) {
        guard !deletions.isEmpty else { return ([:], 0) }
        var dropped = 0
        let cutoff = now.addingTimeInterval(-Double(max(0, maxAgeDays)) * 86_400)
        var live: [ID: Date] = [:]
        live.reserveCapacity(deletions.count)
        for (id, at) in deletions {
            if at < cutoff {
                dropped += 1
            } else {
                live[id] = at
            }
        }
        if maxEntries >= 0, live.count > maxEntries {
            // 保留最新：按时间倒序，前 maxEntries 条留下；并列时按 id 的稳定序
            // （这里只保证结果确定，不追求具体保留哪一条的语义）
            let ordered = live.sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return String(describing: lhs.key) > String(describing: rhs.key)
            }
            dropped += ordered.count - maxEntries
            live = Dictionary(uniqueKeysWithValues: ordered.prefix(maxEntries).map { ($0.key, $0.value) })
        }
        if let domain, dropped > 0 {
            onPrune?(domain, dropped)
        }
        return (live, dropped)
    }
}
