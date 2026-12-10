import Combine
import Foundation
import SwiftUI
import UIKit

/// 远程会话客户端：登录 → 扫码/导入配对 → 中继 → 与 Mac 上的 Agent 对话。
/// 信道端到端加密（会话密钥来自配对二维码，服务器不可读）。
///
/// 传输拓扑（与 Mac 端 RemoteControlStore 对齐，服务端可水平扩展）：
/// - **上行一律 REST** `POST /remote/push`（E2E 密文入库 + 服务器 express 发布）。
/// - **下行 = WS 频道订阅（express，即时） + 前台 1s `GET /remote/pull` 兜底**，
///   两条路径按信箱行 id 去重后走同一处理函数。WS 不承载业务帧。
/// - 20s `sendPing` 探活 + 保活；断线 `wsTask = nil` → 5s→30s 退避重连。
/// - 令牌：401 → 刷新重试一次；刷新也失败 → 清会话回登录页。
///   （此前 access token 过期后 WS 永远 401、界面永远"已断开"，即此根因。）
@MainActor
final class RemoteClient: ObservableObject {
    /// AppIntents 的访问入口（v0.8.66 批 1）：App 的 @StateObject 构造时
    /// 登记唯一实例——Intent 不能用 EnvironmentObject，静态弱引用最直接
    /// （App 持强引用，生命周期覆盖 app 运行期）。
    static private(set) weak var shared: RemoteClient?


    enum Phase: Equatable {
        /// 登录过期/未登录（唯一强制回登录页的情形）
        case login
        /// 已登录主页面：未配对显示连接引导，已配对显示聊天
        case main
    }

    /// 已配对的 Mac（v0.8.80 批 4）：服务端允许同一账号 4 台桌面；手机保留
    /// 每台的会话密钥，切换时只换链路，不重新扫码。
    struct PairedDesktop: Identifiable, Codable, Equatable {
        var deviceID: String
        var name: String
        var sessionKeyB64: String
        var id: String { deviceID }
    }

    struct RemoteSessionInfo: Identifiable, Codable, Equatable {
        var id: String
        var label: String
        var busy: Bool
        var count: Int
        /// 最近更新时间（epoch 秒；Mac 端 conversation.updatedAt）
        var date: Double?
        /// v0.7.23 未读接力：手机看过之后新增的助手回合数（0/缺省 = 已读）。
        var unread: Int?

        var dateValue: Date? {
            date.map { Date(timeIntervalSince1970: $0) }
        }
    }

    @Published var phase: Phase = .login
    /// 服务器覆盖地址：空 = 使用内置默认（内置地址不在界面露出）
    @Published var customServer: String
    @Published var username = ""
    @Published var password = ""
    @Published var loginError: String?
    @Published var isWorking = false
    @Published var pairError: String?
    @Published var desktopName: String?
    @Published var connectionState = "未连接"
    @Published var messages: [ChatMessage] = []
    /// 长会话分页（0.6.8）：「加载更早」取回的侧缓冲——快照每秒**整体替换**
    /// messages，更早的消息绝不能混进去，否则下一秒就被冲掉。随会话切换清空。
    @Published private(set) var earlierMessages: [ChatMessage] = []
    @Published private(set) var hasMoreEarlier = false
    @Published private(set) var loadingEarlier = false
    @Published var busy = false
    /// Mac 离线时发出的消息（排队中，上线后送达）
    @Published var queuedOffline = false
    /// Mac 上的会话列表（聊天记录）
    @Published var sessions: [RemoteSessionInfo] = []
    /// 当前查看的会话 id（nil = Mac 当前活跃会话）
    @Published var selectedSessionID: String?
    /// 本地即时回显的临时用户消息（快照到达后被覆盖）
    @Published var pendingEcho: ChatMessage?
    /// Mac 在线（服务器 last_seen 判定；pull 响应携带）
    @Published private(set) var desktopOnline = true
    /// Apple Handoff 接力卡（v0.8.67 批 2）：Mac 端 Desire 停在某个网页时
    /// 系统送来的继续浏览上下文——配对态才接收（handleHandoff），消费后置 nil。
    @Published var pendingHandoff: HandoffItem?

