import Combine
import Foundation

/// 运营工作台（自推广 + 自媒体/电商专项）：目标、帖子、账号、经验四类数据
/// 的单一真相。Agent 工具（promotion* / promotionAccount* / promotionLesson）、
/// 斜杠 /promote、桥 /promotion/*、Agent 窗口「运营」页全部读写这一份；
/// 持久化走 DiskStore（四个键，量小，单文件数组）。
///
/// 持续学习进化的数据链：帖子/账号的 `metricHistory` 快照积累趋势 →
/// Agent 复盘把结论写成 `lessons`（PromotionLesson）→ promotionBrief 把
/// 经验注入下次起草 → 更好的动作产生新数据。
@MainActor
final class PromotionStore: ObservableObject {
    static let shared = PromotionStore()

    @Published private(set) var goals: [PromotionGoal] = []
    @Published private(set) var posts: [PromotionPost] = []
    @Published private(set) var accounts: [PromotionAccount] = []
    @Published private(set) var lessons: [PromotionLesson] = []
    @Published private(set) var interactions: [PromotionInteraction] = []
    /// 运营战役（v0.8.2）：目标与帖子之间的 campaign 层。
    @Published private(set) var campaigns: [PromotionCampaign] = []
    /// 提及雷达来源（v0.8.2）。
    @Published private(set) var mentionSources: [MentionSource] = []
    /// 增长实验（v0.8.3）：假设/变体/计划样本/决策。
    @Published private(set) var experiments: [PromotionExperiment] = []
    /// 竞品/市场监测来源（v0.8.3）。
    @Published private(set) var competitorSources: [PromotionCompetitorSource] = []
    /// 竞品变化历史（v0.9.37 P-08）：本地文件，不进 promotion 同步。
    @Published private(set) var competitorHistory: [UUID: [CompetitorHistoryCore.ChangeRecord]] = [:]
    @Published private(set) var competitorHistoryWarning: String?
    /// 同步 tombstone：实体 UUID → 删除时刻（v0.9.0 同步域）。
    /// v0.8.95 件 1：落盘（`promotion.deletions`）并在加载时按统一口径裁剪。
    @Published private(set) var pendingDeletions: [String: Date] = [:]

    private static let goalsKey = "promotion.goals"
    private static let postsKey = "promotion.posts"
    private static let accountsKey = "promotion.accounts"
    private static let lessonsKey = "promotion.lessons"
    private static let interactionsKey = "promotion.interactions"
    private static let campaignsKey = "promotion.campaigns"
    private static let mentionSourcesKey = "promotion.mentionSources"
    private static let experimentsKey = "promotion.experiments"
    private static let competitorSourcesKey = "promotion.competitorSources"
    private static let deletionsKey = "promotion.deletions"

    private init() {
        goals = DiskStore.load([PromotionGoal].self, key: Self.goalsKey) ?? []
        posts = DiskStore.load([PromotionPost].self, key: Self.postsKey) ?? []
        accounts = DiskStore.load([PromotionAccount].self, key: Self.accountsKey) ?? []
        lessons = DiskStore.load([PromotionLesson].self, key: Self.lessonsKey) ?? []
        interactions = DiskStore.load([PromotionInteraction].self, key: Self.interactionsKey) ?? []
        campaigns = DiskStore.load([PromotionCampaign].self, key: Self.campaignsKey) ?? []
        mentionSources = DiskStore.load([MentionSource].self, key: Self.mentionSourcesKey) ?? []
        experiments = DiskStore.load([PromotionExperiment].self, key: Self.experimentsKey) ?? []
        competitorSources = DiskStore.load([PromotionCompetitorSource].self,
                                           key: Self.competitorSourcesKey) ?? []
        let history = CompetitorHistoryStorage.load()
        competitorHistory = history.entries
        competitorHistoryWarning = history.warning
        var seeded = false
        for source in competitorSources where competitorHistory[source.id] == nil {
            let migrated = CompetitorHistoryCore.migrated(from: source)
            if !migrated.isEmpty {
                competitorHistory[source.id] = migrated
                seeded = true
            }
        }
        if seeded { _ = CompetitorHistoryStorage.save(competitorHistory) }
        let tombstones = DiskStore.load([String: Date].self, key: Self.deletionsKey) ?? [:]
        pendingDeletions = SyncRetention.prune(tombstones, domain: SyncDomain.promotion.rawValue).kept
    }

    /// 证据引用清洗：trim、去空、截断（最多 12 条，每条 500 字）。
    nonisolated static func cleanEvidenceRefs(_ refs: [String]) -> [String]? {
        let cleaned = refs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.prefix(12)
            .map { String($0.prefix(500)) }
        return cleaned.isEmpty ? nil : Array(cleaned)
    }

    nonisolated func cleanEvidenceRefs(_ refs: [String]) -> [String]? {
        Self.cleanEvidenceRefs(refs)
    }

    // MARK: - 目标

