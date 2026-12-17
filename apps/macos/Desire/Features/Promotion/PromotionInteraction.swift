import Foundation

/// 互动台账（运营中心的第五类数据）：评论 / 私信 / 提及 / 评价——
/// 智能体巡检时登记，用户在面板过目，拟稿 → 确认后回复 → 状态闭环。
/// v0.9.35 P-03：新增 Optional 上下文锚点与回复证据（旧 JSON 缺键安全）。
nonisolated struct PromotionInteraction: Identifiable, Codable, Hashable {
    enum Kind: String, Codable {
        case comment
        case dm
        case mention
        case review
    }

    enum Status: String, Codable {
        /// 待回复（默认）。
        case pending
        case replied
        case ignored
    }

    let id: UUID
    var kind: Kind
    var platform: String
    /// 归属账号（可空——不一定是在自己账号下发现）。
    var accountHandle: String?
    /// 出现在哪篇内容下（可空）。
    var postTitle: String?
    var postURL: String?
    /// 谁写的。
    var author: String
    /// 互动正文（原文摘要）。
    var text: String
    /// 直达链接（评论锚点；能拿就拿——回复时导航用）。
    var url: String?
    var status: Status
    /// 已发出（或待批准）的回复文本。
    var reply: String?
    let createdAt: Date
    var updatedAt: Date
    var repliedAt: Date?

    // MARK: v0.9.35 P-03 Optional 锚点与证据（全部 decodeIfPresent）
    var accountID: UUID?
    var threadURL: String?
    var parentURL: String?
    var platformObjectID: String?
    var parentObjectID: String?
    var authorHandle: String?
    var sourceLabel: String?
    var observedAt: Date?
    var evidenceKind: String?
    var replyEvidence: InteractionEvidenceCore.ReplyEvidence?

    init(id: UUID = UUID(), kind: Kind = .comment, platform: String,
         accountHandle: String? = nil, postTitle: String? = nil, postURL: String? = nil,
         author: String, text: String, url: String? = nil,
         status: Status = .pending, reply: String? = nil,
         createdAt: Date = Date(), updatedAt: Date = Date(), repliedAt: Date? = nil,
         accountID: UUID? = nil, threadURL: String? = nil, parentURL: String? = nil,
         platformObjectID: String? = nil, parentObjectID: String? = nil,
         authorHandle: String? = nil, sourceLabel: String? = nil,
         observedAt: Date? = nil, evidenceKind: String? = nil,
         replyEvidence: InteractionEvidenceCore.ReplyEvidence? = nil) {
        self.id = id
        self.kind = kind
        self.platform = platform
        self.accountHandle = accountHandle
        self.postTitle = postTitle
        self.postURL = postURL
        self.author = author
        self.text = text
        self.url = url
        self.status = status
        self.reply = reply
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.repliedAt = repliedAt
        self.accountID = accountID
        self.threadURL = threadURL
        self.parentURL = parentURL
        self.platformObjectID = platformObjectID
        self.parentObjectID = parentObjectID
        self.authorHandle = authorHandle
        self.sourceLabel = sourceLabel
        self.observedAt = observedAt
        self.evidenceKind = evidenceKind
        self.replyEvidence = replyEvidence
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, platform, accountHandle, postTitle, postURL, author, text, url,
             status, reply, createdAt, updatedAt, repliedAt, accountID, threadURL,
             parentURL, platformObjectID, parentObjectID, authorHandle, sourceLabel,
             observedAt, evidenceKind, replyEvidence
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .comment
        platform = try c.decodeIfPresent(String.self, forKey: .platform) ?? ""
        accountHandle = try c.decodeIfPresent(String.self, forKey: .accountHandle)
        postTitle = try c.decodeIfPresent(String.self, forKey: .postTitle)
        postURL = try c.decodeIfPresent(String.self, forKey: .postURL)
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        url = try c.decodeIfPresent(String.self, forKey: .url)
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .pending
        reply = try c.decodeIfPresent(String.self, forKey: .reply)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        repliedAt = try c.decodeIfPresent(Date.self, forKey: .repliedAt)
        accountID = try c.decodeIfPresent(UUID.self, forKey: .accountID)
        threadURL = try c.decodeIfPresent(String.self, forKey: .threadURL)
        parentURL = try c.decodeIfPresent(String.self, forKey: .parentURL)
        platformObjectID = try c.decodeIfPresent(String.self, forKey: .platformObjectID)
        parentObjectID = try c.decodeIfPresent(String.self, forKey: .parentObjectID)
        authorHandle = try c.decodeIfPresent(String.self, forKey: .authorHandle)
        sourceLabel = try c.decodeIfPresent(String.self, forKey: .sourceLabel)
        observedAt = try c.decodeIfPresent(Date.self, forKey: .observedAt)
        evidenceKind = try c.decodeIfPresent(String.self, forKey: .evidenceKind)
        replyEvidence = try c.decodeIfPresent(InteractionEvidenceCore.ReplyEvidence.self,
                                               forKey: .replyEvidence)
    }

    /// 去重键（纯逻辑，可测）：platformObjectID 优先；其次链接；否则用
    /// 平台+帖子+作者+正文 归一化拼装（空白/标点剥掉、小写）。
    nonisolated static func dedupeKey(url: String?, platform: String, postURL: String?,
                                      author: String, text: String,
                                      platformObjectID: String? = nil,
                                      threadURL: String? = nil) -> String {
        InteractionEvidenceCore.dedupeKey(
            platformObjectID: platformObjectID, url: url, threadURL: threadURL,
            platform: platform, postURL: postURL, author: author, text: text)
    }

    var dedupeKey: String {
        Self.dedupeKey(url: url, platform: platform, postURL: postURL,
                       author: author, text: text,
                       platformObjectID: platformObjectID, threadURL: threadURL)
    }

    func contextInput(account: InteractionEvidenceCore.AccountSnapshot?) -> InteractionEvidenceCore.Input {
        InteractionEvidenceCore.Input(
            url: url, threadURL: threadURL, postURL: postURL,
            parentURL: parentURL, parentObjectID: parentObjectID,
            platformObjectID: platformObjectID, platform: platform,
            author: author, authorHandle: authorHandle, sourceLabel: sourceLabel,
            evidenceKind: InteractionEvidenceCore.parseEvidenceKind(evidenceKind),
            status: status.rawValue, account: account, expectedAccountID: accountID)
    }
}
