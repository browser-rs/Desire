import Foundation

/// 与 Mac 端 RemoteControlStore 对齐的线路模型（E2E 内层协议）。

// MARK: - 二维码载荷（Mac 设置页生成）

struct PairingQRPayload: Codable {
    var v: Int
    /// 中继服务器 base（含账号体系）
    var s: String
    /// 一次性配对码
    var c: String
    /// 会话密钥（AES-256，base64）
    var k: String
    /// 目标 Mac 的设备 id
    var d: String
}

// MARK: - 快照消息（Mac 1 秒一拍、变化才发）

struct ChatMessage: Identifiable, Codable, Equatable {
    let id: String
    let role: String
    let content: String?
    let reasoning: String?
    let toolCalls: [String]?
    /// 与 toolCalls 一一对应的参数摘要（Mac 截 160 字符）
    var toolArgs: [String]? = nil
    /// 截图类工具结果：Mac 侧降采样的 JPEG 预览（data URI）+ 原始大小。
    /// content 为 nil 时这两个字段描述那张图。
    var imageKB: Int? = nil
    var imagePreview: String? = nil
}

/// 「加载更早」回包（0.6.8 长会话分页）：Mac 按手机当前最旧消息 id 往回
/// 取一帧；hasMore = 更上面还有。
struct EarlierMessagesFrame: Codable {
    var t: String
    var session: String
    var hasMore: Bool
    var messages: [ChatMessage]
}

/// Mac 快照里的白板（与面板同一块板；preview 截 200 字符，无 base64）
struct RemoteBoardBlock: Codable, Equatable {
    var type: String
    var title: String?
    var preview: String
    var contentLength: Int
    /// v0.7.23 只读内容：note 全文（截 1200）。
    var text: String?
    /// v0.7.23：table 行（≤12×8；nil = 旧 Mac 或解析不出）。
    var rows: [[String]]?
    /// v0.7.23：image 缩略 data URI（预算内才有）。
    var imageThumb: String?
}

struct RemoteBoard: Codable, Equatable {
    var title: String
    var blocks: [RemoteBoardBlock]
    /// v0.7.24：板评论（未解决在前，最多 6 条；nil = 旧 Mac 或没有评论）。
    var comments: [RemoteBoardComment]?
}

/// v0.7.24：板评论（只读——写评论在 Mac 面板）。
struct RemoteBoardComment: Codable, Equatable {
    var text: String
    var author: String
    /// 目标标签（"块 N · 标题" / "整板" / "已删除的块"）。
    var target: String
    var resolved: Bool
}

struct SnapshotFrame: Codable {
    var t: String
    var messages: [ChatMessage]
    var busy: Bool
    /// Mac 当前遥控的会话 id（新建会话后手机据此锁定选中）
    var session: String?
    /// Agent 状态行
    var model: String?
    var contextPercent: Int?
    /// 压缩预算（字符）与触发阈值%（v0.8.81 批 3）
    var contextBudget: Int?
    var contextTriggerPercent: Int?
    var queueCount: Int?
    var elapsed: Int?

    // MARK: 人工介入 / 进度（与 Mac 端 RemoteSnapshotFrame 对齐；全部可选）

    /// 待审批的工具调用（Agent 挂起等 Allow Once / Always Allow / Deny）
    var approval: RemoteApproval?
    /// Agent 的反问（askUser 挂起等回答）
    var question: RemoteQuestion?
    /// updatePlan 维护的任务清单
    var plan: [RemotePlanStep]?
    /// 子代理实时进度
    var subagents: [RemoteSubagent]?
    /// 回合进行中输入、排队待发的消息
    var queued: [RemoteQueued]?
    /// Agent 将要操作的目标页（"Title — host"）
    var context: String?
    /// FULL ACCESS：所有工具免审批
    var fullAccess: Bool?
    /// 三档访问等级（0 确认 / 1 自动编辑 / 2 完全访问；v0.8.80 批 4）
    var accessLevel: Int?
    /// 上一轮已结束且末条是 assistant → 可重新生成
    var canRegenerate: Bool?
    /// 快捷动作（Mac 为唯一文案来源）
    var quickActions: [RemoteQuickAction]?

    // MARK: 会话状态补充