    @discardableResult
    func addGoal(title: String, objective: String = "", domain: OperationDomain = .promotion,
                 platforms: [String] = [], targetPosts: Int? = nil,
                 dueDate: Date? = nil) -> PromotionGoal? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let goal = PromotionGoal(
            title: trimmed,
            objective: objective.trimmingCharacters(in: .whitespacesAndNewlines),
            domain: domain,
            platforms: platforms.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            targetPosts: targetPosts.flatMap { $0 > 0 ? $0 : nil },
            dueDate: dueDate)
        goals.append(goal)
        persistGoals()
        return goal
    }

    func setGoalActive(_ id: UUID, active: Bool) {
        guard let idx = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[idx].isActive = active
        goals[idx].updatedAt = Date()
        persistGoals()
    }

    /// 删目标不删帖子：历史数据保留，只解除关联。
    /// `recordTombstone`：同步 apply 的远端删除要传 false（否则会把别人的删除再推回去）。
    func removeGoal(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        goals.removeAll { $0.id == id }
        var touched = false
        for i in posts.indices where posts[i].goalID == id {
            posts[i].goalID = nil
            touched = true
        }
        persistGoals()
        if touched { persistPosts() }
    }

    /// 自由文本匹配进行中的目标（标题双向包含，大小写不敏感）。
    func matchGoal(_ text: String) -> PromotionGoal? {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return nil }
        return goals.first { $0.isActive &&
            ($0.title.lowercased().contains(q) || q.contains($0.title.lowercased())) }
    }

    // MARK: - 帖子

    struct SaveOutcome {
        let post: PromotionPost
        /// 传了 goal 文本并匹配到目标时的目标标题（工具回执/调用方提示用）。
        let matchedGoalTitle: String?
        /// 传了 goal 文本但没匹配上（调用方应提醒可用目标清单）。
        var goalMissed: Bool {
            post.goalID == nil && missedGoalText != nil
        }
        fileprivate let missedGoalText: String?
    }

    @discardableResult
    func savePost(goalText: String?, platform: String, title: String, body: String,
                  status: PromotionPost.Status, url: String?, plannedFor: Date? = nil,
                  campaignID: UUID? = nil,
                  variantLabel: String? = nil,
                  evidenceRefs: [String]? = nil) -> SaveOutcome {
        var matched: PromotionGoal?
        let trimmedGoal = goalText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedGoal.isEmpty { matched = matchGoal(trimmedGoal) }
        let now = Date()
        let cleanURL = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanVariant = variantLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let post = PromotionPost(
            goalID: matched?.id,
            campaignID: campaignID,
            variantLabel: (cleanVariant?.isEmpty ?? true) ? nil : cleanVariant,
            platform: platform.trimmingCharacters(in: .whitespacesAndNewlines),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: body,
            status: status,
            url: (cleanURL?.isEmpty ?? true) ? nil : cleanURL,
            publishedAt: status == .published ? now : nil,
            plannedFor: plannedFor,
            evidenceRefs: evidenceRefs.flatMap { cleanEvidenceRefs($0) },
            createdAt: now, updatedAt: now)
        posts.insert(post, at: 0)
        persistPosts()
        _ = PromotionPostRevisionStore.shared.capture(post, reason: .create, now: now)
        return SaveOutcome(post: post, matchedGoalTitle: matched?.title,
                           missedGoalText: matched == nil && !trimmedGoal.isEmpty ? trimmedGoal : nil)
    }

    /// 更新既有帖子（选题→草稿、改排期、补正文/URL）——nil = 保持原值；
    /// `clearPlannedFor` 显式清排期（工具里用空字符串表达）。
    @discardableResult
    func updatePost(id: UUID, goalText: String?? = nil, platform: String? = nil,
                    title: String? = nil, body: String? = nil,
                    status: PromotionPost.Status? = nil, url: String? = nil,
                    plannedFor: Date?? = nil,
                    campaignID: UUID?? = nil,
                    variantLabel: String?? = nil,
                    evidenceRefs: [String]?? = nil) -> PromotionPost? {
        guard let idx = posts.firstIndex(where: { $0.id == id }) else { return nil }
        let previous = posts[idx]
        let now = Date()
        if let platform, !platform.isEmpty { posts[idx].platform = platform }
        if let title, !title.isEmpty { posts[idx].title = title }
        if let body { posts[idx].body = body }
        if let status {
            posts[idx].status = status
            if status == .published, posts[idx].publishedAt == nil {
                posts[idx].publishedAt = now
            }
        }
        if let url {
            let clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
            posts[idx].url = clean.isEmpty ? nil : clean
        }
        if let plannedFor {
            posts[idx].plannedFor = plannedFor
        }
        if let campaignID {
            posts[idx].campaignID = campaignID
        }
        if let variantLabel {
            let clean = variantLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            posts[idx].variantLabel = (clean?.isEmpty ?? true) ? nil : clean
        }
        if let evidenceRefs {
            posts[idx].evidenceRefs = evidenceRefs.flatMap { cleanEvidenceRefs($0) }
        }
        if let goalText {
            let trimmed = goalText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            posts[idx].goalID = trimmed.isEmpty ? nil : matchGoal(trimmed)?.id
        }
        posts[idx].updatedAt = now
        let updated = posts[idx]
        let previousHash = PromotionPostRevisionCore.contentHash(
            title: previous.title, body: previous.body, plannedFor: previous.plannedFor,
            variantLabel: previous.variantLabel, evidenceRefs: previous.evidenceRefs)
        let updatedHash = PromotionPostRevisionCore.contentHash(
            title: updated.title, body: updated.body, plannedFor: updated.plannedFor,
            variantLabel: updated.variantLabel, evidenceRefs: updated.evidenceRefs)
        if previousHash != updatedHash {
            let revisions = PromotionPostRevisionStore.shared
            _ = revisions.capture(previous, reason: .edit, now: now)
            _ = revisions.capture(updated, reason: .edit, now: now)
        }
        persistPosts()
        if posts[idx].status == .published {
            JobStore.shared.completePublishJob(for: id, url: posts[idx].url)
        }
        return posts[idx]
    }

    /// 草稿 → 已发布（用户批准、内容上线后调用）。返回是否找到该帖。
    @discardableResult
    func markPublished(_ id: UUID, url: String?) -> Bool {
        guard let idx = posts.firstIndex(where: { $0.id == id }) else { return false }
        let now = Date()
        posts[idx].status = .published
        posts[idx].publishedAt = now
        let cleanURL = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleanURL, !cleanURL.isEmpty { posts[idx].url = cleanURL }
        posts[idx].updatedAt = now
        persistPosts()
        _ = PromotionPostRevisionStore.shared.capture(posts[idx], reason: .publish, now: now)
        JobStore.shared.completePublishJob(for: id, url: posts[idx].url)
        return true
    }

    /// v0.9.43 P-15：只恢复 5 个编辑字段并写 `updatedAt`；不触碰状态/URL/
    /// 发布时间/指标/目标/战役，也不调用 JobStore 或发布尝试。
    @discardableResult
    func restoreEditorialFields(id: UUID, snapshot: PromotionPostRevisionCore.Snapshot,
                                now: Date = Date()) -> Bool {
        guard let idx = posts.firstIndex(where: { $0.id == id }) else { return false }
        switch PromotionPostRevisionCore.apply(snapshot, to: posts[idx], now: now) {
        case .failure:
            return false
        case .success(let restored):
            posts[idx] = restored
            persistPosts()
            return true
        }
    }

    /// 数据回收：按 id 或 URL 定位帖子，写入互动数据并**追加一条快照**
    /// （nil = 该平台没有这项；快照全部保留，增长可比）。
    @discardableResult
    func recordMetrics(idOrURL: String, views: Int?, likes: Int?, comments: Int?,
                       provenance: PromotionPost.MetricProvenance? = nil) -> PromotionPost? {
        let trimmed = idOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let idx: Int?
        if let uuid = UUID(uuidString: trimmed) {
            idx = posts.firstIndex { $0.id == uuid }
        } else {
            idx = posts.firstIndex { $0.url == trimmed }
        }
        guard let idx else { return nil }
        let now = Date()
        var prov = provenance ?? PromotionPost.MetricProvenance(sourceKind: "manual")
        if prov.observedAt == nil { prov.observedAt = now }
        if let start = prov.windowStart, let end = prov.windowEnd, start > end { return nil }
        var metrics = posts[idx].metrics ?? PromotionPost.Metrics()
        if let views { metrics.views = views }
        if let likes { metrics.likes = likes }
        if let comments { metrics.comments = comments }
        metrics.collectedAt = now
        metrics.provenance = prov
        posts[idx].metrics = metrics
        posts[idx].metricHistory.append(PromotionPost.MetricSnapshot(
            at: now, views: metrics.views, likes: metrics.likes, comments: metrics.comments,
            provenance: prov))
        posts[idx].updatedAt = now
        persistPosts()
        return posts[idx]
    }

    func removePost(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        posts.removeAll { $0.id == id }
        persistPosts()
        PromotionPostRevisionStore.shared.removeAll(for: id)
    }

    func post(id: UUID) -> PromotionPost? { posts.first { $0.id == id } }

    // MARK: - 账号（自媒体/电商专项）

    /// 建档（同 domain+platform+handle 大小写不敏感 upsert，返回账号）。
    @discardableResult
    func saveAccount(domain: OperationDomain, platform: String, handle: String,
                     url: String? = nil, note: String = "") -> PromotionAccount? {
        let p = platform.trimmingCharacters(in: .whitespacesAndNewlines)
        let h = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, !h.isEmpty else { return nil }
        let cleanURL = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = accounts.firstIndex(where: {
            $0.domain == domain && $0.platform.lowercased() == p.lowercased()
                && $0.handle.lowercased() == h.lowercased()
        }) {
            accounts[idx].url = (cleanURL?.isEmpty ?? true) ? accounts[idx].url : cleanURL
            if !note.isEmpty { accounts[idx].note = note }
            accounts[idx].updatedAt = Date()
            persistAccounts()
            return accounts[idx]
        }
        let account = PromotionAccount(domain: domain, platform: p, handle: h,
                                       url: (cleanURL?.isEmpty ?? true) ? nil : cleanURL,
                                       note: note)
        accounts.append(account)
        persistAccounts()
        return account
    }

    /// 账号数据回收：id / handle / url 定位，追加一条快照。
    @discardableResult
    func recordAccountMetrics(idOrHandle: String, followers: Int?, views: Int?,
                              likes: Int?) -> PromotionAccount? {
        let trimmed = idOrHandle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let idx: Int?
        if let uuid = UUID(uuidString: trimmed) {
            idx = accounts.firstIndex { $0.id == uuid }
        } else {
            let q = trimmed.lowercased()
            idx = accounts.firstIndex { $0.handle.lowercased() == q || $0.url == trimmed }
        }
        guard let idx else { return nil }
        accounts[idx].snapshots.append(PromotionAccount.Snapshot(
            at: Date(), followers: followers, views: views, likes: likes))
        accounts[idx].updatedAt = Date()
        persistAccounts()
        return accounts[idx]
    }

    func removeAccount(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        PromotionAccountSessionStore.shared.unbind(id)
        PromotionCadenceStore.shared.removeAccount(id)
        PromotionAccountHealthStore.shared.removeAccount(id)
        accounts.removeAll { $0.id == id }
        persistAccounts()
    }

    /// 渠道 composer host（v0.9.52 P-24：健康检查记录键用；从 composerURL 提取）。
    nonisolated static func canonicalHost(of channel: PromotionChannel) -> String {
        if let raw = channel.composerURL, let host = URL(string: raw)?.host, !host.isEmpty {
            return host.lowercased()
        }
        return channel.platform.lowercased().replacingOccurrences(of: " ", with: "")
    }

    // MARK: - 提及雷达来源（v0.8.2）

    private static let lastMentionScanKey = "promotion.mention.lastScan"
    private static let mentionQueryKey = "promotion.mention.query"

    /// 默认监控关键词（分享/提及雷达共用；可改后持久化）。
    var mentionQuery: String {
        let raw = AppPrefs.defaults.string(forKey: Self.mentionQueryKey) ?? ""
        return raw.isEmpty ? "Desire" : raw
    }

    func setMentionQuery(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        AppPrefs.defaults.set(trimmed, forKey: Self.mentionQueryKey)
    }

    var lastMentionScanAt: Date? {
        let raw = AppPrefs.defaults.double(forKey: Self.lastMentionScanKey)
        return raw > 0 ? Date(timeIntervalSince1970: raw) : nil
    }

    var enabledMentionSources: [MentionSource] {
        mentionSources.filter(\.isEnabled)
    }

    @discardableResult
    func addMentionSource(name: String, platform: String,
                          searchURL: String, query: String? = nil,
                          accountID: UUID? = nil) -> MentionSource? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = platform.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = searchURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !u.isEmpty, URL(string: u) != nil else { return nil }
        let q = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = mentionSources.first(where: { $0.searchURL == u }) {
            return existing
        }
        let source = MentionSource(name: n, platform: p.isEmpty ? "Web" : p,
                                   searchURL: u, query: (q?.isEmpty ?? true) ? nil : q,
                                   accountID: accountID)
        mentionSources.append(source)
        persistMentionSources()
        return source
    }

    @discardableResult
    func setMentionSourceQuery(_ id: UUID, query: String?) -> Bool {
        guard let idx = mentionSources.firstIndex(where: { $0.id == id }) else { return false }
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        mentionSources[idx].query = trimmed.isEmpty ? nil : trimmed
        persistMentionSources()
        return true
    }

    @discardableResult
    func setMentionSourceAccount(_ id: UUID, accountID: UUID?) -> Bool {
        guard let idx = mentionSources.firstIndex(where: { $0.id == id }) else { return false }
        mentionSources[idx].accountID = accountID
        persistMentionSources()
        return true
    }

    func setMentionSourceEnabled(_ id: UUID, enabled: Bool) {
        guard let idx = mentionSources.firstIndex(where: { $0.id == id }) else { return }
        mentionSources[idx].isEnabled = enabled
        persistMentionSources()
    }

    func removeMentionSource(_ id: UUID) {
        mentionSources.removeAll { $0.id == id }
        persistMentionSources()
    }

    func markMentionScan(at date: Date = Date()) {
        AppPrefs.defaults.set(date.timeIntervalSince1970,
                                  forKey: Self.lastMentionScanKey)
    }

    // MARK: - 互动台账（评论/私信/评价）

    /// 批量登记（巡检发现一条登记一条；url 或 平台+帖子+作者+正文 去重跳过）。
    /// 返回实际新增条数。
    @discardableResult
    func logInteractions(_ drafts: [PromotionInteraction]) -> Int {
        guard !drafts.isEmpty else { return 0 }
        var existing = Set(interactions.map(\.dedupeKey))
        var added = 0
        for item in drafts {
            let key = item.dedupeKey
            guard !existing.contains(key) else { continue }
            existing.insert(key)
            interactions.append(item)
            added += 1
        }
        if added > 0 { persistInteractions() }
        return added
    }

    /// 回复闭环：存拟稿 / 定状态。status=replied 记 repliedAt + 手动/Agent 标记证据
    /// （永不写入平台核验）；status=pending 可回退。v0.9.35 P-03。
    @discardableResult
    func replyInteraction(id: UUID, reply: String?, status: PromotionInteraction.Status?,
                          evidenceKind: InteractionEvidenceCore.ReplyEvidence.Kind? = nil,
                          accountID: UUID? = nil, selector: String? = nil,
                          uniqueTarget: Bool? = nil, source: String? = nil) -> PromotionInteraction? {
        guard let idx = interactions.firstIndex(where: { $0.id == id }) else { return nil }
        let now = Date()
        if let reply { interactions[idx].reply = reply }
        if let status {
            interactions[idx].status = status
            interactions[idx].repliedAt = status == .replied ? now : nil
            if status == .replied {
                let kind = evidenceKind ?? .manualMark
                interactions[idx].replyEvidence = InteractionEvidenceCore.ReplyEvidence(
                    kind: kind, at: now,
                    accountID: accountID ?? interactions[idx].accountID,
                    selector: selector, uniqueTarget: uniqueTarget,
                    source: source ?? (kind == .agentMark ? "agent" : "user"))
            } else if status == .ignored {
                interactions[idx].replyEvidence = InteractionEvidenceCore.ReplyEvidence(
                    kind: .ignored, at: now,
                    accountID: accountID ?? interactions[idx].accountID,
                    source: source ?? "user")
            }
        }
        interactions[idx].updatedAt = now
        persistInteractions()
        return interactions[idx]
    }

    /// 回复助手填充成功后的证据（不改变 pending/replied 状态，不自动回复）。
    @discardableResult
    func recordReplyEvidence(id: UUID, kind: InteractionEvidenceCore.ReplyEvidence.Kind,
                             accountID: UUID?, selector: String?, uniqueTarget: Bool,
                             source: String, at: Date = Date()) -> PromotionInteraction? {
        guard let idx = interactions.firstIndex(where: { $0.id == id }),
              interactions[idx].status == .pending else { return nil }
        interactions[idx].replyEvidence = InteractionEvidenceCore.ReplyEvidence(
            kind: kind, at: at, accountID: accountID ?? interactions[idx].accountID,
            selector: selector, uniqueTarget: uniqueTarget, source: source)
        interactions[idx].updatedAt = at
        persistInteractions()
        return interactions[idx]
    }

    /// 当前账号绑定快照（供上下文评估；不自动绑定默认账号）。
    func accountSnapshot(for accountID: UUID?) -> InteractionEvidenceCore.AccountSnapshot? {
        guard let accountID else { return nil }
        guard let account = accounts.first(where: { $0.id == accountID }) else {
            return InteractionEvidenceCore.AccountSnapshot(
                accountID: accountID, exists: false, active: false, bound: false,
                platform: nil, contextStale: false)
        }
        let session = PromotionAccountSessionStore.shared.session(for: accountID)
        let containerReady = session.flatMap {
            ContainerStore.shared.container(for: $0.containerID)
        } != nil
        return InteractionEvidenceCore.AccountSnapshot(
            accountID: accountID, exists: true, active: account.isActive,
            bound: session != nil && containerReady, platform: account.platform,
            contextStale: false)
    }

    func contextAssessment(for item: PromotionInteraction) -> InteractionEvidenceCore.ContextAssessment {
        InteractionEvidenceCore.assess(item.contextInput(account: accountSnapshot(for: item.accountID)))
    }

    func removeInteraction(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        interactions.removeAll { $0.id == id }
        persistInteractions()
    }

    var pendingInteractionCount: Int {
        interactions.filter { $0.status == .pending }.count
    }

    // MARK: - 经验（持续学习）

    /// 记一条经验。完全重复（归一化后相同）直接跳过；返回 nil 表示重复。
    @discardableResult
    func addLesson(text: String, domain: OperationDomain? = nil, platform: String? = nil,
                   source: PromotionLesson.Source = .agent) -> PromotionLesson? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = Self.normalizeLesson(trimmed)
        if lessons.contains(where: { Self.normalizeLesson($0.text) == normalized }) { return nil }
        let cleanPlatform = platform?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lesson = PromotionLesson(
            text: trimmed, domain: domain,
            platform: (cleanPlatform?.isEmpty ?? true) ? nil : cleanPlatform,
            source: source)
        lessons.append(lesson)
        persistLessons()
        return lesson
    }

    func removeLesson(_ id: UUID) {
        lessons.removeAll { $0.id == id }
        persistLessons()
    }

    /// 归一化（去空白/标点、小写）——查重口径与记忆系统同思路。
    static func normalizeLesson(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
    }

    // MARK: - 派生与摘要

    func digest() -> String {
        // 页面监视变化（v0.8.10 基础件 8）：近 24h 有变化的监视进简报——
        // 名称 + AI 分析首行（有分析才带；无分析只报变化次数）。
        let dayAgo = Date().addingTimeInterval(-86_400)
        let watchLines: [String] = PageWatchStore.shared.watches
            .filter { ($0.lastChangedAt ?? .distantPast) > dayAgo }
            .sorted { ($0.lastChangedAt ?? .distantPast) > ($1.lastChangedAt ?? .distantPast) }
            .prefix(6)
            .map { watch -> String in
                var line = "\(watch.name)（变化 \(watch.changeCount) 次）"
                if let analysis = watch.lastAnalysis?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !analysis.isEmpty {
                    line += " · " + String(analysis.prefix(120)).replacingOccurrences(of: "\n", with: " ")
                }
                return line
            }
        return PromotionSummary.digest(goals: goals, posts: posts, accounts: accounts,
                                lessons: lessons, interactions: interactions,
                                watchLines: watchLines.map { String($0) })
    }

    var outstandingDraftCount: Int {
        posts.filter { $0.status == .draft }.count
    }

    // MARK: - 战役（v0.8.2）

    struct CampaignGeneration {
        let campaign: PromotionCampaign
        let posts: [PromotionPost]
    }

    func campaign(id: UUID) -> PromotionCampaign? {
        campaigns.first { $0.id == id }
    }

    func posts(inCampaign id: UUID) -> [PromotionPost] {
        posts.filter { $0.campaignID == id }
            .sorted { ($0.plannedFor ?? $0.createdAt) < ($1.plannedFor ?? $1.createdAt) }
    }

    /// 生成战役 + 各平台草稿（确定性；草稿一律 draft，绝不自动发布）。
    /// 返回 nil = 没有可用的亮点（避免生成一份空泛的营销稿）。
    @discardableResult
    func generateCampaign(_ brief: PromotionCampaignBuilder.Brief) -> CampaignGeneration? {
        let cleanedHighlights = brief.highlights
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleanedHighlights.isEmpty else { return nil }
        var brief = brief
        brief.highlights = cleanedHighlights
        let goal = brief.goalText.flatMap { matchGoal($0) }
        let plan = PromotionCampaignBuilder.makePlan(brief, goalID: goal?.id)
        campaigns.insert(plan.campaign, at: 0)
        persistCampaigns()
        var created: [PromotionPost] = []
        for draft in plan.drafts {
            let outcome = savePost(
                goalText: goal?.title,
                platform: draft.platform,
                title: draft.title,
                body: draft.body,
                status: .draft,
                url: nil,
                plannedFor: draft.plannedFor,
                campaignID: plan.campaign.id)
            created.append(outcome.post)
        }
        return CampaignGeneration(campaign: plan.campaign, posts: created)
    }

    @discardableResult
    func updateCampaignStatus(_ id: UUID, status: PromotionCampaign.Status) -> Bool {
        guard let idx = campaigns.firstIndex(where: { $0.id == id }) else { return false }
        campaigns[idx].status = status
        campaigns[idx].updatedAt = Date()
        persistCampaigns()
        return true
    }

    /// 载体编辑（标题/目标/排期/素材）；nil = 保持原值。
    @discardableResult
    func updateCampaign(_ id: UUID, title: String? = nil, objective: String? = nil,
                        startsAt: Date?? = nil, assets: [String]? = nil) -> PromotionCampaign? {
        guard let idx = campaigns.firstIndex(where: { $0.id == id }) else { return nil }
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            campaigns[idx].title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let objective { campaigns[idx].objective = objective }
        if let startsAt { campaigns[idx].startsAt = startsAt }
        if let assets { campaigns[idx].assets = assets }
        campaigns[idx].updatedAt = Date()
        persistCampaigns()
        return campaigns[idx]
    }

    /// 删除战役不删帖子：历史内容保留，只解除关联（与删目标同口径）。
    func removeCampaign(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        campaigns.removeAll { $0.id == id }
        var touched = false
        for i in posts.indices where posts[i].campaignID == id {
            posts[i].campaignID = nil
            touched = true
        }
        persistCampaigns()
        if touched { persistPosts() }
    }

    // MARK: - Runbook / 排期（v0.8.3）

    /// 写入/替换战役的发布日 Runbook。传 nil = 清除。
    @discardableResult
    func setRunbook(_ id: UUID, steps: [PromotionRunbookStep]?) -> PromotionCampaign? {
        guard let idx = campaigns.firstIndex(where: { $0.id == id }) else { return nil }
        campaigns[idx].runbook = steps
        campaigns[idx].updatedAt = Date()
        persistCampaigns()
        return campaigns[idx]
    }

    /// 新增 Runbook 自定义步骤（v0.9.46 P-19）：校验/构造走 Core，成功一次持久化。
    @discardableResult
    func addRunbookStep(_ campaignID: UUID, title: String, offsetDays: Int = 0,
                        kind: PromotionRunbookStep.Kind = .prepare,
                        platform: String = "", capability: String? = nil,
                        note: String = "", now: Date = Date())
        -> Result<PromotionRunbookStep, PromotionRunbookEditCore.Failure> {
        guard let idx = campaigns.firstIndex(where: { $0.id == campaignID }) else {
            return .failure(.invalidInput)
        }
        let draft = PromotionRunbookEditCore.Draft(
            title: title, offsetDays: offsetDays, kind: kind,
            platform: platform, capability: capability, note: note)
        switch PromotionRunbookEditCore.addStep(
            to: campaigns[idx].runbook ?? [], draft: draft, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let updated):
            guard let step = updated.last else { return .failure(.invalidInput) }
            campaigns[idx].runbook = updated
            campaigns[idx].updatedAt = now
            persistCampaigns()
            return .success(step)
        }
    }

    @discardableResult
    func updateRunbookStep(_ campaignID: UUID, stepID: UUID,
                           patch: PromotionRunbookEditCore.Patch,
                           now: Date = Date())
        -> Result<PromotionRunbookStep, PromotionRunbookEditCore.Failure> {
        guard let idx = campaigns.firstIndex(where: { $0.id == campaignID }) else {
            return .failure(.invalidInput)
        }
        let steps = campaigns[idx].runbook ?? []
        switch PromotionRunbookEditCore.updateStep(in: steps, id: stepID, patch: patch) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let updated):
            guard let step = updated.first(where: { $0.id == stepID }) else {
                return .failure(.stepNotFound)
            }
            campaigns[idx].runbook = updated
            campaigns[idx].updatedAt = now
            persistCampaigns()
            return .success(step)
        }
    }

    @discardableResult
    func removeRunbookStep(_ campaignID: UUID, stepID: UUID,
                           now: Date = Date())
        -> Result<PromotionCampaign, PromotionRunbookEditCore.Failure> {
        guard let idx = campaigns.firstIndex(where: { $0.id == campaignID }) else {
            return .failure(.invalidInput)
        }
        let steps = campaigns[idx].runbook ?? []
        switch PromotionRunbookEditCore.removeStep(in: steps, id: stepID) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let updated):
            campaigns[idx].runbook = updated
            campaigns[idx].updatedAt = now
            persistCampaigns()
            return .success(campaigns[idx])
        }
    }

    @discardableResult
    func moveRunbookStep(_ campaignID: UUID, stepID: UUID,
                         direction: PromotionRunbookEditCore.MoveDirection,
                         now: Date = Date())
        -> Result<PromotionCampaign, PromotionRunbookEditCore.Failure> {
        guard let idx = campaigns.firstIndex(where: { $0.id == campaignID }) else {
            return .failure(.invalidInput)
        }
        let steps = campaigns[idx].runbook ?? []
        switch PromotionRunbookEditCore.moveStep(in: steps, id: stepID, direction: direction) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let updated):
            campaigns[idx].runbook = updated
            campaigns[idx].updatedAt = now
            persistCampaigns()
            return .success(campaigns[idx])
        }
    }

    @discardableResult
    func markRunbookStepChecked(_ campaignID: UUID, stepID: UUID, done: Bool,
                                now: Date = Date())
        -> Result<PromotionRunbookStep, PromotionRunbookEditCore.Failure> {
        guard let idx = campaigns.firstIndex(where: { $0.id == campaignID }) else {
            return .failure(.invalidInput)
        }
        let steps = campaigns[idx].runbook ?? []
        switch PromotionRunbookEditCore.markStep(
            in: steps, id: stepID, done: done, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let updated):
            guard let step = updated.first(where: { $0.id == stepID }) else {
                return .failure(.stepNotFound)
            }
            campaigns[idx].runbook = updated
            campaigns[idx].updatedAt = now
            persistCampaigns()
            return .success(step)
        }
    }

    /// 勾选/取消 Runbook 步骤（发布步骤的"已满足"由帖子状态派生，不写这里）。
    @discardableResult
    func markRunbookStep(_ campaignID: UUID, stepID: UUID, done: Bool) -> PromotionCampaign? {
        guard case .success = markRunbookStepChecked(campaignID, stepID: stepID, done: done)
        else { return nil }
        return campaigns.first(where: { $0.id == campaignID })
    }

    /// 改期一条草稿（日历拖拽/菜单用）。传 nil 清空排期。
    @discardableResult
    func reschedule(postID: UUID, to date: Date?) -> PromotionPost? {
        updatePost(id: postID, plannedFor: .some(date))
    }

    /// 批量应用日历改期（v0.9.40 P-12）：只改存在的草稿的 `plannedFor`/`updatedAt`，
    /// 一次持久化；不改状态、不改发布/正文/战役关联。调用方须先过 Core 全量校验。
    @discardableResult
    func applyCalendarReschedule(_ changes: [UUID: Date], now: Date = Date()) -> Int {
        guard !changes.isEmpty else { return 0 }
        var updated = posts
        var count = 0
        for i in updated.indices where updated[i].status == .draft {
            guard let date = changes[updated[i].id] else { continue }
            let day = Calendar.current.startOfDay(for: date)
            if updated[i].plannedFor != day {
                updated[i].plannedFor = day
                updated[i].updatedAt = now
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        posts = updated
        persistPosts()
        return count
    }

    // MARK: - 增长实验（v0.8.3）

    @discardableResult
    func saveExperiment(_ experiment: PromotionExperiment) -> PromotionExperiment {
        var value = experiment
        value.variants = PromotionExperiment.cleanVariants(experiment.variants)
        value.updatedAt = Date()
        if let idx = experiments.firstIndex(where: { $0.id == value.id }) {
            experiments[idx] = value
        } else {
            experiments.insert(value, at: 0)
        }
        persistExperiments()
        return value
    }

    func removeExperiment(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        experiments.removeAll { $0.id == id }
        persistExperiments()
        PromotionExperimentDecisionService.removeHistory(experimentID: id)
    }

    @discardableResult
    func setExperimentDecision(_ id: UUID,
                               decision: PromotionExperiment.Decision) -> PromotionExperiment? {
        guard let idx = experiments.firstIndex(where: { $0.id == id }) else { return nil }
        experiments[idx].decision = decision
        experiments[idx].endedAt = decision.isOpen ? nil : Date()
        experiments[idx].updatedAt = Date()
        persistExperiments()
        return experiments[idx]
    }

    func experiment(id: UUID) -> PromotionExperiment? {
        experiments.first { $0.id == id }
    }

    // MARK: - 竞品/市场监测（v0.8.3）

    @discardableResult
    func addCompetitorSource(name: String, url: String, note: String = "") -> PromotionCompetitorSource? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let parsed = URL(string: cleanURL),
              parsed.scheme == "http" || parsed.scheme == "https" else { return nil }
        let source = PromotionCompetitorSource(name: cleanName, url: cleanURL, note: note)
        competitorSources.insert(source, at: 0)
        persistCompetitorSources()
        return source
    }

    @discardableResult
    func updateCompetitorSource(_ id: UUID, name: String? = nil, url: String? = nil,
                                note: String? = nil, enabled: Bool? = nil) -> PromotionCompetitorSource? {
        guard let idx = competitorSources.firstIndex(where: { $0.id == id }) else { return nil }
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            competitorSources[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let url {
            let clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = URL(string: clean), parsed.scheme == "http" || parsed.scheme == "https",
               parsed.absoluteString != competitorSources[idx].url {
                competitorSources[idx].url = clean
                // URL 变了以后不能拿旧站点的快照做 diff：清 last 快照，下次检查记新 baseline。
                competitorSources[idx].lastSnapshot = nil
                competitorSources[idx].lastChangeSummary = nil
                competitorSources[idx].lastChangeAt = nil
            }
        }
        if let note { competitorSources[idx].note = note }
        if let enabled { competitorSources[idx].isEnabled = enabled }
        competitorSources[idx].updatedAt = Date()
        persistCompetitorSources()
        return competitorSources[idx]
    }

    func removeCompetitorSource(_ id: UUID, recordTombstone: Bool = true) {
        if recordTombstone { trackDeletion(id) }
        competitorSources.removeAll { $0.id == id }
        if competitorHistory.removeValue(forKey: id) != nil {
            persistCompetitorHistory()
        }
        persistCompetitorSources()
    }

    func competitorSource(id: UUID) -> PromotionCompetitorSource? {
        competitorSources.first { $0.id == id }
    }

    func history(for sourceID: UUID) -> [CompetitorHistoryCore.ChangeRecord] {
        competitorHistory[sourceID] ?? []
    }

    func recordCompetitorCheck(_ id: UUID, snapshot: String, changed: Bool,
                               summary: String, added: [String] = [],
                               removed: [String] = [], usedView: Bool = false,
                               at date: Date = Date()) {
        guard let idx = competitorSources.firstIndex(where: { $0.id == id }) else { return }
        let sourceURL = competitorSources[idx].url
        let previous = competitorSources[idx].lastSnapshot
        let normalized = PromotionCompetitorDiff.normalize(snapshot)
        let kind: CompetitorHistoryCore.Kind
        if previous == nil || (previous ?? "").isEmpty {
            kind = .baseline
        } else if changed {
            kind = .changed
        } else {
            kind = .unchanged
        }
        let lines = normalized.split(separator: "\n").count
        let record = CompetitorHistoryCore.record(
            kind: kind, url: sourceURL,
            contentHash: CompetitorHistoryCore.sha256Hex(normalized),
            totalLines: lines, summary: kind == .unchanged ? "" : summary,
            added: kind == .changed ? added : [],
            removed: kind == .changed ? removed : [],
            usedView: usedView, checkedAt: date)
        competitorHistory[id] = CompetitorHistoryCore.append(
            record, to: competitorHistory[id] ?? [])
        persistCompetitorHistory()

        competitorSources[idx].lastCheckedAt = date
        competitorSources[idx].lastSnapshot = normalized
        if changed {
            competitorSources[idx].lastChangeAt = date
            competitorSources[idx].lastChangeSummary = summary
        }
        competitorSources[idx].updatedAt = date
        persistCompetitorSources()
    }

    // MARK: - 指标导入（v0.8.3）

    /// 导入一条指标；同一天且同来源+同窗口已有快照就覆盖该天数值，
    /// 不同来源/窗口追加新快照（不静默合并不同口径）。
    @discardableResult
    func recordImportedMetrics(postID: UUID, views: Int?, likes: Int?,
                               comments: Int?, at date: Date = Date(),
                               provenance: PromotionPost.MetricProvenance? = nil) -> PromotionPost? {
        guard let idx = posts.firstIndex(where: { $0.id == postID }) else { return nil }
        var prov = provenance ?? PromotionPost.MetricProvenance(sourceKind: "csv")
        if prov.observedAt == nil { prov.observedAt = date }
        if let start = prov.windowStart, let end = prov.windowEnd, start > end { return nil }
        let calendar = Calendar.current
        if let snapIdx = posts[idx].metricHistory.firstIndex(where: {
            calendar.isDate($0.at, inSameDayAs: date)
                && MetricProvenanceCore.sameProvenance($0.provenance, prov)
        }) {
            if let views { posts[idx].metricHistory[snapIdx].views = views }
            if let likes { posts[idx].metricHistory[snapIdx].likes = likes }
            if let comments { posts[idx].metricHistory[snapIdx].comments = comments }
            posts[idx].metricHistory[snapIdx].provenance = prov
        } else {
            posts[idx].metricHistory.append(
                .init(at: date, views: views, likes: likes, comments: comments,
                      provenance: prov))
        }
        var metrics = posts[idx].metrics ?? .init()
        if let views { metrics.views = views }
        if let likes { metrics.likes = likes }
        if let comments { metrics.comments = comments }
        metrics.collectedAt = date
        metrics.provenance = prov
        posts[idx].metrics = metrics
        posts[idx].updatedAt = Date()
        persistPosts()
        return posts[idx]
    }

    /// 批量应用指标导入条目（v0.9.53 P-25）：与 `recordImportedMetrics` 同构的
    /// 分类结果一次写入所有受影响帖（单次 `persistPosts()`）。任何条目 post 不存在 → 零写。
    @discardableResult
    func applyImportedMetrics(entries: [PromotionMetricsImportPlanCore.Entry],
                              now: Date = Date()) -> Result<PromotionMetricsImportPlanCore.ApplyOutcome,
                                                              PromotionMetricsImportPlanCore.Failure> {
        let current = posts
        let outcome = PromotionMetricsImportPlanCore.apply(entries: entries, posts: current, now: now)
        // 任何 applicable 条目指向已删除帖子 → 视为 stale（调用方已校验；双保险）
        for entry in entries where entry.action.isApplicable {
            guard let postID = entry.postID else { continue }
            if !current.contains(where: { $0.id == postID }) { return .failure(.stalePlan) }
        }
        guard !outcome.affected.isEmpty else { return .success(outcome) }
        posts = outcome.posts
        persistPosts()
        return .success(outcome)
    }

    /// 撤销一次指标导入（v0.9.53 P-25）：恢复受影响帖的 metrics/metricHistory 原值。
    @discardableResult
    func undoImportedMetrics(_ record: PromotionMetricsImportPlanCore.UndoRecord,
                             now: Date = Date()) -> Result<Int, PromotionMetricsImportPlanCore.Failure> {
        switch PromotionMetricsImportPlanCore.undo(record, posts: posts, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let result):
            guard result.restored > 0 else { return .success(0) }
            posts = result.posts
            persistPosts()
            return .success(result.restored)
        }
    }

    // MARK: - Sync upserts（v0.9.0 同步域）

    /// 同步 apply 的 upsert 入口（LWW 合并由 SyncPromotion 决定）。
    @discardableResult func saveGoal(_ goal: PromotionGoal) -> PromotionGoal {
        if let idx = goals.firstIndex(where: { $0.id == goal.id }) {
            goals[idx] = goal
        } else {
            goals.append(goal)
        }
        persistGoals()
        return goal
    }

    @discardableResult func savePost(_ post: PromotionPost) -> PromotionPost {
        if let idx = posts.firstIndex(where: { $0.id == post.id }) {
            posts[idx] = post
        } else {
            posts.insert(post, at: 0)
        }
        persistPosts()
        return post
    }

    @discardableResult func saveAccount(_ account: PromotionAccount) -> PromotionAccount {
        if let idx = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[idx] = account
        } else {
            accounts.append(account)
        }
        persistAccounts()
        return account
    }

    @discardableResult func saveCompetitorSource(_ source: PromotionCompetitorSource) -> PromotionCompetitorSource {
        if let idx = competitorSources.firstIndex(where: { $0.id == source.id }) {
            competitorSources[idx] = source
        } else {
            competitorSources.insert(source, at: 0)
        }
        persistCompetitorSources()
        return source
    }

    /// 全量 upsert（同步 apply 用；不走逐字段 update 路径）。
    @discardableResult func updateCampaignFull(_ campaign: PromotionCampaign) -> PromotionCampaign {
        if let idx = campaigns.firstIndex(where: { $0.id == campaign.id }) {
            campaigns[idx] = campaign
            persistCampaigns()
            return campaign
        }
        campaigns.insert(campaign, at: 0)
        persistCampaigns()
        return campaign
    }

    /// 清 tombstone（push applied 后由 SyncStore 调）：服务端确认过的 client_id
    /// （HMAC）与本机待删 id 的 HMAC 对齐后移除。v0.8.95 件 1 修正了旧实现：
    /// 旧版把服务端 id 再套一层 HMAC、又用空密钥比对，两边永远不相等。
    func clearPendingDeletions(_ serverIDs: Set<String>, hmacOf realID: (String) -> String) {
        let removed = PromotionTombstones.clear(&pendingDeletions, serverIDs: serverIDs,
                                                hmacOf: realID)
        if removed > 0 { persistDeletions() }
    }

    /// 标记删除（同步 tombstone）。远端删除（apply）不要走这里——传
    /// `recordTombstone: false` 到对应的 remove 函数。
    func trackDeletion(_ id: UUID) {
        PromotionTombstones.record(&pendingDeletions, id: id)
        persistDeletions()
    }

    /// 远端条目比本机删除新 → 复活时清掉墓碑（LWW：改在删之后算改）。
    func forgetDeletion(_ id: UUID) {
        guard pendingDeletions.removeValue(forKey: id.uuidString) != nil else { return }
        persistDeletions()
    }

    // MARK: - 持久化

    private func persistGoals() { DiskStore.save(goals, key: Self.goalsKey) }
    private func persistPosts() { DiskStore.save(posts, key: Self.postsKey) }
    private func persistAccounts() { DiskStore.save(accounts, key: Self.accountsKey) }
    private func persistLessons() { DiskStore.save(lessons, key: Self.lessonsKey) }
    private func persistInteractions() { DiskStore.save(interactions, key: Self.interactionsKey) }
    private func persistCampaigns() { DiskStore.save(campaigns, key: Self.campaignsKey) }
    private func persistExperiments() { DiskStore.save(experiments, key: Self.experimentsKey) }
    private func persistCompetitorSources() {
        DiskStore.save(competitorSources, key: Self.competitorSourcesKey)
    }
    private func persistCompetitorHistory() {
        _ = CompetitorHistoryStorage.save(competitorHistory)
    }
    private func persistMentionSources() {
        DiskStore.save(mentionSources, key: Self.mentionSourcesKey)
    }
    private func persistDeletions() {
        DiskStore.save(pendingDeletions, key: Self.deletionsKey)
    }
}

