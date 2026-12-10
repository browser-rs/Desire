import Foundation

/// 作业检查点（v0.9.13 ⑧-1，Foundation-only）。
///
/// 只记录“做到哪一步、下一步是谁、哪些副作用已经发生”，不存完整对话正文；
/// 正文仍由会话文件持有。`started` 但未完成的调用在恢复时一律视为 unknown。
nonisolated struct JobCheckpoint: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable {
        case prepared
        case running
        case interrupted
        case needsApproval
        case completed
        case failed
        case unknown
    }

    struct PendingCall: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var argsDigest: String
    }

    static let currentVersion = 1

    var version: Int = JobCheckpoint.currentVersion
    var jobID: UUID
    var kind: JobRecord.Kind
    var phase: Phase
    var completedSteps: Int
    var pendingCall: PendingCall?
    var lastCompletedCallID: String?
    var lastResultDigest: String?
    var sideEffectCallIDs: [String]
    var updatedAt: Date
    var failureReason: String?

    init(jobID: UUID, kind: JobRecord.Kind,
         phase: Phase = .prepared,
         completedSteps: Int = 0,
         pendingCall: PendingCall? = nil,
         lastCompletedCallID: String? = nil,
         lastResultDigest: String? = nil,
         sideEffectCallIDs: [String] = [],
         updatedAt: Date = Date(),
         failureReason: String? = nil) {
        self.jobID = jobID
        self.kind = kind
        self.phase = phase
        self.completedSteps = completedSteps
        self.pendingCall = pendingCall
        self.lastCompletedCallID = lastCompletedCallID
        self.lastResultDigest = lastResultDigest
        self.sideEffectCallIDs = sideEffectCallIDs
        self.updatedAt = updatedAt
        self.failureReason = failureReason
    }
}

nonisolated enum JobCheckpointCore {
    enum DecodeError: Error, Equatable {
        case corrupt
        case unsupportedVersion(Int)
    }

    static func encode(_ checkpoint: JobCheckpoint) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(checkpoint)
    }

    static func decode(_ data: Data) throws -> JobCheckpoint {
        let decoder = JSONDecoder()
        let checkpoint: JobCheckpoint
        do {
            checkpoint = try decoder.decode(JobCheckpoint.self, from: data)
        } catch {
            throw DecodeError.corrupt
        }
        guard checkpoint.version == JobCheckpoint.currentVersion else {
            throw DecodeError.unsupportedVersion(checkpoint.version)
        }
        return sanitized(checkpoint)
    }

    static func sanitized(_ checkpoint: JobCheckpoint) -> JobCheckpoint {
        var clean = checkpoint
        clean.completedSteps = max(0, clean.completedSteps)
        clean.sideEffectCallIDs = Array(Set(clean.sideEffectCallIDs)).sorted()
        return clean
    }

    static func started(_ checkpoint: JobCheckpoint,
                        call: JobCheckpoint.PendingCall,
                        now: Date = Date()) -> JobCheckpoint {
        var next = checkpoint
        next.phase = .running
        next.pendingCall = call
        next.updatedAt = now
        return next
    }

    static func completed(_ checkpoint: JobCheckpoint,
                          callID: String,
                          pendingCall: JobCheckpoint.PendingCall? = nil,
                          digest: String? = nil,
                          sideEffect: Bool = false,
                          now: Date = Date()) -> JobCheckpoint {
        var next = checkpoint
        next.phase = .running
        next.pendingCall = pendingCall
        next.lastCompletedCallID = callID
        next.lastResultDigest = digest
        next.completedSteps += 1
        if sideEffect, !next.sideEffectCallIDs.contains(callID) {
            next.sideEffectCallIDs.append(callID)
        }
        next.updatedAt = now
        return next
    }

    static func needsApproval(_ checkpoint: JobCheckpoint,
                              call: JobCheckpoint.PendingCall?,
                              reason: String,
                              now: Date = Date()) -> JobCheckpoint {
        var next = checkpoint
        next.phase = .needsApproval
        next.pendingCall = call
        next.failureReason = reason
        next.updatedAt = now
        return next
    }

    static func completed(_ checkpoint: JobCheckpoint,
                          now: Date = Date()) -> JobCheckpoint {
        var next = checkpoint
        next.phase = .completed
        next.pendingCall = nil
        next.updatedAt = now
        return next
    }

    static func failed(_ checkpoint: JobCheckpoint,
                       reason: String,
                       now: Date = Date()) -> JobCheckpoint {
        var next = checkpoint
        next.phase = .failed
        next.failureReason = reason
        next.updatedAt = now
        return next
    }

    /// 优雅退出：没有在飞调用就记 interrupted（下次自动续）；有在飞调用则
    /// 与崩溃一样标 unknown，恢复时先让用户确认。
    static func interruptedAtQuit(_ checkpoint: JobCheckpoint,
                                  now: Date = Date()) -> JobCheckpoint {
        guard checkpoint.phase == .running || checkpoint.phase == .prepared
                || checkpoint.phase == .needsApproval else {
            return checkpoint
        }
        var next = checkpoint
        if checkpoint.pendingCall != nil {
            next.phase = .unknown
            next.failureReason = "a tool call was in flight when Desire quit"
        } else {
            next.phase = .interrupted
            next.failureReason = "Desire quit at a safe boundary"
        }
        next.updatedAt = now
        return next
    }

    /// 恢复前把“进行中但未完成”的调用标 unknown；恢复不自动重放它。
    static func reconciledAtLaunch(_ checkpoint: JobCheckpoint,
                                   now: Date = Date()) -> JobCheckpoint {
        guard checkpoint.phase == .running, checkpoint.pendingCall != nil else {
            return checkpoint
        }
        var next = checkpoint
        next.phase = .unknown
        next.failureReason = "tool call was in flight when the previous process stopped"
        next.updatedAt = now
        return next
    }

    static func isTerminal(_ checkpoint: JobCheckpoint) -> Bool {
        checkpoint.phase == .completed || checkpoint.phase == .failed
    }
}
