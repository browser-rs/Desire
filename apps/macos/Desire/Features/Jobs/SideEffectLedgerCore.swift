import CryptoKit
import Foundation

/// 副作用账本（v0.9.13 ⑧-1，Foundation-only）。
///
/// 记录每个工具调用的“开始/完成”状态，用来在续跑时避免重复执行。
/// 只存哈希与状态，不存参数原文/结果正文。
nonisolated struct SideEffectLedgerEntry: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        case started
        case completed
        case failed
        case unknown
    }

    var callID: String
    var tool: String
    var argsHash: String
    var status: Status
    var updatedAt: Date

    init(callID: String, tool: String, argsHash: String,
         status: Status, updatedAt: Date = Date()) {
        self.callID = callID
        self.tool = tool
        self.argsHash = argsHash
        self.status = status
        self.updatedAt = updatedAt
    }
}

nonisolated enum SideEffectLedgerCore {
    static let cap = 500

    enum Verdict: Equatable, Sendable {
        case run
        case skipCompleted
        case needsConfirmation
    }

    static func argsHash(tool: String, args: String) -> String {
        let raw = tool + "\u{1F}" + args
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func verdict(callID: String,
                        entries: [SideEffectLedgerEntry]) -> Verdict {
        guard let entry = entries.last(where: { $0.callID == callID }) else {
            return .run
        }
        switch entry.status {
        case .completed: return .skipCompleted
        case .started, .unknown: return .needsConfirmation
        case .failed: return .run
        }
    }

    static func started(callID: String, tool: String, args: String,
                        now: Date = Date()) -> SideEffectLedgerEntry {
        SideEffectLedgerEntry(callID: callID, tool: tool,
                              argsHash: argsHash(tool: tool, args: args),
                              status: .started, updatedAt: now)
    }

    static func completed(_ entry: SideEffectLedgerEntry,
                          now: Date = Date()) -> SideEffectLedgerEntry {
        var next = entry
        next.status = .completed
        next.updatedAt = now
        return next
    }

    static func failed(_ entry: SideEffectLedgerEntry,
                       now: Date = Date()) -> SideEffectLedgerEntry {
        var next = entry
        next.status = .failed
        next.updatedAt = now
        return next
    }

    /// 启动时把“started 但没完成”的条目标 unknown（不自动重试）。
    static func reconciledAtLaunch(_ entries: [SideEffectLedgerEntry],
                                   now: Date = Date()) -> [SideEffectLedgerEntry] {
        entries.map { entry in
            guard entry.status == .started else { return entry }
            var next = entry
            next.status = .unknown
            next.updatedAt = now
            return next
        }
    }

    static func append(_ entry: SideEffectLedgerEntry,
                       to entries: [SideEffectLedgerEntry]) -> [SideEffectLedgerEntry] {
        var next = entries.filter { $0.callID != entry.callID }
        next.append(entry)
        if next.count > cap { next.removeFirst(next.count - cap) }
        return next
    }

    static func needsConfirmation(_ entries: [SideEffectLedgerEntry]) -> [SideEffectLedgerEntry] {
        entries.filter { $0.status == .unknown || $0.status == .started }
    }
}