    /// 回合被暂停（pause 后、resume 前）
    var paused: Bool?
    /// 本对话累计 token（0 时 Mac 不传）
    var tokens: Int?
    /// 本对话累计成本（未填单价时 Mac 不传——不显示 0）
    var cost: String?
    /// Mac 的显示名（持续下发，冷启动也有真名可显示）
    var desktop: String?
    /// 当前会话的白板（空板/旧 Mac 不传 → nil）
    var board: RemoteBoard?
}

// MARK: - 快照子载荷

struct RemoteApproval: Codable, Identifiable, Equatable {
    var id: String
    var tool: String
    /// readonly | sideEffect | dangerous
    var risk: String
    var summary: String
    /// dangerous 档不提供"始终允许"
    var dangerous: Bool
    /// 结构化出站/购买（v0.9.12）；旧 Mac 不发，旧手机忽略。
    var outbound: RemoteApprovalOutbound?
    var purchase: RemoteApprovalPurchase?

    var isStructuredSend: Bool { outbound != nil || purchase != nil }

    var riskDisplay: String {
        switch risk {
        case "readonly": "只读安全"
        case "dangerous": "执行代码"
        default: "改变状态"
        }
    }
}

struct RemoteApprovalOutbound: Codable, Equatable {
    var channel: String
    var recipients: [String]
    var subject: String?
    var bodyPreview: String?
    var attachmentNames: [String]
    var host: String?
    var actionName: String?
}

struct RemoteApprovalPurchase: Codable, Equatable {
    var merchant: String
    var amount: String?
    var currency: String?
    var orderID: String?
    var host: String
}

struct RemoteQuestion: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    /// 兜底超时（秒）
    var timeout: Int
}

struct RemotePlanStep: Codable, Equatable {
    var content: String
    /// pending | in_progress | done
    var status: String
}

struct RemoteSubagent: Codable, Equatable {
    var label: String
    var step: Int
    var maxSteps: Int
    var tool: String?
}

struct RemoteQueued: Codable, Identifiable, Equatable {
    var id: String
    var text: String
}

struct RemoteQuickAction: Codable, Identifiable, Equatable {
    var key: String
    var title: String
    var icon: String

    var id: String { key }
}

/// 审批决定（approve 指令的 decision 字段）。
enum RemoteApprovalDecision: String {
    case allowOnce
    case alwaysAllow
    case deny
}

// MARK: - 按需拉取的只读信息帧（与 Mac 端 *Frame 组装函数一一对齐）

/// 能力与工具（`t: "capabilities"`）：Agent 能调用的全部工具 + 技能库。
struct RemoteCapabilities: Codable, Equatable {
    var tools: [RemoteToolInfo]
    var skills: [RemoteSkillInfo]
}

struct RemoteToolInfo: Codable, Identifiable, Equatable {
    var name: String
    var description: String
    /// readonly | sideEffect | dangerous
    var risk: String

    var id: String { name }

    /// 与桌面 `ToolRisk.displayName` 同义的中文档位。
    var riskDisplay: String {
        switch risk {
        case "readonly": "只读安全"
        case "dangerous": "执行代码"
        default: "改变状态"
        }
    }
}

struct RemoteSkillInfo: Codable, Identifiable, Equatable {
    var name: String
    var description: String

    var id: String { name }
}

/// 跨会话用量统计（`t: "stats"`）。
struct RemoteStats: Codable, Equatable {
    var totalTokens: Int
    var promptTokens: Int
    var completionTokens: Int
    var turns: Int
    var conversations: Int
    var unpricedTokens: Int
    var peakDayTokens: Int?
    var longestConversationSeconds: Double
    var currentStreak: Int
    var longestStreak: Int
    /// nil = 有未定价的调用（总额不完整，Mac 端刻意不给数）
    var cost: Double?
    var models: [RemoteModelUsage]
}

struct RemoteModelUsage: Codable, Identifiable, Equatable {
    var model: String
    var tokens: Int
    var promptTokens: Int?
    var completionTokens: Int?
    var cost: Double?

    var id: String { model }
}

/// 当前会话轨迹（`t: "trace"`）。
struct RemoteTrace: Codable, Equatable {
    var turns: [RemoteTraceTurn]
    var stats: RemoteTraceStats
}