// MARK: - 业务台账迁移包（v0.9.45 P-17）

extension PromotionStore {
    struct BusinessImportOutcome: Equatable {
        var added: [String: Int]
        var skippedExisting: [String: Int]
        var totalAdded: Int
        var totalSkipped: Int
    }

    /// 只读导出快照：九类业务台账的白名单字段镜像（编码为 JSONValue），
    /// 不包含墓碑、竞品变化历史、设备会话/身份历史/节奏/修订/模板/发布尝试。
    func businessPackSnapshot() -> PromotionBusinessPackCore.Payload {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        func records<T: Encodable>(_ values: [T]) -> [PromotionBusinessPackCore.Record] {
            guard !values.isEmpty else { return [] }
            guard let data = try? encoder.encode(values),
                  let decoded = try? JSONDecoder().decode(
                    [PromotionBusinessPackCore.Record].self, from: data) else {
                return []
            }
            return decoded
        }
        return PromotionBusinessPackCore.Payload(
            goals: records(goals), posts: records(posts), accounts: records(accounts),
            lessons: records(lessons), interactions: records(interactions),
            campaigns: records(campaigns), mentionSources: records(mentionSources),
            experiments: records(experiments), competitorSources: records(competitorSources))
    }

    /// 受控 add-only 导入：按 UUID 跳过既有记录，按包顺序追加缺失记录；一次主 actor
    /// 临界区内只写发生变化的键。既有记录/顺序、墓碑、竞品历史与设备本地 Store
    /// 全部不触碰；导入账号不创建会话绑定。持久化后回读变更键校验，失败恢复九类
    /// 数组旧值并尽力写回旧值。本地持久化口径：`DiskStore.flushSync()` 等待入队写落盘。
    func applyBusinessImport(_ payload: PromotionBusinessPackCore.Payload)
        -> Result<BusinessImportOutcome, PromotionBusinessPackCore.Failure> {
        let existingIDs: [PromotionBusinessPackCore.Collection: Set<UUID>] = [
            .goals: Set(goals.map(\.id)),
            .posts: Set(posts.map(\.id)),
            .accounts: Set(accounts.map(\.id)),
            .lessons: Set(lessons.map(\.id)),
            .interactions: Set(interactions.map(\.id)),
            .campaigns: Set(campaigns.map(\.id)),
            .mentionSources: Set(mentionSources.map(\.id)),
            .experiments: Set(experiments.map(\.id)),
            .competitorSources: Set(competitorSources.map(\.id)),
        ]
        let addedPayload: PromotionBusinessPackCore.NewRecords
        switch PromotionBusinessPackCore.newRecords(in: payload, existingIDs: existingIDs) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let records):
            addedPayload = records
        }
        guard addedPayload.totalAdded > 0 else {
            return .success(BusinessImportOutcome(
                added: addedPayload.addedCounts,
                skippedExisting: addedPayload.skippedCounts,
                totalAdded: 0, totalSkipped: addedPayload.totalSkipped))
        }

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        func decodeAdded<T: Decodable>(_ type: T.Type,
                                       _ collection: PromotionBusinessPackCore.Collection) -> [T]? {
            let records = addedPayload.payload[collection]
            guard !records.isEmpty else { return [] }
            guard let data = try? encoder.encode(records) else { return nil }
            return try? decoder.decode([T].self, from: data)
        }

        guard let newGoals = decodeAdded(PromotionGoal.self, .goals),
              let newPosts = decodeAdded(PromotionPost.self, .posts),
              let newAccounts = decodeAdded(PromotionAccount.self, .accounts),
              let newLessons = decodeAdded(PromotionLesson.self, .lessons),
              let newInteractions = decodeAdded(PromotionInteraction.self, .interactions),
              let newCampaigns = decodeAdded(PromotionCampaign.self, .campaigns),
              let newMentionSources = decodeAdded(MentionSource.self, .mentionSources),
              let newExperiments = decodeAdded(PromotionExperiment.self, .experiments),
              let newCompetitorSources = decodeAdded(
                PromotionCompetitorSource.self, .competitorSources) else {
            return .failure(.applyFailed)
        }

        // 预编码一次，避免写队列里才发现不可编码。
        guard (try? encoder.encode(newGoals)) != nil,
              (try? encoder.encode(newPosts)) != nil,
              (try? encoder.encode(newAccounts)) != nil,
              (try? encoder.encode(newLessons)) != nil,
              (try? encoder.encode(newInteractions)) != nil,
              (try? encoder.encode(newCampaigns)) != nil,
              (try? encoder.encode(newMentionSources)) != nil,
              (try? encoder.encode(newExperiments)) != nil,
              (try? encoder.encode(newCompetitorSources)) != nil else {
            return .failure(.applyFailed)
        }

        let oldGoals = goals
        let oldPosts = posts
        let oldAccounts = accounts
        let oldLessons = lessons
        let oldInteractions = interactions
        let oldCampaigns = campaigns
        let oldMentionSources = mentionSources
        let oldExperiments = experiments
        let oldCompetitorSources = competitorSources

        if !newGoals.isEmpty { goals.append(contentsOf: newGoals) }
        if !newPosts.isEmpty { posts.append(contentsOf: newPosts) }
        if !newAccounts.isEmpty { accounts.append(contentsOf: newAccounts) }
        if !newLessons.isEmpty { lessons.append(contentsOf: newLessons) }
        if !newInteractions.isEmpty { interactions.append(contentsOf: newInteractions) }
        if !newCampaigns.isEmpty { campaigns.append(contentsOf: newCampaigns) }
        if !newMentionSources.isEmpty { mentionSources.append(contentsOf: newMentionSources) }
        if !newExperiments.isEmpty { experiments.append(contentsOf: newExperiments) }
        if !newCompetitorSources.isEmpty { competitorSources.append(contentsOf: newCompetitorSources) }

        if !newGoals.isEmpty { persistGoals() }
        if !newPosts.isEmpty { persistPosts() }
        if !newAccounts.isEmpty { persistAccounts() }
        if !newLessons.isEmpty { persistLessons() }
        if !newInteractions.isEmpty { persistInteractions() }
        if !newCampaigns.isEmpty { persistCampaigns() }
        if !newMentionSources.isEmpty { persistMentionSources() }
        if !newExperiments.isEmpty { persistExperiments() }
        if !newCompetitorSources.isEmpty { persistCompetitorSources() }

        DiskStore.flushSync()

        func persisted<T: Decodable>(_ type: T.Type, key: String,
                                     expected: Int, addedIDs: Set<UUID>,
                                     id: (T) -> UUID) -> Bool {
            guard let loaded = DiskStore.load([T].self, key: key),
                  loaded.count == expected,
                  addedIDs.isSubset(of: Set(loaded.map(id))) else { return false }
            return true
        }

        // 只回读校验本次发生变化的键（未变化的空集合可能本来没有磁盘文件）。
        let verified = (newGoals.isEmpty || persisted(
                            PromotionGoal.self, key: Self.goalsKey,
                            expected: goals.count, addedIDs: Set(newGoals.map(\.id)), id: \.id))
            && (newPosts.isEmpty || persisted(
                PromotionPost.self, key: Self.postsKey,
                expected: posts.count, addedIDs: Set(newPosts.map(\.id)), id: \.id))
            && (newAccounts.isEmpty || persisted(
                PromotionAccount.self, key: Self.accountsKey,
                expected: accounts.count, addedIDs: Set(newAccounts.map(\.id)), id: \.id))
            && (newLessons.isEmpty || persisted(
                PromotionLesson.self, key: Self.lessonsKey,
                expected: lessons.count, addedIDs: Set(newLessons.map(\.id)), id: \.id))
            && (newInteractions.isEmpty || persisted(
                PromotionInteraction.self, key: Self.interactionsKey,
                expected: interactions.count,
                addedIDs: Set(newInteractions.map(\.id)), id: \.id))
            && (newCampaigns.isEmpty || persisted(
                PromotionCampaign.self, key: Self.campaignsKey,
                expected: campaigns.count, addedIDs: Set(newCampaigns.map(\.id)), id: \.id))
            && (newMentionSources.isEmpty || persisted(
                MentionSource.self, key: Self.mentionSourcesKey,
                expected: mentionSources.count,
                addedIDs: Set(newMentionSources.map(\.id)), id: \.id))
            && (newExperiments.isEmpty || persisted(
                PromotionExperiment.self, key: Self.experimentsKey,
                expected: experiments.count, addedIDs: Set(newExperiments.map(\.id)), id: \.id))
            && (newCompetitorSources.isEmpty || persisted(
                PromotionCompetitorSource.self, key: Self.competitorSourcesKey,
                expected: competitorSources.count,
                addedIDs: Set(newCompetitorSources.map(\.id)), id: \.id))
        guard verified else {
            goals = oldGoals
            posts = oldPosts
            accounts = oldAccounts
            lessons = oldLessons
            interactions = oldInteractions
            campaigns = oldCampaigns
            mentionSources = oldMentionSources
            experiments = oldExperiments
            competitorSources = oldCompetitorSources
            persistGoals()
            persistPosts()
            persistAccounts()
            persistLessons()
            persistInteractions()
            persistCampaigns()
            persistMentionSources()
            persistExperiments()
            persistCompetitorSources()
            DiskStore.flushSync()
            return .failure(.writeFailed)
        }

        return .success(BusinessImportOutcome(
            added: addedPayload.addedCounts,
            skippedExisting: addedPayload.skippedCounts,
            totalAdded: addedPayload.totalAdded,
            totalSkipped: addedPayload.totalSkipped))
    }
}
