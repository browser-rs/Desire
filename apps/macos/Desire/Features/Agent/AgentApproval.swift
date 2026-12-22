import Foundation

/// The user's decision on a tool approval prompt. Returned by the UI.
/// Extracted from `AgentSessionStore.swift` (one-file-one-type rule).
enum ApprovalDecision {
    case allowOnce
    case alwaysAllow
    case deny
}

/// Internal outcome the agent loop acts on. Distinct from
/// `ApprovalDecision` because whitelisted / readonly tools resolve to
/// `.allowedOnce` without ever prompting the user.
enum ApprovalOutcome {
    case allowedOnce
    case allowedAlways
    case denied
}

/// 待批审批的**可持久化快照**（v0.8.80 批 3）：continuation 活不过进程，
/// 所以跨重启保留的是"当时在等什么"——工具、参数、站点与摘要。重启后由面板
/// 重新给出允许/拒绝，再续跑被打断的回合（不静默重放副作用）。
nonisolated struct PendingApprovalSnapshot: Codable, Equatable {
    var toolName: String
    var argumentsJSON: String
    var risk: String
    var summary: String
    var siteHost: String?
    /// 购买审批的页面声明摘要（v0.9.11 ③-1）；nil = 非购买动作。
    var purchase: PurchaseCore.Intent? = nil
    var purchaseNotes: [String] = []
    /// 出站动作摘要（v0.9.12 ②/③）；nil = 非出站。
    var outbound: OutboundCore.Request? = nil
    var outboundNotes: [String] = []
    /// 破坏性动作提示（v0.9.17 ③-2）；nil/空 = 非破坏性动作。Optional = 旧快照解码安全。
    var actionNotes: [String]? = nil
    /// 真实 gate 分支的决定依据（v0.9.31 A-01）；旧快照缺键 = nil。
    var explanation: ApprovalDecisionCore.Explanation? = nil
    var createdAt: Date = Date()
    /// 高风险写操作变更预览快照（v0.9.50 A-21）；旧快照缺键 = nil。
    var actionPlan: ActionPlanPreviewCore.Snapshot? = nil

    private enum CodingKeys: String, CodingKey {
        case toolName, argumentsJSON, risk, summary, siteHost, purchase, purchaseNotes
        case outbound, outboundNotes, actionNotes, explanation, createdAt, actionPlan
    }

    init(toolName: String, argumentsJSON: String, risk: String, summary: String,
         siteHost: String?, purchase: PurchaseCore.Intent? = nil,
         purchaseNotes: [String] = [], outbound: OutboundCore.Request? = nil,
         outboundNotes: [String] = [], actionNotes: [String]? = nil,
         explanation: ApprovalDecisionCore.Explanation? = nil,
         createdAt: Date = Date(), actionPlan: ActionPlanPreviewCore.Snapshot? = nil) {
        self.toolName = toolName
        self.argumentsJSON = argumentsJSON
        self.risk = risk
        self.summary = summary
        self.siteHost = siteHost
        self.purchase = purchase
        self.purchaseNotes = purchaseNotes
        self.outbound = outbound
        self.outboundNotes = outboundNotes
        self.actionNotes = actionNotes
        self.explanation = explanation
        self.createdAt = createdAt
        self.actionPlan = actionPlan
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        toolName = (try? c.decodeIfPresent(String.self, forKey: .toolName)) ?? ""
        argumentsJSON = (try? c.decodeIfPresent(String.self, forKey: .argumentsJSON)) ?? ""
        risk = (try? c.decodeIfPresent(String.self, forKey: .risk)) ?? ""
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        siteHost = try? c.decodeIfPresent(String.self, forKey: .siteHost)
        purchase = try? c.decodeIfPresent(PurchaseCore.Intent.self, forKey: .purchase)
        purchaseNotes = (try? c.decodeIfPresent([String].self, forKey: .purchaseNotes)) ?? []
        outbound = try? c.decodeIfPresent(OutboundCore.Request.self, forKey: .outbound)
        outboundNotes = (try? c.decodeIfPresent([String].self, forKey: .outboundNotes)) ?? []
        actionNotes = try? c.decodeIfPresent([String].self, forKey: .actionNotes)
        explanation = try? c.decodeIfPresent(ApprovalDecisionCore.Explanation.self, forKey: .explanation)
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        actionPlan = try? c.decodeIfPresent(ActionPlanPreviewCore.Snapshot.self, forKey: .actionPlan)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(toolName, forKey: .toolName)
        try c.encode(argumentsJSON, forKey: .argumentsJSON)
        try c.encode(risk, forKey: .risk)
        try c.encode(summary, forKey: .summary)
        try c.encodeIfPresent(siteHost, forKey: .siteHost)
        try c.encodeIfPresent(purchase, forKey: .purchase)
        try c.encode(purchaseNotes, forKey: .purchaseNotes)
        try c.encodeIfPresent(outbound, forKey: .outbound)
        try c.encode(outboundNotes, forKey: .outboundNotes)
        try c.encodeIfPresent(actionNotes, forKey: .actionNotes)
        try c.encodeIfPresent(explanation, forKey: .explanation)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(actionPlan, forKey: .actionPlan)
    }
}
