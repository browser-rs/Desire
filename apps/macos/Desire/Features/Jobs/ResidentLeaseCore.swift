import Foundation

/// 常驻作业租约（v0.9.13 ⑧-1，Foundation-only）。
///
/// 前台窗口/隐藏唤醒实例通过租约竞争同一个 job；心跳超时视为 stale，
/// 系统重启（bootID 变化）立即视为 stale。
nonisolated struct ResidentJobLease: Codable, Equatable, Sendable {
    var jobID: UUID
    var ownerPID: Int32
    var bootID: String
    var startedAt: Date
    var heartbeatAt: Date

    init(jobID: UUID, ownerPID: Int32, bootID: String,
         startedAt: Date = Date(), heartbeatAt: Date = Date()) {
        self.jobID = jobID
        self.ownerPID = ownerPID
        self.bootID = bootID
        self.startedAt = startedAt
        self.heartbeatAt = heartbeatAt
    }
}

nonisolated enum ResidentLeaseCore {
    enum Claim: Equatable, Sendable {
        case acquired(ResidentJobLease)
        case renewed(ResidentJobLease)
        case busy(ownerPID: Int32)
    }

    static let defaultTimeout: TimeInterval = 60
    static let heartbeatInterval: TimeInterval = 5

    static func claim(existing: ResidentJobLease?,
                      jobID: UUID,
                      ownerPID: Int32,
                      bootID: String,
                      now: Date = Date(),
                      timeout: TimeInterval = defaultTimeout) -> Claim {
        guard let existing else {
            return .acquired(ResidentJobLease(jobID: jobID, ownerPID: ownerPID,
                                              bootID: bootID,
                                              startedAt: now, heartbeatAt: now))
        }
        if existing.ownerPID == ownerPID, existing.bootID == bootID {
            var renewed = existing
            renewed.heartbeatAt = now
            return .renewed(renewed)
        }
        if isStale(existing, now: now, bootID: bootID, timeout: timeout) {
            return .acquired(ResidentJobLease(jobID: jobID, ownerPID: ownerPID,
                                              bootID: bootID,
                                              startedAt: now, heartbeatAt: now))
        }
        return .busy(ownerPID: existing.ownerPID)
    }

    static func heartbeat(_ lease: ResidentJobLease,
                          now: Date = Date()) -> ResidentJobLease {
        var next = lease
        next.heartbeatAt = now
        return next
    }

    static func isStale(_ lease: ResidentJobLease,
                        now: Date = Date(),
                        bootID: String,
                        timeout: TimeInterval = defaultTimeout) -> Bool {
        if lease.bootID != bootID { return true }
        return now.timeIntervalSince(lease.heartbeatAt) > timeout
    }

    static func isExpired(_ lease: ResidentJobLease,
                          now: Date = Date(),
                          bootID: String,
                          timeout: TimeInterval = defaultTimeout) -> Bool {
        isStale(lease, now: now, bootID: bootID, timeout: timeout)
    }
}
