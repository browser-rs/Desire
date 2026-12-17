import Foundation

/// 运营帖（自推广/运营专项）：草稿 → 发布 → 数据回收 的全生命周期记录。
/// 草稿由 Agent 起草（事实以 CHANGELOG/仓库/产品页为准），用户在对话里
/// 点头后才发布；发布后记录 URL，之后每次回访页面都往 `metricHistory`
/// 追加一条快照——增长曲线是「持续学习进化」的一手数据（复盘 → 经验）。
struct PromotionPost: Identifiable, Codable, Hashable {
    enum Status: String, Codable {
        /// 选题（选题库里待立项的主意）。
        case idea
        case draft
        case published
    }

    /// 指标来源/观测窗口（v0.9.36 P-07）。所有字段 Optional；旧记录缺键 = nil（legacy）。
    /// 手写 decodeIfPresent，旧 JSON 不因缺键解码失败。
    nonisolated struct MetricProvenance: Codable, Hashable, Sendable {
        var sourceKind: String?
        var sourceLabel: String?
        var observedAt: Date?
        var windowStart: Date?
        var windowEnd: Date?
        var note: String?

        var isEmpty: Bool {
            sourceKind == nil && sourceLabel == nil && observedAt == nil
                && windowStart == nil && windowEnd == nil && note == nil
        }

        init(sourceKind: String? = nil, sourceLabel: String? = nil,
             observedAt: Date? = nil, windowStart: Date? = nil,
             windowEnd: Date? = nil, note: String? = nil) {
            self.sourceKind = sourceKind
            self.sourceLabel = sourceLabel
            self.observedAt = observedAt
            self.windowStart = windowStart
            self.windowEnd = windowEnd
            self.note = note
        }

        private enum CodingKeys: String, CodingKey {
            case sourceKind, sourceLabel, observedAt, windowStart, windowEnd, note
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sourceKind = try c.decodeIfPresent(String.self, forKey: .sourceKind)
            sourceLabel = try c.decodeIfPresent(String.self, forKey: .sourceLabel)
            observedAt = try c.decodeIfPresent(Date.self, forKey: .observedAt)
            windowStart = try c.decodeIfPresent(Date.self, forKey: .windowStart)
            windowEnd = try c.decodeIfPresent(Date.self, forKey: .windowEnd)
            note = try c.decodeIfPresent(String.self, forKey: .note)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(sourceKind, forKey: .sourceKind)
            try c.encodeIfPresent(sourceLabel, forKey: .sourceLabel)
            try c.encodeIfPresent(observedAt, forKey: .observedAt)
            try c.encodeIfPresent(windowStart, forKey: .windowStart)
            try c.encodeIfPresent(windowEnd, forKey: .windowEnd)
            try c.encodeIfPresent(note, forKey: .note)
        }
    }

    /// 平台侧回读的互动数据（可多次更新，保存最近一次）。
    nonisolated struct Metrics: Codable, Hashable {
        var views: Int?
        var likes: Int?
        var comments: Int?
        var collectedAt: Date?
        /// v0.9.36 P-07：来源/观测窗口/观测时间；旧记录 nil。
        var provenance: MetricProvenance?

        var isEmpty: Bool { views == nil && likes == nil && comments == nil }

        init(views: Int? = nil, likes: Int? = nil, comments: Int? = nil,
             collectedAt: Date? = nil, provenance: MetricProvenance? = nil) {
            self.views = views
            self.likes = likes
            self.comments = comments
            self.collectedAt = collectedAt
            self.provenance = provenance
        }

        private enum CodingKeys: String, CodingKey {
            case views, likes, comments, collectedAt, provenance
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            views = try c.decodeIfPresent(Int.self, forKey: .views)
            likes = try c.decodeIfPresent(Int.self, forKey: .likes)
            comments = try c.decodeIfPresent(Int.self, forKey: .comments)
            collectedAt = try c.decodeIfPresent(Date.self, forKey: .collectedAt)
            provenance = try c.decodeIfPresent(MetricProvenance.self, forKey: .provenance)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(views, forKey: .views)
            try c.encodeIfPresent(likes, forKey: .likes)
            try c.encodeIfPresent(comments, forKey: .comments)
            try c.encodeIfPresent(collectedAt, forKey: .collectedAt)
            try c.encodeIfPresent(provenance, forKey: .provenance)
        }
    }

