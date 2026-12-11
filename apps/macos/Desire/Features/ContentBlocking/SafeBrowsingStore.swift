import Combine
import Foundation

/// 钓鱼防护（Safe Browsing，v0.8.92 件 5；决策稿 `docs/SAFEBROWSING-DECISION.md` 方案 B）。
///
/// 名单是**注册域集合**：启用后每 24 小时用用户填的 PhishTank app key 下载一次，解析校验后存本地，
/// 导航决策点只做一次内存查表——浏览期间**不发起任何网络请求**。关闭时 `verdict`
/// 第一步就返回；默认关闭，且启动路径上不做任何事（PSL 只在启用后才在后台解析）。
/// 名单缺失或超过 7 天未更新 → 不拦任何站（"绝不因为名单缺失而拦站"）。
@MainActor
final class SafeBrowsingStore: ObservableObject {
    /// 应用级单例（导航决策点、设置页、警告页、桥共用一份）；`AppState` 转发到它。
    static let shared = SafeBrowsingStore()

    /// 名单源。只有 PhishTank：它的 FAQ 明写 *"Is it OK to use the API for both commercial
    /// and non-commercial uses? — Yes, it is OK."*（2026-12-05 复核原文）。代价是用户要自己
    /// 免费注册 app key（没有 key 每天只能下载几次）——Desire 不内置、也不代用户下载。
    /// 曾有的 OpenPhish 社区源条款仅限个人 / 非商业使用，Desire 是商业项目，已移除
    /// （决策稿 §10）。
    nonisolated enum Source: String, CaseIterable, Identifiable, Sendable {
        case phishTank

        var id: String { rawValue }
        var name: String { "PhishTank" }

        /// 官网。站点对脚本抓取返回 403，核实不到更深的页面（误报申诉要先进某条记录的
        /// 详情页，而名单里只有注册域、没有记录 id）——警告页只打开首页让用户自己查。
        var homepage: URL { URL(string: "https://phishtank.org/")! }

        static func phishTankURL(key: String) -> URL? {
            URL(string: "https://data.phishtank.com/data/\(key)/online-valid.json")
        }

        static func named(_ name: String) -> Source? {
            allCases.first { $0.name == name }
        }
    }

