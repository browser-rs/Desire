import AppKit
import Combine
import Foundation
import LocalAuthentication
import Network
import OSLog
import Security

/// 云同步会话与编排（Store 层）：登录态（令牌存 Keychain）、每域拉取游标、
/// 变更驱动的近实时同步。策略：
/// - **push 走脏域门控**：源 store 的 objectWillChange → 标脏 → 5 秒防抖后
///   只上推脏域（`applyingRemote` 守卫保证远端合并回写不再标脏）；启动/登录
///   首轮全脏做全量对账；push 失败保留脏标记，退避重试（5s 翻倍至 5min 封顶）。
/// - **pull 始终游标增量**，每 5 分钟定时巡检 + 唤醒/联网恢复时补一轮。
/// - LWW 仲裁在服务端；单域失败不阻断其他域（结果见 domainStatus）。
///
/// **E2E 加密**：主密钥（256 位）只在客户端 Keychain，永不上传；每个域用
/// HKDF 派生独立密钥做 AES-256-GCM 载荷加密，client_id 用独立派生密钥做
/// HMAC（服务器只见不透明标签）。服务器另有密钥托管（密码包裹的 DEK）用于
/// 新设备恢复。见 SyncCrypto。
///
/// Keychain 读全部 `interactive: false`（LAContext interactionNotAllowed）——
/// 启动/回合中路径禁止触发隐窗授权（v0.3.14 教训，见 AGENTS）。
@MainActor
final class SyncStore: ObservableObject {

    enum AuthState: Equatable {
        case signedOut
        case signedIn(username: String)
    }

    /// 单域最近一次同步结果（设置页逐域展示）。
    enum DomainStatus: Equatable {
        case ok(Date)
        case failed(String)
    }

    @Published private(set) var authState: AuthState = .signedOut
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncAt: Date?
    /// 最近一次同步/登录失败的展示文本；成功后清空。只在**手动**同步失败时刷新
    /// （自动同步的失败落在 domainStatus 里，不拿后台网络抖动打扰用户）。
    @Published private(set) var lastError: String?
    private var lastAuthError: Error?
    /// 各域最近一次同步结果（ok 时间 / failed 文案）。
    @Published private(set) var domainStatus: [SyncDomain: DomainStatus] = [:]
    /// 结构化失败记录（v0.9.34 B-05）：仅内存态，成功即清；旧字段 domainStatus 保留。
    @Published private(set) var domainFailures: [SyncDomain: SyncFailureRecord] = [:]
    /// 冲突解决失败提示（v0.9.34 B-05）：有值时冲突面板保留行并显示。
    @Published private(set) var lastConflictResolutionError: String?
    /// 同步诊断（0.6.8 同步日志）：逐域累计推送条数 / 拉取条数 / LWW 冲突次数
    /// 与最近一次冲突（条目记号 = clientId 尾段 + 时间）。随 UserDefaults 持久化，
    /// 设置 → Sync 的诊断区块展示。
    @Published private(set) var diagnostics: [SyncDomain: SyncDomainDiag] = [:]
    /// 同步服务器地址（设置页/桥可改，立即生效）。
    @Published private(set) var serverBaseURL: String
    /// 服务端能力声明（v0.8.38 C9）：nil = 还没取到/旧服务端（按全支持处理）。
    /// 取到后，服务端不支持的域会跳过并标记"服务端需更新"，而不是每轮都
    /// 拿 404/422 把该域刷成失败。
    @Published private(set) var serverCapabilities: SyncServerCapabilities?
    @Published private(set) var unsupportedDomains: Set<SyncDomain> = []
    /// 用户选择的同步类目（缺省全开）。关闭 = 跳过该域 push/pull；
    /// 游标保留，重新打开后自动补齐关闭期间的增量；服务端数据不删。
    @Published private(set) var enabledDomains: [SyncDomain: Bool] = [:]
    /// E2E 主密钥是否已在 Keychain。没有密钥时同步被阻止（无法加解密）。
    @Published private(set) var hasSyncKey = false
    /// 旧安装的三条同步凭据尚未合并成 `sync-secrets-v1`。为 true 时**不自动
    /// 启动同步**——读取三条旧条目会为每条弹一次钥匙串授权。设置页提供显式
    /// "重新授权"按钮（读一次、写成单条目，之后每次升级最多只弹一次）。
    @Published private(set) var needsSecretMigration = false
    /// 密钥指纹（16 位 hex），设置页展示用于跨设备核对。
    @Published private(set) var syncKeyFingerprint: String?
    /// 当前待用的注册验证码（nil = 未加载/已消费）
    @Published private(set) var captcha: CaptchaInfo?

    /// 默认同步服务器（生产）。本地开发/测试用桥 `POST /sync/server` 钉回
    /// 本地实例（见 AGENTS 测试铁律：app 驱动的 E2E 前必须钉本地）。
    static let defaultServerBaseURL = "https://api.mankong.icu/v9"

    private let bookmarkStore: BookmarkStore
    private let quickDialStore: QuickDialStore
    private let readingListStore: ReadingListStore
    private let historyStore: HistoryStore
    private let shortcutStore: KeyboardShortcutStore
    private let settings: Settings
    private let agentPreferenceStore: AgentPreferenceStore
    /// 凭据域的源 store（v0.8.92 件 1）延迟取用：`PasswordStore` 的构造要枚举钥匙串
    /// 属性，不能因为注进来就进启动路径——只在对应域打开后才订阅它。
    private let passwordStoreProvider: () -> PasswordStore
    private var passwordStore: PasswordStore { passwordStoreProvider() }
    private var credentialObserversInstalled = false
    private let agentMemoryStore = AgentMemoryStore.shared
    private let promotionStore = PromotionStore.shared
    private let jobStore = JobStore.shared
    private let excerptStore = ExcerptStore.shared
    private let clipboardStore = ClipboardHistoryStore.shared
    private var syncTimer: Timer?
    private let defaults = AppPrefs.defaults

    // MARK: 变更驱动同步的状态

    /// 本地有未上推变更的域。源 store 的 objectWillChange 标脏；push 成功才清
    /// （collect 与清标记在同一个同步块里，网络期间的新变更会重新标脏，不丢）。
    private var dirtyDomains: Set<SyncDomain> = []
    /// 远端合并回写（push 胜者落地 / pull 合并 / 清 pending）期间的守卫：
    /// objectWillChange 在属性写**之前**同步触发，这段窗口内的通知不是本地变更。
    private var applyingRemote = false
    /// 防抖任务（nil = 无排程；同一窗口内的多次变更合并成一次同步）。
    private var changeSyncTask: Task<Void, Never>?
    /// 自动重试间隔：5s 起步，失败翻倍，封顶 300s（退化为定时器节奏）。
    private var changeSyncDelay: TimeInterval = changeDebounceSeconds
    /// 网络可达性（离线时自动同步静默跳过；手动照常执行并如实报错）。
    private var isOnline = true
    private var pathMonitor = NWPathMonitor()
    private var wakeObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    // 常量 nonisolated：默认参数值等非隔离上下文也要读（Swift 6 下是错误）。
    nonisolated static let changeDebounceSeconds: TimeInterval = 5
    nonisolated static let maxRetryDelaySeconds: TimeInterval = 300
    /// 服务端 push 单请求条数上限 500（MAX_PUSH_ITEMS），客户端分块留余量。
    nonisolated static let pushChunkSize = 400
    /// 服务端 pull 固定页大小（PULL_LIMIT，请求不带 limit 参数）。
    nonisolated static let pullPageSize = 1000

    // UserDefaults keys
    private let usernameKey = "sync.username"
    private let serverKey = "sync.serverBaseURL"
    private let deviceIDKey = "sync.deviceID"
    private let lastSyncKey = "sync.lastSyncAt"
    /// 归档历史解密缓存（本次运行内；退出/换账号清空）。
    private var archiveHistoryCache: [HistorySyncPayload]?
    // 设置 KV 域的 LWW 戳与"上次已知值"快照（本地变更靠 diff 检测）
    private let settingsStampsKey = "sync.settings.stamps"
    private let settingsSnapshotKey = "sync.settings.snapshot"

    // Keychain（service = bundle id）
    private let keychainService = "me.siwi.Desire"
    private let accessAccount = "sync-access-token"
    private let refreshAccount = "sync-refresh-token"
    private let masterKeyAccount = "sync-master-key"
    nonisolated static let keychainServiceName = "me.siwi.Desire"
    nonisolated static let accessAccountName = "sync-access-token"
    nonisolated static let refreshAccountName = "sync-refresh-token"
    nonisolated static let masterKeyAccountName = "sync-master-key"

    struct CaptchaInfo {
        let id: String
        let pngData: Data
        let devCode: String?
    }

    /// 定时巡检间隔(5 分钟):push 走脏域门控(变更后 5 秒级防抖),pull 始终游标
    /// 增量,定时轮只是其他设备变更的兜底拉取。
    private let syncInterval: TimeInterval = 300

