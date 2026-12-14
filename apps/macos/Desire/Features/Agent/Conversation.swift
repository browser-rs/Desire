import Foundation

struct Conversation: Identifiable, Codable {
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
}


/// 会话回收站保留策略（v0.9.4 件 2-1）：纯逻辑，harness 覆盖边界。
nonisolated enum ConversationTrashPolicy {
    static let retentionDays = 30
    static let retentionSeconds: TimeInterval = TimeInterval(retentionDays) * 86_400

    static func expired(deletedAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(deletedAt) >= retentionSeconds
    }
}