struct RemoteTraceTurn: Codable, Identifiable, Equatable {
    var turn: Int
    var goal: String
    var answer: String?
    var toolCalls: Int
    var startedAt: String?
    var tokens: RemoteTokenSplit?
    var cost: Double?
    var model: String?
    var steps: [RemoteTraceStep]

    var id: Int { turn }
}

struct RemoteTokenSplit: Codable, Equatable {
    var prompt: Int
    var completion: Int
    var total: Int
}

struct RemoteTraceStep: Codable, Equatable {
    var action: String
    var ms: Double?
    var denied: Bool?
    var failed: Bool?
}

/// 轨迹聚合统计（与桌面「用量」页同口径；全可选，因为空会话时 Mac 回 `{}`）。
struct RemoteTraceStats: Codable, Equatable {
    var turns: Int?
    var toolCalls: Int?
    var denied: Int?
    var threwError: Int?
    var avgToolMs: Double?
    var unverifiedTurns: Int?
    var votesUp: Int?
    var votesDown: Int?
    var promptTokens: Int?
    var completionTokens: Int?
    var cost: Double?
    var costIncomplete: Bool?
    var slowestTools: [RemoteToolStat]?
    var flakiestTools: [RemoteToolStat]?
}

struct RemoteToolStat: Codable, Equatable {
    var tool: String
    var calls: Int
    var failed: Int?
    var avgMs: Double?
}

/// 模型服务档案（`t: "models"`）。
struct RemoteModels: Codable, Equatable {
    var profiles: [RemoteProfile]
    /// 当前档案 id
    var active: String
    /// 当前档案的候选模型
    var models: [String]
}

struct RemoteProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var model: String
}

// MARK: - 扫码登录（手机扫 Mac 二维码后确认）

struct QrTicketBody: Codable {
    var ticket: String
}

struct QrScanResp: Codable {
    var desktopName: String?
}

// MARK: - Agent 记忆（t = "memory"）

struct AgentMemory: Codable {
    var t: String
    var profileName: String
    var profileLanguage: String
    var profileStyle: String
    var profileCustom: String
    var facts: [MemoryFactInfo]
    var summaries: [MemorySummaryInfo]

    var profileNonEmpty: Bool {
        !(profileName.isEmpty && profileLanguage.isEmpty && profileStyle.isEmpty && profileCustom.isEmpty)
    }
}

struct MemoryFactInfo: Codable, Identifiable, Equatable {
    var id: String
    var content: String
    var category: String
    var pinned: Bool
    var scope: String
}

struct MemorySummaryInfo: Codable, Identifiable, Equatable {
    var id: String
    var summary: String
}

// MARK: - 信箱帧（WS express 与 pull 兜底共用同一形态）

struct InboxItem: Codable {
    var id: Int64
    var payload: String
}

// MARK: - REST DTO

struct LoginBody: Codable {
    var username: String
    var password: String
    var device: DeviceBody
    struct DeviceBody: Codable {
        var device_id: String
        var device_name: String
        var platform: String
    }
}

struct TokenPair: Codable {
    var accessToken: String
    var refreshToken: String
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
    }
}

struct ClaimBody: Codable {
    var code: String
    var controller_name: String
}

struct ClaimResp: Codable {
    var desktopDeviceId: String
    var desktopName: String
}

/// GET /remote/pull 响应（双信箱；desktopOnline 供控制器判定 Mac 是否在线）
struct PullResp: Codable {
    var items: [InboxItem]
    var desktopOnline: Bool?
}

/// POST /remote/push 请求体（replace = 作废对端信箱里的 pending 旧帧，快照用）
struct PushBody: Codable {
    var payload: String
    var replace: Bool
}

struct PushOK: Codable {
    var ok: Bool
}

struct RevokeBody: Codable {
    var desktop_device_id: String
    var controller_name: String
}

struct RevokeResp: Codable {
    var revoked: Int
}

struct Envelope<Response: Codable>: Codable {
    var code: Int
    var message: String?
    var data: Response?
}

enum APIError: LocalizedError {
    case server(String)
    /// HTTP 401 —— 令牌过期，调用方（authedSend）刷新后重试一次
    case unauthorized(String)

    var errorDescription: String? {
        switch self {
        case .server(let message): message
        case .unauthorized(let message): message
        }
    }
}

