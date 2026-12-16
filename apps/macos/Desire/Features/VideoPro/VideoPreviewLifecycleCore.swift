import Foundation

/// 视频预览构建票据（v0.9.32 V-02，Foundation-only，进 harness）。
///
/// 只决定“某个预览任务在某个 await 之后能否提交结果”，不启动/取消真实
/// AVFoundation 合成。Store 每次 `rebuildPreview` 发新票据并递增项目代次；
/// 每个 await 之后（含最终提交前）询问一次；只有当前票据、未取消、代次匹配
/// 的任务可提交，其余按固定优先级计入丢弃原因。
nonisolated enum VideoPreviewLifecycleCore {
    enum DiscardReason: String, Codable, Equatable, Sendable {
        case cancelled
        case superseded
        case staleSnapshot
        case released
    }

    enum Decision: Equatable, Sendable {
        case commit
        case discard(DiscardReason)
    }

    struct Report: Codable, Equatable, Sendable {
        var issued: Int = 0
        var applied: Int = 0
        var discardedCancelled: Int = 0
        var discardedSuperseded: Int = 0
        var discardedStale: Int = 0
        var discardedReleased: Int = 0
        var pendingTicket: UInt64?
        var appliedTicket: UInt64?
        var latestTicket: UInt64?
        var busy: Bool { pendingTicket != nil }

        /// 守恒式：issued = applied + 各丢弃计数 + 未完成票据（0/1）。
        var isConsistent: Bool {
            issued == applied + discardedCancelled + discardedSuperseded
                + discardedStale + discardedReleased + (pendingTicket == nil ? 0 : 1)
        }

        var bridgeJSON: [String: Any] {
            [
                "issued": issued,
                "applied": applied,
                "discardedCancelled": discardedCancelled,
                "discardedSuperseded": discardedSuperseded,
                "discardedStale": discardedStale,
                "discardedReleased": discardedReleased,
                "pendingTicket": pendingTicket.map { $0 as Any } ?? NSNull(),
                "appliedTicket": appliedTicket.map { $0 as Any } ?? NSNull(),
                "latestTicket": latestTicket.map { $0 as Any } ?? NSNull(),
                "busy": busy,
                "consistent": isConsistent,
            ]
        }
    }

    struct State: Equatable, Sendable {
        private var nextTicket: UInt64 = 1
        private var latestTicket: UInt64?
        private var pendingTicket: UInt64?
        private var appliedTicket: UInt64?
        private var settled: Set<UInt64> = []
        private var report = Report()

        /// 发新票据：取代任意旧票据（旧票据之后会判 superseded/cancelled）。
        mutating func issue() -> UInt64 {
            let ticket = nextTicket
            nextTicket &+= 1
            latestTicket = ticket
            pendingTicket = ticket
            report.issued += 1
            report.latestTicket = ticket
            report.pendingTicket = ticket
            return ticket
        }

        /// 判定优先级：cancelled > superseded > staleSnapshot > commit。
        /// 同一票据重复判定不重复计数。
        mutating func evaluate(ticket: UInt64, cancelled: Bool,
                               capturedRevision: UInt64, liveRevision: UInt64) -> Decision {
            if settled.contains(ticket) {
                if cancelled { return .discard(.cancelled) }
                if ticket != latestTicket { return .discard(.superseded) }
                if capturedRevision != liveRevision { return .discard(.staleSnapshot) }
                return .commit
            }
            if cancelled {
                settle(ticket)
                report.discardedCancelled += 1
                return .discard(.cancelled)
            }
            if ticket != latestTicket {
                settle(ticket)
                report.discardedSuperseded += 1
                return .discard(.superseded)
            }
            if capturedRevision != liveRevision {
                settle(ticket)
                report.discardedStale += 1
                return .discard(.staleSnapshot)
            }
            return .commit
        }

        /// 标记当前票据已提交；只有未结算的当前票据能成功一次。
        @discardableResult
        mutating func markApplied(_ ticket: UInt64) -> Bool {
            guard ticket == latestTicket, !settled.contains(ticket) else { return false }
            settled.insert(ticket)
            appliedTicket = ticket
            pendingTicket = nil
            report.applied += 1
            report.appliedTicket = ticket
            report.pendingTicket = nil
            return true
        }

        /// deinit/关闭时释放尚未提交的票据（release 语义）。
        mutating func releaseAll() {
            guard let pending = pendingTicket, !settled.contains(pending) else { return }
            settled.insert(pending)
            pendingTicket = nil
            report.discardedReleased += 1
            report.pendingTicket = nil
        }

        var currentReport: Report { report }

        private mutating func settle(_ ticket: UInt64) {
            settled.insert(ticket)
            if pendingTicket == ticket {
                pendingTicket = nil
                report.pendingTicket = nil
            }
        }
    }
}
