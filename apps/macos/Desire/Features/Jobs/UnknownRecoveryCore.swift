import Foundation

/// 未知副作用的人工核对与恢复计划（v0.9.31 W-02，Foundation-only，进 harness）。
///
/// 所有 unknown/started 条目必须由用户显式选择 completed/retry/cancel；
/// Core 只生成计划/转换状态，不执行外部动作、不自动重放。
nonisolated enum UnknownRecoveryCore {
    enum Action: String, Codable, CaseIterable, Equatable, Sendable {
        case completed
        case retry
        case cancel
    }

    enum Reason: String, Codable, Equatable, Sendable {
        case inFlightAtQuit = "in-flight-at-quit"
        case unconfirmedSideEffect = "unconfirmed-side-effect"
        case startedWithoutCompletion = "started-without-completion"

        var guidance: String { "verify-external-result" }
    }

    struct Item: Codable, Equatable, Sendable {
        var callID: String
        var jobID: String?
        var jobTitle: String?
        var tool: String
        var argsDigest: String
        var status: String
        var reason: Reason
        var guidance: String
        var updatedAt: Date

        init(callID: String, jobID: String?, jobTitle: String?, tool: String,
             argsDigest: String, status: String, reason: Reason,
             guidance: String = Reason.inFlightAtQuit.guidance,
             updatedAt: Date) {
            self.callID = callID
            self.jobID = jobID
            self.jobTitle = jobTitle
            self.tool = tool
            self.argsDigest = argsDigest
            self.status = status
            self.reason = reason
            self.guidance = guidance
            self.updatedAt = updatedAt
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidCall(String)
        case invalidState(String)
        case invalidAction(String)

        var code: String {
            switch self {
            case .invalidCall: return "invalid-call"
            case .invalidState: return "invalid-state"
            case .invalidAction: return "invalid-action"
            }
        }

        var message: String {
            switch self {
            case .invalidCall(let m), .invalidState(let m), .invalidAction(let m):
                return m
            }
        }
    }

    struct ResolutionResult: Equatable, Sendable {
        var ledger: [SideEffectLedgerEntry]
        var checkpoints: [String: JobCheckpoint]
        var changedJobIDs: [String]
        var resolvedItem: Item
        var remaining: [Item]
    }

    /// 当前所有需要人工核对的 unknown/started 副作用（新→旧，无参数原文）。
    static func items(ledger: [SideEffectLedgerEntry],
                      checkpoints: [String: JobCheckpoint],
                      specs: [ResidentJobSpec]) -> [Item] {
        let specsByID = Dictionary(uniqueKeysWithValues: specs.map { ($0.id.uuidString, $0) })
        let pendingCheckpoints = checkpoints.values.filter { checkpoint in
            guard let call = checkpoint.pendingCall else { return false }
            return checkpoint.phase == .unknown && !call.id.isEmpty
        }
        func checkpoint(forCall callID: String) -> JobCheckpoint? {
            checkpoints.values.first { $0.pendingCall?.id == callID }
        }
        var out: [Item] = []
        var seen = Set<String>()
        for entry in ledger where (entry.status == .unknown || entry.status == .started) {
            guard !entry.callID.isEmpty, seen.insert(entry.callID).inserted else { continue }
            let cp = checkpoint(forCall: entry.callID)
            let jobID = cp?.jobID.uuidString
            let reason: Reason = cp?.phase == .unknown
                ? .inFlightAtQuit
                : (entry.status == .started ? .startedWithoutCompletion : .unconfirmedSideEffect)
            out.append(Item(callID: entry.callID, jobID: jobID,
                            jobTitle: jobID.flatMap { specsByID[$0]?.title },
                            tool: entry.tool, argsDigest: entry.argsHash,
                            status: entry.status.rawValue, reason: reason,
                            updatedAt: entry.updatedAt))
        }
        // checkpoint 里在飞的调用没有 ledger 条目时也要列出（合成条目）。
        for cp in pendingCheckpoints {
            guard let call = cp.pendingCall, !call.id.isEmpty,
                  !seen.contains(call.id) else { continue }
            seen.insert(call.id)
            out.append(Item(callID: call.id, jobID: cp.jobID.uuidString,
                            jobTitle: specsByID[cp.jobID.uuidString]?.title,
                            tool: call.name, argsDigest: call.argsDigest,
                            status: "unknown", reason: .inFlightAtQuit,
                            updatedAt: cp.updatedAt))
        }
        return out.sorted {
            $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt
                : $0.callID < $1.callID
        }
    }

    /// 显式人工选择：completed / retry / cancel。未解决前绝不自动执行。
    static func resolve(callID rawCallID: String, jobID: String? = nil,
                        action: Action, ledger: [SideEffectLedgerEntry],
                        checkpoints: [String: JobCheckpoint],
                        specs: [ResidentJobSpec], source: String,
                        now: Date = Date()) -> Result<ResolutionResult, Failure> {
        let callID = rawCallID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !callID.isEmpty else { return .failure(.invalidCall("callID required")) }
        let matchingCheckpoint = checkpoints.values.first { cp in
            guard cp.pendingCall?.id == callID else { return false }
            if let jobID, cp.jobID.uuidString != jobID { return false }
            return true
        }
        let entryIndex = ledger.firstIndex { $0.callID == callID }
        if let jobID, matchingCheckpoint == nil {
            let hasJob = checkpoints.values.contains { $0.jobID.uuidString == jobID }
            if !hasJob { return .failure(.invalidCall("job not found for call \(callID)")) }
        }
        guard entryIndex != nil || matchingCheckpoint != nil else {
            return .failure(.invalidCall("unknown side effect call: \(callID)"))
        }
        var nextLedger = ledger
        let existing: SideEffectLedgerEntry
        if let entryIndex {
            existing = ledger[entryIndex]
            guard existing.status == .unknown || existing.status == .started else {
                return .failure(.invalidState("call is not awaiting confirmation: \(callID)"))
            }
        } else if let pending = matchingCheckpoint?.pendingCall {
            existing = SideEffectLedgerEntry(
                callID: callID, tool: pending.name, argsHash: pending.argsDigest,
                status: .unknown, updatedAt: matchingCheckpoint?.updatedAt ?? now)
        } else {
            return .failure(.invalidCall("unknown side effect call: \(callID)"))
        }
        var updated = existing
        switch action {
        case .completed:
            updated.status = .completed
        case .retry, .cancel:
            updated.status = .failed
        }
        updated.resolvedAction = action.rawValue
        updated.resolvedBy = source
        updated.resolvedAt = now
        updated.updatedAt = now
        if let entryIndex {
            nextLedger[entryIndex] = updated
        } else {
            nextLedger.append(updated)
        }
        var nextCheckpoints = checkpoints
        var changedJobs: [String] = []
        for (key, cp) in checkpoints where cp.pendingCall?.id == callID {
            if let jobID, cp.jobID.uuidString != jobID { continue }
            var next = cp
            switch action {
            case .completed:
                next = JobCheckpointCore.completed(cp, callID: callID, pendingCall: nil,
                                                   digest: nil, sideEffect: true, now: now)
                next.phase = .interrupted
                next.pendingCall = nil
                next.failureReason = "user confirmed side effect completed"
            case .retry:
                next.phase = .interrupted
                next.pendingCall = nil
                next.failureReason = "user allowed retry after unknown side effect"
            case .cancel:
                next.phase = .failed
                next.pendingCall = nil
                next.failureReason = "cancelled by user after unknown side effect"
            }
            next.updatedAt = now
            nextCheckpoints[key] = next
            changedJobs.append(cp.jobID.uuidString)
        }
        changedJobs.sort()
        let remaining = items(ledger: nextLedger, checkpoints: nextCheckpoints, specs: specs)
        return .success(ResolutionResult(
            ledger: nextLedger, checkpoints: nextCheckpoints,
            changedJobIDs: changedJobs, resolvedItem: Item(
                callID: callID, jobID: matchingCheckpoint?.jobID.uuidString,
                jobTitle: nil, tool: updated.tool, argsDigest: updated.argsHash,
                status: updated.status.rawValue,
                reason: matchingCheckpoint?.phase == .unknown ? .inFlightAtQuit : .unconfirmedSideEffect,
                updatedAt: now),
            remaining: remaining))
    }
}