/// 无状态 HTTP 客户端（信封 {code,message,data}）。
enum API {
    static func send<Response: Codable>(
        _ method: String, _ baseURL: String, _ path: String,
        body: Data? = nil, token: String? = nil
    ) async throws -> Response {
        guard let url = URL(string: baseURL + path) else {
            throw APIError.server("无效的服务器地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = body
        return try await execute(request)
    }

    /// 上传一份原始字节（文件中转的密文体，`application/octet-stream`）；响应仍是信封。
    /// 超时放宽到 60 秒：默认的 20 秒对几十 MB 不够。
    static func sendRaw<Response: Codable>(
        _ method: String, _ baseURL: String, _ path: String,
        body: Data, token: String?, timeout: TimeInterval = 60
    ) async throws -> Response {
        guard let url = URL(string: baseURL + path) else {
            throw APIError.server("无效的服务器地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = body
        return try await execute(request)
    }

    /// 下载一份原始字节（blob 密文体）；404 抛 `.server("…")`，超时放宽到 60 秒。
    static func download(_ baseURL: String, _ path: String, token: String?) async throws -> Data {
        guard let url = URL(string: baseURL + path) else {
            throw APIError.server("无效的服务器地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 60
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw APIError.server(status == 404 ? "文件已不在服务器上" : "服务器错误 (HTTP \(status))")
        }
        return data
    }

    private static func execute<Response: Codable>(_ request: URLRequest) async throws -> Response {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            let message = (try? JSONDecoder().decode(Envelope<Empty>.self, from: data))?
                .message ?? "登录已过期"
            throw APIError.unauthorized(message)
        }
        guard let envelope = try? JSONDecoder().decode(Envelope<Response>.self, from: data),
              envelope.code == 0, let payload = envelope.data else {
            let message = (try? JSONDecoder().decode(Envelope<Empty>.self, from: data))?
                .message ?? "服务器错误 (HTTP \(status))"
            throw APIError.server(message)
        }
        return payload
    }

    struct Empty: Codable {}
}

/// 产物预览回帧（v0.8.92 件 4）。片段 / 首帧带 blob 引用（内容经 blob 下载）；
/// 文件夹给 `entries`；Office 文本给 `content`。
struct ArtifactPreviewFrame: Codable {
    let t: String
    let ok: Bool?
    let path: String
    let kind: String?
    let preview: String?
    let error: String?
    let content: String?
    let truncated: Bool?
    let entries: [RemoteArtifactEntry]?
    let blob: String?
    let mime: String?
    let sizeBytes: Int?
    let sha256: String?
    let name: String?
}

/// 文件夹产物的一个直接子项。
struct RemoteArtifactEntry: Codable, Identifiable {
    let path: String
    let name: String
    let kind: String
    let sizeBytes: Int?
    var id: String { path }
}

/// 解析后的预览：片段 / 首帧已解密落到临时文件，其余直接给文本与清单。
/// `kind` = clip / thumbnail / office / folder / inline / none / error。
struct RemoteArtifactPreviewResult {
    let kind: String
    let text: String?
    let entries: [RemoteArtifactEntry]
    let truncated: Bool
    let fileURL: URL?
    let mime: String?
}

/// POST /remote/blobs 的响应：服务器上的 blob id（放进 `file` 帧告诉 Mac 去取）。
struct BlobUploaded: Codable {
    var id: String
    var size: Int
}


// MARK: - 定时任务（v0.8.11）

struct RemoteTask: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var prompt: String
    var enabled: Bool
    var recurrence: String
    var lastResult: String?
    var builtin: Bool
    /// 成功后自动投递的下一任务（v0.8.80 批 5；旧 Mac 无此字段）。
    var chainTo: String?
}

struct RemoteTasksFrame: Codable {
    var t: String
    var tasks: [RemoteTask]
}


// MARK: - 免打扰策略（v0.8.11）

typealias RemoteNotificationPolicy = RemoteNotificationPolicyFrame

struct RemoteNotificationPolicyFrame: Codable {
    var t: String
    var quietEnabled: Bool
    var quietStart: String
    var quietEnd: String
    var dailyLimit: Int
    var nightOwl: Bool
    var heldCount: Int
}

// MARK: - 下载（v0.8.11）

struct RemoteDownload: Codable, Identifiable, Equatable {
    var id: String
    var filename: String
    var state: String
    var progress: Double
    var isPaused: Bool
    var totalBytes: Int64?
    var downloadedBytes: Int64?
    var speed: Int64?
    var error: String?
    var isPrivate: Bool?
}

struct RemoteDownloadsFrame: Codable {
    var t: String
    var downloads: [RemoteDownload]
}

// MARK: - 最近本地文件（v0.8.12）

struct RemoteRecentFile: Codable, Identifiable, Equatable {
    var url: String
    var filename: String
    var kind: String
    var sizeBytes: Int64?
    var modifiedAt: Double?
    /// 图片缩略图（base64 JPEG，仅 Mac 帧前几张带）
    var thumbnail: String?
    var id: String { url }
}

/// 摘录（v0.8.18）：Mac 端摘录库前 20 条（内容已截断）。
struct RemoteExcerptItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var kind: String
    var content: String
    var source: String
}

struct RemoteExcerptsFrame: Codable {
    var t: String
    var items: [RemoteExcerptItem]
}

/// 每日简报（v0.8.20）：Mac 侧产物（workspace brief-*.md，最近 7 份）。
struct RemoteBriefItem: Codable, Identifiable, Equatable {
    var date: String
    var text: String
    var path: String
    var id: String { date }
}

/// 归档会话（v0.8.20）：已关窗口的会话归档，手机可恢复到 Mac。
struct RemoteArchivedSession: Codable, Identifiable, Equatable {
    var fileName: String
    var tabCount: Int
    var topURLs: String
    var savedAt: TimeInterval
    var id: String { fileName }
}

struct RemoteArchivedSessionsFrame: Codable {
    var t: String
    var items: [RemoteArchivedSession]
}

struct RemoteBriefsFrame: Codable {
    var t: String
    var items: [RemoteBriefItem]
}

struct RemoteRecentFilesFrame: Codable {
    var t: String
    var files: [RemoteRecentFile]
}

// MARK: - 发送到手机（v0.8.38）

struct RemoteInboxItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var url: String?
    var text: String?
    var kind: String
    var at: Double?
}

// MARK: - 书架 / 工具箱 / 工作区（v0.8.38 批二）

struct RemoteBookItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var author: String
    var format: String
    var progress: Double
    var chapterIndex: Int
    var chapterCount: Int
    var favorite: Bool
    var collection: String?
    var lastOpenedAt: Double?
    var fileSize: Int64
}