    init(
        bookmarkStore: BookmarkStore,
        quickDialStore: QuickDialStore,
        readingListStore: ReadingListStore,
        historyStore: HistoryStore,
        shortcutStore: KeyboardShortcutStore,
        settings: Settings,
        agentPreferenceStore: AgentPreferenceStore,
        passwordStore: @escaping () -> PasswordStore
    ) {
        self.bookmarkStore = bookmarkStore
        self.quickDialStore = quickDialStore
        self.readingListStore = readingListStore
        self.historyStore = historyStore
        self.shortcutStore = shortcutStore
        self.settings = settings
        self.agentPreferenceStore = agentPreferenceStore
        self.passwordStoreProvider = passwordStore
        let storedServer = defaults.string(forKey: serverKey) ?? ""
        serverBaseURL = storedServer.isEmpty ? Self.defaultServerBaseURL : storedServer
        for domain in SyncDomain.allCases {
            // opt-in 默认关：浏览历史（高频日志型 + 隐私敏感）、白板（板属个人
            // 创作，默认仅本机）；凭据域（密码 / 支付卡）要先看一次性说明；技能目录
            // （v0.8.92 件 2）随计划默认关；其余域默认开
            let fallback = domain == .history || domain == .whiteboard || domain == .workspace
                || domain == .clipboard || domain == .feeds || domain == .agentSkills
                || SyncDomain.credentialDomains.contains(domain) ? false : true
            enabledDomains[domain] = defaults.object(forKey: enabledKey(domain)) as? Bool ?? fallback
        }
        // Keychain 三读移出主线程（同 AgentPreferenceStore：启动主线程的
        // SecItemCopyMatching 突发是首窗超预算的元凶之一）。authState 首帧
        // 保持 .signedOut，后台读完回主线程发布——真实消费（runSyncCycle）
        // 在启动后 3s 的 Task 里，晚于回填。
        let savedUsername = defaults.string(forKey: usernameKey)
        Task.detached(priority: .userInitiated) { [weak self] in
            // **只查属性、不取 data**（2026-10-22）：ACL 保护 data，读 data
            // 会为每条令牌弹一次授权（启动三条 = 三次）。存在性用属性查询；
            // 指纹在主密钥真正读到后再算（设置页显示"已配置/锁定"）。
            let hasAppVault = KeychainService.exists(account: AppSecretsVault.account,
                                                     service: Self.keychainServiceName)
            let hasMaster = hasAppVault || KeychainService.exists(account: Self.masterKeyAccountName, service: Self.keychainServiceName)
            let hasAccess = hasAppVault || KeychainService.exists(account: Self.accessAccountName, service: Self.keychainServiceName)
            let hasRefresh = hasAppVault || KeychainService.exists(account: Self.refreshAccountName, service: Self.keychainServiceName)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if hasMaster {
                    hasSyncKey = true
                }
                if let savedUsername, hasAccess || hasRefresh {
                    authState = .signedIn(username: savedUsername)
                    let hasVault = hasAppVault
                        || KeychainService.exists(account: SyncSecretBundle.account,
                                                  service: Self.keychainServiceName)
                    if hasVault {
                        startSyncInfrastructure()
                    } else {
                        // 旧安装：凭据还是三条独立条目。别自动读——每条都会
                        // 弹一次授权；等用户在同步设置里点"重新授权"。
                        needsSecretMigration = true
                    }
                }
            }
        }
        if ProcessInfo.processInfo.environment["DESIRE_SYNC_EARLY_START"] != nil {
            startSyncInfrastructure()
        }
        lastSyncAt = defaults.object(forKey: lastSyncKey) as? Date
        if let data = defaults.data(forKey: Self.conflictNotesKey),
           let decoded = try? JSONDecoder().decode([SyncConflictNote].self, from: data) {
            recentConflicts = decoded
        }
        if let data = defaults.data(forKey: Self.conflictAuditKey),
           let decoded = try? JSONDecoder().decode([SyncConflictAuditEntry].self, from: data) {
            conflictAudit = decoded
        }
        if let raw = defaults.data(forKey: Self.diagnosticsKey),
           let decoded = try? JSONDecoder().decode([String: SyncDomainDiag].self, from: raw) {
            diagnostics = Dictionary(uniqueKeysWithValues: decoded.compactMap { key, value in
                SyncDomain(rawValue: key).map { ($0, value) }
            })
        }
        // 变更驱动：源 store 一动就标脏 + 排防抖同步。注意 AgentPreferenceStore
        // 的任何变化（不只提示词）都会标脏 agentPrefs——多标无害（未变化的
        // collect 返回空、不产生 push），换来的是订阅层零特判。
        observeLocalChanges(bookmarkStore.objectWillChange, domain: .bookmarks)
        observeLocalChanges(quickDialStore.objectWillChange, domain: .quickDials)
        observeLocalChanges(readingListStore.objectWillChange, domain: .readingList)
        observeLocalChanges(shortcutStore.objectWillChange, domain: .keyboardShortcuts)
        observeLocalChanges(settings.objectWillChange, domain: .settings)
        observeLocalChanges(agentPreferenceStore.objectWillChange, domain: .agentPrefs)
        observeLocalChanges(agentMemoryStore.objectWillChange, domain: .agentMemory)
        observeLocalChanges(historyStore.objectWillChange, domain: .history)
        observeLocalChanges(WhiteboardStore.shared.objectWillChange, domain: .whiteboard)
        observeLocalChanges(WorkspaceStore.shared.objectWillChange, domain: .workspace)
        observeLocalChanges(promotionStore.objectWillChange, domain: .promotion)
        observeLocalChanges(jobStore.objectWillChange, domain: .jobs)
        observeLocalChanges(excerptStore.objectWillChange, domain: .excerpts)
        observeLocalChanges(clipboardStore.objectWillChange, domain: .clipboard)
        observeLocalChanges(EbookLibraryStore.shared.objectWillChange, domain: .ebooks)
        observeLocalChanges(FeedStore.shared.objectWillChange, domain: .feeds)
        observeLocalChanges(EbookSyncStore.shared.objectWillChange, domain: .ebooks)
        observeLocalChanges(ReadingStatsStore.shared.objectWillChange, domain: .ebooks)
    }

    private func observeLocalChanges(
        _ publisher: ObservableObjectPublisher, domain: SyncDomain
    ) {
        publisher
            .sink { [weak self] _ in self?.noteLocalChange(domain) }
            .store(in: &cancellables)
    }

    /// 凭据域的本地变更订阅（幂等）：任一凭据域打开后才装——第一次调用会构造
    /// `PasswordStore`（枚举钥匙串属性），所以不在 init 里做。启动时若已打开，
    /// 由 startSyncInfrastructure 补装。
    private func installCredentialObservers() {
        guard !credentialObserversInstalled else { return }
        credentialObserversInstalled = true
        observeLocalChanges(passwordStore.objectWillChange, domain: .passwords)
        observeLocalChanges(PaymentCardStore.shared.objectWillChange, domain: .paymentCards)
    }

    // MARK: - 变更驱动调度

    private func noteLocalChange(_ domain: SyncDomain) {
        guard !applyingRemote else { return }
        dirtyDomains.insert(domain)
        scheduleChangeSync()
    }

    /// 排一次防抖同步（已有排程则合并）。isSyncing 时不特殊处理：syncNow
    /// 会把这次调用转成"轮次结束后补排"，脏标记不会丢。
    private func scheduleChangeSync(after delay: TimeInterval = changeDebounceSeconds) {
        guard case .signedIn = authState, hasSyncKey,
              !needsSecretMigration, changeSyncTask == nil else { return }
        changeSyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self else { return }
            self.changeSyncTask = nil
            await self.syncNow(isAuto: true)
        }
    }

    /// 一轮结束后的收尾：还有脏域（轮次中途新变更 / push 失败）就再排一场；
    /// 失败场景指数退避，避免对挂掉的服务器 5 秒一撞。
    private func settleAutoFollowUp(hadFailure: Bool) {
        guard case .signedIn = authState, hasSyncKey,
              !needsSecretMigration, !dirtyDomains.isEmpty else { return }
        if hadFailure {
            changeSyncDelay = min(changeSyncDelay * 2, Self.maxRetryDelaySeconds)
            refreshNextRetryTimes()
        } else {
            changeSyncDelay = Self.changeDebounceSeconds
        }
        scheduleChangeSync(after: changeSyncDelay)
    }

    /// 自动重试下次时间只用于展示（不改变调度）；只有可自动重试的记录给时间。
    private func refreshNextRetryTimes() {
        let deadline = Date().addingTimeInterval(changeSyncDelay)
        for (domain, record) in domainFailures where record.retryable {
            domainFailures[domain] = record.withNextRetry(deadline)
        }
    }

    /// 给 UI/桥用的当前记录：待推标记/待删数是实时派生。
    func currentFailure(_ domain: SyncDomain) -> SyncFailureRecord? {
        guard let stored = domainFailures[domain] else { return nil }
        return stored.withPending(dirty: isDirty(domain),
                                  deletes: pendingTombstoneCounts[domain] ?? 0)
    }

    var failureCount: Int {
        SyncDomain.allCases.filter { isEnabled($0) && domainFailures[$0] != nil }.count
    }

    private func startNetworkMonitoring() {
        guard pathMonitor.pathUpdateHandler == nil else { return }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self, self.isOnline != online else { return }
                self.isOnline = online
                // 断网期间积压的本地变更，恢复联网立刻补推。
                if online { self.scheduleChangeSync() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "me.siwi.Desire.sync.path"))
    }

    /// 睡眠唤醒后补一轮（其他设备睡眠期间的下发 + 本机积压上推）。
    /// 延 10 秒等网络栈就绪；离线则由 isOnline 门控自然跳过。
    private func observeWake() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(10))
                await self?.syncNow(isAuto: true)
            }
        }
    }

    /// 桥/调试用：某域是否有未上推的本地变更。
    func isDirty(_ domain: SyncDomain) -> Bool {
        dirtyDomains.contains(domain)
    }

    // MARK: - 退出前补推（applicationShouldTerminate）

    /// 是否值得在退出前补推：已登录、有密钥、不在同步中、有脏域。
    /// 本次进程里退出前补推已经尝试过：再终止时不再等补推（成败都放行）。
    private(set) var quitFlushAttempted = false

    var needsQuitFlush: Bool {
        guard !quitFlushAttempted else { return false }
        guard case .signedIn = authState, hasSyncKey, !isSyncing else { return false }
        return !dirtyDomains.isEmpty
    }

    /// 退出前限时补推：**只 push 脏域、不 pull**（pull 对退出无意义且耗时），
    /// 单域失败互相不挡，全部 best-effort；推不上去的域放回脏集合（下次启动
    /// 启动首轮全量对账兜底）。无论成败 **5 秒内必回调 onDone**（应用必须退出）。
    func flushOnQuit(onDone: @escaping @MainActor () -> Void) {
        guard needsQuitFlush else { onDone(); return }
        quitFlushAttempted = true
        guard let master = masterKeyBase64 else { onDone(); return }
        let pending = domainAdapters.filter { isEnabled($0.domain) && dirtyDomains.contains($0.domain) }
        var finished = false
        func finish() {
            guard !finished else { return }
            finished = true
            onDone()
        }
        let deadlineTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            finish()
        }
        Task { @MainActor in
            defer { deadlineTask.cancel() }
            guard let token = try? await validAccessToken() else { finish(); return }
            for adapter in pending {
                guard !finished else { return }
                dirtyDomains.remove(adapter.domain)
                let items = adapter.collect(master)
                guard !items.isEmpty else { continue }
                do {
                    let results = try await pushChunked(domain: adapter.domain, items: items, token: token)
                    adapter.commit()
                    let winners = results.compactMap { $0.status == "conflict" ? $0.item : nil }
                    applyRemotely {
                        if !winners.isEmpty { adapter.apply(winners, master) }
                        adapter.clear(Set(results.map(\.clientId)), master)
                    }
                } catch {
                    dirtyDomains.insert(adapter.domain)
                }
            }
            finish()
        }
    }

    /// 服务器覆盖地址是否生效（内置默认地址不在界面露出）。
    var hasServerOverride: Bool {
        guard let stored = defaults.string(forKey: serverKey) else { return false }
        return !stored.isEmpty
    }

    /// 设置服务器覆盖地址：空 / 与内置默认相同 → 清除覆盖回内置
    /// （尾斜杠会造成 //auth/… 双斜杠，先归一）。
    func setServerBaseURL(_ url: String) {
        var trimmed = url.trimmingCharacters(in: .whitespaces)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.isEmpty || trimmed == Self.defaultServerBaseURL {
            defaults.removeObject(forKey: serverKey)
            serverBaseURL = Self.defaultServerBaseURL
            return
        }
        defaults.set(trimmed, forKey: serverKey)
        serverBaseURL = trimmed
    }

    // MARK: - 类目开关

    private func enabledKey(_ domain: SyncDomain) -> String {
        "sync.enabled.\(domain.rawValue)"
    }

    func isEnabled(_ domain: SyncDomain) -> Bool {
        enabledDomains[domain] ?? true
    }

    func setEnabled(_ domain: SyncDomain, _ enabled: Bool) {
        enabledDomains[domain] = enabled
        defaults.set(enabled, forKey: enabledKey(domain))
        if SyncDomain.credentialDomains.contains(domain) {
            if enabled {
                // 凭据域的源 store 此前可能没被订阅（关闭期间本地改动不会标脏）：
                // 打开时补装订阅并强制标脏一次，首轮把本机全部凭据上送。
                installCredentialObservers()
                dirtyDomains.insert(domain)
            }
        }
        // 重新打开：关闭期间积压的本地变更（脏标记一直在）即刻防抖补推，
        // 不等 5 分钟兜底轮。
        if enabled { scheduleChangeSync() }
    }

    // MARK: - E2E 主密钥

    private var masterKeyBase64: String? {
        keychainReadData(masterKeyAccount)?.base64EncodedString()
    }

    /// 拉取一张新的注册验证码（图片 + id；dev 环境附明文码）。
    func loadCaptcha() async {
        do {
            let resp = try await SyncAPIClient.captcha(baseURL: serverBaseURL)
            guard let data = Data(base64Encoded: resp.image) else {
                throw SyncAPIError.network(String(localized: "Sync server returned invalid data"))
            }
            captcha = CaptchaInfo(id: resp.captchaId, pngData: data, devCode: resp.code)
        } catch {
            captcha = nil
        }
    }

    // MARK: - 启动后的首次同步 + 定时器

    func startAutoSync() {
        // R2-24：未登录不启 Timer/网络监视/唤醒观察者（此前 signed-out 也全启，
        // 每 5min 空转一次 syncNow 仅 guard 返回）——登录成功（authenticate）时
        // 再启，logout 时停。
        guard case .signedIn = authState, hasSyncKey else { return }
        // 旧安装（凭据仍是三条独立条目）不自动同步：读三条 = 三次授权弹窗。
        // 设置页有显式"重新授权"入口；迁移后 app vault 存在，之后自动同步只读一条。
        let hasVault = KeychainService.exists(account: AppSecretsVault.account,
                                              service: Self.keychainServiceName)
            || KeychainService.exists(account: SyncSecretBundle.account,
                                      service: Self.keychainServiceName)
        guard hasVault else {
            needsSecretMigration = true
            return
        }
        startSyncInfrastructure()
        // 启动首轮全脏：对账本地未上推的变更（含上次会话遗留的 tombstone）。
        dirtyDomains = Set(SyncDomain.allCases)
        Task { @MainActor [weak self] in
            // Keychain 读取放后台（授权窗可能一直不渲染）；主线程只等结果，
            // 绝不在启动路径同步 SecItemCopyMatching。
            await AppSecretsVault.shared.preload()
            guard let self else { return }
            try? await Task.sleep(for: .seconds(3))
            await self.syncNow(isAuto: true)
        }
    }

    /// 把旧的三条同步凭据合并成单条目并恢复自动同步。**显式用户动作**：
    /// 读取旧条目会为每条弹一次 Keychain 授权（macOS 没有批量授权 API）；
    /// 迁移后每次升级最多只为这一条弹一次。
    func migrateSyncSecrets() async {
        guard case .signedIn = authState else { return }
        // 先让 app/sync vault 在后台读（可能弹一次授权）；legacy 三条是本函数
        // 接下来的显式同步读，用户已点"重新授权"，可以接受。
        await AppSecretsVault.shared.preload()
        let bundle = loadLegacySyncBundle()
        if bundle.master != nil { hasSyncKey = true }
        needsSecretMigration = false
        startSyncInfrastructure()
        dirtyDomains = Set(SyncDomain.allCases)
        await syncNow(isAuto: false)
    }

    /// 定时器 + 网络监视 + 唤醒观察者（幂等）。登录成功路径调用。
    private func startSyncInfrastructure() {
        // 启动时凭据域已是打开的：补装本地变更订阅（不在 init 里装，见该方法注释）。
        if SyncDomain.credentialDomains.contains(where: isEnabled) {
            installCredentialObservers()
        }
        if syncTimer == nil {
            syncTimer = Timer.scheduledTimer(withTimeInterval: syncInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    await self?.syncNow(isAuto: true)
                }
            }
        }
        startNetworkMonitoring()
        observeWake()
    }

    /// 登出时停掉全部自动同步设施。
    private func stopSyncInfrastructure() {
        syncTimer?.invalidate()
        syncTimer = nil
        pathMonitor.cancel()
        pathMonitor = NWPathMonitor()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
    }

    // MARK: - 登录 / 注册 / 退出

    func login(username: String, password: String) async throws {
        try await authenticate(username: username, password: password,
                               register: false, captchaCode: nil)
    }

    func register(username: String, password: String, captchaCode: String? = nil) async throws {
        try await authenticate(username: username, password: password,
                               register: true, captchaCode: captchaCode)
    }

    struct QRLoginSession {
        let ticket: String
        let qrPayload: String
    }

    /// 出票并渲染二维码 payload（{"v":1,"s":服务器,"ticket":…}）。
    ///
    /// 远程控制开着时**顺带带上配对信息**（`c`/`k`/`d`）：手机扫一次登录码就同时
    /// 完成"登录本机"与"配对远程控制"。缺失时手机只完成登录，仍需单独扫配对码
    /// ——会话密钥只在二维码里传（服务器读不到），所以必须由这里带出去。
    func qrLoginStart() async throws -> QRLoginSession {
        let resp = try await SyncAPIClient.qrCreate(
            baseURL: serverBaseURL, deviceID: deviceID,
            deviceName: Host.current().localizedName ?? "Mac")
        var dict: [String: Any] = ["v": 1, "s": serverBaseURL, "ticket": resp.ticket]
        if let pairing = await AppState.live?.remoteControlStore.pairingPayloadForLoginQR() {
            dict.merge(pairing) { _, new in new }
        }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return QRLoginSession(ticket: resp.ticket, qrPayload: String(data: data, encoding: .utf8) ?? "")
    }

    /// 轮询一次。返回 (status, pair, username)；status=2 且 pair 非空 = 本轮领到。
    func qrLoginPoll(ticket: String) async throws -> (status: Int, pair: SyncTokenPair?, username: String?) {
        let resp = try await SyncAPIClient.qrStatus(baseURL: serverBaseURL, ticket: ticket)
        var pair: SyncTokenPair?
        if let a = resp.accessToken, let r = resp.refreshToken {
            pair = SyncTokenPair(accessToken: a, refreshToken: r, expiresIn: 7200)
        }
        return (resp.status, pair, resp.username)
    }

    /// 扫码登录：用手机端确认后颁发的 token 对直接建立登录态。
    /// E2E 主密钥不经过扫码流（密码不出现在链路里）——本机 Keychain 已有
    /// 主密钥（此前用密码登录过）则同步照常；没有则 hasSyncKey 保持 false，
    /// 加密域同步会提示需要用密码登录一次完成托管恢复。
    func signInWithQR(pair: SyncTokenPair, username: String) async {
        storeTokens(pair)
        defaults.set(username, forKey: usernameKey)
        authState = .signedIn(username: username)
        lastError = nil
        if keychainReadData(masterKeyAccount) != nil {
            hasSyncKey = true
            syncKeyFingerprint = try? SyncCrypto.fingerprint(masterKeyBase64: masterKeyBase64 ?? "")
        }
        // 登录后首轮全脏：本地存量与服务器对账一遍
        dirtyDomains = Set(SyncDomain.allCases)
        await syncNow()
    }

    private func authenticate(
        username: String, password: String, register: Bool, captchaCode: String?
    ) async throws {
        let trimmed = username.trimmingCharacters(in: .whitespaces)
        var body = SyncAuthBody(
            username: trimmed,
            password: password,
            nickname: nil,
            device: deviceBody()
        )
        var pair: SyncTokenPair?
        // 注册:验证码可能过期(5 分钟 TTL)/被消费 → 失败后换新码重试一次
        for attempt in 0...(register ? 1 : 0) {
            if register {
                if captcha == nil || attempt > 0 { await loadCaptcha() }
                guard let cap = captcha else {
                    throw SyncAPIError.server(String(localized: "Failed to load the verification code"))
                }
                body.captchaId = cap.id
                body.captchaCode = captchaCode ?? cap.devCode
            }
            do {
                if register {
                    pair = try await SyncAPIClient.register(baseURL: serverBaseURL, body: body)
                } else {
                    pair = try await SyncAPIClient.login(baseURL: serverBaseURL, body: body)
                }
                break
            } catch let err as SyncAPIError {
                // 401 = 验证码/凭据类失败:换一张新验证码重试一次(第二次仍失败则抛出)
                guard attempt == 0, case .unauthorized = err else { throw err }
                captcha = nil
            }
        }
        guard let pair else {
            throw lastAuthError ?? SyncAPIError.server(String(localized: "Sync session expired"))
        }
        storeTokens(pair)
        defaults.set(trimmed, forKey: usernameKey)
        authState = .signedIn(username: trimmed)
        lastError = nil
        // E2E 密钥生命周期(密码仍在作用域):注册 = 首次托管;登录 = 从托管恢复
        try await restoreOrEscrowDEK(password: password)
        // 登录/注册后首轮全脏:本地存量(含换账号场景)全部与服务器对账一遍
        dirtyDomains = Set(SyncDomain.allCases)
        await syncNow()
    }

    /// E2E 密钥生命周期核心(登录/注册成功后调用,密码在作用域内):
    /// - 服务器已有托管 → 用密码解包恢复 DEK(服务器为权威,覆盖本机旧值);
    /// - 无托管(首台设备/旧版升级) → 用本机 DEK(无则新生成)包裹上报;
    /// - 解包失败(托管损坏/密码在别处被改后数据未轮换) → 明确抛错,同步阻止。
    private func restoreOrEscrowDEK(password: String) async throws {
        let escrow = try await SyncAPIClient.keyEscrow(
            baseURL: serverBaseURL, accessToken: validAccessToken())
        if let salt = escrow.kdfSalt, !salt.isEmpty,
           let wrapped = escrow.wrappedDek, !wrapped.isEmpty {
            let restored = try SyncCrypto.unwrapDEK(wrapped, password: password, saltBase64: salt)
            guard let data = Data(base64Encoded: restored) else {
                throw SyncCrypto.CryptoError.invalidKeyFormat
            }
            keychainWrite(data, account: masterKeyAccount)
            hasSyncKey = true
            syncKeyFingerprint = try SyncCrypto.fingerprint(masterKeyBase64: restored)
            return
        }
        // 首台设备:沿用本机已有 DEK(兼容旧版加密数据),没有则新生成
        let dek: String
        if let existing = masterKeyBase64, SyncCrypto.isValidMasterKeyBase64(existing) {
            dek = existing
        } else {
            dek = SyncCrypto.generateMasterKey()
        }
        let salt = SyncCrypto.generateSalt()
        let wrapped = try SyncCrypto.wrapDEK(dekBase64: dek, password: password, saltBase64: salt)
        let check = try SyncCrypto.keyCheckHex(masterKeyBase64: dek)
        try await SyncAPIClient.setKeyEscrow(
            baseURL: serverBaseURL, accessToken: validAccessToken(),
            body: SyncEscrowBody(kdfSalt: salt, wrappedDek: wrapped, keyCheck: check))
        keychainWrite(Data(base64Encoded: dek)!, account: masterKeyAccount)
        hasSyncKey = true
        syncKeyFingerprint = try SyncCrypto.fingerprint(masterKeyBase64: dek)
    }

    func logout() {
        // 通知服务端注销（v0.8.80 批 7）：keychain 非交互读，不再依赖 vault 是否
        // 已加载——此前冷启动直接登出会漏掉服务端吊销，refresh token 活满 14 天。
        if let refresh = keychainReadString(refreshAccount), !refresh.isEmpty {
            let base = serverBaseURL
            Task.detached {
                _ = try? await SyncAPIClient.logout(baseURL: base, refreshToken: refresh)
            }
        }
        keychainDelete(accessAccount)
        keychainDelete(refreshAccount)
        defaults.removeObject(forKey: usernameKey)
        clearSyncState()
        authState = .signedOut
        lastError = nil
        dirtyDomains = []
        domainStatus = [:]
        domainFailures = [:]
        lastConflictResolutionError = nil
        changeSyncTask?.cancel()
        changeSyncTask = nil
        changeSyncDelay = Self.changeDebounceSeconds
    }

    /// 清空账号相关的本地同步状态。游标是**按账号语义**存的（每设备每域的
    /// 拉取位置）——换账号登录若沿用旧账号游标，旧游标之后的增量对新账号
    /// 永久丢失。清掉后重新登录走全量 pull，即"以本机现状 + 服务端全量重建"。
    /// settings 的戳/快照同理清空：新账号首轮 sync 会以本机当前值全量上推。
    /// **主密钥保留**（在 Keychain,属设备而非账号）。
    private func clearSyncState() {
        for domain in SyncDomain.allCases {
            defaults.removeObject(forKey: cursorKey(domain))
        }
        defaults.removeObject(forKey: settingsStampsKey)
        defaults.removeObject(forKey: settingsSnapshotKey)
        archiveHistoryCache = nil
    }

    // MARK: - 归档历史检索（v0.7.25）
    // 服务端存的是密文（E2E）——服务端无法做全文检索。做法：登录且有主密钥时，
    // 从 since=nil **全量拉取**历史域（分页有上限）→ 本地解密 → 过滤；
    // 结果缓存本次运行内（退出登录/换账号清空）。返回 Hits（同 URL 去重）。

    enum HistorySearchError: LocalizedError {
        case signedOut
        case noKey
        var errorDescription: String? {
            switch self {
            case .signedOut:
                String(localized: "Sync is not signed in — archived history is unavailable.")
            case .noKey:
                String(localized: "Sync key is missing — cannot decrypt archived history.")
            }
        }
    }

    func searchArchivedHistory(query: String, limit: Int = 50,
                               maxPages: Int = 20) async throws -> [HistoryArchiveSearch.Hit] {
        guard authState != .signedOut else { throw HistorySearchError.signedOut }
        guard let master = masterKeyBase64 else { throw HistorySearchError.noKey }
        if archiveHistoryCache == nil {
            let token = try await validAccessToken()
            var since: String?
            var sinceID: Int64?
            var collected: [HistorySyncPayload] = []
            var pages = 0
            var seenCursor: String?
            while pages < max(1, maxPages) {
                pages += 1
                let response: SyncPullResponse<SyncEncryptedPayload> = try await SyncAPIClient.pull(
                    baseURL: serverBaseURL, domain: wireName(.history),
                    since: since, sinceID: sinceID, deviceID: nil, accessToken: token)
                if response.items.isEmpty { break }
                let decrypted = decryptItems(response.items, domain: .history, master: master,
                                             as: HistorySyncPayload.self) { item, payload in
                    SyncWireItem<HistorySyncPayload>(
                        clientId: payload.id.uuidString,
                        clientUpdatedAt: item.clientUpdatedAt,
                        deleted: item.deleted, payload: payload, updatedAt: item.updatedAt)
                }
                collected.append(contentsOf: decrypted.compactMap(\.payload))
                if let last = response.items.last {
                    let cursor = "\(last.updatedAt ?? "")|\(last.id ?? 0)"
                    if cursor == seenCursor { break }
                    seenCursor = cursor
                    since = last.updatedAt
                    sinceID = last.id
                }
                if response.items.count < Self.pullPageSize { break }
            }
            archiveHistoryCache = collected
        }
        return HistoryArchiveSearch.match(archiveHistoryCache ?? [],
                                          query: query, limit: limit)
    }

    /// 修改密码（登录态）。成功后现有令牌仍有效，无需重新登录。
    func changePassword(current: String, new: String) async throws {
        guard case .signedIn = authState else {
            throw SyncAPIError.unauthorized(message: nil)
        }
        let trimmedNew = new.trimmingCharacters(in: .whitespaces)
        let hasLetter = trimmedNew.contains(where: { $0.isLetter })
        let hasDigit = trimmedNew.contains(where: { $0.isNumber })
        guard trimmedNew.count >= 8, trimmedNew.count <= 72, hasLetter, hasDigit else {
            throw SyncAPIError.server(String(localized: "Password must be 8-72 characters and include letters and numbers"))
        }
        // E2E 换包:同一个 DEK 用新密码重新包裹,既有密文保持可解
        let dek = masterKeyBase64
        guard let dek, SyncCrypto.isValidMasterKeyBase64(dek) else {
            throw SyncCrypto.CryptoError.invalidKeyFormat
        }
        let newSalt = SyncCrypto.generateSalt()
        let wrapped = try SyncCrypto.wrapDEK(dekBase64: dek, password: trimmedNew,
                                             saltBase64: newSalt)
        try await SyncAPIClient.changePassword(
            baseURL: serverBaseURL,
            accessToken: validAccessToken(),
            body: SetPasswordReq(oldPassword: current, newPassword: trimmedNew,
                                 newKdfSalt: newSalt, newWrappedDek: wrapped)
        )
    }

    // MARK: - 同步

    /// 各域 push（仅脏域）+ pull（全部启用域）。已登录、有密钥且空闲才执行；
    /// 401 时刷新令牌并整体重试一次。isAuto = 定时/防抖/唤醒触发的后台轮次：
    /// 离线静默跳过，失败只落 domainStatus；手动失败才刷新全局 lastError。
    func syncNow(isAuto: Bool = false) async {
        await performSync(isAuto: isAuto, only: nil)
    }

    /// 手动逐域重试（v0.9.34 B-05）：只走该域现有同步路径，不清本地改动，
    /// 不自动处理冲突/登录/密钥/服务端版本问题。返回 nil 表示已尝试。
    @discardableResult
    func retry(domain: SyncDomain) async -> SyncFailureCore.RetryRejection? {
        let signedIn: Bool = {
            if case .signedIn = authState { return true }
            return false
        }()
        let rejection = SyncFailureCore.retryRejection(
            signedIn: signedIn, enabled: isEnabled(domain), syncing: isSyncing,
            failure: currentFailure(domain), isDirty: isDirty(domain),
            pendingDeletes: pendingTombstoneCounts[domain] ?? 0)
        if let rejection { return rejection }
        if needsSecretMigration || AppSecretsVault.shared.isLoading || !hasSyncKey {
            return .retryNotApplicable
        }
        await performSync(isAuto: false, only: [domain])
        return nil
    }

    private func failureRecord(domain: SyncDomain, error: Error,
                               stage: SyncFailureCore.Stage,
                               sessionExpired: Bool = false) -> SyncFailureRecord {
        let input = Self.failureInput(for: error, stage: stage,
                                      sessionExpired: sessionExpired)
        let classified = SyncFailureCore.classify(input)
        let previous = domainFailures[domain]
        let attempts = (previous?.attempts ?? 0) + 1
        return SyncFailureRecord(
            kind: classified.kind,
            rawMessage: error.localizedDescription,
            at: Date(),
            retryable: classified.autoRetry,
            canRetryNow: classified.canRetryNow,
            action: classified.action,
            attempts: attempts,
            nextRetryAt: nil,
            pendingDirty: isDirty(domain),
            pendingDeletes: pendingTombstoneCounts[domain] ?? 0)
    }

    nonisolated static func failureInput(for error: Error,
                                         stage: SyncFailureCore.Stage,
                                         sessionExpired: Bool = false) -> SyncFailureCore.Input {
        if let api = error as? SyncAPIError {
            switch api {
            case .unauthorized:
                return SyncFailureCore.Input(stage: .auth, httpStatus: 401,
                                             isSessionExpired: true)
            case .classified(_, let details):
                return SyncFailureCore.Input(
                    stage: stage, httpStatus: details.httpStatus,
                    serverCode: details.serverCode, urlErrorCode: details.urlErrorCode,
                    isDecodingFailure: details.isDecodingFailure,
                    isSessionExpired: sessionExpired)
            case .server, .network:
                return SyncFailureCore.Input(stage: stage,
                                             isSessionExpired: sessionExpired)
            }
        }
        if error is DecodingError {
            return SyncFailureCore.Input(stage: stage, isDecodingFailure: true)
        }
        if error is SyncCrypto.CryptoError {
            return SyncFailureCore.Input(stage: .decrypt, isVaultUnreadable: true)
        }
        if let urlError = error as? URLError {
            return SyncFailureCore.Input(stage: stage,
                                         urlErrorCode: urlError.code.rawValue)
        }
        return SyncFailureCore.Input(stage: stage,
                                     isSessionExpired: sessionExpired)
    }

    private func recordFailure(domain: SyncDomain, error: Error,
                               stage: SyncFailureCore.Stage = .push,
                               sessionExpired: Bool = false) {
        domainFailures[domain] = failureRecord(
            domain: domain, error: error, stage: stage,
            sessionExpired: sessionExpired)
    }

    private func performSync(isAuto: Bool, only: Set<SyncDomain>?) async {
        if isSyncing {
            // 正在跑的轮次收集不到这批变更——结束后补排一场（见 settleAutoFollowUp）。
            scheduleChangeSync()
            return
        }
        guard case .signedIn = authState else { return }
        guard hasSyncKey else {
            if !isAuto {
                lastError = String(localized: "Set a sync key first — sync stays local until then.")
            }
            return
        }
        // 迁移前不跑同步：凭证还在旧三条里，读它们会逐条弹授权。
        // 设置页的"重新授权"负责迁移；迁移完成后本标志为 false。
        guard !needsSecretMigration else {
            if !isAuto {
                lastError = String(localized: "Re-authorize sync in Settings to resume.")
            }
            return
        }
        // 启动 preload 还在等 Keychain 授权：别在主线程同步读，也别把
        // "授权中"当成同步失败刷屏；等 preload 完成后下一轮/手动再跑。
        if AppSecretsVault.shared.isLoading {
            if !isAuto {
                lastError = String(localized: "Waiting for keychain authorization…")
            }
            return
        }
        if isAuto && !isOnline { return }
        isSyncing = true
        defer { isSyncing = false }
        var outcome = SyncCycleOutcome()
        do {
            outcome = try await runSyncCycle(only: only)
        } catch SyncAPIError.unauthorized {
            // access 过期：强制刷新后整体重试一次
            keychainDelete(accessAccount)
            do {
                _ = try await validAccessToken()
                outcome = try await runSyncCycle(only: only)
            } catch let refreshError as SyncAPIError {
                if case .unauthorized = refreshError {
                    // refresh 也被服务端拒绝（吊销/轮换丢失/服务端换密钥）：
                    // 会话已死——干净登出并给出明确指引，不再每轮空转报 401。
                    let authError = SyncAPIError.unauthorized(
                        message: String(localized: "Sync session expired — please sign in again."))
                    outcome = failAllEnabledDomains(authError, stage: .auth,
                                                    sessionExpired: true, record: false)
                    handleSessionExpired()
                } else {
                    outcome = failAllEnabledDomains(refreshError, stage: .auth)
                }
            } catch {
                outcome = failAllEnabledDomains(error, stage: .auth)
            }
        } catch {
            outcome = failAllEnabledDomains(error, stage: only == nil ? .push : .push)
        }
        if outcome.hasFailure {
            if !isAuto { lastError = outcome.errorText() }
        } else {
            lastError = nil
        }
        if outcome.anySuccess {
            lastSyncAt = Date()
            defaults.set(lastSyncAt, forKey: lastSyncKey)
        }
        settleAutoFollowUp(hadFailure: outcome.hasFailure)
    }

    /// 令牌/主密钥级失败（影响所有启用域）：全部启用域记失败，汇总口径统一。
    private func failAllEnabledDomains(_ message: String) -> SyncCycleOutcome {
        failAllEnabledDomains(SyncAPIError.server(message), stage: .push, record: false)
    }

    private func failAllEnabledDomains(_ error: Error,
                                       stage: SyncFailureCore.Stage = .push,
                                       sessionExpired: Bool = false,
                                       record: Bool = true) -> SyncCycleOutcome {
        var outcome = SyncCycleOutcome()
        let message = error.localizedDescription
        for adapter in domainAdapters where isEnabled(adapter.domain) {
            outcome.failed[adapter.domain] = message
            domainStatus[adapter.domain] = .failed(message)
            if record {
                recordFailure(domain: adapter.domain, error: error,
                              stage: stage, sessionExpired: sessionExpired)
            }
        }
        return outcome
    }

    /// refresh 令牌被服务端拒绝（吊销/轮换丢失/服务端换 JWT 密钥）：
    /// 清干净本地会话回到未登录态。主密钥保留（设备所有），重新登录即自动恢复；
    /// 游标/戳按账号语义清空，重登走全量对账（与 logout 同口径）。
    private func handleSessionExpired() {
        keychainDelete(accessAccount)
        keychainDelete(refreshAccount)
        defaults.removeObject(forKey: usernameKey)
        clearSyncState()
        authState = .signedOut
        domainStatus = [:]
        domainFailures = [:]
        changeSyncTask?.cancel()
        changeSyncTask = nil
        changeSyncDelay = Self.changeDebounceSeconds
        lastError = String(localized: "Sync session expired — please sign in again.")
        // 静默断联事故的补救（v0.7.24）：此前只写 lastError，用户不看设置页
        // 就完全不知道同步停了（本机曾断联 11 天）。一次性 routine 通知；
        // authState 已回未登录态，后续自动同步停摆，不会重复打扰。
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Sync signed out"),
            body: String(localized: "The server rejected this Mac's session. Sign in again in Settings → Sync to resume. Your data and key are safe."),
            tier: .routine)
    }

    /// 单域适配器：collect 本机状态（加密）→ push → 冲突胜者落地 → 清已裁决
    /// tombstone → 游标增量 pull → 合并回写。**新增域 = 在 domainAdapters 加一行
    /// + init 里订阅源 store**（observeLocalChanges），脏标记/防抖/隔离自动生效。
    private struct DomainAdapter {
        let domain: SyncDomain
        let collect: (String) -> [SyncWireItem<SyncEncryptedPayload>]
        let apply: ([SyncWireItem<SyncEncryptedPayload>], String) -> Void
        let clear: (Set<String>, String) -> Void
        /// push 全部成功后调用（settings/agentPrefs 用它把"待生效快照"落盘；
        /// 收集时先攒着，push 失败就不落，下轮以更新戳重推）。
        let commit: () -> Void

        init(
            domain: SyncDomain,
            collect: @escaping (String) -> [SyncWireItem<SyncEncryptedPayload>],
            apply: @escaping ([SyncWireItem<SyncEncryptedPayload>], String) -> Void,
            clear: @escaping (Set<String>, String) -> Void,
            commit: (() -> Void)? = nil
        ) {
            self.domain = domain
            self.collect = collect
            self.apply = apply
            self.clear = clear
            self.commit = commit ?? {}
        }
    }

    private var domainAdapters: [DomainAdapter] {
        [
            DomainAdapter(domain: .bookmarks, collect: collectBookmarks, apply: applyBookmarks, clear: clearBookmarksPending),
            DomainAdapter(domain: .quickDials, collect: collectQuickDials, apply: applyQuickDials, clear: clearQuickDialsPending),
            DomainAdapter(domain: .readingList, collect: collectReadingList, apply: applyReadingList, clear: clearReadingListPending),
            DomainAdapter(domain: .keyboardShortcuts, collect: collectShortcuts, apply: applyShortcuts, clear: { _, _ in }),
            DomainAdapter(domain: .settings, collect: collectSettings, apply: applySettings, clear: { _, _ in },
                          commit: { self.commitSettingsSnapshot() }),
            DomainAdapter(domain: .agentMemory, collect: collectAgentMemory, apply: applyAgentMemory, clear: clearAgentMemoryPending),
            DomainAdapter(domain: .promotion, collect: collectPromotion, apply: applyPromotion, clear: clearPromotionPending),
            DomainAdapter(domain: .jobs, collect: collectJobs, apply: applyJobs, clear: clearJobsPending),
            DomainAdapter(domain: .excerpts, collect: collectExcerpts, apply: applyExcerpts, clear: clearExcerptsPending),
            DomainAdapter(domain: .clipboard, collect: collectClipboard, apply: applyClipboard, clear: clearClipboardPending),
            DomainAdapter(domain: .agentPrefs, collect: collectAgentPrefs, apply: applyAgentPrefs,
                          clear: clearAgentPrefsTombstones,
                          commit: { self.commitAgentPrefsSnapshot() }),
            // 技能目录（v0.8.92 件 2）：每个文件一条记录。
            DomainAdapter(domain: .agentSkills, collect: collectSkillFiles, apply: applySkillFiles,
                          clear: clearSkillDeletions),
            DomainAdapter(domain: .history, collect: collectHistory, apply: applyHistory, clear: clearHistoryPending),
            DomainAdapter(domain: .whiteboard, collect: collectWhiteboards, apply: applyWhiteboards, clear: clearWhiteboardsPending),
            DomainAdapter(domain: .workspace, collect: collectWorkspaces, apply: applyWorkspaces, clear: clearWorkspacePending),
            DomainAdapter(domain: .ebooks, collect: collectEbooks, apply: applyEbooks, clear: clearEbooksPending),
            DomainAdapter(domain: .feeds, collect: collectFeeds, apply: applyFeeds, clear: { _, _ in },
                          commit: { self.commitFeedsSnapshot() }),
            // 凭据域排在最后：它们的预取可能等系统的钥匙串授权窗，不该挡住别的域。
            DomainAdapter(domain: .passwords, collect: collectPasswords, apply: applyPasswords,
                          clear: clearPasswordsPending),
            DomainAdapter(domain: .paymentCards, collect: collectPaymentCards, apply: applyPaymentCards,
                          clear: clearPaymentCardsPending),
        ]
    }

    // MARK: - 技能域（v0.8.92 件 2：技能目录下每个文件一条记录，默认关）

    /// 技能目录的同步状态：跟着**文件**走，存数据目录（DiskStore），不进偏好。清单说的是
    /// "这个目录上次有哪些文件"，与目录分开存就会把别的目录的文件当成"被删了"——
    /// `--data-dir` 启动、换数据目录都是这种场景（双设备 E2E 首跑抓到：两套实例共享隔离
    /// 偏好域，B 一启动就按 A 的清单给自己的目录记了一堆墓碑）。
    struct SkillSyncState: Codable {
        /// 上次收集时目录里的文件（相对路径 → mtime 整秒）。
        var manifest: [String: TimeInterval] = [:]
        /// 还没被服务端接受的删除墓碑（相对路径 → 删除时间）。
        var deletions: [String: TimeInterval] = [:]
    }

    private let skillStateKey = "sync.agentSkills.state"
    private var skillState: SkillSyncState?
    private var skillStateLoaded = false

    private func loadSkillState() -> SkillSyncState {
        if !skillStateLoaded {
            var loaded = DiskStore.load(SkillSyncState.self, key: skillStateKey) ?? SkillSyncState()
            // 删除墓碑按时长/条数裁剪（v0.8.93 件 3）：与其余同步域同一口径
            let pruned = SyncRetention.prune(loaded.deletions.mapValues { Date(timeIntervalSince1970: $0) }, domain: SyncDomain.agentSkills.rawValue)
            loaded.deletions = pruned.kept.mapValues { $0.timeIntervalSince1970 }
            skillState = loaded
            skillStateLoaded = true
        }
        return skillState ?? SkillSyncState()
    }

    private func saveSkillState(_ state: SkillSyncState) {
        skillState = state
        DiskStore.save(state, key: skillStateKey)
    }

    /// 技能目录没有变更通知（设置页、Agent 工具、访达都会改它）：每轮同步前比对一次
    /// 目录清单，有变化就标脏。清单小（技能是提示词文件），一次遍历可忽略。
    private func noteSkillTreeChanges() {
        guard isEnabled(.agentSkills), !applyingRemote else { return }
        let current = Dictionary(SkillStore.syncFileRecords().map { ($0.path, $0.modifiedAt.timeIntervalSince1970) },
                                 uniquingKeysWith: { first, _ in first })
        if current != loadSkillState().manifest { dirtyDomains.insert(.agentSkills) }
    }

    private func collectSkillFiles(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        let files = SkillStore.syncFileRecords()
        var state = loadSkillState()
        // 上次见过、现在不在盘上 → 被删了，记墓碑（谁删的都算）。
        let present = Set(files.map(\.path))
        for path in state.manifest.keys where state.deletions[path] == nil && !present.contains(path) {
            state.deletions[path] = Date().timeIntervalSince1970
        }
        state.manifest = Dictionary(files.map { ($0.path, $0.modifiedAt.timeIntervalSince1970) },
                                    uniquingKeysWith: { first, _ in first })
        saveSkillState(state)
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for file in files {
            guard let data = try? Data(contentsOf: file.url), let payload = SkillSync.payload(path: file.path, data: data),
                  SkillSync.encodedBytes(payload) <= SkillSync.maxEncodedBytes else { continue }
            items.append(encryptedWire(domain: .agentSkills, realID: file.path, clientUpdatedAt: file.modifiedAt,
                                       deleted: false, payload: payload, master: master))
        }
        for (path, deletedAt) in state.deletions {
            items.append(encryptedTombstone(domain: .agentSkills, realID: path,
                                            clientUpdatedAt: Date(timeIntervalSince1970: deletedAt), master: master))
        }
        return items
    }

    private func applySkillFiles(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let live = decryptItems(items, domain: .agentSkills, master: master, as: SkillFileSyncPayload.self) {
            item, payload in
            SyncWireItem<SkillFileSyncPayload>(
                clientId: payload.path, clientUpdatedAt: item.clientUpdatedAt, deleted: false,
                payload: payload, updatedAt: item.updatedAt)
        }.filter { SkillSync.isSafeRelativePath($0.clientId) }
        // 墓碑没有载荷可解：按 HMAC 在本机见过的路径（清单 + 待删清单）里认回。
        let state = loadSkillState()
        let tombstones: [SyncWireItem<SkillFileSyncPayload>] = CredentialSync.resolvingTombstones(
            items.filter { $0.deleted == true },
            candidates: Array(state.manifest.keys) + Array(state.deletions.keys)
        ) { path in
            try? SyncCrypto.hmacClientID(path, domain: .agentSkills, masterKeyBase64: master)
        }
        guard !live.isEmpty || !tombstones.isEmpty else { return }
        let plan = AgentItemSync.planSkillWrites(
            base: SkillStore.syncFileRecords().map { SkillFileStamp(path: $0.path, modifiedAt: $0.modifiedAt) },
            remote: live + tombstones)
        guard !plan.writes.isEmpty || !plan.deletes.isEmpty else { return }
        // 调用方已在 applyRemotely 内（远端落地不标脏）。
        var touched = false
        for item in plan.writes {
            if let payload = item.payload,
               SkillStore.writeSyncedFile(payload, modifiedAt: item.clientUpdatedAt) {
                touched = true
            }
        }
        for path in plan.deletes where SkillStore.removeSyncedFile(path) { touched = true }
        if touched { SkillStore.shared.reload() }
    }

    private func clearSkillDeletions(_ serverIDs: Set<String>, master: String) {
        var state = loadSkillState()
        let accepted = state.deletions.filter { path, _ in
            serverIDs.contains((try? SyncCrypto.hmacClientID(path, domain: .agentSkills, masterKeyBase64: master)) ?? "")
        }
        guard !accepted.isEmpty else { return }
        for path in accepted.keys { state.deletions[path] = nil }
        saveSkillState(state)
    }

    // MARK: - 凭据域（v0.8.92 件 1：密码 / 支付卡，默认关）

    /// collect 之前把还没读进内存的秘密在后台读进来（见两个 store 的 prefetch）。
    /// 超时就带已读到的先走，其余下轮再试。
    private func prefetchCredentialSecrets(for domain: SyncDomain) async {
        switch domain {
        case .passwords: _ = await passwordStore.prefetchSecrets()
        case .paymentCards: _ = await PaymentCardStore.shared.prefetchNumbers()
        default: break
        }
    }

    private func collectPasswords(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for record in passwordStore.syncRecords() where !record.password.isEmpty {
            items.append(encryptedWire(
                domain: .passwords, realID: PasswordSyncCore.identity(domain: record.domain, username: record.username),
                clientUpdatedAt: record.updatedAt, deleted: false,
                payload: PasswordSyncPayload(domain: record.domain, username: record.username,
                                             password: record.password),
                master: master))
        }
        for (identity, deletedAt) in passwordStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .passwords, realID: identity, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyPasswords(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        // 活条目：解密，并把 clientId 换成真实身份（线上是它的 HMAC）。
        let live = decryptItems(items, domain: .passwords, master: master, as: PasswordSyncPayload.self) {
            item, payload in
            SyncWireItem<PasswordSyncPayload>(
                clientId: PasswordSyncCore.identity(domain: payload.domain, username: payload.username),
                clientUpdatedAt: item.clientUpdatedAt, deleted: false,
                payload: payload, updatedAt: item.updatedAt)
        }
        // 墓碑没有载荷可解：按 HMAC 在本机候选集里认回身份。
        let tombstones: [SyncWireItem<PasswordSyncPayload>] = CredentialSync.resolvingTombstones(
            items.filter { $0.deleted == true },
            candidates: passwordStore.syncIdentityCandidates()
        ) { identity in
            try? SyncCrypto.hmacClientID(identity, domain: .passwords, masterKeyBase64: master)
        }
        guard !live.isEmpty || !tombstones.isEmpty else { return }
        applyRemotely { passwordStore.applySyncMerge(live + tombstones) }
    }

    private func clearPasswordsPending(_ serverIDs: Set<String>, master: String) {
        let resolved = passwordStore.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0, domain: .passwords, masterKeyBase64: master)) ?? "")
        }
        passwordStore.clearPendingDeletions(identities: Set(resolved))
    }

    private func collectPaymentCards(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for record in PaymentCardStore.shared.syncRecords() where !record.number.isEmpty {
            let card = record.card
            items.append(encryptedWire(
                domain: .paymentCards, realID: card.id.uuidString,
                clientUpdatedAt: card.updatedAt, deleted: false,
                payload: PaymentCardSyncPayload(
                    id: card.id, label: card.label, cardholder: card.cardholder,
                    number: record.number, expiryMonth: card.expiryMonth,
                    expiryYear: card.expiryYear, createdAt: card.createdAt),
                master: master))
        }
        for (id, deletedAt) in PaymentCardStore.shared.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .paymentCards, realID: id, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyPaymentCards(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let live = decryptItems(items, domain: .paymentCards, master: master, as: PaymentCardSyncPayload.self) {
            item, payload in
            SyncWireItem<PaymentCardSyncPayload>(
                clientId: payload.id.uuidString,
                clientUpdatedAt: item.clientUpdatedAt, deleted: false,
                payload: payload, updatedAt: item.updatedAt)
        }
        let tombstones: [SyncWireItem<PaymentCardSyncPayload>] = CredentialSync.resolvingTombstones(
            items.filter { $0.deleted == true },
            candidates: PaymentCardStore.shared.cards.map { $0.id.uuidString }
                + Array(PaymentCardStore.shared.pendingDeletions.keys)
        ) { id in
            try? SyncCrypto.hmacClientID(id, domain: .paymentCards, masterKeyBase64: master)
        }
        guard !live.isEmpty || !tombstones.isEmpty else { return }
        applyRemotely { PaymentCardStore.shared.applySyncMerge(live + tombstones) }
    }

    private func clearPaymentCardsPending(_ serverIDs: Set<String>, master: String) {
        let store = PaymentCardStore.shared
        let resolved = store.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0, domain: .paymentCards, masterKeyBase64: master)) ?? "")
        }
        store.clearPendingDeletions(ids: Set(resolved.compactMap { UUID(uuidString: $0) }))
    }

    // MARK: - 诊断计数（0.6.8 同步日志）

    private static let diagnosticsKey = "sync.diagnostics"

    /// 各域当前待删墓碑数（同步日志里展示"待删 N"——正常应在裁决后归零，
    /// 长期不为 0 = 该域的同步持续失败，是需要看的信号）。
    // MARK: - 冲突明细（v0.7.23）

    struct SyncConflictNote: Codable, Identifiable, Equatable {
        /// 输掉 LWW 的**本地内容**快照（v0.8.83）：push 冲突时服务端胜者会
        /// 立刻回写本机，若不先存一份，"采用本地"只会把胜者再推一遍。
        struct LocalSnapshot: Codable, Equatable {
            var title: String
            var url: String?
            var tags: [String]?
        }

        var id: UUID
        var domain: String
        /// 解密后提取的可读标签；提取不出时退 client_id 短码。
        var label: String
        var at: Date
        /// 服务端 push 结果里的 client_id（v0.8.82）：用于回找本地条目。
        var clientID: String? = nil
        /// 本地输掉的内容（旧记录没有；缺失时退回"只提戳"的旧行为）。
        var local: LocalSnapshot? = nil
    }

    private static let conflictNotesKey = "sync.recentConflicts"

    /// 设备面板（v0.7.23）：刷新按钮/设置页回显（不持久化——服务端权威）。
    @Published private(set) var devices: [SyncDeviceInfo] = []
    @Published private(set) var devicesError: String?

    /// 拉取设备清单（需登录态；失败如实记录，不清空旧数据）。
    /// 归因仪表盘（v0.8.3）：与同步共用登录态；401 由调用方展示"登录过期"。
    func fetchGrowthSummary(days: Int) async throws -> GrowthSummary {
        let token = try await validAccessToken()
        return try await SyncAPIClient.growthSummary(
            baseURL: serverBaseURL, accessToken: token, days: days)
    }

    func refreshDevices() async {
        guard authState != .signedOut else { return }
        do {
            let token = try await validAccessToken()
            devices = try await SyncAPIClient.fetchDevices(baseURL: serverBaseURL, accessToken: token)
            devicesError = nil
        } catch {
            devicesError = error.localizedDescription
        }
    }

    /// 最近的本机 LWW 输掉的条目（新在前，上限 60，随 UserDefaults 持久化）。
    @Published private(set) var recentConflicts: [SyncConflictNote] = []
    /// 冲突解决审计（v0.8.83）：最近 100 条动作，新在前。
    @Published private(set) var conflictAudit: [SyncConflictAuditEntry] = []
    private static let conflictAuditKey = "sync.conflictAudit"

    func clearConflictAudit() {
        conflictAudit = []
        defaults.removeObject(forKey: Self.conflictAuditKey)
    }

    private func recordConflictAudit(_ note: SyncConflictNote, useLocal: Bool, result: String) {
        conflictAudit.insert(
            SyncConflictAuditEntry(
                id: UUID(), at: Date(), domain: note.domain, label: note.label,
                resolution: useLocal ? "local" : "remote", result: result,
                deviceName: Host.current().localizedName ?? "Mac"),
            at: 0)
        conflictAudit = Array(conflictAudit.prefix(100))
        defaults.set(try? JSONEncoder().encode(conflictAudit), forKey: Self.conflictAuditKey)
    }

    func clearConflictNotes() {
        recentConflicts = []
        defaults.removeObject(forKey: Self.conflictNotesKey)
    }

    /// 可“采用本地”的域（v0.8.82）：条目有明确 UUID 与可提升的 LWW 戳。
    /// 设置/记忆/历史等不做破坏性覆盖。
    func supportsLocalResolution(_ domain: String) -> Bool {
        guard let domain = SyncDomain(rawValue: domain) else { return false }
        return [.bookmarks, .quickDials, .readingList].contains(domain)
    }

    func canResolveLocally(_ note: SyncConflictNote) -> Bool {
        supportsLocalResolution(note.domain) && note.clientID != nil
    }

    /// E2E：清空各域拉取游标（下一次同步从头拉全量）。双设备测试在同一份
    /// 隔离偏好上顺序启动，游标会互相继承；测试需要各自从头对账。
    func resetCursorsForTesting() {
        for domain in SyncDomain.allCases {
            defaults.removeObject(forKey: "sync.cursor.\(domain.wireName(profileID: nil))")
        }
    }

    /// E2E：模拟"启动首轮全脏"（离线设备的本地改动等待上推）。键链在封闭
    /// 模式下异步就绪，自动首轮可能没跑到，测试需要显式把脏标记补齐。
    func markAllDirtyForTesting() {
        dirtyDomains = Set(SyncDomain.allCases)
    }

