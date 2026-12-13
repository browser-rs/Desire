import Foundation

/// Risk classification for browser tools the AI agent can invoke.
///
/// The agent loop (`AgentSessionStore.processLoop`) checks each tool call's
/// risk before executing it. This is the human-in-the-loop gate that lets
/// the agent run autonomously for safe operations while pausing for user
/// consent before anything that changes browser/page state.
///
/// See `docs/ARCHITECTURE.md` (roadmap L3 stage 2 — AgentRuntime v2).
// nonisolated（v0.8.76 批 1）：分类只读三张常量表，回合推进度量与打转护栏在
// 后台/纯逻辑路径上也要查它——不跨线程可读的话，只能另抄一份表，必然漂移。
nonisolated enum ToolRisk: Int, Comparable {
    /// Read-only inspection. No observable change to the browser, page, or
    /// persisted data. Executed automatically without prompting the user.
    ///
    /// Examples: getPageText, screenshot, listTabs, extract.
    case readonly = 0

    /// Changes browser/page state but within the user's expected scope.
    /// Prompts the user once, with a "Always Allow" option that whitelists
    /// the tool for the rest of the session (persisted across launches).
    ///
    /// Examples: navigate, click, fill, addBookmark, toggleDarkMode.
    case sideEffect = 1

    /// Arbitrary code execution or other irreversibly destructive action.
    /// Prompts on EVERY call — "Always Allow" is never offered. This is the
    /// only tier that can bypass the whitelist.
    ///
    /// Currently only `executeJS` qualifies: it runs arbitrary JavaScript in
    /// the page and can do anything (exfiltrate data, modify the DOM in any
    /// way, trigger network requests as the user).
    case dangerous = 2

    static func < (lhs: ToolRisk, rhs: ToolRisk) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Maps a tool name (matching `AgentToolFunctionDef.name` /
    /// `BrowserToolProvider.toolDefs`) to its risk tier.
    ///
    /// Unknown tools default to `.sideEffect` — the conservative middle tier.
    /// We don't default to `.dangerous` (that would block legitimate new
    /// tools behind an un-whitelistable wall), and we don't default to
    /// `.readonly` (that would auto-run unknown side effects).
    static func classify(_ toolName: String) -> ToolRisk {
        // MCP tools are third-party capabilities. Their descriptions are
        // untrusted input and their side effects cannot be inferred from the
        // dynamic schema, so every call requires explicit approval.
        if toolName.hasPrefix("mcp_") {
            return MCPToolRiskRegistry.risk(for: toolName) ?? .dangerous
        }
        if readonlyTools.contains(toolName) { return .readonly }
        if dangerousTools.contains(toolName) { return .dangerous }
        return .sideEffect
    }

    /// Read-only tools. Kept as a Set for O(1) lookup; the exhaustive list
    /// mirrors every `case` in `BrowserToolProvider.execute` that only reads
    /// state or produces output without mutating anything.
    private static let readonlyTools: Set<String> = [
        // Page reading
        "getPageSnapshot", "getPageText", "getPageHTML", "getPageTitle", "getSelectedText",
        "readTab",
        "screenshot", "screenshotElement",
        // 整页长图落盘（v0.8.91）：只写产物文件、不碰页面状态——与 exportPageAsPDF 同族
        "screenshotFullPage",
        // pinImage / recordGIF（v0.8.91）有意**不**进只读集、走默认 sideEffect：贴图会在
        // 用户屏幕上弹窗，GIF 读屏幕内容（与 startRecording 同族），都该让用户看见一次。
        // Listing / inspection
        "listContainers", "listTabs", "listBookmarks", "getHistory", "searchHistory", "listPlugins",
        "listBlockedElements", "listTabGroups", "listQuickDials", "listDownloads",
        "listWorkflows",
        // 资源快照（v0.8.84 批 4）：只读各标签缓存的 DOM/长任务计数。此前漏定级、
        // 落进默认的 sideEffect——只读查询也要用户点一次审批（v0.8.91 E41 首跑抓到）。
        // releaseMemory 会真的挂起标签，仍走默认 sideEffect。
        "getTabResources",
        // Navigation that doesn't lose state (history traversal)
        "goBack", "goForward",
        // View toggles (reversible, local to current view)
        "toggleReaderMode", "zoomIn", "zoomOut", "resetZoom", "setZoom", "setSiteFont", "bilingualTranslate",
        // DOM inspection (read-only queries)
        "extract", "findElements", "getPageLinks",
        // Comment / chat structured extraction (read-only)
        "getComments", "getConversation", "getFormFields",
        // 表单填写先预览（v0.9.5）：只读采集 + 开审查 sheet；写入由用户点 Apply
        // （桥 apply 需 draft id + 指纹），模型无法直接改页面。
        "previewFormFill",
        // Media address extraction (read-only: network sniffer + DOM scan)
        "listPageVideos",
        // 批量读链接（v0.8.99）：只读网页。
        "readURLs",
        // 批量下载进度查询（只读；批量启动是有副作用工具，走默认 sideEffect）
        "listBatchDownloads",
        // 本地代理流量账本（v0.8.97）：只读；改网络条件/mock 是写操作。
        "trafficLog",
        // 后台任务（v0.8.39）：列表/详情只读；watch/cancel/retry 是写操作走默认 sideEffect
        "listBackgroundTasks", "backgroundTaskStatus", "listJobTemplates",
        "listJobChains",
        "imageInfo",
        // Deep page data extraction (read-only)
        "getTables", "getImages", "getPageMeta", "getElementHTML", "getNetworkLog",
        // Document reading & export (local OCR / PDF text layer / page→PDF writes a file only)
        "readPdf", "searchPdf", "ocrImage", "exportPageAsPDF", "exportPageAsWebArchive", "pdfPageScreenshot",
        "listFeeds", "readFeedArticles",
        // 演示文稿大纲读取（v0.8.26；纯读取，不写文件）
        "readPresentation",
        // 一体格式转换（写产物文件、不碰源与任何状态——与 exportPageAsPDF 同族）
        "convertDocument",
        // 文档/表格取文（本地解析：textutil 富文本、xlsx/csv 表格；不写任何状态）
        "readDocument", "readSpreadsheet",
        // 端上翻译（v0.8.87）：文本/文档只产生新内容或新产物，不改页面状态；
        // translatePage 改页面，走默认 sideEffect。
        "translateText", "translateDocument", "listTranslationJobs",
        // 运营工作台简报/周报（只读；promotionSave/Metrics/Lesson 写本地状态走默认 sideEffect）
        "promotionBrief", "promotionReport", "promotionPreflight",
        // Waiting / timing (pure observation)
        "waitForText", "waitForSelector", "waitForDownload",
        // Reading list inspection (add/cache stay side-effect)
        "listReadingList",
        // 归档会话查看（restoreArchivedSession 会替换窗口标签，走默认 sideEffect）
        "listArchivedSessions",
        // 页面监视查看（add/remove/check 是写操作/远端抓取，走默认 sideEffect）
        "listPageWatches",
        // readURL 有意不进只读集：带登录态的 GET 按 httpRequest 同族处理
        //（"抓远端内容"一律过一次审批，fullAccess 档无摩擦）。
        // Workspaces 查看（save/restore/delete 是写操作，走默认 sideEffect）
        "listWorkspaces",
        // Skills (read-only instruction loading)
        "useSkill", "listSkills", "purchaseHistory", "outboundHistory",
        // 按需加载工具定义（v0.8.76 批 5）：只改下一请求的工具集，不改任何外部状态
        "useTools",
        // 浏览器取地址（v0.8.77 批 4）：隐藏解析器加载页面并列出正片，不下载、不改状态
        "resolveVideos",
        // 下载方式探测（v0.8.77 批 6）：读播放列表、量开头几个分片的速度，落在临时目录里量完即删
        "probeDownload",
        // Scheduled task inspection (creation/cancel stays side-effect)
        "listScheduledTasks",
        // Workspace inspection (reads inside the sandboxed working directory)
        "readFile", "listDirectory",
        // Plan checklist (pure UI state)
        "updatePlan",
        // 计划模式（v0.9.20 ②-1）：只登记待批计划、不碰页面/文件——计划模式里
        // 唯一必须放行的"写"（真正的副作用在批准后的执行回合里）。
        "proposePlan",
        // Whiteboard (pure UI state — local render only)
        "whiteboard",
        // Waits for the user's answer; changes nothing
        "askUser",
        // Visual-only (temporary outline class, auto-removed)
        "highlight",
        // Waiting / timing
        "wait", "waitForElement", "findInPage",
        // Media (PiP is a local view action, reversible)
        "togglePictureInPicture",
        // 停止朗读永远安全（消音方向）；readAloud 本身走默认 sideEffect——
        // 它让设备出声，与 notify 同类。
        "stopSpeaking",
        // Past-conversation search / reading (local files, read-only)
        "searchConversations", "readConversation",
        // 研究来源汇总（当前页/标签/正文索引/历史/阅读列表/书签；只读）
        "researchSources",
        // 文档研究工作台（跨文档分段检索，只读）
        "researchDocuments",
        // Reads back an already-stored tool result (session memory, read-only)
        "getToolResult",
        // 讲解视频任务查询（v0.8.91 件 12）：只读本进程的任务台账；makeExplainer 写文件 +
        // 起后台任务，走默认 sideEffect。
        "explainerStatus",
        // Self-critique (one extra model call; changes nothing)
        "reflect",
    ]

    /// Tools that execute arbitrary code or are otherwise unbounded in
    /// effect. Every call requires explicit confirmation.
    private static let dangerousTools: Set<String> = [
        "executeJS", "runCommand", "runBackgroundCommand", "runJobTemplate",
        // 作业链续跑（v0.9.21 ④-1）：会重新起一个步骤，与起链同级。
        "resumeJobChain",
        // 凭据操作：填存档密码并（可选）提交登录——必须显式确认。
        "fillLogin",
        // 日历事件删除（v0.7.20）：**不可逆**且无 Always-Allow 可接受——
        // 每次调用都必须让用户看见对象摘要再点头（确定性"删错比删不掉更糟"）。
        "deleteCalendarEvent",
        // 出站发送（v0.9.12）：邮件永远需要显式确认，即使完全访问。
        "sendEmail",
    ]

    /// A short, human-readable label for this tier, shown in the approval UI.
    var displayName: String {
        switch self {
        case .readonly:   "Safe (read-only)"
        case .sideEffect: "Changes state"
        case .dangerous:  "Runs code"
        }
    }
}