struct RemoteBooksFrame: Codable {
    var t: String
    var books: [RemoteBookItem]
}

/// 单本书的高亮/笔记（v0.8.64 批 4，B1 剩余）——桌面摘录库按 bookHash 过滤。
struct RemoteBookHighlight: Identifiable, Codable, Equatable {
    var id: String
    var chapterTitle: String?
    var content: String
    var note: String?
    var createdAt: Double
}

struct RemoteBookHighlightsFrame: Codable {
    var t: String
    var bookId: String
    var highlights: [RemoteBookHighlight]
}

/// 工具箱目录：与 Mac 端 `ToolboxRuntimeCore.specs` 同源（纯文本工具）。
struct RemoteToolboxTool: Identifiable, Codable, Equatable {
    var name: String
    var summary: String
    var arguments: String
    var id: String { name }
}

struct RemoteToolboxCatalogFrame: Codable {
    var t: String
    var tools: [RemoteToolboxTool]
}

struct RemoteToolboxResult: Codable, Equatable {
    var tool: String
    var ok: Bool
    var text: String
}

/// 命名工作区（Mac 端标签组快照）。
struct RemoteWorkspaceItem: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var tabCount: Int
    var savedAt: Double
    var profileID: String?
}

struct RemoteWorkspacesFrame: Codable {
    var t: String
    var workspaces: [RemoteWorkspaceItem]
}

/// 离线发件箱（v0.8.38 批三）：Mac 离线时输入的指令先落本地，
/// 恢复连接后按加入顺序发出。
struct RemoteOutboxEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var text: String
    var session: String?
    var at: Double
}

// MARK: - 后台任务（v0.8.39）