    struct HandoffItem: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let title: String?
    }

    /// NSUserActivity 接收入口（onContinueUserActivity 调；非主线程到达时
    /// SwiftUI 已在主 actor 上下文）。
    func handleHandoff(activity: NSUserActivity) {
        guard sessionKeyB64 != nil else { return }   // 未配对静默忽略
        guard let url = activity.webpageURL ?? (activity.userInfo?["BrowsingWebPage"] as? String).flatMap(URL.init(string:)) else { return }
        let item = HandoffItem(url: url, title: activity.title)
        if pendingHandoff?.url != item.url {
            pendingHandoff = item
        }
    }
    /// Agent 状态行（快照携带）：模型 / 上下文占用% / 排队数 / 回合已用时秒
    @Published private(set) var agentModel = ""
    @Published private(set) var contextPercent = 0
    @Published private(set) var contextBudget = 0
    @Published private(set) var contextTriggerPercent = 0
    @Published private(set) var queueCount = 0
    @Published private(set) var elapsedSeconds: Int?
    /// Agent 记忆（nil = 未加载；看板打开时拉取）
    @Published private(set) var memory: AgentMemory?

    // MARK: 人工介入 / 进度（快照携带，与 Mac 端 RemoteSnapshotFrame 对齐）

    /// 待审批的工具调用（非 nil = Agent 正挂起等 Allow / Deny）
    @Published private(set) var approval: RemoteApproval?
    /// Agent 的反问（非 nil = askUser 正挂起等回答）
    @Published private(set) var question: RemoteQuestion?
    /// updatePlan 任务清单
    @Published private(set) var plan: [RemotePlanStep] = []
    /// 子代理实时进度
    @Published private(set) var subagents: [RemoteSubagent] = []
    /// 回合进行中输入、排队待发的消息
    @Published private(set) var queued: [RemoteQueued] = []
    /// Agent 将要操作的目标页（"Title — host"）
    @Published private(set) var contextLabel: String?
    /// FULL ACCESS：所有工具免审批（据此解释"为何不弹审批"）
    @Published private(set) var fullAccess = false
    /// 访问等级三档原始值（0 确认 / 1 自动编辑 / 2 完全访问；v0.8.80 批 4）
    @Published private(set) var accessLevel = 0
    /// 上一轮已结束 → 可重新生成
    @Published private(set) var canRegenerate = false
    /// 快捷动作（Mac 为唯一文案来源）
    @Published private(set) var quickActions: [RemoteQuickAction] = []
    /// 回合被暂停（面板"继续"按钮据此显示）
    @Published private(set) var paused = false
    /// 已发出「停止」，但 Mac 还没确认。
    ///
    /// 取消只能在**检查点**生效：Agent 正卡在一个不可中断的工具里时（例如
    /// `executeJS`／下载），快照要过一会儿才回 `busy=false`。中间这段时间界面
    /// 必须告诉用户"已经收到，正在停"，否则点下去毫无反馈、看着就是没反应。
    @Published private(set) var stopping = false
    /// 本对话累计 token / 成本（未填单价时 cost 为 nil——不显示 0）
    @Published private(set) var tokens: Int?
    @Published private(set) var cost: String?
    /// Mac 当前会话的白板（快照 board 帧；空板/旧 Mac 为 nil）
    @Published private(set) var board: RemoteBoard?

    // MARK: 按需拉取的只读信息（能力 / 统计 / 轨迹 / 模型）
    //
    // 这四类数据量比状态大，Mac 端只在手机主动请求时回一帧；页面进入时
    // 拉一次 + 支持下拉刷新即可，不进每秒快照。

    /// Agent 可调用的工具（含风险分级）+ 技能库
    @Published private(set) var capabilities: RemoteCapabilities?
    /// 跨会话用量统计
    @Published private(set) var stats: RemoteStats?
    /// 当前会话的轨迹（按回合）
    @Published private(set) var trace: RemoteTrace?
    /// 定时任务面（v0.8.11）：Mac 下发的任务清单。
    @Published private(set) var tasks: [RemoteTask] = []
    /// 免打扰策略（v0.8.11）：只读展示 + 夜间档切换。
    @Published private(set) var notificationPolicy: RemoteNotificationPolicy?
    /// 下载监控（v0.8.11）：状态/进度 + 单条暂停恢复。
    @Published private(set) var downloads: [RemoteDownload] = []
    /// 批量下载（v0.8.80 批 4）：批次 + 逐项状态 + 日志尾 + 暂停/恢复/跳过/重试。
    @Published private(set) var batchDownloads: [RemoteBatchDownloadsFrame.Batch] = []
    /// 下载记录（v0.8.80 批 4）：按站点的成败 / 吞吐（Mac 端从批次派生）。
    @Published private(set) var downloadHistory: RemoteDownloadHistoryFrame?
    /// 实时标签页（v0.8.80 批 4）。
    @Published private(set) var tabsFrame: RemoteTabsFrame?
    /// Agent 体检（v0.8.80 批 4）。
    @Published private(set) var doctor: RemoteDoctorFrame?
    /// 同步健康 + 设备（v0.8.80 批 4）。
    @Published private(set) var syncHealth: RemoteSyncHealthFrame?
    /// DPP 适配器（v0.8.80 批 4）。
    @Published private(set) var adapters: RemoteAdaptersFrame?
    /// 产物帧（v0.8.80 批 4：改走控制帧；旧变量名保留给页面）。
    @Published private(set) var artifacts: [RemoteArtifact] = []
    /// 产物内容（按 path 匹配请求）。
    @Published private(set) var artifactContent: RemoteArtifactContent?
    /// 一次性动作回执（ok 帧；自动消失）。
    @Published var actionNotice: String?
    /// 错误横幅（独立于连接状态，不覆盖"已连接/重连中"）。
    @Published var errorBanner: String?
    private var noticeTask: Task<Void, Never>?

    /// 最近本地文件（v0.8.12）：Mac 端最近打开清单 + 远端打开。
    @Published private(set) var recentFiles: [RemoteRecentFile] = []
    @Published private(set) var excerpts: [RemoteExcerptItem] = []
    @Published private(set) var briefs: [RemoteBriefItem] = []
    @Published private(set) var archivedSessions: [RemoteArchivedSession] = []
    /// 发送到手机收件箱（v0.8.38）。
    @Published private(set) var inbox: [RemoteInboxItem] = []
    /// 书架 / 工具箱 / 工作区（v0.8.38 批二）——Mac 按需回帧，不进每秒快照。
    @Published private(set) var books: [RemoteBookItem] = []
    /// 书详情页高亮（v0.8.64 批 4）：按请求的 bookId 匹配回包（防串台）。
    @Published private(set) var bookHighlights: [RemoteBookHighlight] = []
    @Published private(set) var bookHighlightsRequestID: String?
    @Published private(set) var toolboxTools: [RemoteToolboxTool] = []
    /// 最近一次工具执行结果（读取端自行清空）。
    @Published var toolboxResult: RemoteToolboxResult?
    @Published private(set) var workspaces: [RemoteWorkspaceItem] = []
    /// 后台任务（v0.8.39）：Mac 统一 Job 账本的手机视图。
    @Published private(set) var backgroundJobs: [RemoteJobItem] = []
    @Published private(set) var backgroundJobsActive = 0
    @Published private(set) var jobDetail: RemoteJobDetail?
    /// 链路延迟（拉取往返，毫秒；v0.8.38 批三）
    @Published private(set) var latencyMs: Int?
    /// Mac 最后一次被判在线的时间（离线时可以告诉用户"最后在线 …"）
    @Published private(set) var lastOnlineAt: Date?
    /// 离线发件箱（v0.8.38 批三）：Mac 离线时先存在本地，恢复后按序发出。
    @Published private(set) var outbox: [RemoteOutboxEntry] = []
    /// 通知动作（Allow/Deny/打开）要回到当前客户端实例。
    static private(set) weak var active: RemoteClient?
    /// 模型服务档案 + 当前档案的候选模型
    @Published private(set) var models: RemoteModels?

    /// 已保存的配对（重新打开 App 直接进控制台）。
    @Published private(set) var hasSavedPairing = false
    /// 已配对的 Mac 列表与当前活跃设备（v0.8.80 批 4）。
    @Published private(set) var pairedDesktops: [PairedDesktop] = []
    @Published private(set) var activeDesktopID: String?

    // MARK: - 主题

    /// 外观：system / light / dark（设置页可改，持久化）。
    @Published var appearance: String {
        didSet { defaults.set(appearance, forKey: "remote.appearance") }
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private let defaults = UserDefaults.standard
    private var accessToken: String?
    /// 配对密钥（internal：AppIntents 判"已配对"用；值本身不外泄）。
    var sessionKeyB64: String?
    private var desktopDeviceID: String?
    private var controllerName: String
    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pullTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var pullFailures = 0
    /// 已处理过的信箱帧 id（WS express 先到时，兜底 pull 的同 id 行跳过）
    private var processedIDs: Set<Int64> = []
    /// 待回执帧（v0.8.81 批 4）：WS 收到的行不会像 pull 那样被取走，
    /// 处理完要 ack；500ms 合并、最多 200 条/批。
    private var pendingAckIDs: [Int64] = []
    private var ackTask: Task<Void, Never>?
    private var ackInFlight = false
    @Published private(set) var lastAckAt: Date?
    @Published private(set) var ackedFrames = 0
    /// 产物请求/回帧配对（v0.8.80 批 4）。
    private var artifactRequestPath: String?
    private var artifactsGeneration = 0
    private var artifactContentGeneration = 0
    /// 刚请求新建会话：下一帧快照的 session 字段即新会话 id，据此锁定选中
    private var pendingNewSession = false
    /// 会话列表延迟刷新（写操作后等 Mac 回包，1.8s 兜底；多次触发合并）
    private var sessionsRefreshTask: Task<Void, Never>?

    /// 内置生产地址（不出现在任何界面文案里；可被覆盖设置替换）
    static let builtinServer = "https://api.mankong.icu/v9"

    convenience init() {
        self.init(appearance: "")
        Self.shared = self
    }

    init(appearance _: String) {
        appearance = UserDefaults.standard.string(forKey: "remote.appearance") ?? "system"
        // 迁移：旧版把内置默认地址写进了覆盖位——清掉，地址不再于界面露出
        let savedServer = defaults.string(forKey: "remote.server") ?? ""
        if savedServer == Self.builtinServer {
            defaults.removeObject(forKey: "remote.server")
        }
        customServer = savedServer == Self.builtinServer ? "" : savedServer
        controllerName = UIDevice.current.name
        migrateSecretsToKeychain()
        if let token = KeychainStore.get("remote.access"),
           let key = KeychainStore.get("remote.sessionKey"),
           let desktop = KeychainStore.get("remote.desktopID") {
            // 令牌/配对密钥在 Keychain——卸载重装后自动恢复登录与配对
            accessToken = token
            sessionKeyB64 = key
            desktopDeviceID = desktop
            hasSavedPairing = true
            activeDesktopID = desktop
            loadPairedDesktops()
            phase = .main
            username = KeychainStore.get("remote.username")
                ?? defaults.string(forKey: "remote.username") ?? ""
            // Mac 名字也从本地恢复：否则冷启动后是 nil，界面会渲染成
            // "未连接 Mac"（而链路其实是通的）。随后每帧快照会校正它。
            desktopName = defaults.string(forKey: "remote.desktopName")
            // 恢复持久化的对话记录（杀 App 不丢）
            if let data = defaults.data(forKey: "remote.messages"),
               let saved = try? JSONDecoder().decode([ChatMessage].self, from: data) {
                messages = saved
            }
            restoreCachedLists()
            if let stamp = defaults.object(forKey: "remote.lastOnlineAt") as? Date {
                lastOnlineAt = stamp
            }
            busy = defaults.bool(forKey: "remote.busy")
            connectWS()
            startPullLoop()
            // 冷启动恢复配对时也要拉一次会话列表——此前只在"配对成功"和
            // 写操作后拉取，杀进程重开后列表永远是空的。
            requestSessions()
        }
        Self.active = self
    }

    // MARK: - 离线缓存（v0.8.38 批三）
    //
    // 只缓存列表/元数据（会话列表、任务、摘录、书架…），不缓存审批/提问这类
    // 需要实时性的交互状态——避免恢复出一个早已失效的审批卡。

    private func restoreCachedLists() {
        func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            guard let data = defaults.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }
        sessions = load([RemoteSessionInfo].self, "remote.cache.sessions") ?? []
        tasks = load([RemoteTask].self, "remote.cache.tasks") ?? []
        downloads = load([RemoteDownload].self, "remote.cache.downloads") ?? []
        recentFiles = load([RemoteRecentFile].self, "remote.cache.recentFiles") ?? []
        excerpts = load([RemoteExcerptItem].self, "remote.cache.excerpts") ?? []
        briefs = load([RemoteBriefItem].self, "remote.cache.briefs") ?? []
        archivedSessions = load([RemoteArchivedSession].self, "remote.cache.archivedSessions") ?? []
        books = load([RemoteBookItem].self, "remote.cache.books") ?? []
        workspaces = load([RemoteWorkspaceItem].self, "remote.cache.workspaces") ?? []
        backgroundJobs = load([RemoteJobItem].self, "remote.cache.jobs") ?? []
        backgroundJobsActive = defaults.integer(forKey: "remote.cache.jobsActive")
        toolboxTools = load([RemoteToolboxTool].self, "remote.cache.toolbox") ?? []
        inbox = load([RemoteInboxItem].self, "remote.cache.inbox") ?? []
        outbox = load([RemoteOutboxEntry].self, "remote.outbox") ?? []
    }

    private func cache<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    /// 清空本地缓存（设置页"清理缓存"入口）；发件箱不动。
    func clearOfflineCache() {
        for key in ["sessions", "tasks", "downloads", "recentFiles", "excerpts",
                    "briefs", "archivedSessions", "books", "workspaces",
                    "toolbox", "inbox"] {
            defaults.removeObject(forKey: "remote.cache.\(key)")
        }
        sessions = []
        tasks = []
        downloads = []
        recentFiles = []
        excerpts = []
        briefs = []
        archivedSessions = []
        books = []
        workspaces = []
        backgroundJobs = []
        backgroundJobsActive = 0
        toolboxTools = []
        inbox = []
    }

    /// 规范化后的服务器地址（扫码登录时与二维码 payload 的 s 字段比对）
    var normalizedServerURL: String {
        let chosen = customServer.isEmpty ? Self.builtinServer : customServer
        var base = chosen.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    private var baseURL: String { normalizedServerURL }

    // MARK: - 登录

    func login() {
        guard !username.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else { return }
        isWorking = true
        loginError = nil
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let deviceID = savedOrCreateDeviceID()
                let body = LoginBody(
                    username: username.trimmingCharacters(in: .whitespaces),
                    password: password,
                    device: .init(device_id: deviceID,
                                  device_name: UIDevice.current.name,
                                  platform: "iOS"))
                let pair: TokenPair = try await API.send(
                    "POST", baseURL, "/auth/login",
                    body: try JSONEncoder().encode(body))
                accessToken = pair.accessToken
                KeychainStore.set(pair.accessToken, account: "remote.access")
                KeychainStore.set(pair.refreshToken, account: "remote.refresh")
                // 服务器覆盖：只在用户显式设置过时持久化（空 = 内置默认）
                if !customServer.isEmpty {
                    defaults.set(baseURL, forKey: "remote.server")
                }
                defaults.set(username, forKey: "remote.username")
                phase = .main
            } catch {
                loginError = error.localizedDescription
            }
        }
    }

    /// 一次性迁移：旧版把令牌/配对密钥放 UserDefaults（卸载即丢）——
    /// 迁入 Keychain（重装保留），随后清掉 UserDefaults 副本。
    private func migrateSecretsToKeychain() {
        for key in ["remote.access", "remote.refresh", "remote.sessionKey", "remote.desktopID", "remote.username"] {
            if let value = defaults.string(forKey: key) {
                if KeychainStore.get(key) == nil {
                    KeychainStore.set(value, account: key)
                }
                defaults.removeObject(forKey: key)
            }
        }
    }

    private func savedOrCreateDeviceID() -> String {
        if let id = defaults.string(forKey: "remote.deviceID") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "remote.deviceID")
        return id
    }

    // MARK: - 令牌（401 → 刷新重试一次；刷新失败回登录页）

    private func currentToken() async throws -> String {
        if let accessToken { return accessToken }
        return try await forceRefresh()
    }

    /// 刷新单飞（single-flight）：并发请求共用一个刷新任务。
    ///
    /// refresh token 在服务端是**一次性的**——每次刷新即吊销旧的、轮换发新的
    /// （`auth_service::refresh` 的 `UPDATE ... revoked_at`）。此前 pull 轮询、
    /// push 上行、WS 重连会各自发起刷新：两个并发请求拿着同一个旧 token，
    /// 第二个必然被服务端拒（"refresh token revoked"），而旧代码把任何失败都
    /// 当成会话过期 → 清凭证回登录页。现象就是"莫名其妙被退出登录"。
    private var refreshTask: Task<String, Error>?

    private func forceRefresh() async throws -> String {
        if let existing = refreshTask { return try await existing.value }
        let task = Task<String, Error> { [weak self] in
            guard let self else { throw APIError.server("登录已过期，请重新登录") }
            defer { self.refreshTask = nil }
            return try await self.performRefresh()
        }
        refreshTask = task
        return try await task.value
    }

    private func performRefresh() async throws -> String {
        guard let refresh = KeychainStore.get("remote.refresh") else {
            throw sessionExpired()
        }
        do {
            let refreshed: TokenPair = try await API.send(
                "POST", baseURL, "/auth/refresh",
                body: try JSONEncoder().encode(["refresh_token": refresh]))
            accessToken = refreshed.accessToken
            KeychainStore.set(refreshed.accessToken, account: "remote.access")
            KeychainStore.set(refreshed.refreshToken, account: "remote.refresh")
            return refreshed.accessToken
        } catch APIError.unauthorized {
            // 服务端明确拒绝（被吊销 / 过期 / 已被轮换过）：会话确实结束了
            throw sessionExpired()
        } catch {
            // 网络抖动 / 服务端 5xx / 解析失败：**不能**清会话。
            // 此前 catch 兜底所有错误都清凭证，断网一次或服务器抖一下就把用户
            // 踢回登录页——这是"退出登录"最常被误归因到 Mac 端动作的原因。
            throw error
        }
    }

    /// 会话彻底过期：清令牌回登录页（服务端轮换后旧 refresh 一律失效）。
    private func sessionExpired() -> APIError {
        accessToken = nil
        KeychainStore.set(nil, account: "remote.access")
        KeychainStore.set(nil, account: "remote.refresh")
        phase = .login
        connectionState = "登录已过期，请重新登录"
        return APIError.server("登录已过期，请重新登录")
    }

    /// 带令牌请求 + 401 自动刷新重试一次。
    private func authedSend<Response: Codable>(
        _ method: String, _ path: String, body: Data? = nil
    ) async throws -> Response {
        let token = try await currentToken()
        do {
            return try await API.send(method, baseURL, path, body: body, token: token)
        } catch APIError.unauthorized {
            let fresh = try await forceRefresh()
            return try await API.send(method, baseURL, path, body: body, token: fresh)
        }
    }

    /// 设置页修改服务器覆盖地址：空 = 清除覆盖回内置默认
    /// （需重新登录才生效到令牌层面）。
    func saveServerURL(_ url: String) {
        var base = url.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        customServer = base
        if base.isEmpty {
            defaults.removeObject(forKey: "remote.server")
        } else {
            defaults.set(base, forKey: "remote.server")
        }
    }

    var savedUsername: String {
        defaults.string(forKey: "remote.username") ?? ""
    }

    // MARK: - 账号安全（只读/吊销；改密必须留在 Mac，见 AGENTS）

    func fetchAuthAudit() async throws -> [RemoteAuditEvent] {
        let token = try await currentToken()
        return try await API.send("GET", baseURL, "/auth/audit", token: token)
    }

    func fetchAuthDevices() async throws -> [RemoteAuthDevice] {
        let token = try await currentToken()
        return try await API.send("GET", baseURL, "/auth/devices", token: token)
    }

    func generateRecoveryCode() async throws -> String {
        let token = try await currentToken()
        let resp: RecoveryCodeResponse = try await API.send(
            "POST", baseURL, "/auth/recovery-code", token: token)
        return resp.recoveryCode
    }

    func revokeAuthDevice(_ deviceID: String) async throws {
        let token = try await currentToken()
        let body = try JSONEncoder().encode(["device_id": deviceID])
        let _: API.Empty = try await API.send(
            "POST", baseURL, "/auth/devices/revoke", body: body, token: token)
    }

    func logout() {
        // 服务端注销（v0.8.80 批 7）：吊销 refresh 并让本机 access 立即失效
        //（设备级 token 版本 +1）；失败不阻塞本地登出。
        if let token = accessToken, let refresh = KeychainStore.get("remote.refresh") {
            Task {
                let _: PushOK? = try? await API.send(
                    "POST", baseURL, "/auth/logout",
                    body: try? JSONEncoder().encode(["refresh_token": refresh]),
                    token: token)
            }
        }
        KeychainStore.set(nil, account: "remote.access")
        KeychainStore.set(nil, account: "remote.refresh")
        stopAllTransports()
        accessToken = nil
        phase = .login
    }

    // MARK: - 配对（扫码 / 粘贴导入）

    /// 登录二维码里顺带带来的配对信息（Mac 侧「远程控制」开着时才会带）。
    struct LoginPairingInfo {
        var code: String
        var sessionKeyB64: String
    }

    /// 扫码或粘贴得到**配对二维码**内容 → 解析 → 认领。
    func importPairing(_ raw: String) {
        pairError = nil
        guard let data = raw.data(using: .utf8),
              let qr = try? JSONDecoder().decode(PairingQRPayload.self, from: data) else {
            pairError = "二维码内容无法识别"
            return
        }
        // 配对二维码自带服务器地址——用户扫码即显式选择，作为覆盖存下
        saveServerURL(qr.s)
        isWorking = true
        let info = LoginPairingInfo(code: qr.c, sessionKeyB64: qr.k)
        Task { @MainActor in
            defer { isWorking = false }
            do {
                try await self.claimPairing(info)
            } catch {
                pairError = error.localizedDescription
            }
        }
    }

    /// 完成远程配对（认领）：写入会话密钥与桌面设备 id，进主界面并起链路。
    ///
    /// 两个入口共用：扫**配对码**，以及扫**登录码**时 Mac 顺带带过来的配对信息。
    /// 后者的存在意义是省掉"再扫一次配对码"——此前扫码登录只解决账号登录，
    /// 手机没有会话密钥（只在配对码里传），于是登录成功后仍卡在配对页。
    func claimPairing(_ info: LoginPairingInfo) async throws {
        sessionKeyB64 = info.sessionKeyB64
        RemoteNotifications.requestPermissionIfNeeded()
        let token = try await currentToken()
        let resp: ClaimResp = try await API.send(
            "POST", baseURL, "/remote/pairing/claim",
            body: try JSONEncoder().encode(
                ClaimBody(code: info.code, controller_name: controllerName)),
            token: token)
        desktopDeviceID = resp.desktopDeviceId
        desktopName = resp.desktopName
        defaults.set(resp.desktopName, forKey: "remote.desktopName")
        KeychainStore.set(info.sessionKeyB64, account: "remote.sessionKey")
        KeychainStore.set(resp.desktopDeviceId, account: "remote.desktopID")
        activeDesktopID = resp.desktopDeviceId
        rememberPairedDesktop(deviceID: resp.desktopDeviceId,
                              name: resp.desktopName,
                              key: info.sessionKeyB64)
        hasSavedPairing = true
        messages = []
        earlierMessages = []
        hasMoreEarlier = false
        busy = false
        phase = .main
        connectWS()
        startPullLoop()
        requestSessions()
    }

    // MARK: - 多 Mac（v0.8.80 批 4）

    private func loadPairedDesktops() {
        if let raw = KeychainStore.get("remote.pairedDesktops"),
           let data = raw.data(using: .utf8),
           let list = try? JSONDecoder().decode([PairedDesktop].self, from: data) {
            pairedDesktops = list
        }
        if pairedDesktops.isEmpty, let id = desktopDeviceID, let key = sessionKeyB64 {
            pairedDesktops = [PairedDesktop(deviceID: id,
                                            name: desktopName ?? "Mac",
                                            sessionKeyB64: key)]
            savePairedDesktops()
        }
        if activeDesktopID == nil { activeDesktopID = desktopDeviceID }
    }

    private func savePairedDesktops() {
        guard let data = try? JSONEncoder().encode(pairedDesktops),
              let raw = String(data: data, encoding: .utf8) else { return }
        KeychainStore.set(raw, account: "remote.pairedDesktops")
    }

    private func rememberPairedDesktop(deviceID: String, name: String, key: String) {
        if let index = pairedDesktops.firstIndex(where: { $0.deviceID == deviceID }) {
            pairedDesktops[index].name = name
            pairedDesktops[index].sessionKeyB64 = key
        } else {
            pairedDesktops.append(PairedDesktop(deviceID: deviceID, name: name,
                                                sessionKeyB64: key))
        }
        savePairedDesktops()
    }

    /// 切换到另一台已配对的 Mac（会话密钥各自独立，不重新扫码）。
    func switchDesktop(to deviceID: String) {
        guard deviceID != activeDesktopID,
              let target = pairedDesktops.first(where: { $0.deviceID == deviceID }) else { return }
        stopAllTransports()
        desktopDeviceID = target.deviceID
        sessionKeyB64 = target.sessionKeyB64
        desktopName = target.name
        activeDesktopID = target.deviceID
        KeychainStore.set(target.sessionKeyB64, account: "remote.sessionKey")
        KeychainStore.set(target.deviceID, account: "remote.desktopID")
        defaults.set(target.name, forKey: "remote.desktopName")
        // 列表与对话属于上一台 Mac——清空后重新拉取。
        messages = []
        earlierMessages = []
        hasMoreEarlier = false
        sessions = []
        selectedSessionID = nil
        memory = nil
        tabsFrame = nil
        doctor = nil
        syncHealth = nil
        adapters = nil
        batchDownloads = []
        downloadHistory = nil
        artifacts = []
        artifactContent = nil
        backgroundJobs = []
        approval = nil
        question = nil
        plan = []
        queued = []
        busy = false
        desktopOnline = true
        connectionState = "连接中…"
        hasSavedPairing = true
        phase = .main
        connectWS()
        startPullLoop()
        requestSessions()
        requestSync()
    }

    /// 解除**当前**这台 Mac（还有别的配对时使用）：吊销当前配对、切到下一台。
    func unpairCurrentDesktop() {
        let token = accessToken
        let desktopID = desktopDeviceID
        stopAllTransports()
        if let desktopID {
            pairedDesktops.removeAll { $0.deviceID == desktopID }
            savePairedDesktops()
        }
        if let token, let desktopID {
            Task {
                let _: RevokeResp? = try? await API.send(
                    "POST", baseURL, "/remote/pairing/revoke",
                    body: try JSONEncoder().encode(
                        RevokeBody(desktop_device_id: desktopID, controller_name: controllerName)),
                    token: token)
            }
        }
        activeDesktopID = nil
        if let next = pairedDesktops.first {
            switchDesktop(to: next.deviceID)
        } else {
            unpair()
        }
    }

    /// 回到前台：重连续 transports 并补快照。
    func appForegrounded() {
        guard hasSavedPairing, phase == .main else { return }
        startPullLoop()
        if wsTask == nil { connectWS() }
        requestSync()
        // 会话列表也补一次：Mac 侧可能在后台期间新增/重命名过会话
        requestSessions()
    }

    /// 退到后台：停轮询（省电）；WS 会被系统掐断，回前台统一重建。
    func appWentBackground() {
        pullTask?.cancel()
        pullTask = nil
    }

    /// 解除配对：先 best-effort 吊销服务器侧配对，再清本地。
    /// （此前只清本地——Mac 端设备列表里手机永远挂着。吊销失败时设备
    /// 仍留在 Mac 列表，可在 Mac 端手动吊销。）
    func unpair() {
        let token = accessToken
        let desktopID = desktopDeviceID
        stopAllTransports()
        KeychainStore.set(nil, account: "remote.sessionKey")
        KeychainStore.set(nil, account: "remote.desktopID")
        KeychainStore.set(nil, account: "remote.access")
        KeychainStore.set(nil, account: "remote.refresh")
        defaults.removeObject(forKey: "remote.messages")
        defaults.removeObject(forKey: "remote.busy")
        defaults.removeObject(forKey: "remote.desktopName")
        sessionKeyB64 = nil
        desktopDeviceID = nil
        accessToken = nil
        messages = []
        earlierMessages = []
        hasMoreEarlier = false
        sessions = []
        pendingNewSession = false
        memory = nil
        agentModel = ""
        contextPercent = 0
        queueCount = 0
        elapsedSeconds = nil
        selectedSessionID = nil
        busy = false
        queuedOffline = false
        desktopOnline = true
        approval = nil
        question = nil
        plan = []
        subagents = []
        queued = []
        contextLabel = nil
        fullAccess = false
        canRegenerate = false
        quickActions = []
        paused = false
        tokens = nil
        cost = nil
        capabilities = nil
        stats = nil
        trace = nil
        models = nil
        connectionState = "未连接"
        hasSavedPairing = false
        phase = .main
        pairedDesktops = []
        savePairedDesktops()
        activeDesktopID = nil
        guard let token, let desktopID else { return }
        Task {
            let _: RevokeResp? = try? await API.send(
                "POST", baseURL, "/remote/pairing/revoke",
                body: try JSONEncoder().encode(
                    RevokeBody(desktop_device_id: desktopID, controller_name: controllerName)),
                token: token)
        }
    }

    private func stopAllTransports() {
        sessionsRefreshTask?.cancel()
        sessionsRefreshTask = nil
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        pingTask?.cancel()
        pingTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        pullTask?.cancel()
        pullTask = nil
    }

    // MARK: - WebSocket（下行订阅 + 探活）

    private func connectWS() {
        guard hasSavedPairing, let desktopDeviceID else { return }
        reconnectTask?.cancel()
        reconnectTask = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let token = try await self.currentToken()
                var wsBase = self.baseURL
                if wsBase.hasPrefix("https://") {
                    wsBase = "wss://" + wsBase.dropFirst("https://".count)
                } else if wsBase.hasPrefix("http://") {
                    wsBase = "ws://" + wsBase.dropFirst("http://".count)
                }
                guard let url = URL(string: "\(wsBase)/remote/ws?role=controller&device=\(desktopDeviceID)") else {
                    return
                }
                var request = URLRequest(url: url)
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                let task = URLSession.shared.webSocketTask(with: request)
                self.wsTask = task
                task.resume()
                if !self.connectionState.contains("工作中") {
                    self.connectionState = "连接中…"
                }
                self.startPingLoop(task)
                self.receiveLoop(task)
                self.pushFrame(["t": "clientCapabilities", "structuredApproval": true], replace: false)
                self.requestSync()
            } catch {
                // 会话过期：sessionExpired() 已置回登录页；其余失败走重连
                if self.hasSavedPairing, self.phase != .login {
                    self.connectionState = "重连中…"
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func scheduleReconnect() {
        guard hasSavedPairing, phase != .login, reconnectTask == nil else { return }
        reconnectAttempt += 1
        let delay = min(30, 5 * reconnectAttempt)
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.reconnectTask = nil
            self.connectWS()
        }
    }

    /// 20s sendPing：保活 + 半开连接探活（探活失败 = 链路已死，
    /// 主动拆掉触发重连，界面不再永远停在"已连接"的假象上）。
    private func startPingLoop(_ task: URLSessionWebSocketTask) {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled else { break }
                task.sendPing { error in
                    guard error != nil else { return }
                    Task { @MainActor [weak self] in
                        self?.wsTaskDidDie(task)
                    }
                }
            }
        }
    }

    private func wsTaskDidDie(_ dead: URLSessionWebSocketTask) {
        guard wsTask === dead else { return }
        dead.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        connectionState = "重连中…"
        scheduleReconnect()
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) {
        receiveTask?.cancel()
        receiveTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message?
                do {
                    message = try await task.receive()
                } catch {
                    break
                }
                guard let message, !Task.isCancelled else { break }
                let text: String
                switch message {
                case .string(let t): text = t
                case .data(let d): text = String(data: d, encoding: .utf8) ?? ""
                @unknown default: continue
                }
                self?.handleExpressEnvelope(text)
            }
            guard !Task.isCancelled else { return }
            // 被动断开（新连接接管/登出时不走这儿）
            guard let self, self.wsTask === task else { return }
            self.wsTask = nil
            self.connectionState = "重连中…"
            self.scheduleReconnect()
        }
    }

    /// WS express 帧 = 信箱行 `{"id":..,"payload":".."}`（与 pull items 同形）。
    private func handleExpressEnvelope(_ text: String) {
        guard let data = text.data(using: .utf8),
              let item = try? JSONDecoder().decode(InboxItem.self, from: data) else { return }
        noteLinkActivity()
        ingestItems([item])
    }

    // MARK: - pull 兜底（前台 1s 一拍）

    private func startPullLoop() {
        guard pullTask == nil else { return }
        pullTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.pullOnce()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func pullOnce() async {
        guard let desktopDeviceID else { return }
        do {
            let started = Date()
            let resp: PullResp = try await authedSend(
                "GET", "/remote/pull?role=controller&device=\(desktopDeviceID)")
            latencyMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
            pullFailures = 0
            desktopOnline = resp.desktopOnline ?? true
            if desktopOnline {
                lastOnlineAt = Date()
                defaults.set(lastOnlineAt, forKey: "remote.lastOnlineAt")
                flushOutbox()
            }
            ingestItems(resp.items)
            refreshConnectionText()
        } catch APIError.server(let message) where message.contains("登录已过期") {
            // 会话过期：sessionExpired() 已置回登录页
            stopAllTransports()
        } catch {
            pullFailures += 1
            latencyMs = nil
            if pullFailures >= 3 {
                connectionState = "重连中…"
            }
        }
    }

    private func ingestItems(_ items: [InboxItem]) {
        for item in items {
            guard !processedIDs.contains(item.id) else { continue }
            processedIDs.insert(item.id)
            queueAck(id: item.id)
            if processedIDs.count > 500 { processedIDs.removeAll() }
            guard let sessionKeyB64,
                  let inner = RemoteCrypto.decrypt(payloadB64: item.payload, sessionKeyB64: sessionKeyB64)
            else { continue }
            handleInner(inner)
        }
    }

    /// 帧回执（v0.8.81 批 4）：不阻塞业务；失败就丢（1s pull 兜底会清行）。
    private func queueAck(id: Int64) {
        guard !pendingAckIDs.contains(id) else { return }
        pendingAckIDs.append(id)
        guard ackTask == nil else { return }
        ackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let self, !Task.isCancelled else { return }
            self.ackTask = nil
            self.flushAcks()
        }
    }

    private func flushAcks() {
        guard !ackInFlight, !pendingAckIDs.isEmpty, let device = desktopDeviceID else { return }
        let batch = Array(pendingAckIDs.prefix(200))
        pendingAckIDs.removeFirst(batch.count)
        ackInFlight = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.ackInFlight = false }
            do {
                let body = try JSONEncoder().encode(["ids": batch])
                let _: AckResult = try await authedSend(
                    "POST", "/remote/ack?device=\(device)", body: body)
                self.lastAckAt = Date()
                self.ackedFrames += batch.count
            } catch {
                // 旧服务端/网络失败：不重排队（pull 1s 兜底），避免 404 重试风暴。
                self.pendingAckIDs.removeAll()
                print("remote ack failed: \(error.localizedDescription)")
            }
            if !self.pendingAckIDs.isEmpty {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    self?.flushAcks()
                }
            }
        }
    }

    private struct AckResult: Codable {
        var deleted: Int
    }

    /// 链路有活动：重连退避归零，界面回到连接态文案。
    private func noteLinkActivity() {
        reconnectAttempt = 0
        pullFailures = 0
        refreshConnectionText()
    }

    private func refreshConnectionText() {
        let target: String
        if busy {
            target = "Agent 工作中…"
        } else if !desktopOnline {
            target = "Mac 离线"
        } else if connectionState.contains("断开") || connectionState.contains("重连")
            || connectionState == "未连接" || connectionState == "连接中…" {
            target = "已连接"
        } else {
            return
        }
        if connectionState != target { connectionState = target }
    }

    // MARK: - 业务帧处理

    private func handleInner(_ text: String) {
        guard let data = text.data(using: .utf8) else { return }
        // 具名回包（没有 messages/busy 字段，解不出 SnapshotFrame）先按 t 分发。
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let kind = root["t"] as? String, kind != "snapshot" {
            switch kind {
            case "memory":
                memory = try? JSONDecoder().decode(AgentMemory.self, from: data)
            case "sessions":
                if let list = root["list"] as? [[String: Any]] {
                    sessions = list.compactMap { item in
                        guard let id = item["id"] as? String, let label = item["label"] as? String else { return nil }
                        return RemoteSessionInfo(id: id, label: label,
                                                 busy: item["busy"] as? Bool ?? false,
                                                 count: item["count"] as? Int ?? 0,
                                                 date: item["date"] as? Double)
                    }
                    cache(Array(sessions.prefix(100)), key: "remote.cache.sessions")
                }
            case "capabilities":
                capabilities = try? JSONDecoder().decode(RemoteCapabilities.self, from: data)
            case "stats":
                stats = try? JSONDecoder().decode(RemoteStats.self, from: data)
            case "trace":
                trace = try? JSONDecoder().decode(RemoteTrace.self, from: data)
            case "models":
                models = try? JSONDecoder().decode(RemoteModels.self, from: data)
            case "tasks":
                if let frame = try? JSONDecoder().decode(RemoteTasksFrame.self, from: data) {
                    tasks = frame.tasks
                    cache(tasks, key: "remote.cache.tasks")
                }
            case "notificationPolicy":
                if let frame = try? JSONDecoder().decode(RemoteNotificationPolicyFrame.self, from: data) {
                    notificationPolicy = frame
                }
            case "downloads":
                if let frame = try? JSONDecoder().decode(RemoteDownloadsFrame.self, from: data) {
                    downloads = frame.downloads
                    cache(downloads, key: "remote.cache.downloads")
                }
            // ── v0.8.80 批 4：控制帧通道扩展 ──
            case "batchDownloads":
                if let frame = try? JSONDecoder().decode(RemoteBatchDownloadsFrame.self, from: data) {
                    batchDownloads = frame.batches
                }
            case "downloadHistory":
                if let frame = try? JSONDecoder().decode(RemoteDownloadHistoryFrame.self, from: data) {
                    downloadHistory = frame
                }
            case "tabs":
                if let frame = try? JSONDecoder().decode(RemoteTabsFrame.self, from: data) {
                    tabsFrame = frame
                }
            case "doctor":
                if let frame = try? JSONDecoder().decode(RemoteDoctorFrame.self, from: data) {
                    doctor = frame
                }
            case "syncHealth":
                if let frame = try? JSONDecoder().decode(RemoteSyncHealthFrame.self, from: data) {
                    syncHealth = frame
                }
            case "adapters":
                if let frame = try? JSONDecoder().decode(RemoteAdaptersFrame.self, from: data) {
                    adapters = frame
                }
            case "artifacts":
                if let frame = try? JSONDecoder().decode(ArtifactsResponse.self, from: data) {
                    artifacts = frame.artifacts
                    artifactsGeneration += 1
                }
            case "artifactPreview":
                if let frame = try? JSONDecoder().decode(ArtifactPreviewFrame.self, from: data) {
                    artifactPreviewFrame = frame
                    artifactPreviewGeneration += 1
                }
            case "artifactFile":
                if let frame = try? JSONDecoder().decode(ArtifactPreviewFrame.self, from: data) {
                    artifactFileFrame = frame
                    artifactFileGeneration += 1
                }
            case "artifactContent":
                if let frame = try? JSONDecoder().decode(ArtifactContentFrame.self, from: data),
                   frame.path == artifactRequestPath {
                    artifactContent = RemoteArtifactContent(
                        ok: frame.ok, mime: frame.mime, sizeBytes: frame.sizeBytes,
                        content: frame.content, dataURI: frame.dataURI, error: frame.error,
                        blob: frame.blob, sha256: frame.sha256, truncated: frame.truncated)
                    artifactContentGeneration += 1
                }
            case "ok":
                // Mac 确认帧（v0.8.80 批 4）：成功回执与连接状态分开。
                if let message = root["message"] as? String, !message.isEmpty {
                    showNotice(message)
                }

            case "recentFiles":
                if let frame = try? JSONDecoder().decode(RemoteRecentFilesFrame.self, from: data) {
                    recentFiles = frame.files
                    cache(recentFiles, key: "remote.cache.recentFiles")
                }
            case "excerpts":
                if let frame = try? JSONDecoder().decode(RemoteExcerptsFrame.self, from: data) {
                    excerpts = frame.items
                    cache(excerpts, key: "remote.cache.excerpts")
                }
            case "briefs":
                if let frame = try? JSONDecoder().decode(RemoteBriefsFrame.self, from: data) {
                    briefs = frame.items
                    cache(briefs, key: "remote.cache.briefs")
                }
            case "books":
                if let frame = try? JSONDecoder().decode(RemoteBooksFrame.self, from: data) {
                    books = frame.books
                    cache(books, key: "remote.cache.books")
                }
            case "bookHighlights":
                if let frame = try? JSONDecoder().decode(RemoteBookHighlightsFrame.self, from: data),
                   frame.bookId == bookHighlightsRequestID {
                    bookHighlights = frame.highlights
                }
            case "toolboxCatalog":
                if let frame = try? JSONDecoder().decode(RemoteToolboxCatalogFrame.self, from: data) {
                    toolboxTools = frame.tools
                    cache(toolboxTools, key: "remote.cache.toolbox")
                }
            case "toolboxResult":
                if let frame = try? JSONDecoder().decode(RemoteToolboxResult.self, from: data) {
                    toolboxResult = frame
                }
            case "workspaces":
                if let frame = try? JSONDecoder().decode(RemoteWorkspacesFrame.self, from: data) {
                    workspaces = frame.workspaces
                    cache(workspaces, key: "remote.cache.workspaces")
                }
            case "backgroundJobs":
                if let frame = try? JSONDecoder().decode(RemoteBackgroundJobsFrame.self, from: data) {
                    backgroundJobs = frame.jobs
                    backgroundJobsActive = frame.active
                    cache(backgroundJobs, key: "remote.cache.jobs")
                    UserDefaults.standard.set(frame.active, forKey: "remote.cache.jobsActive")
                }
            case "jobDetail":
                if let detail = try? JSONDecoder().decode(RemoteJobDetail.self, from: data) {
                    jobDetail = detail
                }
            case "archivedSessions":
                if let frame = try? JSONDecoder().decode(RemoteArchivedSessionsFrame.self, from: data) {
                    archivedSessions = frame.items
                    cache(archivedSessions, key: "remote.cache.archivedSessions")
                }
            case "earlierMessages":
                // 长会话分页（0.6.8）：追加进侧缓冲（按 id 去重），不碰 messages
                // ——快照每秒整体替换 messages，侧缓冲绝不能混进去。
                if let frame = try? JSONDecoder().decode(EarlierMessagesFrame.self, from: data) {
                    loadingEarlier = false
                    hasMoreEarlier = frame.hasMore
                    var merged = earlierMessages
                    for message in frame.messages where !merged.contains(where: { $0.id == message.id }) {
                        merged.append(message)
                    }
                    earlierMessages = merged
                }
            case "sendToPhone":
                if let item = try? JSONDecoder().decode(RemoteInboxItem.self, from: data) {
                    if let index = inbox.firstIndex(where: { $0.id == item.id }) {
                        inbox[index] = item
                    } else {
                        inbox.insert(item, at: 0)
                        if inbox.count > 50 { inbox = Array(inbox.prefix(50)) }
                    }
                    RemoteNotifications.postInbox(title: item.title,
                                                  body: item.text ?? item.url ?? "")
                    cache(inbox, key: "remote.cache.inbox")
                }
            case "notify":
                // Mac 侧主动通知（v0.8.38 批三）：审批 / 提问出现时推一帧。
                let notifyKind = root["kind"] as? String ?? ""
                let notifyID = root["id"] as? String
                let notifyTitle = root["text"] as? String ?? ""
                let notifyBody = root["body"] as? String ?? ""
                let notifySession = root["session"] as? String
                switch notifyKind {
                case "job":
                    if let notifyID {
                        RemoteNotifications.postJob(
                            id: notifyID, title: notifyTitle, body: notifyBody,
                            failed: root["flag"] as? Bool ?? false,
                            artifact: root["artifact"] as? String)
                        requestBackgroundJobs()
                    }
                case "approval":
                    if let notifyID {
                        RemoteNotifications.postApproval(
                            id: notifyID, title: notifyTitle, body: notifyBody,
                            session: notifySession)
                    }
                case "question":
                    if let notifyID {
                        RemoteNotifications.postQuestion(
                            id: notifyID, title: notifyTitle, body: notifyBody,
                            session: notifySession)
                    }
                default:
                    break
                }
            case "turnDone":
                // Remote 完成通知（0.6.8）：iOS 对前台 app 默认不展示本地通知，
                // 系统行为正好 = "页面在前台就不打扰"；后台/杀掉后由推送通道的
                // 缺位兜底（本地通知只在 app 活着时能收到，快照通道在线即触发）。
                let title = root["text"] as? String ?? "Conversation"
                let body = root["body"] as? String ?? ""
                RemoteNotifications.postTurnDone(title: title, body: body,
                                                 session: selectedSessionID)
            case "error":
                // Mac 端反馈（例如"没有活跃的 Agent 会话"）：独立横幅，不覆盖连接状态。
                if let message = root["message"] as? String, !message.isEmpty {
                    errorBanner = message
                }
            case "file-saved", "file-error":
                // 文件中转回执（v0.8.92 件 3）：Mac 落盘成功 / 拒收。
                // 与发图的回显同一位置进消息流。
                let name = root["name"] as? String ?? ""
                messages.append(ChatMessage(
                    id: "file-\(UUID().uuidString)", role: "assistant",
                    content: kind == "file-saved"
                        ? "📎 文件已保存到 Mac（\(name)）"
                        : "文件发送失败：\(root["message"] as? String ?? "未知原因")",
                    reasoning: nil, toolCalls: nil))
            default:
                break
            }
            return
        }
        guard let frame = try? JSONDecoder().decode(SnapshotFrame.self, from: data) else { return }
        messages = frame.messages
        if pendingEcho != nil { pendingEcho = nil }
        if pendingNewSession, let sid = frame.session, !sid.isEmpty {
            pendingNewSession = false
            selectedSessionID = sid
        }
        busy = frame.busy
        // 相同值不发布：避免每秒快照触发全 UI 重绘（Menu 打开时的闪动源）
        let newModel = frame.model ?? ""
        if agentModel != newModel { agentModel = newModel }
        let newContext = frame.contextPercent ?? 0
        if contextPercent != newContext { contextPercent = newContext }
        let newBudget = frame.contextBudget ?? 0
        if contextBudget != newBudget { contextBudget = newBudget }
        let newTrigger = frame.contextTriggerPercent ?? 0
        if contextTriggerPercent != newTrigger { contextTriggerPercent = newTrigger }
        let newQueue = frame.queueCount ?? 0
        if queueCount != newQueue { queueCount = newQueue }
        if elapsedSeconds != frame.elapsed { elapsedSeconds = frame.elapsed }
        // 人工介入 / 进度：相同值不发布（与上面同口径，防每秒快照触发全 UI 重绘）
        if approval != frame.approval { approval = frame.approval }
        if question != frame.question { question = frame.question }
        let newPlan = frame.plan ?? []
        if plan != newPlan { plan = newPlan }
        let newSubagents = frame.subagents ?? []
        if subagents != newSubagents { subagents = newSubagents }
        let newQueued = frame.queued ?? []
        if queued != newQueued { queued = newQueued }
        if contextLabel != frame.context { contextLabel = frame.context }
        let newFullAccess = frame.fullAccess ?? false
        if fullAccess != newFullAccess { fullAccess = newFullAccess }
        // 三档访问等级（v0.8.80 批 4）：快照优先；旧 Mac 没有该字段时由 fullAccess 推导。
        let newAccessLevel = frame.accessLevel ?? (newFullAccess ? 2 : 0)
        if accessLevel != newAccessLevel { accessLevel = newAccessLevel }
        let newCanRegenerate = frame.canRegenerate ?? false
        if canRegenerate != newCanRegenerate { canRegenerate = newCanRegenerate }
        let newQuickActions = frame.quickActions ?? []
        if quickActions != newQuickActions { quickActions = newQuickActions }
        let newPaused = frame.paused ?? false
        if paused != newPaused { paused = newPaused }
        // 停止生效 = Mac 不再忙
        if stopping, !busy { stopping = false }
        if tokens != frame.tokens { tokens = frame.tokens }
        if cost != frame.cost { cost = frame.cost }
        let newBoard = frame.board
        if board != newBoard { board = newBoard }
        // Mac 名字以快照为准（权威、改名也能跟上），并持久化——此前它只在配对
        // 响应里拿过一次，冷启动后为 nil，界面会显示成"未连接 Mac"。
        if let name = frame.desktop, !name.isEmpty, desktopName != name {
            desktopName = name
            defaults.set(name, forKey: "remote.desktopName")
        }
        let target = busy ? "Agent 工作中…" : (desktopOnline ? "已连接" : "Mac 离线")
        if connectionState != target { connectionState = target }
        if let data = try? JSONEncoder().encode(frame.messages) {
            defaults.set(data, forKey: "remote.messages")
        }
        defaults.set(busy, forKey: "remote.busy")
        if queuedOffline, !busy, desktopOnline {
            queuedOffline = false
            connectionState = "已连接"
        }
    }

    // MARK: - 上行（一律 REST push）

    /// 成功回执：顶部小横幅，2.5s 自动消失（v0.8.80 批 4）。
    func showNotice(_ message: String) {
        actionNotice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.actionNotice = nil
        }
    }

    private func pushFrame(_ dict: [String: Any], replace: Bool) {
        guard let sessionKeyB64, let desktopDeviceID,
              let payload = RemoteCrypto.innerFrame(dict, sessionKeyB64: sessionKeyB64) else { return }
        Task { [weak self] in
            guard let self,
                  let body = try? JSONEncoder().encode(PushBody(payload: payload, replace: replace)) else { return }
            let _: PushOK? = try? await self.authedSend(
                "POST", "/remote/push?role=controller&device=\(desktopDeviceID)",
                body: body)
        }
    }

    // MARK: - 整份产物下发（v0.8.93）

    @Published private(set) var artifactFileFrame: ArtifactPreviewFrame?
    private var artifactFileGeneration = 0

    /// 保存整份产物到手机：Mac 把文件本体经 blob 送达，这里解密、校验 SHA-256
    /// 后落到临时文件，交给系统的分享/存储面板。大文件要多等一会儿。
    func downloadArtifact(path: String) async throws -> URL {
        artifactFileFrame = nil
        let before = artifactFileGeneration
        pushFrame(["t": "artifactFile", "text": path], replace: false)
        for _ in 0..<240 {
            try? await Task.sleep(for: .milliseconds(500))
            if let frame = artifactFileFrame, artifactFileGeneration != before {
                if frame.ok != true { throw APIError.server(frame.error ?? "unknown") }
                return try await writeArtifactFile(frame)
            }
        }
        throw RemoteRequestTimeout()
    }

    private func writeArtifactFile(_ frame: ArtifactPreviewFrame) async throws -> URL {
        guard let blob = frame.blob, let sha256 = frame.sha256 else {
            throw APIError.server("服务器没有返回文件引用")
        }
        let token = try await currentToken()
        let ciphertext = try await API.download(baseURL, "/remote/blobs/\(blob)", token: token)
        guard let sessionKeyB64, let plain = RemoteCrypto.open(data: ciphertext, sessionKeyB64: sessionKeyB64) else {
            throw APIError.server("解密失败——请重新配对")
        }
        guard RemoteCrypto.sha256Hex(plain) == sha256 else { throw APIError.server("内容校验失败") }
        let _: API.Empty? = try? await API.send("DELETE", baseURL, "/remote/blobs/\(blob)", token: token)
        let name = (frame.name as NSString?)?.lastPathComponent ?? "artifact.bin"
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("\(UUID().uuidString)-\(name)")
        try plain.write(to: url)
        return url
    }

    // MARK: - 产物预览（v0.8.92 件 4）

    @Published private(set) var artifactPreviewFrame: ArtifactPreviewFrame?
    private var artifactPreviewGeneration = 0

    /// 产物预览：片段 / 视频首帧经 blob 取回并解密到临时文件；文件夹清单与 Office
    /// 文本直接在回帧里。Mac 转码时这一帧要等几秒到几十秒，所以等得比别的请求久。
    func previewArtifact(path: String) async throws -> RemoteArtifactPreviewResult {
        artifactPreviewFrame = nil
        let before = artifactPreviewGeneration
        pushFrame(["t": "artifactPreview", "text": path], replace: false)
        for _ in 0..<120 {
            try? await Task.sleep(for: .milliseconds(500))
            if let frame = artifactPreviewFrame, artifactPreviewGeneration != before {
                return try await materializePreview(frame)
            }
        }
        throw RemoteRequestTimeout()
    }

    private func materializePreview(_ frame: ArtifactPreviewFrame) async throws -> RemoteArtifactPreviewResult {
        if frame.ok != true {
            return RemoteArtifactPreviewResult(kind: "error", text: frame.error ?? "unknown", entries: [],
                                         truncated: false, fileURL: nil, mime: nil)
        }
        guard let blob = frame.blob, let sha256 = frame.sha256 else {
            return RemoteArtifactPreviewResult(kind: frame.preview ?? "none", text: frame.content,
                                         entries: frame.entries ?? [], truncated: frame.truncated ?? false,
                                         fileURL: nil, mime: frame.mime)
        }
        let token = try await currentToken()
        let ciphertext = try await API.download(baseURL, "/remote/blobs/\(blob)", token: token)
        guard let sessionKeyB64, let plain = RemoteCrypto.open(data: ciphertext, sessionKeyB64: sessionKeyB64) else {
            throw APIError.server("解密失败——请重新配对")
        }
        guard RemoteCrypto.sha256Hex(plain) == sha256 else {
            throw APIError.server("内容校验失败")
        }
        let mime = frame.mime ?? ""
        let ext = mime.hasPrefix("audio") ? "m4a" : (mime.hasPrefix("video") ? "mp4" : "jpg")
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("remote-preview-\(UUID().uuidString).\(ext)")
        try plain.write(to: url)
        // 取走即删；删不掉也只是 7 天后由服务器清理
        let _: API.Empty? = try? await API.send("DELETE", baseURL, "/remote/blobs/\(blob)", token: token)
        return RemoteArtifactPreviewResult(kind: frame.preview ?? "", text: nil, entries: [],
                                     truncated: false, fileURL: url, mime: frame.mime)
    }

    // MARK: - 对外动作

    /// 产物列表（v0.8.80 批 4）：**改走控制帧通道**。此前直连中继 `/artifacts`
    /// ——服务端没有该路由、信封也不同，产物屏在真机上根本不工作（S4）。
    func fetchArtifacts() async throws -> [RemoteArtifact] {
        let before = artifactsGeneration
        pushFrame(["t": "artifacts"], replace: false)
        for _ in 0..<50 {
            if artifactsGeneration != before { return artifacts }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw RemoteRequestTimeout()
    }

    /// 产物内容预览（v0.8.80 批 4）：同样走控制帧；文本 ≤256KB / 图片 ≤5MB
    /// 直接回内容，其余 error = "在 Mac 上打开"（Mac 端做安全白名单过滤）。
    func readArtifact(path: String) async throws -> RemoteArtifactContent {
        artifactRequestPath = path
        artifactContent = nil
        let before = artifactContentGeneration
        pushFrame(["t": "artifactRead", "text": path], replace: false)
        for _ in 0..<120 {
            if let content = artifactContent, artifactContentGeneration != before {
                return try await materializeArtifactContent(content)
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
        throw RemoteRequestTimeout()
    }

    /// 大负载走 blob（v0.8.93 件 1）：下载、解密、校验 SHA-256，取走后即删；
    /// 文本回 content、图片 / PDF 回本地 dataURI（视图层不用改）。
    private func materializeArtifactContent(_ content: RemoteArtifactContent) async throws -> RemoteArtifactContent {
        guard let blob = content.blob, let sha256 = content.sha256 else { return content }
        let token = try await currentToken()
        let ciphertext = try await API.download(baseURL, "/remote/blobs/\(blob)", token: token)
        guard let sessionKeyB64, let plain = RemoteCrypto.open(data: ciphertext, sessionKeyB64: sessionKeyB64) else {
            throw APIError.server("解密失败——请重新配对")
        }
        guard RemoteCrypto.sha256Hex(plain) == sha256 else {
            throw APIError.server("内容校验失败")
        }
        let _: API.Empty? = try? await API.send("DELETE", baseURL, "/remote/blobs/\(blob)", token: token)
        let mime = content.mime ?? ""
        if mime.hasPrefix("text/") {
            return RemoteArtifactContent(ok: true, mime: mime, sizeBytes: plain.count,
                                         content: String(data: plain, encoding: .utf8),
                                         dataURI: nil, error: nil, blob: nil, sha256: nil, truncated: false)
        }
        return RemoteArtifactContent(ok: true, mime: mime, sizeBytes: plain.count, content: nil,
                                     dataURI: "data:\(mime);base64,\(plain.base64EncodedString())",
                                     error: nil, blob: nil, sha256: nil, truncated: false)
    }

    // MARK: - 手机发图（v0.8.69 批 2）

    /// 单张图片分片上行：JPEG → base64 → 24KB 片逐帧 push（32KB 帧硬限；
    /// Mac 端按 id 聚齐落盘到 workspace/RemoteUploads/ 并写 system 备注，
    /// Agent 即可用 lookImage 处理）。返回错误文案（nil = 已发完）。
    func sendPhoto(imageData: Data, name: String) async -> String? {
        guard sessionKeyB64 != nil else { return "未与 Mac 配对" }
        guard desktopOnline else { return "Mac 离线——上线后再发" }
        guard !imageData.isEmpty else { return "图片数据为空" }
        // base64 是纯 ASCII：UTF-8 字节切片安全（String.Index 不必）。
        let payload = [UInt8](imageData.base64EncodedString().utf8)
        let chunkSize = 24_000
        let total = (payload.count + chunkSize - 1) / chunkSize
        let id = UUID().uuidString
        pushFrame(["t": "photo-start", "id": id, "total": total, "name": name],
                  replace: false)
        // 逐片发送：小间隔防服务器 240 次/分钟限流（一张图 ≤100 片，安全）。
        var sent = 0
        for (index, start) in stride(from: 0, to: payload.count, by: chunkSize).enumerated() {
            let end = min(start + chunkSize, payload.count)
            let chunk = String(decoding: payload[start..<end], as: UTF8.self)
            pushFrame(["t": "photo-chunk", "id": id, "idx": index,
                       "data": chunk],
                      replace: false)
            sent += 1
            if sent % 6 == 0 { try? await Task.sleep(nanoseconds: 250_000_000) }
        }
        return nil
    }

    // MARK: - 手机发文件（v0.8.92 件 3）

    /// 单份文件上限（明文）。服务端按密文限 100MB；手机端要把整个文件读进内存
    /// 加密再上传，峰值约为文件的三倍，所以收在 50MB。
    static let maxFileBytes = 50 * 1024 * 1024

    /// 原始字节上传 + 401 刷新重试（与 authedSend 同一套令牌逻辑）。
    private func authedSendRaw<Response: Codable>(
        _ method: String, _ path: String, body: Data
    ) async throws -> Response {
        let token = try await currentToken()
        do {
            return try await API.sendRaw(method, baseURL, path, body: body, token: token)
        } catch APIError.unauthorized {
            let fresh = try await forceRefresh()
            return try await API.sendRaw(method, baseURL, path, body: body, token: fresh)
        }
    }

    /// 发一份任意类型的文件：内容与清单（文件名 / MIME / 大小 / SHA-256）都用会话密钥
    /// 端到端加密，密文经服务器 blob 中转（服务器只见密文与大小），再推一帧 `file`
    /// 告诉 Mac 去取。**不要求 Mac 在线**：帧在信箱里留 24 小时、blob 留 7 天，Mac
    /// 上线后按列表补投。Mac 落盘成功回 `file-saved`，失败回 `file-error`（见分发处）。
    /// 返回错误文案（nil = 已上传并通知）。
    func sendFile(data: Data, name: String, mime: String) async -> String? {
        guard let sessionKeyB64, let desktopDeviceID else { return "未与 Mac 配对" }
        guard !data.isEmpty else { return "文件是空的" }
        guard data.count <= Self.maxFileBytes else { return "文件超过 50MB" }
        let sha = RemoteCrypto.sha256Hex(data)
        guard let ciphertext = RemoteCrypto.seal(data: data, sessionKeyB64: sessionKeyB64),
              let meta = RemoteCrypto.encryptedManifest(
                name: name, mime: mime, size: data.count, sha256: sha, sessionKeyB64: sessionKeyB64),
              // base64 的 + / = 必须转义后才能进查询参数
              let encodedMeta = meta.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return "加密失败" }
        let uploaded: BlobUploaded
        do {
            uploaded = try await authedSendRaw(
                "POST", "/remote/blobs?device=\(desktopDeviceID)&to=desktop&meta=\(encodedMeta)",
                body: ciphertext)
        } catch {
            return "文件上传失败：\(error.localizedDescription)"
        }
        pushFrame(["t": "file", "id": uploaded.id, "name": name, "mime": mime,
                   "size": data.count, "sha256": sha], replace: false)
        return nil
    }

    /// 压缩并发送：长边 ≤2048px、JPEG 质量 0.8（1-2MB 量级）。
    func sendPhoto(uiImage: UIImage, name: String) async -> String? {
        guard let data = uiImage.resizedForUpload().jpegData(compressionQuality: 0.8) else {
            return "图片编码失败"
        }
        return await sendPhoto(imageData: data, name: name)
    }

    func sendPrompt(_ text: String) {
        guard sessionKeyB64 != nil else { return }
        var dict: [String: Any] = ["t": "prompt", "text": text]
        if let selectedSessionID { dict["session"] = selectedSessionID }
        let offline = !desktopOnline
        if offline {
            // 发件箱（v0.8.38 批三）：Mac 离线时不推（推了也只能排在服务器、
            // 且本地看不到"待发"的确定性状态）；恢复连接后按加入顺序发。
            outbox.append(RemoteOutboxEntry(
                id: UUID(), text: text, session: selectedSessionID,
                at: Date().timeIntervalSince1970))
            cache(outbox, key: "remote.outbox")
        } else {
            pushFrame(dict, replace: false)
        }
        queuedOffline = offline
        // 即时回显：不等 Mac 快照，先让指令出现在对话里
        let echo = ChatMessage(id: "echo-\(UUID().uuidString)", role: "user",
                               content: text, reasoning: nil, toolCalls: nil)
        messages.append(echo)
        pendingEcho = echo
        connectionState = offline ? "已排队，Mac 上线后送达" : "Agent 工作中…"
    }

    /// Mac 恢复在线后按序发出积压消息（由 pull 循环触发，主 actor 上同步完成，
    /// 不会与新输入交错）。
    private func flushOutbox() {
        guard desktopOnline, !outbox.isEmpty else { return }
        let pending = outbox
        outbox = []
        cache(outbox, key: "remote.outbox")
        for entry in pending {
            var dict: [String: Any] = ["t": "prompt", "text": entry.text]
            if let session = entry.session { dict["session"] = session }
            pushFrame(dict, replace: false)
        }
        queuedOffline = false
        connectionState = "已连接"
    }

    /// 清空离线发件箱（设置页入口）。
    func clearOutbox() {
        outbox = []
        cache(outbox, key: "remote.outbox")
        queuedOffline = false
    }

    func sendCancel() {
        pushFrame(["t": "cancel"], replace: false)
        // 桌面 cancel() 会同时解除审批与提问的挂起——本地同步清空，
        // 不必等下一帧（用户点了"停止"就该立刻看到卡片消失）。
        approval = nil
        question = nil
        paused = false
        // Mac 确认（busy=false）之前一直显示"正在停止…"
        stopping = true
    }

    // MARK: - 人工介入 / 进度（上行，一律 REST push）

    /// 审批工具调用。`id` 必须来自快照——Mac 端会校验，防陈旧误批。
    func approve(id: String, decision: RemoteApprovalDecision) {
        pushFrame(["t": "approve", "id": id, "decision": decision.rawValue], replace: false)
        approval = nil
    }

    /// 回答 Agent 的反问。`id` 必须来自快照。
    func answer(id: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pushFrame(["t": "answer", "id": id, "text": trimmed], replace: false)
        question = nil
    }

    /// 重跑上一条用户消息。
    func regenerate() {
        pushFrame(["t": "regenerate"], replace: false)
    }

    /// 快捷动作（`key` 来自快照 `quickActions`）。
    func quickAction(key: String) {
        pushFrame(["t": "quickAction", "action": key], replace: false)
    }

    /// 移除队列里的某一条（本地乐观移除，Mac 处理后回推快照校正）。
    func removeQueued(id: String) {
        queued.removeAll { $0.id == id }
        pushFrame(["t": "removeQueued", "id": id], replace: false)
    }

    /// 清空排队消息。
    func clearQueued() {
        queued = []
        pushFrame(["t": "clearQueued"], replace: false)
    }

    // MARK: - 会话控制（上行；与桌面面板头部按钮同一语义）

    /// 清空当前对话 = 桌面面板的「新对话」：Mac 会先沉淀记忆摘要再清空。
    func clearConversation() {
        pushFrame(["t": "clear"], replace: false)
        // 本地先清（不等下一帧）：点了"新对话"就该立刻看到空对话
        messages = []
        earlierMessages = []
        hasMoreEarlier = false
        approval = nil
        question = nil
        plan = []
        subagents = []
        queued = []
        pendingEcho = nil
        canRegenerate = false
        queuedOffline = false
        tokens = nil
        cost = nil
        paused = false
    }

    /// 暂停回合（在下一个检查点前生效，即下一个模型调用/工具执行之前）。
    func pauseTurn() {
        pushFrame(["t": "pause"], replace: false)
        paused = true
    }

    func resumeTurn() {
        pushFrame(["t": "resume"], replace: false)
        paused = false
    }

    /// FULL ACCESS：所有工具免审批（**含任意代码执行**）。风险最高，UI 侧二次确认。
    func setFullAccess(_ on: Bool) {
        pushFrame(["t": "setFullAccess", "flag": on], replace: false)
        fullAccess = on
        accessLevel = on ? 2 : 0
    }

    /// 三档访问等级（v0.8.80 批 4）：0 确认 / 1 自动编辑 / 2 完全访问。
    func setAccessLevel(_ level: Int) {
        let clamped = min(max(level, 0), 2)
        pushFrame(["t": "setAccessLevel", "text": String(clamped)], replace: false)
        accessLevel = clamped
        fullAccess = clamped == 2
    }

    // MARK: - 只读信息（按需拉取；页面进入时请求一次 + 下拉刷新）

    func requestCapabilities() {
        pushFrame(["t": "clientCapabilities", "structuredApproval": true], replace: false)
        pushFrame(["t": "capabilities"], replace: false)
    }
    func requestStats() { pushFrame(["t": "stats"], replace: false) }
    func requestTrace() { pushFrame(["t": "trace"], replace: false) }
    func requestModels() { pushFrame(["t": "models"], replace: false) }
    func requestTasks() { pushFrame(["t": "tasks"], replace: false) }
    func requestNotificationPolicy() { pushFrame(["t": "notificationPolicy"], replace: false) }
    func requestDownloads() { pushFrame(["t": "downloads"], replace: false) }
    func requestBatchDownloads() { pushFrame(["t": "batchDownloads"], replace: false) }
    func requestDownloadHistory() { pushFrame(["t": "downloadHistory"], replace: false) }
    func requestTabs() { pushFrame(["t": "tabs"], replace: false) }
    /// 同步安全动作（v0.8.81 批 4）：retry / clearConflicts。
    func syncAction(_ action: String) {
        pushFrame(["t": "syncAction", "text": action], replace: false)
    }

    /// 处理一条同步冲突（v0.8.82）：useLocal=true 让 Mac 把本地版本再推一次。
    func resolveSyncConflict(id: String, useLocal: Bool) {
        pushFrame(["t": "syncConflict", "id": id, "flag": useLocal], replace: false)
    }
    func requestDoctor() { pushFrame(["t": "doctor"], replace: false) }
    func requestSyncHealth() { pushFrame(["t": "syncHealth"], replace: false) }
    func requestAdapters() { pushFrame(["t": "adapters"], replace: false) }

    /// 标签动作：select / close / move（move 需要目标窗口 id）。
    func tabAction(_ action: String, id: String, window: String? = nil) {
        var frame: [String: Any] = ["t": "tabAction", "action": action, "id": id]
        if let window { frame["window"] = window }
        pushFrame(frame, replace: false)
    }

    /// 不带标签 id 的标签动作（v0.8.81 批 4）：new / duplicate / toggleGroup。
    /// `text` = 新标签 URL 或组 id/组名。
    func tabAction(_ action: String, text: String) {
        pushFrame(["t": "tabAction", "action": action, "text": text], replace: false)
    }

    /// 批量下载动作：pause / resume / retryFailed / cancel（批次）；
    /// skip / retry（需要 itemID）。
    func batchAction(_ action: String, batchID: String, itemID: String? = nil) {
        var frame: [String: Any] = ["t": "batchAction", "action": action, "id": batchID]
        if let itemID { frame["itemID"] = itemID }
        pushFrame(frame, replace: false)
    }

    /// 手机发起批量下载（v0.8.81 批 4）：URL 列表 + 文件夹/并发/时段窗口。
    func startBatch(urls: [String], folder: String?, connections: Int?,
                    windowStart: String?, windowEnd: String?,
                    maxMinutes: Int, maxConcurrent: Int) {
        var spec: [String: Any] = [
            "urls": urls,
            "connections": connections ?? 0,
            "maxMinutes": maxMinutes,
            "maxConcurrent": maxConcurrent,
        ]
        if let folder, !folder.isEmpty { spec["folder"] = folder }
        if let windowStart, let windowEnd, !windowStart.isEmpty, !windowEnd.isEmpty {
            spec["windowStart"] = windowStart
            spec["windowEnd"] = windowEnd
        }
        guard let data = try? JSONSerialization.data(withJSONObject: spec),
              let body = String(data: data, encoding: .utf8) else { return }
        pushFrame(["t": "batchAction", "action": "start", "body": body], replace: false)
    }

    /// 适配器启停。
    func toggleAdapter(name: String, enabled: Bool) {
        pushFrame(["t": "toggleAdapter", "text": name, "flag": enabled], replace: false)
    }
    func downloadAction(id: String, action: String) { pushFrame(["t": "downloadAction", "id": id, "action": action], replace: false) }
    func requestRecentFiles() { pushFrame(["t": "recentFiles"], replace: false) }
    func openRecentFile(_ urlString: String) { pushFrame(["t": "openRecentFile", "id": urlString], replace: false) }
    func requestExcerpts() { pushFrame(["t": "excerpts"], replace: false) }

    /// 在 Mac 打开收件箱里的 URL/页面（v0.8.38）。
    func openOnMac(url: String) {
        pushFrame(["t": "openURL", "text": url], replace: false)
    }

    func clearInbox() { inbox = [] }
    func requestBriefs() { pushFrame(["t": "briefs"], replace: false) }
    // v0.8.20：手机发起下载 / 下载批量操作 / 归档会话（Mac 端命令对偶）。
    func startDownload(url: String) { pushFrame(["t": "startDownload", "text": url], replace: false) }
    func downloadsBulk(_ action: String) { pushFrame(["t": "downloadsBulk", "action": action], replace: false) }
    func requestArchivedSessions() { pushFrame(["t": "archivedSessions"], replace: false) }
    func restoreArchivedSession(file: String) {
        pushFrame(["t": "restoreArchivedSession", "id": file], replace: false)
    }
    func openExcerpt(_ source: String) { pushFrame(["t": "openExcerpt", "id": source], replace: false) }
    // v0.8.38 批二：书架 / 工具箱 / 工作区（Mac 按需回帧）。
    func requestBooks() { pushFrame(["t": "books"], replace: false) }
    /// 在 Mac 打开某本书；`chapter` 来自列表里的续读位置。
    /// 请求单本书的最近高亮/笔记（v0.8.64 批 4）。
    func requestBookHighlights(id: String) {
        bookHighlightsRequestID = id
        bookHighlights = []
        pushFrame(["t": "bookHighlights", "id": id], replace: false)
    }

    func openBook(id: String, chapter: Int? = nil) {
        var frame: [String: Any] = ["t": "bookOpen", "id": id]
        if let chapter { frame["chapter"] = chapter }
        pushFrame(frame, replace: false)
    }
    func requestToolboxCatalog() { pushFrame(["t": "toolboxCatalog"], replace: false) }
    /// 跑一个纯文本工具。`args` 的键必须与工具 spec 的参数名一致。
    func runToolboxTool(_ tool: String, args: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: args),
              let body = String(data: data, encoding: .utf8) else { return }
        toolboxResult = nil
        pushFrame(["t": "toolboxRun", "text": tool, "body": body], replace: false)
    }
    func requestWorkspaces() { pushFrame(["t": "workspaces"], replace: false) }
    func openWorkspace(id: String) {
        pushFrame(["t": "openWorkspace", "id": id], replace: false)
    }
    func requestBackgroundJobs() { pushFrame(["t": "backgroundJobs"], replace: false) }
    func requestJobDetail(id: String) {
        jobDetail = nil
        pushFrame(["t": "jobDetail", "id": id], replace: false)
    }
    func cancelJob(id: String) { pushFrame(["t": "cancelJob", "id": id], replace: false) }
    func retryJob(id: String) { pushFrame(["t": "retryJob", "id": id], replace: false) }
    func openJobArtifact(_ path: String) {
        pushFrame(["t": "openJobArtifact", "text": path], replace: false)
    }
    func setNightOwl(_ enabled: Bool) { pushFrame(["t": "setNightOwl", "flag": enabled], replace: false) }

    // MARK: 定时任务遥控（v0.8.11）

    func createTask(name: String, prompt: String, minutes: Int?, hour: Int?, minute: Int?) {
        var frame: [String: Any] = ["t": "createTask", "text": name, "body": prompt]
        if let minutes { frame["minutes"] = minutes }
        if let hour { frame["hour"] = hour }
        if let minute { frame["minute"] = minute }
        pushFrame(frame, replace: false)
    }

    func toggleTask(id: String) { pushFrame(["t": "toggleTask", "taskID": id], replace: false) }
    func removeTask(id: String) { pushFrame(["t": "removeTask", "taskID": id], replace: false) }
    // 任务编辑（v0.8.19）：Mac 端按任务名定位，prompt / 节奏可改。
    func updateTask(name: String, prompt: String, minutes: Int?, hour: Int?, minute: Int?) {
        var frame: [String: Any] = ["t": "updateTask", "text": name]
        if !prompt.isEmpty { frame["body"] = prompt }
        if let minutes { frame["minutes"] = minutes }
        if let hour { frame["hour"] = hour }
        if let minute { frame["minute"] = minute }
        pushFrame(frame, replace: false)
    }

    /// 切换服务档案 / 模型（`profile` 传 nil = 只改当前档案的模型）。
    /// 与桌面模型菜单同一落点：写的是 Mac 上的当前档案。
    func selectModel(_ model: String, profile: String? = nil) {
        var dict: [String: Any] = ["t": "setModel", "model": model]
        if let profile { dict["profile"] = profile }
        pushFrame(dict, replace: false)
    }

    /// 请求 Mac 的会话列表（聊天记录）。
    func requestSessions() {
        pushFrame(["t": "sessions"], replace: false)
    }

    /// 长会话分页（0.6.8）：把当前持有的最旧消息 id 发给 Mac，回包落在
    /// earlierMessages 侧缓冲。锚点优先取缓冲头（连续上翻），回退到快照头。
    func loadEarlier() {
        guard !loadingEarlier, let anchor = earlierMessages.first?.id ?? messages.first?.id else { return }
        loadingEarlier = true
        pushFrame(["t": "fetchEarlier", "session": selectedSessionID ?? "", "id": anchor],
                  replace: false)
        // 安全网：Mac 离线/丢帧时 6s 后放行，按钮不至于永久转圈
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            await MainActor.run { self?.loadingEarlier = false }
        }
    }

    /// 让 Mac 新建一个会话并切过去（列表页"+"按钮）。
    /// 乐观切换：不等 Mac 回帧，先进空聊天室（Mac 离线时该指令会在其上线后
    /// 补执行）；Mac 创建后的第一帧快照带 session 字段，据此锁定选中会话。
    func newSession() {
        pendingNewSession = true
        selectedSessionID = nil
        messages = []
        earlierMessages = []
        hasMoreEarlier = false
        busy = false
        queuedOffline = false
        connectionState = desktopOnline ? "已连接" : "Mac 离线"
        phase = .main
        pushFrame(["t": "newSession"], replace: false)
        scheduleSessionsRefresh()
    }

    /// 写操作（新建/删除/重命名）后等 Mac 处理完再刷列表。
    private func scheduleSessionsRefresh() {
        sessionsRefreshTask?.cancel()
        sessionsRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled, let self else { return }
            self.requestSessions()
        }
    }

    /// 删除会话（列表滑动删除）：本地即时移除 + 通知 Mac 删除落盘。
    func deleteSession(_ id: String) {
        sessions.removeAll { $0.id == id }
        if selectedSessionID == id {
            selectedSessionID = nil
            messages = []
        earlierMessages = []
        hasMoreEarlier = false
            pendingNewSession = false
        }
        pushFrame(["t": "deleteSession", "session": id], replace: false)
        scheduleSessionsRefresh()
    }

    /// 重命名会话（列表滑动/长按菜单）：本地即时改 + 通知 Mac 持久化。
    func renameSession(_ id: String, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = sessions.firstIndex(where: { $0.id == id }) {
            sessions[idx].label = trimmed
        }
        pushFrame(["t": "renameSession", "session": id, "text": String(trimmed.prefix(100))], replace: false)
        scheduleSessionsRefresh()
    }

    /// 打开某个会话（Mac 侧切换遥控目标并回推该会话快照）。
    func selectSession(_ id: String?) {
        pendingNewSession = false
        selectedSessionID = id
        messages = []
        earlierMessages = []
        hasMoreEarlier = false
        busy = false
        phase = .main
        var dict: [String: String] = ["t": "select"]
        if let id { dict["session"] = id }
        pushFrame(dict, replace: false)
        requestSync()
    }

    func requestSync() {
        guard sessionKeyB64 != nil else { return }
        pushFrame(["t": "sync"], replace: false)
    }

    /// 扫码登录 Mac：scan（置已扫码）+ confirm（为桌面签发 token）。
    /// 返回桌面名供 UI 确认弹窗展示。
    func qrLoginScanAndConfirm(ticket: String) async throws -> String {
        let token = try await currentToken()
        let scan: QrScanResp = try await API.send(
            "POST", baseURL, "/auth/qr/scan",
            body: try JSONEncoder().encode(QrTicketBody(ticket: ticket)), token: token)
        let _: PushOK = try await API.send(
            "POST", baseURL, "/auth/qr/confirm",
            body: try JSONEncoder().encode(QrTicketBody(ticket: ticket)), token: token)
        return scan.desktopName ?? "Mac"
    }

    /// 拉取 Agent 记忆（画像/事实/摘要；看板打开与下拉刷新时调）。
    func requestMemory() {
        guard sessionKeyB64 != nil else { return }
        pushFrame(["t": "getMemory"], replace: false)
    }

    /// 删除一条事实/摘要（rid 形如 "fact:<uuid>" / "summary:<uuid>"）。
    /// 本地乐观移除，Mac 删除后回推全量记忆帧校正。
    func deleteMemory(rid: String) {
        if let memory {
            var facts = memory.facts
            var summaries = memory.summaries
            facts.removeAll { "fact:\($0.id)" == rid }
            summaries.removeAll { "summary:\($0.id)" == rid }
            self.memory = AgentMemory(t: "memory", profileName: memory.profileName,
                                      profileLanguage: memory.profileLanguage,
                                      profileStyle: memory.profileStyle,
                                      profileCustom: memory.profileCustom,
                                      facts: facts, summaries: summaries)
        }
        pushFrame(["t": "deleteMemory", "id": rid], replace: false)
    }
}

/// 控制帧请求超时（Mac 离线/未回帧时给页面一个可展示的错误）。
struct RemoteRequestTimeout: LocalizedError {
    var errorDescription: String? { "Mac 没有回应——确认 Mac 端 Desire 在线后重试" }
}
