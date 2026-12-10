import CryptoKit
import Foundation

/// 常驻作业的纯逻辑（v0.9.13 ②-1，Foundation-only）。
///
/// 只描述“这个作业是什么、退出后该不该自动续、是否需要用户点一下”，
/// 不碰进程/文件/launchd；运行链在 `ResidentJobStore`/`BackgroundAgentRunner`。
nonisolated struct ResidentJobSpec: Identifiable, Codable, Equatable, Sendable {
    enum Origin: String, Codable, CaseIterable, Sendable {
        case interactive
        case scheduled
        case event
        case background

        /// 无人值守来源：隐藏实例里不能弹审批，敏感动作一律拒绝/排队。
        var isUnattended: Bool {
            switch self {
            case .interactive: false
            case .scheduled, .event, .background: true
            }
        }
    }

    var id: UUID
    var kind: JobRecord.Kind
    var origin: Origin
    var title: String
    /// Agent 回合的提示词；命令作业用既有 `CommandSpec`，这里只存展示摘要。
    var prompt: String?
    var sessionID: UUID?
    var profileID: UUID?
    var containerID: UUID?
    var conversationID: UUID?
    var checkpointID: UUID?
    var idempotencyKey: String
    var allowedTools: [String]?
    var createdAt: Date
    var updatedAt: Date
    var expiresAt: Date?

    init(id: UUID = UUID(), kind: JobRecord.Kind, origin: Origin, title: String,
         prompt: String? = nil, sessionID: UUID? = nil, profileID: UUID? = nil,
         containerID: UUID? = nil, conversationID: UUID? = nil, checkpointID: UUID? = nil,
         idempotencyKey: String? = nil, allowedTools: [String]? = nil,
         createdAt: Date = Date(), updatedAt: Date = Date(),
         expiresAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.origin = origin
        self.title = title
        self.prompt = prompt
        self.sessionID = sessionID
        self.profileID = profileID
        self.containerID = containerID
        self.conversationID = conversationID
        self.checkpointID = checkpointID ?? id
        self.idempotencyKey = idempotencyKey ?? Self.makeIdempotencyKey(
            kind: kind, origin: origin, prompt: prompt, sessionID: sessionID)
        self.allowedTools = allowedTools
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
    }

    /// 幂等键：同来源、同会话、同 prompt 视为同一次作业（显式传入优先）。
    static func makeIdempotencyKey(kind: JobRecord.Kind,
                                   origin: Origin,
                                   prompt: String?,
                                   sessionID: UUID?) -> String {
        let raw = [kind.rawValue, origin.rawValue,
                   sessionID?.uuidString ?? "", prompt ?? ""].joined(separator: "\u{1F}")
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// 续跑判定（纯逻辑）：只回答“自动续 / 等用户点 / 不能续”。
nonisolated enum ResidentJobCore {
    enum ResumeDecision: Equatable, Sendable {
        case autoResume
        case needsUserResume
        case doNotResume(String)
    }

    static let defaultMaxAge: TimeInterval = 7 * 24 * 3600

    static func resumeDecision(spec: ResidentJobSpec,
                               checkpoint: JobCheckpoint?,
                               now: Date = Date(),
                               maxAge: TimeInterval = defaultMaxAge) -> ResumeDecision {
        if let expiresAt = spec.expiresAt, expiresAt <= now {
            return .doNotResume("expired")
        }
        guard let checkpoint else {
            return .doNotResume("no checkpoint")
        }
        if checkpoint.phase == .completed {
            return .doNotResume("already completed")
        }
        if checkpoint.phase == .failed {
            return .doNotResume("checkpoint marked failed")
        }
        let age = now.timeIntervalSince(checkpoint.updatedAt)
        if age > maxAge {
            return .doNotResume("checkpoint older than \(Int(maxAge))s")
        }
        if spec.origin == .interactive {
            return .needsUserResume
        }
        if checkpoint.phase == .needsApproval || checkpoint.phase == .unknown {
            // 隐藏实例不能替用户批准；在飞调用也可能已经产生副作用。
            return .needsUserResume
        }
        return .autoResume
    }

    /// 隐藏实例可用的工具子集：出站/购买/危险动作一律不在后台自动放行。
    static func allowsUnattended(tool: String,
                                 isDangerous: Bool,
                                 isOutbound: Bool,
                                 isPurchase: Bool) -> Bool {
        if isDangerous || isOutbound || isPurchase { return false }
        return true
    }
}
