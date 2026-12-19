import Foundation
import SwiftUI

/// 离屏快照夹具（`videoproxycleanup`）：固定代理清理策略/统计/分类列表。
@MainActor
struct VideoProxyCleanupFixtureView: View {
    private let policy: ProxyCacheCleanupCore.CleanupPolicy
    private let plan: ProxyCacheCleanupCore.Plan

    init() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let mb: Int64 = 1024 * 1024
        let items: [ProxyCacheCleanupCore.PlanItem] = [
            ProxyCacheCleanupCore.PlanItem(
                proxyPath: "/Users/me/Library/Application Support/Desire/VideoProProxies/3f9a2c1d-clipA.mp4",
                sourcePath: "/Volumes/Media/ProjectA/clipA.mp4",
                bytes: 640 * mb, reason: .stale,
                lastModifiedAt: base.addingTimeInterval(-18 * 86_400)),
            ProxyCacheCleanupCore.PlanItem(
                proxyPath: "/Users/me/Library/Application Support/Desire/VideoProProxies/8c21-old.mp4",
                sourcePath: nil,
                bytes: 210 * mb, reason: .orphan,
                lastModifiedAt: base.addingTimeInterval(-40 * 86_400)),
            ProxyCacheCleanupCore.PlanItem(
                proxyPath: "/Users/me/Library/Application Support/Desire/VideoProProxies/a7d3-intro.mp4",
                sourcePath: "/Volumes/Media/ProjectB/intro.mp4",
                bytes: 96 * mb, reason: .overAge,
                lastModifiedAt: base.addingTimeInterval(-45 * 86_400)),
            ProxyCacheCleanupCore.PlanItem(
                proxyPath: "/Users/me/Library/Application Support/Desire/VideoProProxies/b1e2-render.mp4",
                sourcePath: "/Volumes/Media/ProjectC/render.mp4",
                bytes: 300 * mb, reason: .overBudget,
                lastModifiedAt: base.addingTimeInterval(-3 * 86_400)),
        ]
        let reclaim = items.reduce(Int64(0)) { $0 + $1.bytes }
        let scanned: Int64 = 3_800 * mb
        let fixturePolicy = ProxyCacheCleanupCore.CleanupPolicy()
        policy = fixturePolicy
        plan = ProxyCacheCleanupCore.Plan(
            policy: fixturePolicy,
            scannedBytes: scanned,
            reclaimBytes: reclaim,
            projectedBytes: max(0, scanned - reclaim),
            items: items,
            protectedPaths: [
                "/Users/me/Library/Application Support/Desire/VideoProProxies/5a10-active.mp4",
                "/Users/me/Library/Application Support/Desire/VideoProProxies/6b22-open.mp4",
            ],
            skippedSymlinks: [
                "/Users/me/Library/Application Support/Desire/VideoProProxies/legacy-link.mp4",
            ],
            warnings: ["skipped-symlink: legacy-link.mp4"],
            truncated: false)
    }

    var body: some View {
        ProxyCleanupContent(
            policy: .constant(policy),
            plan: plan,
            busy: false,
            errorMessage: nil,
            resultMessage: nil,
            onRescan: {},
            onApply: {},
            onClose: {})
    }
}
