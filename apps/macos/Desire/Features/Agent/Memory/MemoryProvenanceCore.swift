import Foundation

/// 记忆来源/档案/站点可追溯（v0.9.33 A-02，Foundation-only 进 harness）。
/// 只做来源归类、显式 scope 纠正校验与“当前为何不注入”解释；不修改隔离/
/// 召回/遗忘规则（仍由 MemoryProfileCore / MemoryScopeCore 决定）。
nonisolated enum MemoryProvenanceCore {
    enum Origin: String, Codable, CaseIterable, Sendable {
        case user
        case conversation
        case agentTool = "agent-tool"
        case feedback
        case importData = "import"
        case unknown
    }

    enum Activation: String, Codable, Sendable {
        case active
        case otherProfile = "other-profile"
        case otherSite = "other-site"
        case siteDisabled = "site-disabled"
        case pendingReview = "pending-review"
        case unknown
    }

    enum ScopeMoveError: String, Error, Equatable, Sendable {
        case invalidScope = "invalid-scope"
        case unchanged = "scope-unchanged"
        case factMissing = "fact-not-found"
    }

    static func parseOrigin(_ raw: String?) -> Origin? {
        guard let raw else { return nil }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        switch key {
        case "user": return .user
        case "conversation": return .conversation
        case "agent-tool", "agenttool": return .agentTool
        case "feedback": return .feedback
        case "import": return .importData
        case "unknown": return .unknown
        default: return nil
        }
    }

    /// 旧记录没有显式 origin 时仅按已知 source 标记归类；不把无来源旧事实
    /// 冒认为用户手动添加。
    static func deriveOrigin(explicit: String?, source: String?) -> Origin {
        if let parsed = parseOrigin(explicit) { return parsed }
        let raw = source?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if raw == "lesson" { return .feedback }
        if raw == "agent-tool" { return .agentTool }
        if !raw.isEmpty { return .conversation }
        return .unknown
    }

    private static func validHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        guard !host.hasPrefix("."), !host.hasSuffix("."), !host.contains("..") else { return false }
        return host.split(separator: ".").allSatisfy { part in
            !part.isEmpty && !part.hasPrefix("-") && !part.hasSuffix("-")
        }
    }

    static func normalizedScope(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = MemoryModels.normalizeScope(trimmed)
        if normalized == "global" { return "global" }
        return validHost(normalized) ? normalized : nil
    }

    /// 显式范围纠正：仅接受 global 或合法 host；未明确目标/目标与当前相同
    /// 返回 unchanged；不自动升级 global，也不提供跨档案迁移。
    static func normalizedMove(current: String, target: String)
        -> Result<String, ScopeMoveError> {
        guard let next = normalizedScope(target) else { return .failure(.invalidScope) }
        let old = MemoryModels.normalizeScope(current)
        guard next != old else { return .failure(.unchanged) }
        return .success(next)
    }

    static func activation(scope: String, recordProfileID: UUID?,
                           currentProfileID: UUID?, currentHost: String?,
                           siteDisabled: Bool, pending: Bool) -> Activation {
        if pending { return .pendingReview }
        guard MemoryProfileCore.matches(itemProfileID: recordProfileID,
                                        active: currentProfileID) else {
            return .otherProfile
        }
        guard let siteScope = MemoryScopeCore.normalizedScope(scope) else { return .active }
        let host = MemoryScopeCore.normalizedHost(currentHost ?? "")
        guard !host.isEmpty, MemoryScopeCore.matches(scope: siteScope, host: host) else {
            return .otherSite
        }
        return siteDisabled ? .siteDisabled : .active
    }
}