    /// 一个源的名单快照（落盘用；日期按时间间隔存，两端都是本类型的编解码，不碰日期策略）。
    nonisolated struct Snapshot: Codable, Equatable, Sendable {
        var domains: Set<String>
        var updatedAt: Date
        var error: String?

        init(domains: Set<String>, updatedAt: Date, error: String? = nil) {
            self.domains = domains
            self.updatedAt = updatedAt
            self.error = error
        }

        private enum CodingKeys: String, CodingKey { case domains, updatedAt, error }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            domains = try container.decode(Set<String>.self, forKey: .domains)
            updatedAt = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .updatedAt))
            error = try container.decodeIfPresent(String.self, forKey: .error)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(domains, forKey: .domains)
            try container.encode(updatedAt.timeIntervalSince1970, forKey: .updatedAt)
            try container.encodeIfPresent(error, forKey: .error)
        }
    }

    enum State: Equatable {
        case off
        case notReady(String)
        case ready(Date)
        case stale(Date)
    }

    /// 总开关：默认关。打开时设置页写明"会定期下载名单、浏览时不发送任何数据"。
    @Published var enabled: Bool {
        didSet {
            guard enabled != AppPrefs.defaults.bool(forKey: Self.enabledKey) else { return }
            AppPrefs.defaults.set(enabled, forKey: Self.enabledKey)
            if enabled {
                prepareResolver()
                Task { await updateIfNeeded() }
            }
        }
    }
    /// PhishTank 的 app key（留空 = 没有名单源，防护处于"未就绪"）。输入是逐字符来的：
    /// 防抖 1.5 秒再刷新，否则每敲一个字母就带着半截 key 去请求一次。
    @Published var phishTankKey: String {
        didSet {
            let key = trimmedKey
            guard key != AppPrefs.defaults.string(forKey: Self.phishTankKeyKey) else { return }
            AppPrefs.defaults.set(key, forKey: Self.phishTankKeyKey)
            keyRefreshTask?.cancel()
            keyRefreshTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                await self?.updateIfNeeded(force: true)
            }
        }
    }
    /// "继续访问"的本站白名单（注册域 → 7 天）。
    @Published var whitelist: SafeBrowsingWhitelist {
        didSet { persistWhitelist() }
    }
    @Published private(set) var snapshots: [String: Snapshot] = [:]
    @Published private(set) var isUpdating = false
    /// 最近一次警告（桥与设置页观察；不是持久状态）。
    @Published private(set) var lastWarning: PhishingWarning?

    private static let enabledKey = "safeBrowsing.enabled"
    private static let phishTankKeyKey = "safeBrowsing.phishTankKey"
    private static let whitelistKey = "safeBrowsing.whitelist"
    /// 桥注入的 fixture 名单（不落盘、重启即清）。
    static let fixtureKey = "fixture"

    /// 随包 PSL 的解析结果。启用后才在后台解析（约 350KB 文本），解析完成前一律放行。
    private var resolver: RegisteredDomainResolver?
    private var resolverLoading = false
    private var keyRefreshTask: Task<Void, Never>?

    private static var userAgent: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return "Desire-browser/\(version) (+https://desire.mankong.icu/)"
    }

    init() {
        let defaults = AppPrefs.defaults
        // v0.9.14：内置高置信规则默认开；显式关过的用户保持关闭。
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        phishTankKey = defaults.string(forKey: Self.phishTankKeyKey) ?? ""
        whitelist = SafeBrowsingWhitelist()
        if let data = defaults.data(forKey: Self.whitelistKey),
           let stored = try? JSONDecoder().decode(SafeBrowsingWhitelist.self, from: data) {
            whitelist = stored
        }
        snapshots = Self.loadSnapshots()
        var pruned = whitelist
        if !pruned.prune(now: Date()).isEmpty { whitelist = pruned }
        if enabled {
            prepareResolver()
            Task { await updateIfNeeded() }
        }
    }

    // MARK: - 查询

    /// 填了 key（去掉首尾空白后非空）才有名单源。
    private var trimmedKey: String {
        phishTankKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var enabledSources: [Source] {
        trimmedKey.isEmpty ? [] : [.phishTank]
    }

    /// 参与判定的快照键：启用中的源 + fixture。
    private var candidateKeys: [String] {
        enabledSources.map(\.rawValue) + [Self.fixtureKey]
    }

    /// 仍在有效期内的名单快照（判定用）：该快照不超过 7 天。
    /// 更新失败的源保留上一份，到期自动被这里滤掉。
    private func activeSnapshots(now: Date) -> [(key: String, snapshot: Snapshot)] {
        candidateKeys.compactMap { key in
            guard let snapshot = snapshots[key], !snapshot.domains.isEmpty,
                  !SafeBrowsingPolicy.isStale(lastUpdated: snapshot.updatedAt, now: now) else { return nil }
            return (key, snapshot)
        }
    }

    var state: State {
        guard enabled else { return .off }
        let now = Date()
        if isUpdating { return .notReady("正在下载名单…") }
        let active = activeSnapshots(now: now)
        if active.isEmpty {
            // 有过名单、但都超过 7 天：显示"已过期"并停止用名单拦截。
            let known = candidateKeys.compactMap { snapshots[$0] }
                .filter { !$0.domains.isEmpty && $0.updatedAt != .distantPast }
            if let newest = known.map(\.updatedAt).max(),
               !enabledSources.isEmpty || snapshots[Self.fixtureKey] != nil {
                return .stale(newest)
            }
            // 没有名单源 = 只用随包本地规则，仍算已保护。
            if enabledSources.isEmpty { return .ready(now) }
            let errors = enabledSources.compactMap { snapshots[$0.rawValue]?.error }
            if !errors.isEmpty { return .notReady(errors.joined(separator: "；")) }
            return .notReady("尚未下载名单")
        }
        return .ready(active.map(\.snapshot.updatedAt).max() ?? now)
    }

    /// `/diag/health` 与桥用的短状态：off / notReady / ready / stale。
    var healthState: String {
        switch state {
        case .off: "off"
        case .notReady: "notReady"
        case .ready: "ready"
        case .stale: "stale"
        }
    }

    /// 导航决策点调用（主线程、同步）。关闭或 PSL 尚未就绪 → 立即放行。
    func verdict(for url: URL) -> SafeBrowsingVerdict {
        guard enabled else { return .allow }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host else { return .allow }
        let resolved = resolver?.registeredDomain(of: host)
        let now = Date()
        if let domain = resolved, whitelist.allows(domain, now: now) { return .allow }
        // 本地规则不依赖名单新鲜度：默认开、无 key 也能拦明显仿冒。
        // IDN 同形（①-2）不要求 PSL 解析成功——punycode 主机也必须能命中。
        if let hit = SafeBrowsingLocalRules.matchedRule(host: host, registeredDomain: resolved,
                                               resolver: resolver) {
            return .warn(PhishingWarning(
                url: url, domain: resolved ?? host,
                source: SafeBrowsingLocalRules.sourceName,
                listUpdated: .distantPast,
                reason: hit.isHomograph ? "lookalike of \(hit.brand)" : nil))
        }
        guard let resolver else { return .allow }
        let active = activeSnapshots(now: now)
        let lists = active.map { key, snapshot in
            (key == Self.fixtureKey ? "fixture" : Source(rawValue: key)?.name ?? key, snapshot.domains)
        }
        return SafeBrowsingPolicy.verdict(url: url, enabled: true, lists: lists,
                                          lastUpdated: active.map(\.snapshot.updatedAt).max(),
                                          whitelist: whitelist, resolver: resolver, now: now)
    }

    func noteWarning(_ warning: PhishingWarning) {
        lastWarning = warning
    }

    /// 警告页"继续访问"：本站（注册域）7 天内不再拦。
    func proceed(with warning: PhishingWarning) {
        whitelist.allow(warning.domain, now: Date())
    }

    func revokeWhitelist(_ domain: String) {
        whitelist.revoke(domain)
    }

    // MARK: - 更新

    /// 每 24 小时一次；没有任何可用名单时立刻补一次。
    func updateIfNeeded(force: Bool = false) async {
        guard enabled else { return }
        let sources = enabledSources
        guard !sources.isEmpty else { return }
        let newest = sources.compactMap { snapshots[$0.rawValue]?.updatedAt }.max()
        if !force, let newest, Date().timeIntervalSince(newest) < SafeBrowsingPolicy.updateInterval { return }
        await refresh()
    }

    /// 立即更新：成功的替换快照，失败的保留上一份并记下原因。
    func refresh() async {
        guard !isUpdating else { return }
        // PSL 还在后台解析：解析完会补一次 updateIfNeeded（见 prepareResolver）。
        guard let resolver else { return }
        let key = trimmedKey
        guard !key.isEmpty else { return }
        isUpdating = true
        defer { isUpdating = false }
        let result = await Self.fetch(phishTankKey: key, userAgent: Self.userAgent, resolver: resolver)
        let source = Source.phishTank
        switch result {
        case .success(let snapshot):
            snapshots[source.rawValue] = snapshot
        case .failure(let failure):
            let reason = failure.reason
            if snapshots[source.rawValue] != nil {
                snapshots[source.rawValue]?.error = reason
            } else {
                snapshots[source.rawValue] = Snapshot(domains: [], updatedAt: .distantPast, error: reason)
            }
        }
        persistSnapshots()
    }

    /// 下载 + 解析 + 校验都在后台线程；校验不过按失败处理，不安装半份名单。
    private nonisolated static func fetch(phishTankKey: String, userAgent: String,
                                          resolver: RegisteredDomainResolver) async -> Result<Snapshot, FetchFailure> {
        guard let url = Source.phishTankURL(key: phishTankKey) else {
            return .failure(FetchFailure(reason: "PhishTank app key 不是合法的路径片段"))
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await ProxyEnvironment.session.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return .failure(FetchFailure(reason: "HTTP \(http.statusCode)"))
            }
            guard let text = String(data: data, encoding: .utf8) else { return .failure(FetchFailure(reason: "不是 UTF-8 文本")) }
            let parsed = PhishingListParser.parse(text: text,
                                                  format: PhishingListParser.detectFormat(text: text),
                                                  resolver: resolver)
            if let reason = parsed.rejectionReason(minimumEntries: SafeBrowsingPolicy.minimumEntries) {
                return .failure(FetchFailure(reason: reason))
            }
            return .success(Snapshot(domains: parsed.domains, updatedAt: Date()))
        } catch {
            return .failure(FetchFailure(reason: error.localizedDescription))
        }
    }

    // MARK: - fixture（桥 /safebrowsing；不落盘）

    func installFixture(domains: [String], updatedAt: Date = Date()) {
        snapshots[Self.fixtureKey] = Snapshot(domains: Set(domains.map { $0.lowercased() }), updatedAt: updatedAt)
    }

    func removeFixture() {
        snapshots.removeValue(forKey: Self.fixtureKey)
    }

    /// 桥模拟"继续访问"（按注册域加 7 天白名单）。
    func proceed(domain: String) {
        whitelist.allow(domain, now: Date())
    }

    func clearLastWarning() {
        lastWarning = nil
    }

    /// `GET /safebrowsing` 的状态字典（v0.8.92 件 5 的 e2e 断言源）。
    func bridgeStatus() -> [String: Any] {
        let enabledKeys = Set(enabledSources.map(\.rawValue))
        var sources: [String: [String: Any]] = [:]
        for (key, snapshot) in snapshots {
            sources[key] = ["enabled": enabledKeys.contains(key),
                            "domains": snapshot.domains.count,
                            "updatedAt": snapshot.updatedAt.timeIntervalSince1970,
                            "ageDays": Date().timeIntervalSince(snapshot.updatedAt) / 86400,
                            "error": snapshot.error ?? ""]
        }
        var status: [String: Any] = [
            "enabled": enabled,
            "health": healthState,
            "isUpdating": isUpdating,
            "resolverReady": resolver != nil,
            "localRules": true,
            "phishTankEnabled": !trimmedKey.isEmpty,
            "sources": sources,
            "whitelist": Dictionary(uniqueKeysWithValues:
                whitelist.active(now: Date()).map { ($0.domain, $0.until.timeIntervalSince1970) }),
        ]
        switch state {
        case .notReady(let reason):
            status["stateDetail"] = reason
        case .stale(let date):
            status["stateDetail"] = "stale since \(date.timeIntervalSince1970)"
        case .off, .ready:
            status["stateDetail"] = ""
        }
        if let warning = lastWarning {
            var last: [String: Any] = ["url": warning.url.absoluteString,
                                       "domain": warning.domain,
                                       "source": warning.source,
                                       "listUpdated": warning.listUpdated.timeIntervalSince1970]
            if let reason = warning.reason { last["reason"] = reason }
            status["lastWarning"] = last
        }
        return status
    }

    // MARK: - 持久化

    private static var snapshotsDirectory: URL {
        StorageRoot.directory.appendingPathComponent("SafeBrowsing", isDirectory: true)
    }

    private static var snapshotsURL: URL {
        snapshotsDirectory.appendingPathComponent("lists.json")
    }

    /// 只读不建：关闭状态下启动不留下任何目录（"关闭后零代码路径"的可观测口径）。
    private static func loadSnapshots() -> [String: Snapshot] {
        let url = snapshotsURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Snapshot].self, from: data)) ?? [:]
    }

    private func persistSnapshots() {
        let url = Self.snapshotsURL
        try? FileManager.default.createDirectory(at: Self.snapshotsDirectory,
                                                 withIntermediateDirectories: true)
        var stored = snapshots
        stored.removeValue(forKey: Self.fixtureKey)
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func persistWhitelist() {
        if let data = try? JSONEncoder().encode(whitelist) {
            AppPrefs.defaults.set(data, forKey: Self.whitelistKey)
        }
    }

    nonisolated struct FetchFailure: Error, Sendable {
        let reason: String
    }

    private func resolverLoaded(_ loaded: RegisteredDomainResolver?) {
        resolverLoading = false
        if let loaded { resolver = loaded }
        // 刚打开开关时 refresh 可能抢在解析之前跑了空转，这里补一次。
        if enabled { Task { await updateIfNeeded() } }
    }

    /// 启用后把随包 PSL 读进来（后台解析，不占主线程；完成前 `verdict` 一律放行）。
    private func prepareResolver() {
        guard resolver == nil, !resolverLoading else { return }
        resolverLoading = true
        Task.detached(priority: .utility) { [weak self] in
            let loaded = RegisteredDomainResolver.bundled()
            // 解析期间保留 self：它是应用级单例，不会泄漏；绑定成常量再跨闭包用。
            guard let store = self else { return }
            await store.resolverLoaded(loaded)
        }
    }
}
