import Foundation

/// 待跑队列跨进程接管纯规则（v0.9.36 W-04，Foundation-only 进 harness）。
///
/// 每条 queued 回合有独立 claim（ownerPID/bootID/token/state/heartbeat/expiry）。
/// 同一 owner 可续约；异主未过期返回 busy；claimed 过期或 bootID 变化才可 takeover；
/// 已进入 runner 的 `running` claim 永不自动重放（由 job spec/checkpoint/ledger 恢复）。
nonisolated enum ResidentQueueTakeoverCore {
    enum EntryState: String, Codable, Equatable, Sendable {
        case queued, claimed, running, done, expired
    }

    struct Claim: Codable, Equatable, Sendable {
        var entryID: UUID
        var ownerPID: Int32
        var bootID: String
        var token: String
        var state: EntryState
        var claimedAt: Date
        var heartbeatAt: Date
        var expiresAt: Date

        init(entryID: UUID, ownerPID: Int32, bootID: String, token: String,
             state: EntryState, claimedAt: Date = Date(),
             heartbeatAt: Date = Date(), timeout: TimeInterval = defaultTimeout) {
            self.entryID = entryID
            self.ownerPID = ownerPID
            self.bootID = bootID
            self.token = token
            self.state = state
            self.claimedAt = claimedAt
            self.heartbeatAt = heartbeatAt
            self.expiresAt = heartbeatAt.addingTimeInterval(timeout)
        }

        var bridgeJSON: [String: Any] {
            [
                "entryID": entryID.uuidString, "ownerPID": ownerPID,
                "bootID": bootID, "state": state.rawValue,
                "claimedAt": claimedAt.timeIntervalSince1970,
                "heartbeatAt": heartbeatAt.timeIntervalSince1970,
                "expiresAt": expiresAt.timeIntervalSince1970,
            ]
        }
    }

    enum Decision: Equatable, Sendable {
        case claimed(Claim)
        case renewed(Claim)
        case takeover(Claim)
        case busy(ownerPID: Int32, state: EntryState)

        var claim: Claim? {
            switch self {
            case .claimed(let claim), .renewed(let claim), .takeover(let claim):
                return claim
            case .busy: return nil
            }
        }

        var name: String {
            switch self {
            case .claimed: return "claimed"
            case .renewed: return "renewed"
            case .takeover: return "takeover"
            case .busy: return "busy"
            }
        }
    }

    static let defaultTimeout: TimeInterval = 60
    static let heartbeatInterval: TimeInterval = 5

    static func decide(existing: Claim?, entryID: UUID, ownerPID: Int32,
                       bootID: String, token: String, now: Date = Date(),
                       timeout: TimeInterval = defaultTimeout) -> Decision {
        guard let existing else {
            return .claimed(Claim(entryID: entryID, ownerPID: ownerPID, bootID: bootID,
                                  token: token, state: .claimed, claimedAt: now,
                                  heartbeatAt: now, timeout: timeout))
        }
        if existing.ownerPID == ownerPID, existing.bootID == bootID,
           existing.state != .done {
            var renewed = existing
            renewed.token = token
            renewed.heartbeatAt = now
            renewed.expiresAt = now.addingTimeInterval(timeout)
            if renewed.state == .expired || renewed.state == .queued {
                renewed.state = .claimed
            }
            return .renewed(renewed)
        }
        if existing.state == .running {
            return .busy(ownerPID: existing.ownerPID, state: .running)
        }
        if existing.bootID != bootID || now >= existing.expiresAt || existing.state == .expired {
            return .takeover(Claim(entryID: entryID, ownerPID: ownerPID, bootID: bootID,
                                   token: token, state: .claimed, claimedAt: now,
                                   heartbeatAt: now, timeout: timeout))
        }
        return .busy(ownerPID: existing.ownerPID, state: existing.state)
    }

    static func heartbeat(_ claim: Claim, now: Date = Date(),
                          timeout: TimeInterval = defaultTimeout) -> Claim {
        var next = claim
        next.heartbeatAt = now
        next.expiresAt = now.addingTimeInterval(timeout)
        return next
    }

    static func markRunning(_ claim: Claim, now: Date = Date(),
                            timeout: TimeInterval = defaultTimeout) -> Claim {
        var next = claim
        next.state = .running
        next.heartbeatAt = now
        next.expiresAt = now.addingTimeInterval(timeout)
        return next
    }

    static func isStale(_ claim: Claim, now: Date = Date(), bootID: String,
                        timeout: TimeInterval = defaultTimeout) -> Bool {
        if claim.bootID != bootID { return true }
        if claim.state == .running { return false }
        return now >= claim.expiresAt || claim.state == .expired
    }

    static func owns(_ claim: Claim?, ownerPID: Int32, bootID: String) -> Bool {
        guard let claim else { return false }
        return claim.ownerPID == ownerPID && claim.bootID == bootID
    }
}