#if DEBUG
    /// E2E 专用：注入一条结构化域失败（不访问网络/不伪造登录态）；仅 DEBUG 存在。
    func debugSeedFailure(domain: SyncDomain, kind: SyncFailureCore.FailureKind,
                          action: SyncFailureCore.Action, message: String,
                          retryable: Bool, canRetryNow: Bool, attempts: Int,
                          pendingDirty: Bool, pendingDeletes: Int,
                          nextRetryIn: TimeInterval?) {
        let now = Date()
        domainFailures[domain] = SyncFailureRecord(
            kind: kind, rawMessage: message, at: now, retryable: retryable,
            canRetryNow: canRetryNow, action: action, attempts: max(1, attempts),
            nextRetryAt: nextRetryIn.map { now.addingTimeInterval($0) },
            pendingDirty: pendingDirty, pendingDeletes: pendingDeletes)
        domainStatus[domain] = .failed(message)
    }

    func debugClearFailures() {
        domainFailures = [:]
        lastConflictResolutionError = nil
    }
#endif

    /// 冲突动作：useLocal = 把本地条目 LWW 戳提到现在并重推；false = 接受
    /// 服务端胜者（已在本机落地，只需移除记录）。返回 false = 无法定位本地条目。
    @discardableResult
    func resolveConflict(noteID: UUID, useLocal: Bool) -> Bool {
        guard let index = recentConflicts.firstIndex(where: { $0.id == noteID }),
              let domain = SyncDomain(rawValue: recentConflicts[index].domain) else {
            lastConflictResolutionError = String(localized: "This conflict is no longer available.")
            return false
        }
        let note = recentConflicts[index]
        if useLocal {
            guard supportsLocalResolution(note.domain),
                  let clientID = note.clientID,
                  let master = masterKeyBase64,
                  let localID = localID(forClientID: clientID, domain: domain, master: master) else {
                recordConflictAudit(note, useLocal: true, result: "failed")
                lastConflictResolutionError = String(localized: "Couldn't locate this item for Use Local. It may have been removed on this Mac.")
                return false
            }
            // 先恢复输掉的本地内容，再把 LWW 戳提到现在（只提戳会把服务端
            // 胜者原样再推一遍——v0.8.83 修正）。
            if let snapshot = note.local {
                switch domain {
                case .bookmarks:
                    if var node = bookmarkStore.find(id: localID) {
                        node.title = snapshot.title
                        if let url = snapshot.url { node.url = url }
                        node.tags = snapshot.tags
                        bookmarkStore.update(node)
                    }
                case .quickDials:
                    if let url = snapshot.url {
                        quickDialStore.update(id: localID, title: snapshot.title, url: url)
                    }
                case .readingList:
                    if let url = snapshot.url {
                        readingListStore.restoreForSync(id: localID,
                                                        title: snapshot.title, url: url)
                    }
                default:
                    break
                }
            }
            let touched: Bool
            switch domain {
            case .bookmarks:
                touched = bookmarkStore.touchForSync(id: localID)
            case .quickDials:
                touched = quickDialStore.touchForSync(id: localID)
            case .readingList:
                touched = readingListStore.touchForSync(id: localID)
            default:
                touched = false
            }
            guard touched else {
                recordConflictAudit(note, useLocal: true, result: "failed")
                lastConflictResolutionError = String(localized: "Couldn't update this item for Use Local. It may have been removed on this Mac.")
                return false
            }
            recordConflictAudit(note, useLocal: true, result: "applied")
        } else {
            recordConflictAudit(note, useLocal: false, result: "kept-remote")
        }
        lastConflictResolutionError = nil
        recentConflicts.remove(at: index)
        defaults.set(try? JSONEncoder().encode(recentConflicts), forKey: Self.conflictNotesKey)
        if useLocal {
            Task { await syncNow() }
        }
        return true
    }

    private func localID(forClientID clientID: String, domain: SyncDomain,
                         master: String) -> UUID? {
        func match(_ id: UUID) -> Bool {
            (try? SyncCrypto.hmacClientID(id.uuidString, domain: domain,
                                          masterKeyBase64: master)) == clientID
        }
        switch domain {
        case .bookmarks:
            return bookmarkStore.bookmarks.flatMap { $0.flattened() }
                .map(\.0.id).first(where: match)
        case .quickDials:
            return quickDialStore.dials.map(\.id).first(where: match)
        case .readingList:
            return readingListStore.items.map(\.id).first(where: match)
        default:
            return nil
        }
    }

    /// 冲突条目的本地内容快照（**必须在服务端胜者回写之前调用**）。
    private func conflictLocalSnapshots(
        domain: SyncDomain,
        results: [SyncPushResult<SyncEncryptedPayload>],
        master: String
    ) -> [String: SyncConflictNote.LocalSnapshot] {
        guard supportsLocalResolution(domain.rawValue) else { return [:] }
        var snapshots: [String: SyncConflictNote.LocalSnapshot] = [:]
        for result in results {
            guard let localID = localID(forClientID: result.clientId,
                                        domain: domain, master: master) else { continue }
            switch domain {
            case .bookmarks:
                guard let node = bookmarkStore.find(id: localID) else { continue }
                snapshots[result.clientId] = .init(title: node.title, url: node.url,
                                                   tags: node.tags)
            case .quickDials:
                guard let dial = quickDialStore.dials.first(where: { $0.id == localID }) else { continue }
                snapshots[result.clientId] = .init(title: dial.title, url: dial.url, tags: nil)
            case .readingList:
                guard let item = readingListStore.items.first(where: { $0.id == localID }) else { continue }
                snapshots[result.clientId] = .init(title: item.title, url: item.url, tags: nil)
            default:
                break
            }
        }
        return snapshots
    }

    /// push conflict = 服务端胜者已落地：逐条解密胜者载荷提取可读标签。
    private func recordConflictNotes(domain: SyncDomain,
                                     results: [SyncPushResult<SyncEncryptedPayload>],
                                     master: String,
                                     localSnapshots: [String: SyncConflictNote.LocalSnapshot]) {
        var notes = recentConflicts
        for result in results {
            var label = String(result.clientId.suffix(8))
            if let envelope = result.item?.payload,
               let plain = try? SyncCrypto.decryptRaw(envelope, domain: domain, masterKeyBase64: master),
               let text = String(data: plain, encoding: .utf8),
               let extracted = SyncConflictLabel.label(fromPlainJSON: text) {
                label = extracted
            }
            notes.insert(SyncConflictNote(id: UUID(), domain: domain.rawValue,
                                          label: label, at: Date(),
                                          clientID: result.clientId,
                                          local: localSnapshots[result.clientId]), at: 0)
        }
        recentConflicts = Array(notes.prefix(60))
        defaults.set(try? JSONEncoder().encode(recentConflicts), forKey: Self.conflictNotesKey)
    }

    var pendingTombstoneCounts: [SyncDomain: Int] {
        [
            .workspace: WorkspaceStore.shared.pendingDeletions.count,
            .bookmarks: bookmarkStore.pendingDeletions.count,
            .quickDials: quickDialStore.pendingDeletions.count,
            .readingList: readingListStore.pendingDeletions.count,
            .agentMemory: agentMemoryStore.pendingDeletions.count,
            .promotion: promotionStore.pendingDeletions.count,
            .jobs: jobStore.pendingDeletions.count,
            .excerpts: excerptStore.pendingDeletions.count,
            .clipboard: clipboardStore.pendingDeletions.count,
            .history: historyStore.pendingDeletions.count,
            .whiteboard: WhiteboardStore.shared.pendingDeletions.count,
            .ebooks: EbookSyncStore.shared.pendingBookmarkDeletions.count,
            .passwords: passwordStore.pendingDeletions.count,
            .paymentCards: PaymentCardStore.shared.pendingDeletions.count,
            .agentSkills: loadSkillState().deletions.count,
        ]
    }

    private func recordDiag(_ domain: SyncDomain, update: (inout SyncDomainDiag) -> Void) {
        var diag = diagnostics[domain] ?? SyncDomainDiag()
        update(&diag)
        diagnostics[domain] = diag
        if let data = try? JSONEncoder().encode(
            Dictionary(uniqueKeysWithValues: diagnostics.map { ($0.key.rawValue, $0.value) })) {
            defaults.set(data, forKey: Self.diagnosticsKey)
        }
    }

    private func runSyncCycle(only: Set<SyncDomain>? = nil) async throws -> SyncCycleOutcome {
        let token = try await validAccessToken()
        guard let master = masterKeyBase64 else {
            throw SyncCrypto.CryptoError.invalidKeyFormat
        }
        var outcome = SyncCycleOutcome()
        if only == nil {
            // 每轮取一次能力声明（公开端点、极轻）；失败保留上次结果，不阻断同步。
            await refreshServerCapabilities(token: token)
            noteSkillTreeChanges()
        }
        let includesWhiteboard = only?.contains(.whiteboard) ?? true
        if includesWhiteboard, isEnabled(.whiteboard),
           !unsupportedDomains.contains(.whiteboard) {
            await prepareWhiteboardImages(token: token, master: master)
        }
        for adapter in domainAdapters where isEnabled(adapter.domain) {
            if let only, !only.contains(adapter.domain) { continue }
            if unsupportedDomains.contains(adapter.domain) {
                let message = String(localized: "Server update required")
                outcome.failed[adapter.domain] = message
                domainStatus[adapter.domain] = .failed(message)
                let previous = domainFailures[adapter.domain]
                let classified = SyncFailureCore.classify(
                    SyncFailureCore.Input(stage: .push, isServerUpdateRequired: true))
                domainFailures[adapter.domain] = SyncFailureRecord(
                    kind: classified.kind, rawMessage: message, at: Date(),
                    retryable: classified.autoRetry, canRetryNow: classified.canRetryNow,
                    action: classified.action, attempts: (previous?.attempts ?? 0) + 1,
                    nextRetryAt: nil, pendingDirty: isDirty(adapter.domain),
                    pendingDeletes: pendingTombstoneCounts[adapter.domain] ?? 0)
                continue
            }
            do {
                try await runDomainSync(adapter, token: token, master: master)
                outcome.succeeded.insert(adapter.domain)
                domainStatus[adapter.domain] = .ok(Date())
                domainFailures.removeValue(forKey: adapter.domain)
            } catch {
                // 401 = 令牌过期，抛给上层整体刷新重试；其余按域隔离，不阻断其他域。
                if let syncError = error as? SyncAPIError, case .unauthorized = syncError {
                    throw error
                }
                let message = error.localizedDescription
                outcome.failed[adapter.domain] = message
                domainStatus[adapter.domain] = .failed(message)
                recordFailure(domain: adapter.domain, error: error)
            }
        }
        if includesWhiteboard, isEnabled(.whiteboard),
           !unsupportedDomains.contains(.whiteboard) {
            await fillWhiteboardImages(token: token, master: master)
        }
        return outcome
    }

    /// 服务端能力（v0.8.38 C9）：GET /meta/capabilities。
    /// 旧服务端返回 404 → 保持"全支持"语义（服务端不识别的域会在同步时
    /// 自己报错，与升级前行为一致）。
    private func refreshServerCapabilities(token: String) async {
        do {
            let capabilities = try await SyncAPIClient.capabilities(baseURL: serverBaseURL)
            serverCapabilities = capabilities
            let supported = Set(capabilities.syncDomains)
            unsupportedDomains = Set(SyncDomain.allCases.filter {
                !supported.contains($0.rawValue)
            })
            if !unsupportedDomains.isEmpty {
                Log.app.info(
                    "server capabilities: v\(capabilities.apiVersion, privacy: .public), unsupported domains: \(self.unsupportedDomains.map(\.rawValue).sorted().joined(separator: ","), privacy: .public)")
            }
        } catch {
            // 兼容旧服务端：不把"没有能力端点"当成失败
            Log.app.debug("server capabilities unavailable: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 远端数据落地（push 胜者 / pull 合并 / 清 pending）一律包在这里：
    /// objectWillChange 在属性写**之前**同步触发，守卫窗口内的通知不是本地变更
    /// ——否则拉取回来的数据会把自己标脏，形成推拉互振。
    private func applyRemotely(_ body: () -> Void) {
        applyingRemote = true
        body()
        applyingRemote = false
    }

    /// push 分块：服务端单请求上限 500 条（MAX_PUSH_ITEMS），大书签库全量对账
    /// 一发会被整单拒绝；按 400 一块顺序推，结果聚合。
    private func pushChunked(
        domain: SyncDomain, items: [SyncWireItem<SyncEncryptedPayload>], token: String
    ) async throws -> [SyncPushResult<SyncEncryptedPayload>] {
        var results: [SyncPushResult<SyncEncryptedPayload>] = []
        results.reserveCapacity(items.count)
        let base = serverBaseURL
        var index = items.startIndex
        while index < items.endIndex {
            let end = items.index(index, offsetBy: Self.pushChunkSize, limitedBy: items.endIndex) ?? items.endIndex
            let chunkResults: [SyncPushResult<SyncEncryptedPayload>] = try await SyncAPIClient.push(
                baseURL: base, domain: wireName(domain),
                items: Array(items[index..<end]), accessToken: token
            )
            results.append(contentsOf: chunkResults)
            index = end
        }
        return results
    }

    /// 单域骨架：脏域才 push（空集合不发请求）→ 冲突胜者落地 → 清已裁决的
    /// 待删 → 游标增量 pull（整页则继续翻页）→ 合并回写 → 游标推进到末条。
    private func runDomainSync(
        _ adapter: DomainAdapter, token: String, master: String
    ) async throws {
        let domain = adapter.domain
        var pushResults: [SyncPushResult<SyncEncryptedPayload>] = []
        if dirtyDomains.contains(domain) {
            // 先摘脏标记再 collect：collect 同步执行，此后网络窗口内的新变更会
            // 重新标脏，不会被这次 push 吞掉。push 失败则放回脏集合等退避重试。
            dirtyDomains.remove(domain)
            await prefetchCredentialSecrets(for: domain)
            let items = adapter.collect(master)
            if !items.isEmpty {
                do {
                    pushResults = try await pushChunked(domain: domain, items: items, token: token)
                } catch {
                    dirtyDomains.insert(domain)
                    throw error
                }
                adapter.commit()
                let winners = pushResults.compactMap { $0.status == "conflict" ? $0.item : nil }
                // **先拍本地快照再回写胜者**（v0.8.83）：胜者落地后本地内容就
                // 变成服务端那份了，"采用本地"需要输掉的那一份才能重推。
                let conflictedResults = pushResults.filter { $0.status == "conflict" }
                let localSnapshots = conflictLocalSnapshots(domain: domain,
                                                            results: conflictedResults,
                                                            master: master)
                applyRemotely {
                    if !winners.isEmpty { adapter.apply(winners, master) }
                    // applied 与 conflict 都代表"服务端已权威裁决"：applied 是本机赢了,
                    // conflict 是服务端赢了(胜者已落地)。两种情况下待删清单里的旧 tombstone
                    // 都该清掉——否则输掉 LWW 的删除会每周期重推一遍,永远 conflict。
                    adapter.clear(Set(pushResults.map(\.clientId)), master)
                }
                if !conflictedResults.isEmpty {
                    recordConflictNotes(domain: domain, results: conflictedResults,
                                        master: master, localSnapshots: localSnapshots)
                }
                // 诊断：pushed = 实发条数；conflict = LWW 输掉（服务端胜者回写）。
                recordDiag(domain) { diag in
                    diag.pushed += items.count
                    let conflicted = pushResults.filter { $0.status == "conflict" }
                    if let last = conflicted.last {
                        diag.conflicts += conflicted.count
                        diag.lastConflictAt = Date()
                        diag.lastConflictMark = String(last.clientId.suffix(8))
                    }
                }
            }
        }

        // pull 增量。游标是复合的 "updated_at|id"——仅凭时间戳时,同刻行恰跨
        // 分页边界会被 `> since` 永久跳过(静默丢失)。返回整页(=服务端页大小)
        // 说明可能还有下一页,翻到不足一页为止;中途失败游标不落盘,下轮重拉(幂等)。
        let cursor = defaults.string(forKey: cursorKey(domain))
        var since: String?
        var sinceID: Int64?
        if let cursor, !cursor.isEmpty {
            let parts = cursor.split(separator: "|", maxSplits: 1).map(String.init)
            since = parts.first
            sinceID = parts.count > 1 ? Int64(parts[1]) : nil
        }
        var finalCursor: String?
        var pages = 0
        var pulledThisCycle = 0
        while pages < 50 {
            pages += 1
            let response: SyncPullResponse<SyncEncryptedPayload> = try await SyncAPIClient.pull(
                baseURL: serverBaseURL, domain: wireName(domain),
                since: since, sinceID: sinceID, deviceID: deviceID, accessToken: token
            )
            if response.items.isEmpty { break }
            // R2-22：服务端改为 `updated_at >= 游标`（单 range 走索引序）后，
            // 游标行本身与同戳但 id 更小的已见行会重复返回——按 (updatedAt, id)
            // 过滤掉。旧服务端（`> OR`语义）不会返回这类行，过滤为空操作：
            // 新旧服务端都兼容。
            var filtered = response.items
            if let since, let sinceID {
                filtered = response.items.filter { item in
                    !(item.updatedAt == since && (item.id ?? 0) <= sinceID)
                }
            }
            applyRemotely { adapter.apply(filtered, master) }
            pulledThisCycle += filtered.count
            if let last = response.items.last {
                let newCursor = "\(last.updatedAt ?? "")|\(last.id ?? 0)"
                // 无进展断页：整页都是已见行时游标不动，必须退出（否则同页
                // 无限拉取）。
                if newCursor == finalCursor { break }
                finalCursor = newCursor
                since = last.updatedAt
                sinceID = last.id
            }
            if response.items.count < Self.pullPageSize { break }
        }
        if let finalCursor {
            defaults.set(finalCursor, forKey: cursorKey(domain))
            // 诊断：pulled = 本轮游标增量收到的条数（已过滤已见行）。
            recordDiag(domain) { $0.pulled += pulledThisCycle }
        }
    }

    // MARK: - 各域 adapter(加解密边界;合并逻辑在 SyncMerge,纯逻辑可测)

    private func encryptedTombstone(
        domain: SyncDomain, realID: String, clientUpdatedAt: Date, master: String
    ) -> SyncWireItem<SyncEncryptedPayload> {
        SyncWireItem(
            clientId: (try? SyncCrypto.hmacClientID(realID, domain: domain, masterKeyBase64: master)) ?? "",
            clientUpdatedAt: clientUpdatedAt,
            deleted: true,
            payload: nil,
            updatedAt: nil
        )
    }

    private func collectBookmarks(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items = BookmarkSync.flatten(bookmarkStore.bookmarks).map { entry in
            encryptedWire(
                domain: .bookmarks, realID: entry.id.uuidString,
                clientUpdatedAt: entry.updatedAt, deleted: false, payload: entry.payload,
                master: master)
        }
        for (id, deletedAt) in bookmarkStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .bookmarks, realID: id.uuidString,
                clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyBookmarks(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let decrypted = decryptItems(items, domain: .bookmarks, master: master, as: BookmarkSyncPayload.self) { item, payload in
            SyncWireItem<BookmarkSyncPayload>(
                clientId: payload.id.uuidString,
                clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted,
                payload: payload,
                updatedAt: item.updatedAt
            )
        }
        let merged = BookmarkSync.merge(base: bookmarkStore.bookmarks, remote: decrypted)
        let deleted = matchPullTombstones(
            items, master: master, domain: .bookmarks,
            candidateIDs: BookmarkSync.flatten(merged).map { $0.id.uuidString })
        // 命中墓碑的节点连同子树移除（父删时子不应"孤儿归位"复活成根）。
        bookmarkStore.replaceForSync(PullTombstones.filterTree(merged, deleted: deleted))
    }

    private func clearBookmarksPending(_ serverIDs: Set<String>, master: String) {
        let real = bookmarkStore.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0.uuidString, domain: .bookmarks, masterKeyBase64: master)) ?? "")
        }
        bookmarkStore.clearPendingDeletions(Set(real.map(\.uuidString)))
    }

    private func collectQuickDials(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items = quickDialStore.dials.map {
            encryptedWire(domain: .quickDials, realID: $0.id.uuidString,
                          clientUpdatedAt: $0.updatedAt, deleted: false,
                          payload: QuickDialSync.payload($0), master: master)
        }
        for (id, deletedAt) in quickDialStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .quickDials, realID: id.uuidString,
                clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyQuickDials(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let decrypted = decryptItems(items, domain: .quickDials, master: master, as: QuickDialSyncPayload.self) { item, payload in
            SyncWireItem<QuickDialSyncPayload>(
                clientId: payload.id.uuidString,
                clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted,
                payload: payload,
                updatedAt: item.updatedAt
            )
        }
        var merged = QuickDialSync.merge(base: quickDialStore.dials, remote: decrypted)
        PullTombstones.apply(
            to: &merged,
            deleted: matchPullTombstones(
                items, master: master, domain: .quickDials,
                candidateIDs: quickDialStore.dials.map { $0.id.uuidString }),
            idOf: { $0.id.uuidString }, updatedAtOf: { $0.updatedAt })
        quickDialStore.replaceForSync(merged)
    }

    private func clearQuickDialsPending(_ serverIDs: Set<String>, master: String) {
        let real = quickDialStore.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0.uuidString, domain: .quickDials, masterKeyBase64: master)) ?? "")
        }
        quickDialStore.clearPendingDeletions(Set(real.map(\.uuidString)))
    }

    private func collectReadingList(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items = readingListStore.items.map {
            encryptedWire(domain: .readingList, realID: $0.id.uuidString,
                          clientUpdatedAt: $0.updatedAt, deleted: false,
                          payload: ReadingListSync.payload($0), master: master)
        }
        for (id, deletedAt) in readingListStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .readingList, realID: id.uuidString,
                clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyReadingList(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let decrypted = decryptItems(items, domain: .readingList, master: master, as: ReadingListSyncPayload.self) { item, payload in
            SyncWireItem<ReadingListSyncPayload>(
                clientId: payload.id.uuidString,
                clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted,
                payload: payload,
                updatedAt: item.updatedAt
            )
        }
        var merged = ReadingListSync.merge(base: readingListStore.items, remote: decrypted)
        PullTombstones.apply(
            to: &merged,
            deleted: matchPullTombstones(
                items, master: master, domain: .readingList,
                candidateIDs: readingListStore.items.map { $0.id.uuidString }),
            idOf: { $0.id.uuidString }, updatedAtOf: { $0.updatedAt })
        readingListStore.replaceForSync(merged)
    }

    private func clearReadingListPending(_ serverIDs: Set<String>, master: String) {
        let real = readingListStore.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0.uuidString, domain: .readingList, masterKeyBase64: master)) ?? "")
        }
        readingListStore.clearPendingDeletions(Set(real.map(\.uuidString)))
    }

    private func collectShortcuts(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        shortcutStore.shortcuts.map {
            encryptedWire(domain: .keyboardShortcuts, realID: $0.id,
                          clientUpdatedAt: $0.updatedAt, deleted: false,
                          payload: ShortcutSync.payload($0), master: master)
        }
    }

    private func applyShortcuts(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let decrypted = decryptItems(items, domain: .keyboardShortcuts, master: master, as: ShortcutSyncPayload.self) { item, payload in
            SyncWireItem<ShortcutSyncPayload>(
                clientId: payload.id,
                clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted,
                payload: payload,
                updatedAt: item.updatedAt
            )
        }
        shortcutStore.replaceForSync(
            ShortcutSync.merge(base: shortcutStore.shortcuts, remote: decrypted)
        )
    }

    // MARK: - 设置 KV 域(键名也加密:线上 client_id = HMAC(键名))

    /// collect 期间攒下的"推送后生效"快照（push 成功才落盘，见 DomainAdapter.commit）。
    private var pendingSettingsSnapshot: [String: SettingsSyncValue]?
    private var pendingAgentPrefsSnapshot: [String: SettingsSyncValue]?

    /// 只推与"上次已知值"不同的键（快照 diff）。快照缺键 = 首推或清账号状态后
    /// 的全量补齐。旧实现每轮都推全部条目：本地改过的键在 collect 时盖新戳但
    /// 快照不更新，下轮 diff 仍不等 → 戳越盖越新、每 5 分钟重推一遍。
    private func collectSettings(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var snapshot = loadSettingsSnapshot()
        var stamps = loadSettingsStamps()
        let now = Date()
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for entry in SettingsSync.catalog {
            guard let value = entry.read(settings) else { continue }
            guard snapshot[entry.key] != value else { continue }
            snapshot[entry.key] = value
            stamps[entry.key] = now
            let payload = SettingsSyncEntryPayload(key: entry.key, value: value)
            items.append(encryptedWire(domain: .settings, realID: entry.key,
                                       clientUpdatedAt: now, deleted: false,
                                       payload: payload, master: master))
        }
        if !items.isEmpty {
            pendingSettingsSnapshot = snapshot
            saveSettingsStamps(stamps)
        }
        return items
    }

    private func commitSettingsSnapshot() {
        if let snapshot = pendingSettingsSnapshot {
            saveSettingsSnapshot(snapshot)
            pendingSettingsSnapshot = nil
        }
    }

    private func applySettings(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        var stamps = loadSettingsStamps()
        var snapshot = loadSettingsSnapshot()
        for item in items {
            guard item.deleted != true, let envelope = item.payload else { continue }
            guard let payload = try? SyncCrypto.decrypt(
                envelope, domain: .settings, masterKeyBase64: master,
                as: SettingsSyncEntryPayload.self) else { continue }
            guard let entry = SettingsSync.entry(forKey: payload.key),
                  entry.apply(settings, payload.value) else { continue }
            stamps[payload.key] = item.clientUpdatedAt
            snapshot[payload.key] = payload.value
        }
        saveSettingsStamps(stamps)
        saveSettingsSnapshot(snapshot)
    }

    // MARK: - Agent 记忆域（画像 / 事实 / 摘要；对话本身留本地）

    private func collectAgentMemory(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        // 画像
        items.append(encryptedWire(
            domain: .agentMemory, realID: "profile",
            clientUpdatedAt: agentMemoryStore.archive.profileUpdatedAt,
            deleted: false, payload: agentMemoryStore.archive.profile, master: master))
        // 事实
        for fact in agentMemoryStore.archive.facts {
            items.append(encryptedWire(
                domain: .agentMemory, realID: fact.id.uuidString,
                clientUpdatedAt: fact.updatedAt, deleted: false,
                payload: AgentMemoryItem.fact(fact), master: master))
        }
        // 摘要
        for summary in agentMemoryStore.archive.summaries {
            items.append(encryptedWire(
                domain: .agentMemory, realID: summary.id.uuidString,
                clientUpdatedAt: summary.createdAt, deleted: false,
                payload: AgentMemoryItem.summary(summary), master: master))
        }
        // 待删 tombstone
        for (id, deletedAt) in agentMemoryStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .agentMemory, realID: id, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyAgentMemory(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let snapshot = AgentMemorySnapshot(
            profile: agentMemoryStore.archive.profile,
            profileUpdatedAt: agentMemoryStore.archive.profileUpdatedAt,
            facts: agentMemoryStore.archive.facts,
            summaries: agentMemoryStore.archive.summaries)
        // 本机条目的 HMAC 反查表:远端 tombstone 只有 HMAC,靠它找到本机真实 id
        var factHMAC: [String: UUID] = [:]
        var summaryHMAC: [String: UUID] = [:]
        for fact in snapshot.facts {
            factHMAC[(try? SyncCrypto.hmacClientID(fact.id.uuidString, domain: .agentMemory, masterKeyBase64: master)) ?? ""] = fact.id
        }
        for summary in snapshot.summaries {
            summaryHMAC[(try? SyncCrypto.hmacClientID(summary.id.uuidString, domain: .agentMemory, masterKeyBase64: master)) ?? ""] = summary.id
        }
        let profileID = (try? SyncCrypto.hmacClientID("profile", domain: .agentMemory, masterKeyBase64: master)) ?? ""

        var changes: [AgentMemoryChange] = []
        changes.reserveCapacity(items.count)
        for item in items {
            let stamp = item.clientUpdatedAt
            if item.clientId == profileID {
                guard item.deleted != true, let envelope = item.payload else { continue }
                guard let profile = try? SyncCrypto.decrypt(
                    envelope, domain: .agentMemory, masterKeyBase64: master,
                    as: UserProfile.self) else { continue }
                changes.append(AgentMemoryChange(
                    realID: "profile", clientUpdatedAt: stamp, deleted: false,
                    item: .profile(profile)))
                continue
            }
            if item.deleted == true {
                if let factID = factHMAC[item.clientId] {
                    changes.append(AgentMemoryChange(
                        realID: factID.uuidString, clientUpdatedAt: stamp, deleted: true, item: nil))
                } else if let summaryID = summaryHMAC[item.clientId] {
                    changes.append(AgentMemoryChange(
                        realID: summaryID.uuidString, clientUpdatedAt: stamp, deleted: true, item: nil))
                }
                continue
            }
            guard let envelope = item.payload else { continue }
            guard let payload = try? SyncCrypto.decrypt(
                envelope, domain: .agentMemory, masterKeyBase64: master,
                as: AgentMemoryItem.self) else { continue }
            let realID: String
            switch payload {
            case .fact(let fact): realID = fact.id.uuidString
            case .summary(let summary): realID = summary.id.uuidString
            case .profile: realID = "profile"
            }
            changes.append(AgentMemoryChange(
                realID: realID, clientUpdatedAt: stamp, deleted: false, item: payload))
        }
        let merged = AgentMemorySync.apply(base: snapshot, changes: changes)
        var archive = agentMemoryStore.archive
        archive.profile = merged.profile
        archive.profileUpdatedAt = merged.profileUpdatedAt
        archive.facts = merged.facts
        archive.summaries = merged.summaries
        agentMemoryStore.replaceForSync(archive)
    }

    private func clearAgentMemoryPending(_ serverIDs: Set<String>, master: String) {
        agentMemoryStore.clearPendingDeletions(serverIDs) { realID in
            (try? SyncCrypto.hmacClientID(realID, domain: .agentMemory, masterKeyBase64: master)) ?? ""
        }
    }

    // MARK: - Promotion sync（v0.9.0 第十一类域）

    private func collectPromotion(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        let promo = promotionStore

        func wire(_ id: UUID, _ updatedAt: Date, _ payload: SyncPromotion.SyncPayload) {
            items.append(encryptedWire(
                domain: .promotion, realID: id.uuidString,
                clientUpdatedAt: updatedAt, deleted: false,
                payload: payload, master: master))
        }

        for goal in promo.goals {
            wire(goal.id, goal.effectiveUpdatedAt, .goal(goal))
        }
        for post in promo.posts {
            wire(post.id, post.updatedAt, .post(post))
        }
        for account in promo.accounts {
            wire(account.id, account.effectiveUpdatedAt, .account(account))
        }
        for exp in promo.experiments {
            wire(exp.id, exp.updatedAt, .experiment(exp))
        }
        for interaction in promo.interactions {
            wire(interaction.id, interaction.updatedAt, .interaction(interaction))
        }
        for campaign in promo.campaigns {
            wire(campaign.id, campaign.updatedAt, .campaign(campaign))
        }
        for source in promo.competitorSources {
            wire(source.id, source.effectiveUpdatedAt, .competitor(source))
        }
        // Tombstone（v0.8.95 件 1）：同一 id 既在实体列表又有墓碑时只发实体
        // （复活路径已清墓碑；这里再兜一层，避免同一 client_id 一推两条）。
        let liveIDs = Set(promo.goals.map(\.id.uuidString)
            + promo.posts.map(\.id.uuidString)
            + promo.accounts.map(\.id.uuidString)
            + promo.experiments.map(\.id.uuidString)
            + promo.interactions.map(\.id.uuidString)
            + promo.campaigns.map(\.id.uuidString)
            + promo.competitorSources.map(\.id.uuidString))
        for (id, deletedAt) in promo.pendingDeletions where !liveIDs.contains(id) {
            items.append(encryptedTombstone(
                domain: .promotion, realID: id, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyPromotion(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let promo = promotionStore
        // 本机实体反查表（v0.8.95 件 1）：墓碑 payload 为 NULL，只能拿 clientId
        // （HMAC）与本端候选集正向匹配；删除动作与戳一起登记，供 LWW 判定。
        var localUpdatedAt: [String: Date] = [:]
        var removeLocal: [String: (Bool) -> Void] = [:]
        for goal in promo.goals {
            localUpdatedAt[goal.id.uuidString] = goal.effectiveUpdatedAt
            removeLocal[goal.id.uuidString] = { promo.removeGoal(goal.id, recordTombstone: $0) }
        }
        for post in promo.posts {
            localUpdatedAt[post.id.uuidString] = post.updatedAt
            removeLocal[post.id.uuidString] = { promo.removePost(post.id, recordTombstone: $0) }
        }
        for account in promo.accounts {
            localUpdatedAt[account.id.uuidString] = account.effectiveUpdatedAt
            removeLocal[account.id.uuidString] = { promo.removeAccount(account.id, recordTombstone: $0) }
        }
        for experiment in promo.experiments {
            localUpdatedAt[experiment.id.uuidString] = experiment.updatedAt
            removeLocal[experiment.id.uuidString] = { promo.removeExperiment(experiment.id, recordTombstone: $0) }
        }
        for interaction in promo.interactions {
            localUpdatedAt[interaction.id.uuidString] = interaction.updatedAt
            removeLocal[interaction.id.uuidString] = { promo.removeInteraction(interaction.id, recordTombstone: $0) }
        }
        for campaign in promo.campaigns {
            localUpdatedAt[campaign.id.uuidString] = campaign.updatedAt
            removeLocal[campaign.id.uuidString] = { promo.removeCampaign(campaign.id, recordTombstone: $0) }
        }
        for source in promo.competitorSources {
            localUpdatedAt[source.id.uuidString] = source.effectiveUpdatedAt
            removeLocal[source.id.uuidString] = { promo.removeCompetitorSource(source.id, recordTombstone: $0) }
        }
        let tombstoned = matchPullTombstones(items, master: master, domain: .promotion,
                                             candidateIDs: Array(localUpdatedAt.keys))

        var remotePayloads: [(id: String, payload: SyncPromotion.SyncPayload, updatedAt: Date, deleted: Bool)] = []
        for item in items {
            guard let encrypted = item.payload,
                  let decrypted: SyncPromotion.SyncPayload = try? SyncCrypto.decrypt(
                encrypted, domain: .promotion,
                masterKeyBase64: master, as: SyncPromotion.SyncPayload.self) else { continue }
            remotePayloads.append((
                id: item.clientId,
                payload: decrypted,
                updatedAt: item.clientUpdatedAt,
                deleted: item.deleted ?? false
            ))
        }
        guard !remotePayloads.isEmpty || !tombstoned.isEmpty else { return }

        // HMAC 反查表
        var hmacToEntity: [String: Date] = [:]
        func register(_ id: UUID, _ updatedAt: Date) {
            hmacToEntity[SyncPromotion.clientID(for: id.uuidString, masterKeyBase64: master)] = updatedAt
        }
        promo.goals.forEach { register($0.id, $0.effectiveUpdatedAt) }
        promo.posts.forEach { register($0.id, $0.updatedAt) }
        promo.accounts.forEach { register($0.id, $0.effectiveUpdatedAt) }
        promo.experiments.forEach { register($0.id, $0.updatedAt) }
        promo.interactions.forEach { register($0.id, $0.updatedAt) }
        promo.campaigns.forEach { register($0.id, $0.updatedAt) }
        promo.competitorSources.forEach { register($0.id, $0.effectiveUpdatedAt) }

        // 本机墓碑的 LWW（v0.8.95 件 1）：远端条目比删除时刻新 = "改在删之后"，
        // 复活并清墓碑；否则保持删除（不把别人的旧条目带回来）。
        func blockedByLocalDeletion(_ id: UUID, remoteUpdatedAt: Date) -> Bool {
            guard let deletedAt = promo.pendingDeletions[id.uuidString] else { return false }
            if PromotionTombstones.shouldResurrect(localDeletedAt: deletedAt,
                                                   remoteUpdatedAt: remoteUpdatedAt) {
                promo.forgetDeletion(id)
                return false
            }
            return true
        }

        applyRemotely {
            // 远端墓碑：本机更新更晚（严格大于）则保留本机，否则按删除处理；
            // 删除动作不记本地墓碑（否则会把别人的删除再推回去）。
            for (id, tombstoneAt) in tombstoned {
                guard let local = localUpdatedAt[id] else { continue }
                if local > tombstoneAt { continue }
                removeLocal[id]?(false)
            }
            for (_, payload, updatedAt, deleted) in remotePayloads {
                switch payload {
                case .goal(let v):
                    if deleted { promo.removeGoal(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    _ = promo.saveGoal(v)
                case .post(let v):
                    if deleted { promo.removePost(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    _ = promo.savePost(v)
                case .account(let v):
                    if deleted { promo.removeAccount(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    _ = promo.saveAccount(v)
                case .experiment(let v):
                    if deleted { promo.removeExperiment(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    _ = promo.saveExperiment(v)
                case .interaction(let v):
                    if deleted { promo.removeInteraction(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    if promo.interactions.contains(where: { $0.id == v.id }) {
                        _ = promo.replyInteraction(id: v.id, reply: v.reply, status: v.status)
                    } else {
                        promo.logInteractions([v])
                    }
                case .campaign(let v):
                    if deleted { promo.removeCampaign(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    _ = promo.updateCampaignFull(v)
                case .competitor(let v):
                    if deleted { promo.removeCompetitorSource(v.id, recordTombstone: false); continue }
                    if blockedByLocalDeletion(v.id, remoteUpdatedAt: updatedAt) { continue }
                    if let l = hmacToEntity[SyncPromotion.clientID(for: v.id.uuidString, masterKeyBase64: master)], updatedAt <= l { continue }
                    _ = promo.saveCompetitorSource(v)
                }
            }
        }
    }

    private func clearPromotionPending(_ serverIDs: Set<String>, master: String) {
        promotionStore.clearPendingDeletions(serverIDs) { realID in
            SyncPromotion.clientID(for: realID, masterKeyBase64: master)
        }
    }

    // MARK: - Jobs 同步域（v0.8.10 第十二域）

    private func collectJobs(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for job in jobStore.jobs {
            items.append(encryptedWire(
                domain: .jobs, realID: job.id.uuidString,
                clientUpdatedAt: job.updatedAt, deleted: false,
                payload: job, master: master))
        }
        for (id, deletedAt) in jobStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .jobs, realID: id.uuidString, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyJobs(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        guard !items.isEmpty else { return }
        // HMAC 反查表：本地条目 id → updatedAt（LWW 比较基准）。
        var hmacToLocal: [String: Date] = [:]
        var hmacToJobID: [String: UUID] = [:]
        for job in jobStore.jobs {
            let hmac = SyncPromotion.clientID(for: job.id.uuidString, masterKeyBase64: master)
            hmacToLocal[hmac] = job.updatedAt
            hmacToJobID[hmac] = job.id
        }
        // 墓碑 payload 为 NULL（服务端不保留已删内容）：按 HMAC 反查本机条目。
        let tombstoned = matchPullTombstones(items, master: master, domain: .jobs,
                                             candidateIDs: jobStore.jobs.map(\.id.uuidString))
        applyRemotely {
            for (id, tombstoneAt) in tombstoned {
                let hmac = SyncPromotion.clientID(for: id, masterKeyBase64: master)
                guard let uuid = hmacToJobID[hmac] else { continue }
                if let localAt = hmacToLocal[hmac], localAt > tombstoneAt { continue }
                jobStore.removeForSync(id: uuid)
            }
            for item in items {
                guard let encrypted = item.payload,
                      let record = try? SyncCrypto.decrypt(
                    encrypted, domain: .jobs,
                    masterKeyBase64: master, as: JobRecord.self) else { continue }
                let hmac = SyncPromotion.clientID(for: record.id.uuidString, masterKeyBase64: master)
                if item.deleted == true {
                    if hmacToLocal[hmac] != nil { jobStore.removeForSync(id: record.id) }
                    continue
                }
                if let localAt = hmacToLocal[hmac], item.clientUpdatedAt <= localAt { continue }
                jobStore.upsertForSync(record)
            }
        }
    }

    private func clearJobsPending(_ serverIDs: Set<String>, master: String) {
        let ids = serverIDs.compactMap { UUID(uuidString: $0) }
        jobStore.clearPendingDeletions(serverIDs: Set(ids))
    }

    // MARK: - 摘录域（v0.8.17 第十三域）

    private func collectExcerpts(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for excerpt in excerptStore.excerpts {
            items.append(encryptedWire(
                domain: .excerpts, realID: excerpt.id.uuidString,
                clientUpdatedAt: excerpt.updatedAt, deleted: false,
                payload: excerpt, master: master))
        }
        for (id, deletedAt) in excerptStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .excerpts, realID: id, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyExcerpts(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        guard !items.isEmpty else { return }
        var hmacToLocal: [String: Date] = [:]
        var hmacToExcerptID: [String: UUID] = [:]
        for excerpt in excerptStore.excerpts {
            let hmac = SyncPromotion.clientID(for: excerpt.id.uuidString,
                                              masterKeyBase64: master)
            hmacToLocal[hmac] = excerpt.updatedAt
            hmacToExcerptID[hmac] = excerpt.id
        }
        // 墓碑 payload 为 NULL（服务端不保留已删内容）：按 HMAC 反查本机条目。
        let tombstoned = matchPullTombstones(items, master: master, domain: .excerpts,
                                             candidateIDs: excerptStore.excerpts.map(\.id.uuidString))
        applyRemotely {
            for (id, tombstoneAt) in tombstoned {
                let hmac = SyncPromotion.clientID(for: id, masterKeyBase64: master)
                guard let uuid = hmacToExcerptID[hmac] else { continue }
                if let localAt = hmacToLocal[hmac], localAt > tombstoneAt { continue }
                excerptStore.removeForSync(id: uuid)
                EbookSyncStore.shared.removeRemoteHighlight(excerptID: uuid)
            }
            for item in items {
                guard let encrypted = item.payload,
                      let excerpt = try? SyncCrypto.decrypt(
                    encrypted, domain: .excerpts,
                    masterKeyBase64: master, as: Excerpt.self) else { continue }
                let hmac = SyncPromotion.clientID(for: excerpt.id.uuidString, masterKeyBase64: master)
                if item.deleted == true {
                    if let id = hmacToExcerptID[hmac] {
                        excerptStore.removeForSync(id: id)
                        EbookSyncStore.shared.removeRemoteHighlight(excerptID: id)
                    }
                    continue
                }
                if let localAt = hmacToLocal[hmac], item.clientUpdatedAt <= localAt { continue }
                excerptStore.upsertForSync(excerpt)
                EbookSyncStore.shared.applyRemoteExcerpt(excerpt)
            }
        }
    }

    private func clearExcerptsPending(_ serverIDs: Set<String>, master: String) {
        excerptStore.clearPendingDeletions(serverIDs: Set(serverIDs.compactMap { UUID(uuidString: $0) }))
    }

    // MARK: - 剪贴板域（v0.8.20 第十四域，opt-in 默认关）

    private func collectClipboard(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for entry in clipboardStore.entries {
            items.append(encryptedWire(
                domain: .clipboard, realID: entry.id.uuidString,
                clientUpdatedAt: entry.capturedAt, deleted: false,
                payload: entry, master: master))
        }
        for (id, deletedAt) in clipboardStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .clipboard, realID: id, clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyClipboard(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        guard !items.isEmpty else { return }
        var hmacToLocal: [String: Date] = [:]
        var hmacToEntryID: [String: UUID] = [:]
        for entry in clipboardStore.entries {
            let hmac = SyncPromotion.clientID(for: entry.id.uuidString, masterKeyBase64: master)
            hmacToLocal[hmac] = entry.capturedAt
            hmacToEntryID[hmac] = entry.id
        }
        // 墓碑 payload 为 NULL（服务端不保留已删内容）：按 HMAC 反查本机条目。
        let tombstoned = matchPullTombstones(items, master: master, domain: .clipboard,
                                             candidateIDs: clipboardStore.entries.map(\.id.uuidString))
        applyRemotely {
            for (id, tombstoneAt) in tombstoned {
                let hmac = SyncPromotion.clientID(for: id, masterKeyBase64: master)
                guard let uuid = hmacToEntryID[hmac] else { continue }
                if let localAt = hmacToLocal[hmac], localAt > tombstoneAt { continue }
                clipboardStore.removeForSync(id: uuid)
            }
            for item in items {
                guard let encrypted = item.payload,
                      let entry = try? SyncCrypto.decrypt(
                    encrypted, domain: .clipboard,
                    masterKeyBase64: master, as: ClipboardHistoryStore.Entry.self) else { continue }
                let hmac = SyncPromotion.clientID(for: entry.id.uuidString, masterKeyBase64: master)
                if item.deleted == true {
                    if hmacToLocal[hmac] != nil { clipboardStore.removeForSync(id: entry.id) }
                    continue
                }
                if let localAt = hmacToLocal[hmac], item.clientUpdatedAt <= localAt { continue }
                clipboardStore.upsertForSync(entry)
            }
        }
    }

    private func clearClipboardPending(_ serverIDs: Set<String>, master: String) {
        clipboardStore.clearPendingDeletions(serverIDs: Set(serverIDs.compactMap { UUID(uuidString: $0) }))
    }

    // MARK: - 电子书域（v0.8.37）

    private func collectEbooks(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        let books = EbookLibraryStore.shared.books
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for book in books {
            let stamp = max(book.syncUpdatedAt ?? .distantPast,
                            max(book.lastOpenedAt ?? .distantPast, book.addedAt))
            items.append(encryptedWire(
                domain: .ebooks, realID: EbookSyncCore.bookID(hash: book.hash),
                clientUpdatedAt: stamp, deleted: false,
                payload: EbookSyncCore.bookPayload(book), master: master))
            for bookmark in EbookBookmarkStore.load(book.id) {
                let payload = EbookSyncBookmarkPayload(
                    bookHash: book.hash, bookmark: bookmark,
                    updatedAt: bookmark.createdAt)
                items.append(encryptedWire(
                    domain: .ebooks,
                    realID: EbookSyncCore.bookmarkID(bookHash: book.hash,
                                                     bookmarkID: bookmark.id),
                    clientUpdatedAt: bookmark.createdAt, deleted: false,
                    payload: payload, master: master))
            }
        }
        for (key, deletedAt) in EbookSyncStore.shared.pendingBookmarkDeletions {
            guard let (hash, id) = ebooksDeletionParts(key) else { continue }
            items.append(encryptedTombstone(
                domain: .ebooks,
                realID: EbookSyncCore.bookmarkID(bookHash: hash, bookmarkID: id),
                clientUpdatedAt: deletedAt, master: master))
        }
        let stats = ReadingStatsStore.shared.syncPayload(deviceID: deviceID)
        if !stats.days.isEmpty || !stats.books.isEmpty || !stats.pagesByDay.isEmpty {
            items.append(encryptedWire(
                domain: .ebooks, realID: "stats:\(deviceID)",
                clientUpdatedAt: stats.updatedAt, deleted: false,
                payload: stats, master: master))
        }
        return items
    }

    private func applyEbooks(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let bookItems = decryptItems(items, domain: .ebooks, master: master,
                                     as: EbookSyncBookPayload.self) { item, payload in
            SyncWireItem(clientId: item.clientId,
                         clientUpdatedAt: item.clientUpdatedAt,
                         deleted: item.deleted, payload: payload,
                         updatedAt: item.updatedAt)
        }
        let bookmarkItems = decryptItems(items, domain: .ebooks, master: master,
                                         as: EbookSyncBookmarkPayload.self) { item, payload in
            SyncWireItem(clientId: item.clientId,
                         clientUpdatedAt: item.clientUpdatedAt,
                         deleted: item.deleted, payload: payload,
                         updatedAt: item.updatedAt)
        }
        let statsItems = decryptItems(items, domain: .ebooks, master: master,
                                      as: ReadingStatsPayload.self) { item, payload in
            SyncWireItem(clientId: item.clientId,
                         clientUpdatedAt: item.clientUpdatedAt,
                         deleted: item.deleted, payload: payload,
                         updatedAt: item.updatedAt)
        }

        let books = EbookLibraryStore.shared.books
        var candidates: [String] = []
        for book in books {
            for bookmark in EbookBookmarkStore.load(book.id) {
                candidates.append(EbookSyncCore.bookmarkID(
                    bookHash: book.hash, bookmarkID: bookmark.id))
            }
        }
        for key in EbookSyncStore.shared.pendingBookmarkDeletions.keys {
            guard let (hash, id) = ebooksDeletionParts(key) else { continue }
            candidates.append(EbookSyncCore.bookmarkID(bookHash: hash, bookmarkID: id))
        }
        for (hash, payloads) in EbookSyncStore.shared.orphanBookmarks {
            for payload in payloads {
                candidates.append(EbookSyncCore.bookmarkID(
                    bookHash: hash, bookmarkID: payload.bookmark.id))
            }
        }
        let tombstones = matchPullTombstones(
            items, master: master, domain: .ebooks, candidateIDs: candidates)

        for item in bookItems {
            guard let payload = item.payload else { continue }
            if !EbookLibraryStore.shared.applyRemoteBook(payload) {
                EbookSyncStore.shared.saveOrphanBook(payload)
            }
        }

        var deletedByBook: [String: Set<UUID>] = [:]
        for realID in tombstones.keys {
            guard let (hash, id) = ebooksDeletionPartsFromRealID(realID) else { continue }
            deletedByBook[hash, default: []].insert(id)
            EbookSyncStore.shared.clearBookmarkDeletions(
                keys: [EbookSyncStore.shared.deletionKey(bookHash: hash,
                                                         bookmarkID: id)])
            EbookSyncStore.shared.removeOrphanBookmark(bookHash: hash, bookmarkID: id)
        }

        let grouped = Dictionary(grouping: bookmarkItems.compactMap(\.payload),
                                 by: { $0.bookHash.lowercased() })
        let hashes = Set(grouped.keys).union(deletedByBook.keys)
        for hash in hashes {
            guard let book = EbookLibraryStore.shared.books.first(where: {
                $0.hash.lowercased() == hash
            }) else {
                for payload in grouped[hash] ?? [] {
                    EbookSyncStore.shared.saveOrphanBookmark(payload)
                }
                continue
            }
            let local = EbookBookmarkStore.load(book.id)
            let remote = grouped[hash] ?? []
            let deleted = deletedByBook[hash] ?? []
            let merged = EbookSyncCore.mergeBookmarks(
                local: local, remote: remote, deletedIDs: deleted)
            if merged != local {
                EbookBookmarkStore.save(merged, for: book.id)
                NotificationCenter.default.post(
                    name: .ebookBookmarksDidSync, object: book.id)
            }
        }

        for item in statsItems {
            guard let payload = item.payload, payload.deviceID != deviceID else { continue }
            ReadingStatsStore.shared.applySyncPayload(payload)
        }
    }

    private func clearEbooksPending(_ serverIDs: Set<String>, master: String) {
        var keys: Set<String> = []
        for key in EbookSyncStore.shared.pendingBookmarkDeletions.keys {
            guard let (hash, id) = ebooksDeletionParts(key) else { continue }
            let realID = EbookSyncCore.bookmarkID(bookHash: hash, bookmarkID: id)
            guard let hmac = try? SyncCrypto.hmacClientID(
                realID, domain: .ebooks, masterKeyBase64: master) else { continue }
            if serverIDs.contains(hmac) { keys.insert(key) }
        }
        EbookSyncStore.shared.clearBookmarkDeletions(keys: keys)
    }

    private func ebooksDeletionParts(_ key: String) -> (String, UUID)? {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        return (parts[0], id)
    }

    private func ebooksDeletionPartsFromRealID(_ realID: String) -> (String, UUID)? {
        let parts = realID.split(separator: ":").map(String.init)
        guard parts.count == 3, parts[0] == "bookmark",
              let id = UUID(uuidString: parts[2]) else { return nil }
        return (parts[1], id)
    }

    // MARK: - Agent 偏好域（自定义系统提示词 + 模型档案 + 自定义搜索引擎）

    private static let agentPromptKey = "system-prompt"

    /// 一条系统提示词记录 + 档案 / 自定义引擎各一条（v0.8.92 件 2）。提示词按"上次
    /// 已知值"去重；档案与引擎数量少，域脏了就整批上送（没变的条目同刻，服务端忽略）。
    private func collectAgentPrefs(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items = collectAgentPrompt(master: master)
        for item in agentPreferenceStore.syncProfileItems() where item.updatedAt > .distantPast {
            items.append(encryptedWire(domain: .agentPrefs, realID: item.recordKey,
                                       clientUpdatedAt: item.updatedAt, deleted: false,
                                       payload: item, master: master))
        }
        for (key, deletedAt) in agentPreferenceStore.removedProfileStamps {
            items.append(encryptedTombstone(domain: .agentPrefs, realID: key,
                                            clientUpdatedAt: deletedAt, master: master))
        }
        for item in settings.syncEngineItems() where item.updatedAt > .distantPast {
            items.append(encryptedWire(domain: .agentPrefs, realID: item.recordKey,
                                       clientUpdatedAt: item.updatedAt, deleted: false,
                                       payload: item, master: master))
        }
        for (key, deletedAt) in settings.removedEngineStamps {
            items.append(encryptedTombstone(domain: .agentPrefs, realID: key,
                                            clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func collectAgentPrompt(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        let key = Self.agentPromptKey
        var snapshot = loadSettingsSnapshot()
        var stamps = loadSettingsStamps()
        let now = Date()
        let value = agentPreferenceStore.systemPrompt
        let name = agentPreferenceStore.agentName
        let persona = agentPreferenceStore.agentPersona
        let templates = agentPreferenceStore.customTemplates
        // 四元组相对"上次已知值"无变化 → 不推（collect 空数组 = 本轮不发请求）。
        let unchanged = snapshot[key] == .string(value)
            && loadPrefsSnapshotMeta()["name"] == name
            && loadPrefsSnapshotMeta()["persona"] == persona
            && loadPrefsSnapshotMeta()["templates"] == encodeTemplates(templates)
        guard !unchanged else { return [] }
        snapshot[key] = .string(value)
        var meta = loadPrefsSnapshotMeta()
        meta["name"] = name
        meta["persona"] = persona
        meta["templates"] = encodeTemplates(templates)
        savePrefsSnapshotMeta(meta)
        stamps[key] = now
        saveSettingsStamps(stamps)
        pendingAgentPrefsSnapshot = snapshot
        let payload = AgentPrefsSyncPayload(systemPrompt: value, agentName: name,
                                            agentPersona: persona, customTemplates: templates)
        return [encryptedWire(domain: .agentPrefs, realID: key,
                              clientUpdatedAt: now, deleted: false,
                              payload: payload, master: master)]
    }

    private func commitAgentPrefsSnapshot() {
        if let snapshot = pendingAgentPrefsSnapshot {
            saveSettingsSnapshot(snapshot)
            pendingAgentPrefsSnapshot = nil
        }
    }

    /// agentPrefs 附加快照（名字/语气/模板）：快照主表只存 string 值，
    /// 这三个塞不进 SettingsSyncValue——单独放 UserDefaults（键 aiPrefsMeta）。
    private func loadPrefsSnapshotMeta() -> [String: String] {
        if let data = AppPrefs.defaults.data(forKey: "aiPrefsMeta"),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            return decoded
        }
        return [:]
    }

    private func savePrefsSnapshotMeta(_ meta: [String: String]) {
        if let data = try? JSONEncoder().encode(meta) {
            AppPrefs.defaults.set(data, forKey: "aiPrefsMeta")
        }
    }

    private func encodeTemplates(_ templates: [AgentQuickTemplate]) -> String {
        guard let data = try? JSONEncoder().encode(templates) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// 提示词记录 + 档案 / 引擎记录按形状各自认领（解不成 `AgentPrefsSyncPayload` 的
    /// 才是后两种）。档案与引擎按条 LWW：本机更新的保留（下轮以新戳上送），远端新的
    /// 盖写，远端墓碑删本地。
    private func applyAgentPrefs(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        var stamps = loadSettingsStamps()
        var snapshot = loadSettingsSnapshot()
        var remoteProfiles: [SyncWireItem<ModelProfileSyncItem>] = []
        var remoteEngines: [SyncWireItem<SearchEngineSyncItem>] = []
        var tombstoneItems: [SyncWireItem<SyncEncryptedPayload>] = []
        for item in items {
            if item.deleted == true {
                tombstoneItems.append(item)
                continue
            }
            guard let envelope = item.payload else { continue }
            if let payload = try? SyncCrypto.decrypt(
                envelope, domain: .agentPrefs, masterKeyBase64: master,
                as: AgentPrefsSyncPayload.self) {
                agentPreferenceStore.systemPrompt = payload.systemPrompt
                if let name = payload.agentName { agentPreferenceStore.agentName = name }
                if let persona = payload.agentPersona { agentPreferenceStore.agentPersona = persona }
                if let templates = payload.customTemplates { agentPreferenceStore.customTemplates = templates }
                stamps[Self.agentPromptKey] = item.clientUpdatedAt
                snapshot[Self.agentPromptKey] = .string(payload.systemPrompt)
                continue
            }
            // 内置预设不同步（各设备的内置档案 id 不同）。
            if let payload = try? SyncCrypto.decrypt(
                envelope, domain: .agentPrefs, masterKeyBase64: master, as: ModelProfileSyncItem.self),
               !payload.isBuiltin {
                remoteProfiles.append(SyncWireItem(
                    clientId: payload.recordKey, clientUpdatedAt: item.clientUpdatedAt, deleted: false,
                    payload: payload, updatedAt: item.updatedAt))
                continue
            }
            if let payload = try? SyncCrypto.decrypt(
                envelope, domain: .agentPrefs, masterKeyBase64: master, as: SearchEngineSyncItem.self) {
                remoteEngines.append(SyncWireItem(
                    clientId: payload.recordKey, clientUpdatedAt: item.clientUpdatedAt, deleted: false,
                    payload: payload, updatedAt: item.updatedAt))
            }
        }
        let hmac = { (key: String) in
            (try? SyncCrypto.hmacClientID(key, domain: .agentPrefs, masterKeyBase64: master)) ?? ""
        }
        // 墓碑没有载荷可解：按 HMAC 在本机候选集（本地条目 + 待删清单）里认回。
        // 提示词记录没有删除语义，认回也不落地。
        let localProfiles = agentPreferenceStore.syncProfileItems()
        let profileTombstones: [SyncWireItem<ModelProfileSyncItem>] = CredentialSync.resolvingTombstones(
            tombstoneItems,
            candidates: localProfiles.map(\.recordKey) + Array(agentPreferenceStore.removedProfileStamps.keys),
            hmacOf: hmac)
        let mergedProfiles = AgentItemSync.mergeProfiles(
            base: localProfiles, remote: remoteProfiles + profileTombstones)
        if mergedProfiles != localProfiles {
            agentPreferenceStore.applySyncedProfiles(mergedProfiles)
        }
        let localEngines = settings.syncEngineItems()
        let engineTombstones: [SyncWireItem<SearchEngineSyncItem>] = CredentialSync.resolvingTombstones(
            tombstoneItems,
            candidates: localEngines.map(\.recordKey) + Array(settings.removedEngineStamps.keys),
            hmacOf: hmac)
        let mergedEngines = AgentItemSync.mergeEngines(
            base: localEngines, remote: remoteEngines + engineTombstones)
        if mergedEngines != localEngines {
            settings.applySyncedEngines(mergedEngines)
        }
        saveSettingsStamps(stamps)
        saveSettingsSnapshot(snapshot)
    }

    /// 被服务端接受的档案 / 引擎墓碑清出待删清单。
    private func clearAgentPrefsTombstones(_ serverIDs: Set<String>, master: String) {
        let hmac = { (key: String) in
            (try? SyncCrypto.hmacClientID(key, domain: .agentPrefs, masterKeyBase64: master)) ?? ""
        }
        agentPreferenceStore.clearRemovedProfiles(
            ids: Set(agentPreferenceStore.removedProfileStamps.keys.filter { serverIDs.contains(hmac($0)) }))
        settings.clearRemovedEngines(
            ids: Set(settings.removedEngineStamps.keys.filter { serverIDs.contains(hmac($0)) }))
    }

    /// 本机即时写入（桥/测试用）：应用 + 盖戳 + 标脏（**不写快照**——快照语义是
    /// "与服务器已一致"，写快照会让这次变更永远推不上去），下个防抖周期上推。
    func applyExternalSetting(key: String, value: SettingsSyncValue) -> Bool {
        guard let entry = SettingsSync.entry(forKey: key), entry.apply(settings, value) else {
            return false
        }
        var stamps = loadSettingsStamps()
        stamps[key] = Date()
        saveSettingsStamps(stamps)
        dirtyDomains.insert(.settings)
        scheduleChangeSync()
        return true
    }

    private func loadSettingsStamps() -> [String: Date] {
        guard let data = defaults.data(forKey: settingsStampsKey) else { return [:] }
        return (try? SyncJSON.makeDecoder().decode([String: Date].self, from: data)) ?? [:]
    }

    private func saveSettingsStamps(_ stamps: [String: Date]) {
        defaults.set(try? SyncJSON.makeEncoder().encode(stamps), forKey: settingsStampsKey)
    }

    private func loadSettingsSnapshot() -> [String: SettingsSyncValue] {
        guard let data = defaults.data(forKey: settingsSnapshotKey) else { return [:] }
        return (try? SyncJSON.makeDecoder().decode([String: SettingsSyncValue].self, from: data)) ?? [:]
    }

    private func saveSettingsSnapshot(_ snapshot: [String: SettingsSyncValue]) {
        defaults.set(try? SyncJSON.makeEncoder().encode(snapshot), forKey: settingsSnapshotKey)
    }

    // MARK: - 订阅域（v0.8.45 第十六域；整体快照 LWW，opt-in 默认关）

    private static let feedsSnapshotKey = "sync.feeds.snapshot"
    private var pendingFeedsSnapshot: String?

    private func loadFeedsSyncSnapshot() -> String {
        defaults.string(forKey: Self.feedsSnapshotKey) ?? ""
    }

    private func collectFeeds(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        let payload = FeedSyncCore.buildPayload(feeds: FeedStore.shared.feeds,
                                                items: FeedStore.shared.items)
        guard let encoded = try? SyncJSON.makeEncoder().encode(payload),
              let json = String(data: encoded, encoding: .utf8) else { return [] }
        // 相对"上次已知快照"无变化 → 不推（collect 空数组 = 本轮不发请求）。
        let unchanged = loadFeedsSyncSnapshot() == json
        guard !unchanged else { return [] }
        let now = Date()
        defaults.set(json, forKey: Self.feedsSnapshotKey)
        pendingFeedsSnapshot = json
        return [encryptedWire(domain: .feeds, realID: "feeds-library",
                              clientUpdatedAt: now, deleted: false,
                              payload: payload, master: master)]
    }

    private func commitFeedsSnapshot() {
        // collect 已即时落快照（JSON 字符串原子替换）；pending 仅作占位语义。
        pendingFeedsSnapshot = nil
    }

    private func applyFeeds(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        for item in items {
            guard item.deleted != true, let envelope = item.payload else { continue }
            guard let payload = try? SyncCrypto.decrypt(
                envelope, domain: .feeds, masterKeyBase64: master,
                as: FeedSyncPayload.self) else { continue }
            let changes = FeedSyncCore.remoteChanges(
                payload: payload,
                localFeeds: FeedStore.shared.feeds,
                localItems: FeedStore.shared.items)
            FeedStore.shared.applySyncChanges(changes)
        }
    }

    // MARK: - 历史域（opt-in；服务端专表 + 90 天 TTL）

    private func collectHistory(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items = historyStore.entries.map {
            encryptedWire(domain: .history, realID: $0.id.uuidString,
                          clientUpdatedAt: $0.updatedAt ?? $0.timestamp, deleted: false,
                          payload: HistorySync.payload($0), master: master)
        }
        for (id, deletedAt) in historyStore.pendingDeletions {
            items.append(encryptedTombstone(
                domain: .history, realID: id.uuidString,
                clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyHistory(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        let decrypted = decryptItems(items, domain: .history, master: master, as: HistorySyncPayload.self) { item, payload in
            SyncWireItem<HistorySyncPayload>(
                clientId: payload.id.uuidString,
                clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted,
                payload: payload,
                updatedAt: item.updatedAt
            )
        }
        var merged = HistorySync.merge(base: historyStore.entries, remote: decrypted)
        PullTombstones.apply(
            to: &merged,
            deleted: matchPullTombstones(
                items, master: master, domain: .history,
                candidateIDs: historyStore.entries.map { $0.id.uuidString }),
            idOf: { $0.id.uuidString }, updatedAtOf: { $0.updatedAt })
        historyStore.replaceForSync(merged)
    }

    private func clearHistoryPending(_ serverIDs: Set<String>, master: String) {
        let real = historyStore.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0.uuidString, domain: .history, masterKeyBase64: master)) ?? "")
        }
        historyStore.clearPendingDeletions(Set(real))
    }

    // MARK: - 白板域（0.6.8 第九类，每会话一文档的 KV 域）

    /// 白板图片的 blob 引用（sha256 → blob id / 大小 / 上传时间）。**落盘**
    ///（v0.8.94 件 4）：v0.8.93 的内存缓存每次重启都会把每张图重传一遍，白占
    /// 账号配额；现在重启直接复用，满 3.5 天续命（blob 留 7 天）。
    private var whiteboardBlobRefs: [String: WhiteboardSync.BlobRef] = SyncStore.loadWhiteboardBlobRefs()
    private static let whiteboardBlobRefsKey = "sync.whiteboard.blobs"

    private static func loadWhiteboardBlobRefs() -> [String: WhiteboardSync.BlobRef] {
        let loaded = DiskStore.load([String: WhiteboardSync.BlobRef].self, key: whiteboardBlobRefsKey) ?? [:]
        return WhiteboardSync.pruneRefs(loaded)
    }

    private func persistWhiteboardBlobRefs() {
        whiteboardBlobRefs = WhiteboardSync.pruneRefs(whiteboardBlobRefs)
        DiskStore.save(whiteboardBlobRefs, key: Self.whiteboardBlobRefsKey)
    }

    /// 白板图片上传（v0.8.93 件 2）：collect 前把待同步的图片块传成 blob
    /// （`to=sync`，账号级；单图 ≤2MB、每板 ≤4 张）。加密用**同步主密钥**的
    /// 白板域 blob 密钥——与远程会话密钥是两套。
    private func prepareWhiteboardImages(token: String, master: String) async {
        var touchedBoards: Set<String> = []
        for (conversationId, spec) in WhiteboardStore.shared.boardsByConversation {
            var uploaded = 0
            for block in spec.blocks where block.type == WhiteboardBlock.Kind.image {
                guard let data = WhiteboardSync.dataURIBytes(block.content) else { continue }
                let sha = SyncCrypto.sha256Hex(data)
                if let ref = whiteboardBlobRefs[sha] {
                    if !WhiteboardSync.needsRefresh(ref, now: Date().timeIntervalSince1970) { continue }
                    // 到期前续命（v0.8.94 件 4）：一次很小的 POST，不重传图片。
                    do {
                        try await SyncAPIClient.remoteBlobRenew(
                            baseURL: serverBaseURL, accessToken: token, id: ref.blob)
                        whiteboardBlobRefs[sha]?.uploadedAt = Date().timeIntervalSince1970
                        persistWhiteboardBlobRefs()
                        continue
                    } catch SyncBlobError.notFound {
                        // 过期 / 被清：引用作废，下面重传换新 id，板也要推一次。
                        whiteboardBlobRefs[sha] = nil
                        persistWhiteboardBlobRefs()
                    } catch {
                        // 网络抖动：本轮跳过（下轮再试），不重传——否则会狂传。
                        Log.app.info("whiteboard sync: renew deferred — \(error.localizedDescription, privacy: .public)")
                        continue
                    }
                }
                guard data.count <= WhiteboardSync.maxImageBytes else {
                    Log.app.info("whiteboard sync: image over 2MB — placeholder only")
                    continue
                }
                guard uploaded < WhiteboardSync.maxImagesPerBoard else { continue }
                do {
                    let cipher = try SyncCrypto.sealData(data, domain: .whiteboard,
                                                         masterKeyBase64: master)
                    let stored = try await SyncAPIClient.remoteBlobUpload(
                        baseURL: serverBaseURL, accessToken: token, deviceID: deviceID,
                        recipient: "sync", meta: "", ciphertext: cipher)
                    whiteboardBlobRefs[sha] = WhiteboardSync.BlobRef(
                        blob: stored.id, sizeBytes: data.count,
                        uploadedAt: Date().timeIntervalSince1970)
                    persistWhiteboardBlobRefs()
                    uploaded += 1
                    touchedBoards.insert(conversationId)
                } catch {
                    Log.app.warning("whiteboard sync: image upload failed — \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        // 引用变了（首次上传或重传）→ 把这几块板推一次，别的设备才拿得到新 id。
        for id in touchedBoards {
            WhiteboardStore.shared.markRefreshed(conversationID: id)
        }
    }

    /// 白板补图（v0.8.93 件 2）：apply 之后把远端占位符换成真实图片。
    /// 下载 → 解密 → 校验 SHA-256 → attachImage（不盖 updatedTimes）。
    private func fillWhiteboardImages(token: String, master: String) async {
        for (conversationId, spec) in WhiteboardStore.shared.boardsByConversation {
            for block in spec.blocks where block.type == WhiteboardBlock.Kind.image {
                guard let ref = WhiteboardSync.parseBlobPlaceholder(block.content) else { continue }
                do {
                    let cipher = try await SyncAPIClient.remoteBlobDownload(
                        baseURL: serverBaseURL, accessToken: token, id: ref.blob)
                    let data = try SyncCrypto.openData(cipher, domain: .whiteboard,
                                                       masterKeyBase64: master)
                    guard SyncCrypto.sha256Hex(data) == ref.sha256 else {
                        Log.app.warning("whiteboard sync: image hash mismatch — kept placeholder")
                        continue
                    }
                    // 补回来的图也记进引用表：下一轮 collect 用同一个引用；到期后
                    // 由持有原图的设备续命（404 时重传换新引用）。
                    if whiteboardBlobRefs[ref.sha256] == nil {
                        whiteboardBlobRefs[ref.sha256] = WhiteboardSync.BlobRef(
                            blob: ref.blob, sizeBytes: data.count,
                            uploadedAt: Date().timeIntervalSince1970)
                        persistWhiteboardBlobRefs()
                    }
                    WhiteboardStore.shared.attachImage(
                        dataURI: "data:\(ref.mime);base64,\(data.base64EncodedString())",
                        conversationID: conversationId, blockID: block.id)
                } catch {
                    // 过期（7 天）/ 网络问题：保持占位符，下轮再试
                    Log.app.info("whiteboard sync: image fill deferred — \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private func collectWhiteboards(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for (conversationId, spec) in WhiteboardStore.shared.boardsByConversation {
            // 无戳的旧板（v2 存储迁移前创建且未变更过）：盖当前时间参与 LWW，
            // 下轮起以真实变更时间滚动。
            let updatedAt = WhiteboardStore.shared.updatedTimes[conversationId] ?? Date()
            var blobs: [String: WhiteboardSync.BlobImage] = [:]
            for block in spec.blocks where block.type == WhiteboardBlock.Kind.image {
                guard let data = WhiteboardSync.dataURIBytes(block.content) else { continue }
                let sha = SyncCrypto.sha256Hex(data)
                if let ref = whiteboardBlobRefs[sha] {
                    blobs[block.id.uuidString] = WhiteboardSync.BlobImage(
                        uuid: block.id.uuidString, sha256: sha,
                        sizeBytes: ref.sizeBytes, blob: ref.blob)
                }
            }
            guard let payload = WhiteboardSync.payload(
                for: spec, conversationId: conversationId,
                updatedAt: updatedAt, blobs: blobs) else {
                Log.app.warning("whiteboard sync: board \(conversationId, privacy: .public) over payload budget — skipped")
                continue
            }
            items.append(encryptedWire(domain: .whiteboard, realID: conversationId,
                                       clientUpdatedAt: updatedAt, deleted: false,
                                       payload: payload, master: master))
        }
        for (id, deletedAt) in WhiteboardStore.shared.pendingDeletions {
            items.append(encryptedTombstone(domain: .whiteboard, realID: id,
                                            clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyWhiteboards(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        // 墓碑（payload NULL）先解出：**正向 HMAC 匹配**本地会话 id——远端删除
        // 跨设备落地（decryptItems 只处理非删除项，平铺域至今缺这一步）。
        var tombstones: [String: Date] = [:]
        let store = WhiteboardStore.shared
        let candidateIDs = store.allConversationIDs + Array(store.pendingDeletions.keys)
        for item in items where item.deleted == true {
            for localID in candidateIDs where item.clientId == (try? SyncCrypto.hmacClientID(
                localID, domain: .whiteboard, masterKeyBase64: master)) {
                tombstones[localID] = item.clientUpdatedAt
            }
        }
        let decrypted = decryptItems(items, domain: .whiteboard, master: master, as: WhiteboardSync.Payload.self) { item, payload in
            SyncWireItem<WhiteboardSync.Payload>(
                clientId: payload.conversationId,
                clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted,
                payload: payload,
                updatedAt: item.updatedAt
            )
        }
        let outcome = WhiteboardSync.apply(
            base: store.boardsByConversation, base: store.updatedTimes,
            remote: decrypted, tombstones: tombstones)
        // 逐键写入（replaceForSync 不进撤销栈、不盖本地戳；objectWillChange
        // 已在本调用外层的 applyingRemote 窗口内）。
        let changedKeys = Set(outcome.boards.keys).union(Set(store.boardsByConversation.keys))
        for key in changedKeys {
            let spec = outcome.boards[key]
            let time = outcome.times[key]
            if spec != store.boardsByConversation[key] || time != store.updatedTimes[key] {
                store.replaceForSync(spec, conversationID: key, updatedAt: time)
            }
        }
    }

    private func clearWhiteboardsPending(_ serverIDs: Set<String>, master: String) {
        let real = WhiteboardStore.shared.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0, domain: .whiteboard, masterKeyBase64: master)) ?? "")
        }
        WhiteboardStore.shared.clearPendingDeletions(Set(real))
    }

    // MARK: 工作区域（v0.7.25 第十域，默认关；每工作区一文档 + savedAt LWW）

    private func collectWorkspaces(master: String) -> [SyncWireItem<SyncEncryptedPayload>] {
        var items: [SyncWireItem<SyncEncryptedPayload>] = []
        for workspace in WorkspaceStore.shared.workspaces {
            guard let payload = Self.workspacePayloadForSync(workspace) else {
                Log.app.warning("workspace sync: \(workspace.id.uuidString, privacy: .public) over payload budget — skipped")
                continue
            }
            items.append(encryptedWire(domain: .workspace, realID: workspace.id.uuidString,
                                       clientUpdatedAt: workspace.savedAt, deleted: false,
                                       payload: payload, master: master))
        }
        for (id, deletedAt) in WorkspaceStore.shared.pendingDeletions {
            items.append(encryptedTombstone(domain: .workspace, realID: id.uuidString,
                                            clientUpdatedAt: deletedAt, master: master))
        }
        return items
    }

    private func applyWorkspaces(_ items: [SyncWireItem<SyncEncryptedPayload>], master: String) {
        var tombstones: [String: Date] = [:]
        let store = WorkspaceStore.shared
        let candidateIDs = store.workspaces.map { $0.id.uuidString }
            + store.pendingDeletions.keys.map { $0.uuidString }
        for item in items where item.deleted == true {
            for localID in candidateIDs where item.clientId == (try? SyncCrypto.hmacClientID(
                localID, domain: .workspace, masterKeyBase64: master)) {
                tombstones[localID] = item.clientUpdatedAt
            }
        }
        let decrypted = decryptItems(items, domain: .workspace, master: master,
                                     as: WorkspaceSync.Payload.self) { item, payload in
            SyncWireItem<WorkspaceSync.Payload>(
                clientId: payload.id, clientUpdatedAt: item.clientUpdatedAt,
                deleted: item.deleted, payload: payload, updatedAt: item.updatedAt)
        }
        var base: [String: WorkspaceSync.Payload] = [:]
        for workspace in store.workspaces {
            if let payload = Self.workspacePayloadForSync(workspace) { base[payload.id] = payload }
        }
        let merged = WorkspaceSync.apply(base: base, remote: decrypted, tombstones: tombstones)
        for (id, payload) in merged {
            if let existing = store.workspaces.first(where: { $0.id.uuidString == id }),
               existing.savedAt == payload.savedAt, existing.name == payload.name {
                continue
            }
            store.replaceForSync(Self.workspace(from: payload))
        }
        for workspace in store.workspaces where merged[workspace.id.uuidString] == nil {
            store.removeForSync(workspace.id)
        }
    }

    private func clearWorkspacePending(_ serverIDs: Set<String>, master: String) {
        let real = WorkspaceStore.shared.pendingDeletions.keys.filter {
            serverIDs.contains((try? SyncCrypto.hmacClientID($0.uuidString, domain: .workspace,
                                                             masterKeyBase64: master)) ?? "")
        }
        WorkspaceStore.shared.clearPendingDeletions(Set(real))
    }

    private static func workspacePayloadForSync(_ workspace: WorkspaceStore.Workspace) -> WorkspaceSync.Payload? {
        WorkspaceSync.payload(
            id: workspace.id.uuidString,
            name: workspace.name,
            tabs: workspace.session.tabs.map {
                WorkspaceSync.TabPayload(url: $0.url, isOnNewTabPage: $0.isOnNewTabPage,
                                         isPinned: $0.isPinned)
            },
            selectedIndex: workspace.session.selectedIndex,
            savedAt: workspace.savedAt)
    }

    /// 远端载荷 → 本地 Workspace：SavedTab 重建（tabID 新生成、sessionState
    /// 为空——机器本地还原状态不带跨端）。
    private static func workspace(from payload: WorkspaceSync.Payload) -> WorkspaceStore.Workspace {
        let tabs = payload.tabs.map {
            SavedTab(tabID: UUID(), url: $0.url, isOnNewTabPage: $0.isOnNewTabPage,
                     isPinned: $0.isPinned, sessionState: nil, containerID: nil)
        }
        let index = tabs.isEmpty ? 0 : min(max(0, payload.selectedIndex), tabs.count - 1)
        return WorkspaceStore.Workspace(
            id: UUID(uuidString: payload.id) ?? UUID(),
            name: payload.name,
            session: SavedSession(tabs: tabs, selectedIndex: index, profileID: nil),
            savedAt: payload.savedAt)
    }

    // MARK: - 加解密小工具

    /// 拉取墓碑 → 本地真实 id（0.6.8：跨设备删除的拉取侧补齐）。墓碑 payload
    /// 为 NULL，只能拿 clientId（HMAC）与**本端候选集**正向匹配；服务器不解读
    /// id，本端持有哪些元素就只能删哪些——没在本地出现过的远端删除天然无感。
    private func matchPullTombstones(
        _ items: [SyncWireItem<SyncEncryptedPayload>], master: String,
        domain: SyncDomain, candidateIDs: [String]
    ) -> [String: Date] {
        var out: [String: Date] = [:]
        let tombstones = items.filter { $0.deleted == true }
        guard !tombstones.isEmpty else { return out }
        for id in candidateIDs {
            guard let hmac = try? SyncCrypto.hmacClientID(id, domain: domain, masterKeyBase64: master)
            else { continue }
            for tombstone in tombstones where tombstone.clientId == hmac {
                out[id] = tombstone.clientUpdatedAt
            }
        }
        return out
    }

    private func encryptedWire<T: Encodable>(
        domain: SyncDomain, realID: String, clientUpdatedAt: Date?,
        deleted: Bool, payload: T?, master: String
    ) -> SyncWireItem<SyncEncryptedPayload> {
        let envelope: SyncEncryptedPayload?
        if let payload, !deleted {
            envelope = try? SyncCrypto.encrypt(payload, domain: domain, masterKeyBase64: master)
        } else {
            envelope = nil
        }
        return SyncWireItem(
            clientId: (try? SyncCrypto.hmacClientID(realID, domain: domain, masterKeyBase64: master)) ?? "",
            clientUpdatedAt: clientUpdatedAt ?? .distantPast,
            deleted: deleted,
            payload: envelope,
            updatedAt: nil
        )
    }

    /// 解密一批线路条目;解不开(密钥不对/密文损坏)的条目跳过——
    /// 指纹校验已在前,走到这里的失败通常是个别历史脏数据。
    private func decryptItems<T: Decodable>(
        _ items: [SyncWireItem<SyncEncryptedPayload>], domain: SyncDomain, master: String,
        as type: T.Type,
        rebuild: (SyncWireItem<SyncEncryptedPayload>, T) -> SyncWireItem<T>
    ) -> [SyncWireItem<T>] {
        var out: [SyncWireItem<T>] = []
        out.reserveCapacity(items.count)
        for item in items {
            if item.deleted == true { continue }
            guard let envelope = item.payload else { continue }
            guard let payload = try? SyncCrypto.decrypt(
                envelope, domain: domain, masterKeyBase64: master, as: type) else { continue }
            out.append(rebuild(item, payload))
        }
        return out
    }

    // MARK: - 令牌 / 设备 / Keychain

    private func cursorKey(_ domain: SyncDomain) -> String {
        "sync.cursor.\(wireName(domain))"
    }

    // MARK: - 同步健康（v0.8.65 批 1，快拨重复事故的可观测收口）

    /// 同址重复检测（"地址即身份"的 URL 域）+ 各域概览。设置页健康卡与
    /// 桥 `GET /sync/health` 消费同一份派生（SyncDomainHealth 纯逻辑）。
    /// 书签域只显示不去重（多处收藏是语义）——auto=false 由 UI 标注豁免。
    func healthReport() -> [String: Any] {
        let duplicates: [[String: Any]] = [
            duplicateRow("quickdials", quickDialStore.dials.map(\.url), autoDedupe: true),
            duplicateRow("bookmarks", bookmarkStore.bookmarks.compactMap(\.url), autoDedupe: false),
            duplicateRow("reading_list", readingListStore.items.compactMap(\.url), autoDedupe: false),
        ]
        let rows: [[String: Any]] = [
            domainRow("bookmarks", bookmarkStore.bookmarks.count,
                      bookmarkStore.pendingDeletions.count),
            domainRow("quickdials", quickDialStore.dials.count,
                      quickDialStore.pendingDeletions.count),
            domainRow("reading_list", readingListStore.items.count,
                      readingListStore.pendingDeletions.count),
            domainRow("keyboard_shortcuts", shortcutStore.shortcuts.count, nil),
            domainRow("history", historyStore.entries.count,
                      historyStore.pendingDeletions.count),
            domainRow("agent_memory", agentMemoryStore.archive.facts.count,
                      agentMemoryStore.pendingDeletions.count),
            domainRow("jobs", jobStore.allJobs.count, nil),
            domainRow("excerpts", excerptStore.excerpts.count, nil),
            domainRow("ebooks", EbookLibraryStore.shared.books.count, nil),
            // 凭据域只有条数与墓碑数——这里从不读秘密。
            domainRow("passwords", passwordStore.entries.count, passwordStore.pendingDeletions.count),
            domainRow("payment_cards", PaymentCardStore.shared.cards.count,
                      PaymentCardStore.shared.pendingDeletions.count),
        ]
        return ["duplicates": duplicates, "domains": rows]
    }

    private func duplicateRow(_ domain: String, _ urls: [String],
                              autoDedupe: Bool) -> [String: Any] {
        let stats = SyncDomainHealth.urlDuplicates(urls)
        return ["domain": domain,
                "groups": stats.groups,
                "extra": stats.extra,
                "total": stats.total,
                // true = 客户端会自动同址收敛（快拨，b10fc03d）
                "autoDedupe": autoDedupe]
    }

    private func domainRow(_ domain: String, _ count: Int,
                           _ tombstones: Int?) -> [String: Any] {
        var row: [String: Any] = ["domain": domain,
                                  "localCount": count,
                                  "hasCursor": defaults.string(forKey: cursorKey(SyncDomain(rawValue: domain) ?? .settings)) != nil]
        row["tombstoneCount"] = tombstones != nil ? tombstones! : NSNull()
        return row
    }

    /// 多档案域键（v0.8.18 方案 A）：随档案换桶的域（书签/历史/快拨）拼
    /// `@<profileUUID>` 后缀——服务端行域/游标按档案隔离；其余域全局。
    /// 切档案时 store 换桶发布 → 脏标记 → 后缀变了游标为空 → 全量对账一轮。
    private func wireName(_ domain: SyncDomain) -> String {
        domain.wireName(profileID: ProfileStore.shared.activeProfileID)
    }

    // MARK: - 档案远端清理（v0.9.0 件 2）

    struct ProfilePurgeReport: Equatable {
        var domains: [String: Int] = [:]
        var total: Int { domains.values.reduce(0, +) }
    }

    /// 把某档案在档案作用域域（书签/历史/快拨）的远端数据全部打成墓碑。
    /// `dryRun` 只统计条数（设置页干跑预览）。同步协议没有服务端"清域"接口——
    /// 墓碑是唯一路径：拉全量 → **复用条目自带的 clientId 造墓碑**（HMAC 幂等，
    /// zone 内唯一，无需解密）→ 按 200/批推送；服务端墓碑 GC 会按游标收走。
    /// **只动 `@<profileID>` 后缀域**——其它档案与全局域不受影响。
    func purgeRemoteProfileData(profileID: UUID, dryRun: Bool) async throws -> ProfilePurgeReport {
        guard case .signedIn = authState else {
            throw NSError(domain: "sync", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Sign in to sync to clean remote data",
            ])
        }
        let token = try await validAccessToken()
        var report = ProfilePurgeReport()
        for domain in SyncDomain.profileScopedDomains.sorted(by: { $0.rawValue < $1.rawValue }) {
            let wire = domain.wireName(profileID: profileID)
            var tombstones: [SyncWireItem<SyncEncryptedPayload>] = []
            var since: String?
            var sinceID: Int64?
            var pages = 0
            while pages < 200 {
                pages += 1
                let response: SyncPullResponse<SyncEncryptedPayload> = try await SyncAPIClient.pull(
                    baseURL: serverBaseURL, domain: wire,
                    since: since, sinceID: sinceID, deviceID: deviceID, accessToken: token)
                if response.items.isEmpty { break }
                for item in response.items where item.deleted != true && !item.clientId.isEmpty {
                    tombstones.append(SyncWireItem(
                        clientId: item.clientId,
                        clientUpdatedAt: Date(),
                        deleted: true,
                        payload: nil,
                        updatedAt: nil))
                }
                if let last = response.items.last {
                    since = last.updatedAt
                    sinceID = last.id
                }
                if response.items.count < Self.pullPageSize { break }
            }
            if !dryRun {
                var index = 0
                while index < tombstones.count {
                    let end = min(index + 200, tombstones.count)
                    _ = try await SyncAPIClient.push(
                        baseURL: serverBaseURL, domain: wire,
                        items: Array(tombstones[index..<end]), accessToken: token)
                    index = end
                }
            }
            report.domains[wire] = tombstones.count
        }
        return report
    }

    /// access 优先；缺失/被清时用 refresh 换新（服务端轮换：旧的即 revoked）。
    private func validAccessToken() async throws -> String {
        if let access = keychainReadString(accessAccount), !access.isEmpty { return access }
        guard let refresh = keychainReadString(refreshAccount), !refresh.isEmpty else {
            throw SyncAPIError.unauthorized(message: nil)
        }
        let pair = try await SyncAPIClient.refresh(baseURL: serverBaseURL, refreshToken: refresh)
        storeTokens(pair)
        return pair.accessToken
    }

    private func storeTokens(_ pair: SyncTokenPair) {
        keychainWrite(Data(pair.accessToken.utf8), account: accessAccount)
        keychainWrite(Data(pair.refreshToken.utf8), account: refreshAccount)
    }

    private func deviceBody() -> SyncDeviceBody {
        SyncDeviceBody(deviceID: deviceID, name: Host.current().localizedName ?? "Mac", platform: "macOS")
    }

    /// 本机稳定设备 id（远程配对与云同步共用同一标识）。
    var deviceID: String {
        if let stored = defaults.string(forKey: deviceIDKey), !stored.isEmpty {
            return stored
        }
        let id = UUID().uuidString
        defaults.set(id, forKey: deviceIDKey)
        return id
    }

    /// 子系统（远程控制等）取访问令牌：缺失/过期自动刷新。
    func remoteAuthToken() async throws -> String {
        try await validAccessToken()
    }

    // MARK: - 同步凭据（与 AI Key 共用 app-secrets-v1 单条目）

    /// 读同步凭据：`AppSecretsVault` 单条目（首次读最多一次授权，之后进程内缓存）。
    private func keychainReadData(_ account: String) -> Data? {
        let bundle = AppSecretsVault.shared.ensureLoaded().sync
        refreshSyncKeyState()
        switch account {
        case Self.masterKeyAccountName: return bundle.master.flatMap { Data(base64Encoded: $0) }
        case Self.accessAccountName: return bundle.access.flatMap { Data($0.utf8) }
        case Self.refreshAccountName: return bundle.refresh.flatMap { Data($0.utf8) }
        default: return nil
        }
    }

    private func keychainReadString(_ account: String) -> String? {
        let bundle = AppSecretsVault.shared.ensureLoaded().sync
        refreshSyncKeyState()
        switch account {
        case Self.masterKeyAccountName: return bundle.master
        case Self.accessAccountName: return bundle.access
        case Self.refreshAccountName: return bundle.refresh
        default: return nil
        }
    }

    private func keychainWrite(_ data: Data, account: String) {
        AppSecretsVault.shared.updateSync { bundle in
            switch account {
            case Self.masterKeyAccountName: bundle.master = data.base64EncodedString()
            case Self.accessAccountName: bundle.access = String(data: data, encoding: .utf8)
            case Self.refreshAccountName: bundle.refresh = String(data: data, encoding: .utf8)
            default: break
            }
        }
        refreshSyncKeyState()
    }

    private func keychainDelete(_ account: String) {
        // 没有单条目时不要为了删除去读旧三条（那是三次授权）；旧凭据留在原地，
        // 由显式迁移或重新登录覆盖。有单条目才更新。
        let hasVault = AppSecretsVault.shared.hasVault
            || KeychainService.exists(account: AppSecretsVault.account, service: keychainService)
        guard hasVault else { return }
        AppSecretsVault.shared.ensureLoaded()
        guard AppSecretsVault.shared.isWritable else { return }
        AppSecretsVault.shared.updateSync { bundle in
            switch account {
            case Self.masterKeyAccountName: bundle.master = nil
            case Self.accessAccountName: bundle.access = nil
            case Self.refreshAccountName: bundle.refresh = nil
            default: break
            }
        }
        refreshSyncKeyState()
    }

    /// 显式迁移：没有 app/sync vault 时读旧三条（每条一次授权）并写成 app vault。
    /// **只由 `migrateSyncSecrets()` 调用**——自动路径绝不读旧三条。
    private func loadLegacySyncBundle() -> SyncSecretBundle {
        AppSecretsVault.shared.ensureLoaded()
        if AppSecretsVault.shared.hasVault {
            refreshSyncKeyState()
            return AppSecretsVault.shared.sync
        }
        var legacy = SyncSecretBundle()
        legacy.master = KeychainService.read(account: Self.masterKeyAccountName,
                                             service: keychainService,
                                             interactive: false)?.base64EncodedString()
        legacy.access = KeychainService.readString(account: Self.accessAccountName,
                                                   service: keychainService, interactive: false)
        legacy.refresh = KeychainService.readString(account: Self.refreshAccountName,
                                                    service: keychainService, interactive: false)
        if !legacy.isEmpty {
            AppSecretsVault.shared.setSync(legacy)
            needsSecretMigration = false
        }
        refreshSyncKeyState()
        return legacy
    }

    private func refreshSyncKeyState() {
        let bundle = AppSecretsVault.shared.sync
        if bundle.master != nil { hasSyncKey = true }
        if syncKeyFingerprint == nil, let master = bundle.master, !master.isEmpty {
            syncKeyFingerprint = try? SyncCrypto.fingerprint(masterKeyBase64: master)
        }
    }
}
