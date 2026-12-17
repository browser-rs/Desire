import Foundation

/// 互动上下文与回复证据纯规则（v0.9.35 P-03，Foundation-only 进 harness）。
/// 核心红线：搜索片段永远不是 thread-bound；所有填充/标记证据永不声称
/// “平台已核验”；缺失账号/错平台/已回复/上下文过期必须 fail-closed。
nonisolated enum InteractionEvidenceCore {
    enum EvidenceKind: String, Codable, CaseIterable {
        case searchSnippet = "search-snippet"
        case threadBound = "thread-bound"
        case manualImport = "manual-import"
        case legacy
    }

    enum ContextLevel: String, Codable {
        case insufficient
        case searchSnippet = "search-snippet"
        case threadBound = "thread-bound"
    }

    struct ReplyEvidence: Codable, Equatable, Hashable {
        enum Kind: String, Codable {
            case dppFill = "dpp-fill"
            case fallbackFill = "fallback-fill"
            case manualMark = "manual-mark"
            case agentMark = "agent-mark"
            case ignored
        }

        var kind: Kind
        var at: Date
        var accountID: UUID?
        var selector: String?
        var uniqueTarget: Bool?
        var source: String?

        private enum CodingKeys: String, CodingKey {
            case kind, at, accountID, selector, uniqueTarget, source
        }

        init(kind: Kind, at: Date = Date(), accountID: UUID? = nil,
             selector: String? = nil, uniqueTarget: Bool? = nil, source: String? = nil) {
            self.kind = kind
            self.at = at
            self.accountID = accountID
            self.selector = selector
            self.uniqueTarget = uniqueTarget
            self.source = source
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .manualMark
            at = try c.decodeIfPresent(Date.self, forKey: .at) ?? Date(timeIntervalSince1970: 0)
            accountID = try c.decodeIfPresent(UUID.self, forKey: .accountID)
            selector = try c.decodeIfPresent(String.self, forKey: .selector)
            uniqueTarget = try c.decodeIfPresent(Bool.self, forKey: .uniqueTarget)
            source = try c.decodeIfPresent(String.self, forKey: .source)
        }

        /// 永远不是平台核验；仅表示本地填充/标记证据。
        var platformVerified: Bool { false }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "kind": kind.rawValue,
                "at": at.timeIntervalSince1970,
                "platformVerified": false,
            ]
            if let accountID { out["accountID"] = accountID.uuidString }
            if let selector { out["selector"] = selector }
            if let uniqueTarget { out["uniqueTarget"] = uniqueTarget }
            if let source { out["source"] = source }
            return out
        }
    }

    struct AccountSnapshot: Equatable {
        var accountID: UUID?
        var exists: Bool
        var active: Bool
        var bound: Bool
        var platform: String?
        var contextStale: Bool

        init(accountID: UUID? = nil, exists: Bool = true, active: Bool = true,
             bound: Bool = true, platform: String? = nil, contextStale: Bool = false) {
            self.accountID = accountID
            self.exists = exists
            self.active = active
            self.bound = bound
            self.platform = platform
            self.contextStale = contextStale
        }
    }

    struct Input: Equatable {
        var url: String?
        var threadURL: String?
        var postURL: String?
        var parentURL: String?
        var parentObjectID: String?
        var platformObjectID: String?
        var platform: String
        var author: String
        var authorHandle: String?
        var sourceLabel: String?
        var evidenceKind: EvidenceKind?
        var status: String?
        var account: AccountSnapshot?
        var expectedAccountID: UUID?

        init(url: String? = nil, threadURL: String? = nil, postURL: String? = nil,
             parentURL: String? = nil, parentObjectID: String? = nil,
             platformObjectID: String? = nil, platform: String,
             author: String, authorHandle: String? = nil, sourceLabel: String? = nil,
             evidenceKind: EvidenceKind? = nil, status: String? = "pending",
             account: AccountSnapshot? = nil, expectedAccountID: UUID? = nil) {
            self.url = url
            self.threadURL = threadURL
            self.postURL = postURL
            self.parentURL = parentURL
            self.parentObjectID = parentObjectID
            self.platformObjectID = platformObjectID
            self.platform = platform
            self.author = author
            self.authorHandle = authorHandle
            self.sourceLabel = sourceLabel
            self.evidenceKind = evidenceKind
            self.status = status
            self.account = account
            self.expectedAccountID = expectedAccountID
        }
    }

    struct ContextAssessment: Equatable {
        var level: ContextLevel
        var blockers: [String]
        var warnings: [String]
        var canPrepare: Bool
        var canMarkReplied: Bool

        var platformVerified: Bool { false }

        var bridgeJSON: [String: Any] {
            [
                "level": level.rawValue,
                "blockers": blockers,
                "warnings": warnings,
                "canPrepare": canPrepare,
                "canMarkReplied": canMarkReplied,
                "platformVerified": false,
            ]
        }
    }

    static let missingTargetURL = "missing-target-url"
    static let invalidTargetURL = "invalid-target-url"
    static let missingAuthor = "missing-author"
    static let missingThread = "missing-thread"
    static let accountUnbound = "account-unbound"
    static let accountMismatch = "account-mismatch"
    static let contextStale = "context-stale"
    static let alreadyReplied = "already-replied"
    static let authorFromSearchSource = "author-from-search-source"
    static let missingParent = "missing-parent"
    static let unverifiedContext = "unverified-context"

    static func validHTTPURL(_ raw: String?) -> Bool {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, let c = URLComponents(string: trimmed),
              let scheme = c.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return false }
        return true
    }

    private static func nonEmpty(_ value: String?) -> String {
        value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func assess(_ input: Input) -> ContextAssessment {
        var blockers: [String] = []
        var warnings: [String] = []
        let target = nonEmpty(input.url).isEmpty
            ? (nonEmpty(input.threadURL).isEmpty ? input.postURL : input.threadURL)
            : input.url
        let targetTrimmed = nonEmpty(target)
        if targetTrimmed.isEmpty {
            blockers.append(missingTargetURL)
        } else if !validHTTPURL(targetTrimmed) {
            blockers.append(invalidTargetURL)
        }

        let authorTrimmed = nonEmpty(input.author)
        if authorTrimmed.isEmpty || authorTrimmed == "?" {
            blockers.append(missingAuthor)
        }

        let evidence = input.evidenceKind
        let thread = nonEmpty(input.threadURL)
        let post = nonEmpty(input.postURL)
        let level: ContextLevel
        if evidence == .searchSnippet {
            level = .searchSnippet
        } else if evidence == .threadBound || validHTTPURL(thread)
                    || (evidence != .searchSnippet && (validHTTPURL(post) || !nonEmpty(input.platformObjectID).isEmpty)) {
            level = .threadBound
        } else {
            level = .insufficient
        }
        if level != .threadBound {
            if evidence == .searchSnippet && authorTrimmed.isEmpty {
                warnings.append(authorFromSearchSource)
            }
            blockers.append(missingThread)
            warnings.append(unverifiedContext)
        }
        if nonEmpty(input.parentURL).isEmpty && nonEmpty(input.parentObjectID).isEmpty {
            warnings.append(missingParent)
        }

        if let account = input.account {
            if !account.exists || !account.active || !account.bound {
                blockers.append(accountUnbound)
            } else {
                if let accountPlatform = account.platform, !accountPlatform.isEmpty,
                   !input.platform.isEmpty,
                   accountPlatform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    != input.platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                    blockers.append(accountMismatch)
                }
                if let expected = input.expectedAccountID, account.accountID != expected {
                    blockers.append(accountMismatch)
                }
                if account.contextStale { blockers.append(contextStale) }
            }
        } else {
            blockers.append(accountUnbound)
        }

        let status = (input.status ?? "pending").lowercased()
        if status == "replied" { blockers.append(alreadyReplied) }

        let targetValid = validHTTPURL(targetTrimmed)
        let authorOK = !authorTrimmed.isEmpty && authorTrimmed != "?"
        let canPrepare = blockers.isEmpty && level == .threadBound
        let canMarkReplied = targetValid && authorOK && status != "replied"
        return ContextAssessment(level: level, blockers: blockers, warnings: warnings,
                                 canPrepare: canPrepare, canMarkReplied: canMarkReplied)
    }

    /// 去重键：platformObjectID 优先于链接/文本；搜索片段也不得冒充完整线程。
    static func dedupeKey(platformObjectID: String?, url: String?, threadURL: String?,
                          platform: String, postURL: String?, author: String,
                          text: String) -> String {
        func norm(_ s: String?) -> String {
            (s ?? "").lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
        }
        let objectID = nonEmpty(platformObjectID)
        if !objectID.isEmpty {
            return "o:" + norm(platform) + "|" + norm(objectID)
        }
        let rawURL = nonEmpty(url).isEmpty ? threadURL : url
        let cleanURL = nonEmpty(rawURL)
        if !cleanURL.isEmpty { return "u:" + cleanURL.lowercased() }
        return "k:" + norm(platform) + "|" + norm(postURL) + "|" + norm(author) + "|" + norm(text)
    }

    /// 桥/工具可写入的标记证据类型：只接受 manual / agent（绝不信任调用方传 dpp）。
    static func bridgeEvidenceKind(_ raw: String?) -> ReplyEvidence.Kind?? {
        let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if clean.isEmpty { return .some(nil) }
        switch clean {
        case "manual", "manual-mark", "user": return .some(.manualMark)
        case "agent", "agent-mark", "model": return .some(.agentMark)
        default: return nil
        }
    }

    static func parseEvidenceKind(_ raw: String?) -> EvidenceKind? {
        guard let raw else { return nil }
        return EvidenceKind(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}