    /// 一次采集的快照（全部追加进 metricHistory，保增长可回溯）。
    nonisolated struct MetricSnapshot: Codable, Hashable {
        let at: Date
        var views: Int?
        var likes: Int?
        var comments: Int?
        /// v0.9.36 P-07：该次快照来源/观测窗口；旧记录 nil。
        var provenance: MetricProvenance?

        init(at: Date, views: Int? = nil, likes: Int? = nil, comments: Int? = nil,
             provenance: MetricProvenance? = nil) {
            self.at = at
            self.views = views
            self.likes = likes
            self.comments = comments
            self.provenance = provenance
        }

        private enum CodingKeys: String, CodingKey {
            case at, views, likes, comments, provenance
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            at = try c.decode(Date.self, forKey: .at)
            views = try c.decodeIfPresent(Int.self, forKey: .views)
            likes = try c.decodeIfPresent(Int.self, forKey: .likes)
            comments = try c.decodeIfPresent(Int.self, forKey: .comments)
            provenance = try c.decodeIfPresent(MetricProvenance.self, forKey: .provenance)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(at, forKey: .at)
            try c.encodeIfPresent(views, forKey: .views)
            try c.encodeIfPresent(likes, forKey: .likes)
            try c.encodeIfPresent(comments, forKey: .comments)
            try c.encodeIfPresent(provenance, forKey: .provenance)
        }
    }

    let id: UUID
    var goalID: UUID?
    /// 所属运营战役（v0.8.2）。Optional + 合成解码：旧帖子/旧文件不受影响。
    var campaignID: UUID?
    /// A/B 变体标记（v0.8.2）：如 "A"/"B"/"标题-疑问句"；nil = 未参与实验。
    var variantLabel: String?
    var platform: String
    var title: String
    var body: String
    var status: Status
    var url: String?
    var publishedAt: Date?
    /// 计划发布日（排期；草稿/选题可带，发布后保留作对照）。
    var plannedFor: Date?
    var metrics: Metrics?
    var metricHistory: [MetricSnapshot]
    /// v0.9.35 P-06：来源/证据引用（URL 或简短来源说明）；Optional 兼容旧数据。
    var evidenceRefs: [String]?
    let createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), goalID: UUID? = nil, campaignID: UUID? = nil,
         variantLabel: String? = nil,
         platform: String, title: String, body: String,
         status: Status = .draft, url: String? = nil, publishedAt: Date? = nil,
         plannedFor: Date? = nil, metrics: Metrics? = nil, metricHistory: [MetricSnapshot] = [],
         evidenceRefs: [String]? = nil,
         createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.goalID = goalID
        self.campaignID = campaignID
        self.variantLabel = variantLabel
        self.platform = platform
        self.title = title
        self.body = body
        self.status = status
        self.url = url
        self.publishedAt = publishedAt
        self.plannedFor = plannedFor
        self.metrics = metrics
        self.metricHistory = metricHistory
        self.evidenceRefs = evidenceRefs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// 最新指标：优先聚合字段，缺了回退到快照序列末条（旧数据/直构对象兼容）。
    nonisolated var latestMetrics: Metrics? {
        if let metrics { return metrics }
        guard let last = metricHistory.last else { return nil }
        return Metrics(views: last.views, likes: last.likes, comments: last.comments,
                       collectedAt: last.at, provenance: last.provenance)
    }

    /// 最新来源/观测窗口（聚合字段与历史快照的兼容回退；缺失 = legacy）。
    nonisolated var latestProvenance: MetricProvenance? {
        metrics?.provenance ?? metricHistory.last?.provenance
    }

    /// 首末对比的浏览增长（不足两个快照 / 任一缺值 = nil）。
    nonisolated var viewsGrowth: Int? {
        guard metricHistory.count >= 2,
              let first = metricHistory.first?.views,
              let last = metricHistory.last?.views else { return nil }
        return last - first
    }

    private enum CodingKeys: String, CodingKey {
        case id, goalID, campaignID, variantLabel, platform, title, body, status, url,
             publishedAt, plannedFor, metrics, metricHistory, evidenceRefs, createdAt, updatedAt
    }

    // 容错解码（metricHistory / campaignID / variantLabel 是后加字段——旧数据不整份失败）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        goalID = try c.decodeIfPresent(UUID.self, forKey: .goalID)
        campaignID = try c.decodeIfPresent(UUID.self, forKey: .campaignID)
        variantLabel = try c.decodeIfPresent(String.self, forKey: .variantLabel)
        platform = try c.decode(String.self, forKey: .platform)
        title = try c.decode(String.self, forKey: .title)
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .draft
        url = try c.decodeIfPresent(String.self, forKey: .url)
        publishedAt = try c.decodeIfPresent(Date.self, forKey: .publishedAt)
        plannedFor = try c.decodeIfPresent(Date.self, forKey: .plannedFor)
        metrics = try c.decodeIfPresent(Metrics.self, forKey: .metrics)
        metricHistory = try c.decodeIfPresent([MetricSnapshot].self, forKey: .metricHistory) ?? []
        evidenceRefs = try c.decodeIfPresent([String].self, forKey: .evidenceRefs)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}
