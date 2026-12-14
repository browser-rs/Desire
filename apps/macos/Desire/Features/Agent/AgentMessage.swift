import Foundation

enum AgentMessageRole: String, Codable, Sendable {
    case system, user, assistant, tool
}

/// 一笔**旁路模型调用**（标题生成/记忆整理/自评/reflect 工具）的逐笔用量。
/// 这些调用发生在回合收尾（或 reflect 工具内），token 既已并入所在助手消息的
/// 总量，这里再单独成行——因为成本路由后旁路**跑的模型可能 ≠ 主模型**，成本要
/// 按真跑的那个算，就必须知道每笔的模型。随会话落盘；旧会话没有此字段 = 旁路
/// 无法从总量里拆出，全部按主回合计（口径见 `AgentUsage.of`）。
struct AgentBypassUsage: Codable, Equatable, Sendable {
    /// "title" / "facts" / "summary" / "critique" / "reflect"
    var kind: String
    /// 实际请求所用模型（响应自报的 `model` 优先）。
    var model: String?
    var promptTokens: Int
    var completionTokens: Int
}

/// 消息引用（v0.9.22 ②-2）：引用某条消息再问。只把摘要带进请求，不复制整条消息；
/// 落盘在用户消息上，气泡显示引用块，请求副本里拼成 `<quoted>`。
nonisolated struct QuotedMessage: Codable, Equatable, Sendable {
    let messageID: UUID
    /// "user" / "assistant"（工具结果不参与引用）。
    let role: String
    let excerpt: String
    let createdAt: Date

    static let maxExcerpt = 500

    init(messageID: UUID, role: String, excerpt: String, createdAt: Date = Date()) {
        self.messageID = messageID
        self.role = role
        self.excerpt = String(excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(Self.maxExcerpt))
        self.createdAt = createdAt
    }

    /// 请求里给模型看的原文块（XML 转义；截断已在上限内）。
    var promptBlock: String {
        let escaped = excerpt
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        return "<quoted role=\"\(role)\">\(escaped)</quoted>"
    }
}

/// 一版回答（v0.9.23 ②-1）：同一轮用户消息的多候选。只存文本/推理/模型/用量，
/// 工具轨迹仍只保留选中版（多候选不复制工具调用）。
nonisolated struct AnswerVariant: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var content: String
    var model: String?
    var createdAt: Date
    var reasoning: String?
    var promptTokens: Int?
    var completionTokens: Int?

    init(id: UUID = UUID(), content: String, model: String? = nil,
         createdAt: Date = Date(), reasoning: String? = nil,
         promptTokens: Int? = nil, completionTokens: Int? = nil) {
        self.id = id
        self.content = content
        self.model = model
        self.createdAt = createdAt
        self.reasoning = reasoning
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
    }
}

nonisolated enum AnswerVariantCore {
    /// 每轮最多保留的候选数（含当前版）。
    static let maxVariants = 4

    /// 追加一版：同内容去重；超过上限丢最旧。
    static func appended(_ variants: [AnswerVariant], _ variant: AnswerVariant) -> [AnswerVariant] {
        var next = variants.filter { $0.content != variant.content }
        next.append(variant)
        if next.count > maxVariants {
            next.removeFirst(next.count - maxVariants)
        }
        return next
    }

    /// 当前正文对应的候选下标（没有 = nil，当前版还没被捕获）。
    static func index(ofContent content: String, in variants: [AnswerVariant]) -> Int? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return variants.firstIndex { $0.content.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }
    }

    /// 界面用的完整列表：存储的候选 +（当前版未被捕获时）一个合成项。
    static func displayList(_ variants: [AnswerVariant], content: String) -> [AnswerVariant] {
        guard index(ofContent: content, in: variants) == nil,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return variants
        }
        return variants + [AnswerVariant(content: content)]
    }
}

