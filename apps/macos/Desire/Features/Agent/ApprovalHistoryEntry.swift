import Foundation

/// 审批历史日志：每次工具审批决策记录一条（持久化最近 200 条）。
struct ApprovalHistoryEntry: Codable, Identifiable {
    let id: UUID
    var toolName: String
    /// 站点维度（0.8.1）：审批时的页面 host；nil = 与站点无关。
    var host: String?
    var decision: String
    var source: String // ui | bridge | policy | hook | …
    var createdAt: Date
    /// 本次真实 gate 分支的决定依据（v0.9.31 A-01）；旧记录无此键 = nil。
    var explanation: ApprovalDecisionCore.Explanation?
    /// 高风险写预览的 planHash（v0.9.50 A-21）；旧记录缺键 = nil。
    var actionPlanHash: String?

    init(id: UUID = UUID(), toolName: String, host: String? = nil,
         decision: String, source: String, createdAt: Date = Date(),
         explanation: ApprovalDecisionCore.Explanation? = nil,
         actionPlanHash: String? = nil) {
        self.id = id
        self.toolName = toolName
        self.host = host
        self.decision = decision
        self.source = source
        self.createdAt = createdAt
        self.explanation = explanation
        self.actionPlanHash = actionPlanHash
    }

    private enum CodingKeys: String, CodingKey {
        case id, toolName, host, decision, source, createdAt, explanation, actionPlanHash
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        toolName = try c.decode(String.self, forKey: .toolName)
        host = try c.decodeIfPresent(String.self, forKey: .host)
        decision = try c.decode(String.self, forKey: .decision)
        source = try c.decode(String.self, forKey: .source)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        explanation = try c.decodeIfPresent(ApprovalDecisionCore.Explanation.self,
                                            forKey: .explanation)
        actionPlanHash = try c.decodeIfPresent(String.self, forKey: .actionPlanHash)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(toolName, forKey: .toolName)
        try c.encodeIfPresent(host, forKey: .host)
        try c.encode(decision, forKey: .decision)
        try c.encode(source, forKey: .source)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(explanation, forKey: .explanation)
        try c.encodeIfPresent(actionPlanHash, forKey: .actionPlanHash)
    }
}
