import Foundation

/// 会话输入草稿（v0.9.48 A-19）：仅本机会话文件，不参与模型请求/导出/搜索/同步。
nonisolated struct AgentInputDraft: Codable, Equatable, Sendable {
    static let maxTextChars = 200_000
    var text: String
    var quoted: QuotedMessage?
    var images: [String]?
    var attachments: [AttachmentCore.Attachment]?
    var updatedAt: Date

    private enum CodingKeys: String, CodingKey { case text, quoted, images, attachments, updatedAt }

    init(text: String, quoted: QuotedMessage? = nil, images: [String]? = nil,
         attachments: [AttachmentCore.Attachment]? = nil, updatedAt: Date = Date()) {
        self.text = String(text.prefix(Self.maxTextChars))
        self.quoted = quoted
        self.images = images?.isEmpty == false ? images : nil
        self.attachments = attachments?.isEmpty == false ? attachments : nil
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        text = String(raw.prefix(Self.maxTextChars))
        quoted = try? c.decodeIfPresent(QuotedMessage.self, forKey: .quoted)
        images = try? c.decodeIfPresent([String].self, forKey: .images)
        attachments = try? c.decodeIfPresent([AttachmentCore.Attachment].self, forKey: .attachments)
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(quoted, forKey: .quoted)
        try c.encodeIfPresent(images, forKey: .images)
        try c.encodeIfPresent(attachments, forKey: .attachments)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

/// 排队消息完整记录（v0.9.48 A-19）：替代旧 `queuedMessages: [String]` 的只文本表达。
nonisolated struct AgentQueuedDraft: Codable, Equatable, Sendable {
    var id: UUID
    var text: String
    var images: [String]?
    var attachments: [AttachmentCore.Attachment]?
    var quote: QuotedMessage?
    /// "user" | "system"；未知值回退 user。
    var origin: String
    var createdAt: Date?

    private enum CodingKeys: String, CodingKey { case id, text, images, attachments, quote, origin, createdAt }

    init(id: UUID = UUID(), text: String, images: [String]? = nil,
         attachments: [AttachmentCore.Attachment]? = nil, quote: QuotedMessage? = nil,
         origin: String = "user", createdAt: Date? = Date()) {
        self.id = id
        self.text = text
        self.images = images?.isEmpty == false ? images : nil
        self.attachments = attachments?.isEmpty == false ? attachments : nil
        self.quote = quote
        self.origin = origin
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        images = try? c.decodeIfPresent([String].self, forKey: .images)
        attachments = try? c.decodeIfPresent([AttachmentCore.Attachment].self, forKey: .attachments)
        quote = try? c.decodeIfPresent(QuotedMessage.self, forKey: .quote)
        origin = (try? c.decodeIfPresent(String.self, forKey: .origin)) ?? "user"
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

nonisolated struct Conversation: Identifiable, Codable {
    /// fork 来源（v0.9.46 A-18）：仅新 fork 写入；旧会话/旧版 fork 缺键 nil，不推断。
    nonisolated struct ForkOrigin: Codable, Equatable, Sendable {
        var parentConversationID: UUID
        var parentMessageID: UUID?
        var forkedAt: Date
    }
    let id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    /// 置顶时间（v0.8.96 件 7）：nil = 未置顶；历史列表按它倒序排在最上面。
    /// 可选 + 合成 Codable：旧会话文件缺键解码为 nil，不丢数据。
    var pinnedAt: Date?
    /// 回收站时间（v0.9.4 件 2-1）：非 nil = 已软删除，不出现在列表/搜索；
    /// 30 天后启动时清理。旧文件缺键解码为 nil。
    var deletedAt: Date?
    var messages: [AgentMessage]
    /// 本对话的输入历史（面板输入框 ↑/↓ 翻阅）。最新在末尾，可选字段——
    /// 旧会话文件没有它也能解码。
    var inputHistory: [String]?
    /// 当前会话未发送草稿（v0.9.48 A-19，纯本地；旧文件缺键 nil）。
    var inputDraft: AgentInputDraft? = nil
    /// 排队消息完整记录（v0.9.48 A-19；旧文件缺键 nil，回退 queuedMessages）。
    var queuedDraftRecords: [AgentQueuedDraft]? = nil
    /// updatePlan 的任务清单（计划跟着会话走：切回/重启后恢复）。
    var planSteps: [AgentPlanStep]?
    /// **回合进行中检查点**：回合开始置 true 随保存落盘，回合结束（含
    /// 报错/上限/取消）清除。崩溃/强杀后该标志残留 = 回合被打断，重新
    /// 打开时面板给出"继续/放弃"（检查点恢复）。
    var turnActive: Bool?
    /// **会话级临时指令**（2026-10-02 个性化增强）："本次对话用英文"这类
    /// 覆盖——随会话文件落盘、切会话跟随，**不进长期记忆**。注入
    /// <session_directive> 层（仅本会话生效）。
    var directive: String?
    /// 会话预算档位（v0.7.18）：超当前档停机后前进到下一档，随会话落盘
    /// （切回/重启后仍按"已经付过的档"继续，而不是一重启又拦）。
    var budgetStopLevel: Int?
    /// 退出时还在等审批的操作快照（v0.8.80 批 3）：continuation 不跨进程，
    /// 重启后由面板重新给允许/拒绝，再续跑被打断的回合。
    var pendingApproval: PendingApprovalSnapshot?
    /// 回合中排队待发的消息（v0.8.80 批 6，锁屏/重启后仍在）。只存文本——
    /// 图片附件不落盘（体积与隐私）。
    var queuedMessages: [String]?
    /// 所属浏览器档案（v0.9.7 件 ②-1）：nil = Default；旧文件缺键安全。
    var profileID: UUID? = nil
    /// 本会话附着的 Context Pack（v0.9.8 件 ③-1）：旧文件缺键 = 未附着。
    var contextPackIDs: [UUID]? = nil
    /// 会话级模型钉选（v0.9.19 ②-2）：nil = 跟随全局活动档案。旧版绑定按窗口
    /// 存（`agentModelBind.<registryID>`），读到时作为本字段的兜底。
    var modelProfileID: UUID? = nil
    /// 计划模式（v0.9.20 ②-1）：true = 动手前先出计划等用户批准；nil = 旧文件（关）。
    var planMode: Bool? = nil
    /// 会话工作目录（v0.9.20 ②-2）：runCommand 的默认目录；nil = 跟随 Agent 工作区。
    var workingDirectory: String? = nil
    /// 回复多候选（v0.9.23 ②-1）：key = 该轮用户消息 id；每轮 ≤4 版。
    /// Optional——旧会话文件缺键安全。
    var answerVariants: [String: [AnswerVariant]]? = nil
    /// 最近一次持久压缩记录（v0.9.34 A-03）：只存计数/时间/来源，不存正文。
    var lastCompaction: CompactionRecord? = nil
    /// 已归档轮次的用量账本（v0.9.34 A-04）：按日+模型 token，不存 USD。
    var compactedUsage: UsageLedger? = nil
    /// fork 来源谱系（v0.9.46 A-18）：Optional；旧会话文件缺键 = nil。
    var forkOrigin: ForkOrigin? = nil
    /// 任务页归属账本（v0.9.51 F-21）：Optional；旧会话文件缺键 = nil。
    var taskPageLedger: TaskPageLedgerCore.Ledger? = nil
}

nonisolated extension Conversation {
    private enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, pinnedAt, deletedAt, messages, inputHistory
        case planSteps, turnActive, directive, budgetStopLevel, pendingApproval
        case queuedMessages, profileID, contextPackIDs, modelProfileID, planMode
        case workingDirectory, answerVariants, lastCompaction, compactedUsage
        case forkOrigin, inputDraft, queuedDraftRecords, taskPageLedger
    }

    /// 手写 Codable：新增持久字段全部 Optional + decodeIfPresent（旧会话文件
    /// 缺键安全，不靠合成 Decodable 的默认值补缺键）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        pinnedAt = try c.decodeIfPresent(Date.self, forKey: .pinnedAt)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        messages = try c.decode([AgentMessage].self, forKey: .messages)
        inputHistory = try c.decodeIfPresent([String].self, forKey: .inputHistory)
        planSteps = try c.decodeIfPresent([AgentPlanStep].self, forKey: .planSteps)
        turnActive = try c.decodeIfPresent(Bool.self, forKey: .turnActive)
        directive = try c.decodeIfPresent(String.self, forKey: .directive)
        budgetStopLevel = try c.decodeIfPresent(Int.self, forKey: .budgetStopLevel)
        pendingApproval = try c.decodeIfPresent(PendingApprovalSnapshot.self, forKey: .pendingApproval)
        queuedMessages = try c.decodeIfPresent([String].self, forKey: .queuedMessages)
        profileID = try c.decodeIfPresent(UUID.self, forKey: .profileID)
        contextPackIDs = try c.decodeIfPresent([UUID].self, forKey: .contextPackIDs)
        modelProfileID = try c.decodeIfPresent(UUID.self, forKey: .modelProfileID)
        planMode = try c.decodeIfPresent(Bool.self, forKey: .planMode)
        workingDirectory = try c.decodeIfPresent(String.self, forKey: .workingDirectory)
        answerVariants = try c.decodeIfPresent([String: [AnswerVariant]].self, forKey: .answerVariants)
        lastCompaction = try c.decodeIfPresent(CompactionRecord.self, forKey: .lastCompaction)
        compactedUsage = try c.decodeIfPresent(UsageLedger.self, forKey: .compactedUsage)
        forkOrigin = try c.decodeIfPresent(ForkOrigin.self, forKey: .forkOrigin)
        taskPageLedger = try? c.decodeIfPresent(TaskPageLedgerCore.Ledger.self, forKey: .taskPageLedger)
        inputDraft = try? c.decodeIfPresent(AgentInputDraft.self, forKey: .inputDraft)
        queuedDraftRecords = try? c.decodeIfPresent([AgentQueuedDraft].self, forKey: .queuedDraftRecords)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(pinnedAt, forKey: .pinnedAt)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try c.encode(messages, forKey: .messages)
        try c.encodeIfPresent(inputHistory, forKey: .inputHistory)
        try c.encodeIfPresent(planSteps, forKey: .planSteps)
        try c.encodeIfPresent(turnActive, forKey: .turnActive)
        try c.encodeIfPresent(directive, forKey: .directive)
        try c.encodeIfPresent(budgetStopLevel, forKey: .budgetStopLevel)
        try c.encodeIfPresent(pendingApproval, forKey: .pendingApproval)
        try c.encodeIfPresent(queuedMessages, forKey: .queuedMessages)
        try c.encodeIfPresent(profileID, forKey: .profileID)
        try c.encodeIfPresent(contextPackIDs, forKey: .contextPackIDs)
        try c.encodeIfPresent(modelProfileID, forKey: .modelProfileID)
        try c.encodeIfPresent(planMode, forKey: .planMode)
        try c.encodeIfPresent(workingDirectory, forKey: .workingDirectory)
        try c.encodeIfPresent(answerVariants, forKey: .answerVariants)
        try c.encodeIfPresent(lastCompaction, forKey: .lastCompaction)
        try c.encodeIfPresent(compactedUsage, forKey: .compactedUsage)
        try c.encodeIfPresent(forkOrigin, forKey: .forkOrigin)
        try c.encodeIfPresent(taskPageLedger, forKey: .taskPageLedger)
        try c.encodeIfPresent(inputDraft, forKey: .inputDraft)
        try c.encodeIfPresent(queuedDraftRecords, forKey: .queuedDraftRecords)
    }
}


/// 会话回收站保留策略（v0.9.4 件 2-1）：纯逻辑，harness 覆盖边界。
nonisolated enum ConversationTrashPolicy {
    static let retentionDays = 30
    static let retentionSeconds: TimeInterval = TimeInterval(retentionDays) * 86_400

    static func expired(deletedAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(deletedAt) >= retentionSeconds
    }
}