nonisolated struct AgentMessage: Identifiable, Codable, Sendable {
    let id: UUID
    let role: AgentMessageRole
    var content: String?
    var toolCalls: [AgentToolCall]?
    var toolCallId: String?
    var toolName: String?
    /// 这条用户消息引用的原消息（v0.9.22 ②-2）；旧消息缺键 = nil。
    var quoted: QuotedMessage? = nil
    /// 推理模型的思考过程（DeepSeek/Qwen 的 `reasoning_content`、部分网关的
    /// `reasoning`/`thinking`）。面板里折叠展示，不进正文，也不回传给模型。
    var reasoning: String?
    /// 回合收尾时模型对自己的**自评**（可选）：只挂在有工具动作的回合上，面板里折叠展示。
    var critique: String?
    /// 这条回答是否在自评后自动修订过（v0.8.80 批 3；有客观失败证据才发生一次）。
    var wasRevised: Bool?
    /// 修订前的原文（v0.8.81 批 3）：只随会话保存，绝不回传模型；用于 diff 与撤销。
    var originalAnswer: String?
    /// 工具执行的墙钟耗时（毫秒）。轨迹里唯一**无法从消息派生**的一项，所以记在工具消息上、
    /// 随会话落盘——这样历史回合导出的轨迹也带耗时。
    var toolDurationMs: Double?
    /// 这次模型调用的 token 用量（服务端在最后一个 chunk 上报；不是所有服务都给）。
    /// 同样记在消息上、随会话落盘——成本要从**历史**会话里算出来，而它派不出来。
    var promptTokens: Int?
    var completionTokens: Int?
    /// 这次调用里**命中提示词缓存**的输入 token 数（v0.8.80；服务端上报才有）。
    var cachedPromptTokens: Int?
    /// 本请求 system 稳定段的前缀哈希 + 变化来源（v0.8.81 批 3）。随会话落盘：
    /// 轨迹/统计页能回答"缓存为什么没命中"，而不是只看命中率。
    var promptPrefixHash: String?
    var promptPrefixChanged: String?
    /// 稳定段各层的哈希（不含 environment/page_context），用于下次请求定位变化来源。
    var promptSectionHashes: [String: String]?
    /// **性能真值**（v0.8.74 批 3）：本次调用的首 token 延迟与总时长（毫秒）。
    /// 派生不出来就落盘的老规矩——轨迹/统计页按模型看"网关快不快"。
    var modelTTFTMs: Double?
    var modelLatencyMs: Double?
    /// 这次回答实际用的模型 id（优先取响应里的 `model`，服务端没给才用请求时所选）。
    /// 成本按它查单价——会话中途换模型、routing 挑模型的场景因此也算得对。
    var model: String?
    /// 成本感知路由的审计字段（v0.7.26）：本回合是否被路由到廉价档案、原因、
    /// 以及"廉价失败→主模型兜底"。nil = 走主模型（绝大多数回合）。
    var routeReason: String?
    /// 用户对该条回答的评价："up" / "down"（可选）。这是**最便宜也最真实的回答质量标签**，
    /// 随会话文件落盘，将来用来攒评估集。
    var feedback: String?
    /// 回合收尾的**机械核验**结论（可选，0 次模型调用）：只讲客观事实，例如"本轮所有工具
    /// 调用都失败却给出了结论"。面板里以橙色折叠块提示用户——不阻塞、不重试。
    var verificationNote: String?
    /// User-attached images as JPEG data URIs (vision models only; stripped
    /// before persistence so conversation files stay small). Optional, so
    /// conversations saved before this field existed still decode.
    var imageDataURIs: [String]?
    /// 文件附件（v0.9.19 ②-1）：抽取出的文本有界随会话落盘；请求时才拼进
    /// 对应用户消息（见 assembleRequestMessages）。
    var attachments: [AttachmentCore.Attachment]?
    /// 本回合收尾旁路调用（标题/记忆整理/自评）的逐笔用量；token 已并入上面的
    /// prompt/completion 总量，这里只为"按笔拆模型、分主旁路"保留明细。
    var bypassUsage: [AgentBypassUsage]?
    /// 内容来源（v0.9.7 件 ③-1）：`untrustedPage` = 工具结果是页面/站点内容；
    /// nil = 普通/可信。旧会话缺键安全。
    var provenance: String?
    let createdAt: Date

    init(role: AgentMessageRole, content: String? = nil, toolCalls: [AgentToolCall]? = nil, toolCallId: String? = nil, toolName: String? = nil, images: [String]? = nil, reasoning: String? = nil, critique: String? = nil, verificationNote: String? = nil, feedback: String? = nil, toolDurationMs: Double? = nil, promptTokens: Int? = nil, completionTokens: Int? = nil, model: String? = nil) {
        self.id = UUID()
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolCallId = toolCallId
        self.toolName = toolName
        self.imageDataURIs = images
        self.reasoning = reasoning
        self.critique = critique
        self.verificationNote = verificationNote
        self.feedback = feedback
        self.toolDurationMs = toolDurationMs
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.cachedPromptTokens = nil
        self.model = model
        self.createdAt = Date()
    }
}