struct RemoteJobItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var kind: String
    var state: String
    var progress: Double?
    var detail: String
    var error: String?
    var artifact: String?
    var logFile: String?
    var exitCode: Int32?
    var updatedAt: Double
    var conversationID: String?

    var isActive: Bool {
        ["queued", "running", "paused", "needsReview", "needsApproval"].contains(state)
    }

    var stateLabel: String {
        switch state {
        case "queued": "排队中"
        case "running": "运行中"
        case "paused": "已暂停"
        case "needsReview": "待检查"
        case "needsApproval": "待审批"
        case "done": "完成"
        case "failed": "失败"
        case "cancelled": "已取消"
        default: state
        }
    }

    var kindLabel: String {
        switch kind {
        case "download": "下载"
        case "batch": "批量"
        case "media": "媒体"
        case "command": "命令"
        case "scheduled": "定时"
        case "agent": "Agent"
        default: kind
        }
    }
}

struct RemoteBackgroundJobsFrame: Codable {
    var t: String
    var active: Int
    var jobs: [RemoteJobItem]
}


// MARK: - 后台任务详情（v0.8.40）

struct RemoteJobDetail: Codable, Equatable {
    var id: String
    var title: String
    var kind: String
    var state: String
    var progress: Double?
    var detail: String
    var error: String?
    var artifact: String?
    var exitCode: Int32?
    var logTail: String
    var watchCondition: String?
    var watchMode: String?
    var updatedAt: Double
}


/// 产物（v0.8.63 批 2）：桌面 `/artifacts` 的条目（作业产物/会话产物/转换
/// 产物统一入库的形态）。`id` = path（桌面端产物以路径为唯一标识）。
struct RemoteArtifact: Codable, Identifiable, Equatable {
    let at: String
    let conversationId: String?
    let jobId: String
    let jobTitle: String
    let kind: String
    let path: String
    /// 字节数（文件；文件夹为 null——尺寸没有意义）。Optional = 旧桌面
    /// 版本响应无此字段解码安全（v0.8.63 批 6）。
    var sizeBytes: Int?
    /// 预览类型（v0.8.92 件 4）：clip / thumbnail / folder / office / inline / none。
    /// 旧桌面版本没有这个字段。
    var preview: String?

    var id: String { path }
    /// 展示名：路径末段。
    var displayName: String {
        let comps = path.split(separator: "/").map(String.init)
        return comps.last ?? path
    }
    var isFolder: Bool { kind == "folder" }
    /// 人类可读大小（nil = 文件夹或未知）。
    var sizeText: String? {
        guard let sizeBytes else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
    }
}

/// 产物内容读取（v0.8.64 批 4）：桌面 /artifacts/read 的响应。文本走
/// content；图片走 dataURI；其余只回 reason（"在 Mac 上打开"）。
struct RemoteArtifactContent: Codable {
    let ok: Bool?
    let mime: String?
    let sizeBytes: Int?
    let content: String?
    let dataURI: String?
    let error: String?
    /// blob 引用（取回前）：content / dataURI 为空，materialize 后填回。
    var blob: String? = nil
    var sha256: String? = nil
    /// 文本被截断（帧预算内退回的开头）。
    var truncated: Bool? = nil
}

struct ArtifactsResponse: Codable {
    let ok: Bool
    let count: Int
    let artifacts: [RemoteArtifact]
}

// MARK: - 实时标签页（v0.8.80 批 4）

struct RemoteTabsFrame: Codable {
    let t: String
    let activeWindow: String?
    let windows: [RemoteWindowInfo]
    let groups: [RemoteTabGroupInfo]
    let tabs: [RemoteTabItem]
}

struct RemoteWindowInfo: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let tabs: Int
    let active: Bool
}

struct RemoteTabGroupInfo: Codable, Identifiable, Equatable {
    let name: String
    let colorIndex: Int
    let collapsed: Bool
    let count: Int
    /// 组 id（v0.8.81 批 4；旧 Mac 不填 → 用组名兜底）
    var groupID: String?
    var id: String { groupID ?? name }
}

struct RemoteTabItem: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let url: String
    let group: String?
    var groupID: String?
    let groupColor: Int?
    let groupCollapsed: Bool?
    let selected: Bool
    let loading: Bool
    let muted: Bool
    let playing: Bool
    let incognito: Bool
    let suspended: Bool
}

// MARK: - 体检 / 同步 / 适配器（v0.8.80 批 4）

struct RemoteDoctorFrame: Codable {
    struct Check: Codable, Identifiable, Equatable {
        let name: String
        let ok: Bool
        let detail: String
        var id: String { name }
    }
    let t: String
    let ok: Bool
    let passed: Int
    let total: Int
    let checks: [Check]
}

struct RemoteSyncHealthFrame: Codable {
    struct DomainRow: Codable, Identifiable, Equatable {
        let domain: String
        let ok: Bool
        let at: Double?
        let error: String?
        var id: String { domain }
    }
    struct Conflict: Codable, Identifiable, Equatable {
        let domain: String
        let label: String
        let at: Double
        var conflictID: String?
        var canUseLocal: Bool?
        var id: String { conflictID ?? (domain + label + String(at)) }
    }
    struct Device: Codable, Identifiable, Equatable {
        let id: String
        let name: String
        let platform: String
        let revoked: Bool
        let lastSeenAt: Double?
    }
    let t: String
    let signedIn: Bool
    let username: String?
    let syncing: Bool
    let lastSyncAt: Double?
    let lastError: String?
    let server: String?
    let domains: [DomainRow]?
    let conflicts: [Conflict]?
    let devices: [Device]?
    let devicesError: String?
}

struct RemoteAdaptersFrame: Codable {
    struct Adapter: Codable, Identifiable, Equatable {
        let name: String
        let hosts: [String]
        let enabled: Bool
        let autoDisabled: Bool
        let notes: String?
        let lastError: String?
        let lastSuccessAt: Double?
        let lastFailureAt: Double?
        let successCount: Int
        let failureCount: Int
        var id: String { name }
    }
    let t: String
    let adapters: [Adapter]
    let loadErrors: [String: String]?
}

// MARK: - 批量下载 / 下载记录（v0.8.80 批 4）

struct RemoteBatchDownloadsFrame: Codable {
    struct Item: Codable, Identifiable, Equatable {
        let id: String
        let title: String
        let state: String
        let attempts: Int
        let progress: Double?
        let progressDone: Int?
        let progressTotal: Int?
        let unit: String?
        let rate: Double?
        let bytes: Int64?
        let seconds: Double?
        let summary: String?
        let failureReason: String?
    }
    struct Window: Codable, Equatable {
        let start: String
        let end: String
        let maxMinutes: Int
        let maxConcurrent: Int
        let summary: String
        let open: Bool
    }
    struct Batch: Codable, Identifiable, Equatable {
        let id: String
        let mode: String
        let state: String
        let folder: String
        let createdAt: Double
        let paused: Bool
        let suspendedReason: String?
        let saveRoot: String?
        let finished: Int
        let total: Int
        let items: [Item]
        let logTail: [String]
        /// 时段窗口（v0.8.80 批 5；旧 Mac 无此字段）。
        let window: Window?
    }
    let t: String
    let batches: [Batch]
}

struct RemoteDownloadHistoryFrame: Codable {
    struct Site: Codable, Identifiable, Equatable {
        let host: String
        let batches: Int
        let items: Int
        let finished: Int
        let failed: Int
        let skipped: Int
        let bytes: Int64
        let engines: [String: Int]
        let averageBytesPerSecond: Double?
        let averageSeconds: Double?
        let connections: Int?
        let lastAt: Double?
        let hint: String?
        var id: String { host }
    }
    struct Batch: Codable, Identifiable, Equatable {
        let id: String
        let createdAt: Double
        let state: String
        let folder: String
        let items: Int
        let finished: Int
        let failed: Int
        let skipped: Int
        let bytes: Int64
    }
    struct Totals: Codable, Equatable {
        let finished: Int
        let failed: Int
        let skipped: Int
        let bytes: Int64
    }
    let t: String
    let sites: [Site]
    let batches: [Batch]
    let totals: Totals
}

/// 产物内容回帧（v0.8.80 批 4）：带 path 便于与请求对号（防串台）。
struct ArtifactContentFrame: Codable {
    let path: String
    let ok: Bool?
    let mime: String?
    let sizeBytes: Int?
    let content: String?
    let dataURI: String?
    let error: String?
    /// 大负载经 blob（v0.8.93 件 1）：有引用的内容在手机端取回、解密、校验后再展示。
    let blob: String?
    let sha256: String?
    let name: String?
    let truncated: Bool?
}
