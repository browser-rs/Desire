import Combine
import Foundation
import os
import WebKit

/// Manages community filter lists (EasyList China / EasyList): downloads the
/// ABP-format list, converts it on-device (ABPRuleConverter), compiles it
/// into a cached WKContentRuleList, and recompiles every
/// `updateInterval` days. Compiled lists are selectively added/removed from
/// registered controllers — NEVER via removeAllContentRuleLists, which would
/// wipe ContentBlockerStore's lists on the same controllers.
@MainActor
class FilterListStore: ObservableObject {
    static let shared = FilterListStore()
    static let updateInterval: TimeInterval = 7 * 24 * 3600

    struct ListState: Identifiable {
        let id: String
        let name: String
        let subtitle: String
        let sourceURL: URL
        /// 备用源（主源被墙/宕机时按序尝试）。
        var mirrorURLs: [URL] = []
        var isEnabled: Bool
        var lastUpdated: Date?
        var ruleCount: Int?
        var isUpdating: Bool = false
        var errorText: String? = nil
        /// 非 nil = 用户自定义列表（v0.9.29 ①-1）；内置列表为 nil。
        var customKind: FilterListCore.SourceKind? = nil
        var isCustom: Bool { customKind != nil }
    }

    struct ListMeta: Codable {
        var enabled: Bool = false
        var lastUpdated: Date?
        var ruleCount: Int?
    }

    @Published private(set) var lists: [ListState] = []

    private let definitions: [ListState] = [
        // China list is ON by default: it is the single highest-value
        // first-run feature, and the fetch/compile runs in the background.
        ListState(id: "easylist-china", name: "EasyList China", subtitle: "中文广告过滤（国内网站）",
                  sourceURL: URL(string: "https://easylist-downloads.adblockplus.org/easylistchina.txt")!,
                  mirrorURLs: [URL(string: "https://cdn.jsdelivr.net/gh/easylist/easylistchina@master/easylistchina.txt")!],
                  isEnabled: true),
        ListState(id: "easylist", name: "EasyList", subtitle: "国际广告过滤（英文网站）",
                  sourceURL: URL(string: "https://easylist-downloads.adblockplus.org/easylist.txt")!,
                  mirrorURLs: [URL(string: "https://cdn.jsdelivr.net/gh/easylist/easylist@master/easylist.txt")!],
                  isEnabled: true),
        ListState(id: "adguard-annoyances", name: "Annoyances（弹窗/横幅）", subtitle: "Cookie 横幅、新闻通讯弹窗、社交浮层、全屏插播（AdGuard 维护）",
                  sourceURL: URL(string: "https://filters.adtidy.org/extension_filters/annoyances.txt")!,
                  mirrorURLs: [URL(string: "https://cdn.jsdelivr.net/gh/AdguardTeam/FiltersRegistry@master/filters/filter_14_Annoyances/filter_14_Annoyances.txt")!],
                  isEnabled: false),
        // Annoyances（AdGuard 维护）：cookie 横幅/新闻通讯弹窗/社交浮层/全屏插播——
        // 社区共识的"第二张列表"（与主广告列表互补不重叠）。默认关（会隐藏部分
        // 网站的提示类元素，尊重用户选择）。
        ListState(id: "ublock-quick-fixes", name: "uBlock Quick-Fixes（YouTube 等）",
                  subtitle: "uBlock Origin 团队的快速修复清单：YouTube 广告对抗等最新失效的紧急规则（社区持续更新，建议常开）",
                  sourceURL: URL(string: "https://raw.githubusercontent.com/uBlockOrigin/uAssets/master/filters/quick-fixes.txt")!,
                  mirrorURLs: [URL(string: "https://cdn.jsdelivr.net/gh/uBlockOrigin/uAssets@master/filters/quick-fixes.txt")!],
                  isEnabled: true),
    ]

    private var compiled: [String: WKContentRuleList] = [:]
    private var metas: [String: ListMeta] = [:]
    private var customDefinitions: [FilterListCore.CustomDefinition] = []

    private struct WeakController { weak var controller: WKUserContentController? }
    private var registered: [WeakController] = []
    /// What this store added to each controller, for selective removal.
    private var addedRuleLists: [ObjectIdentifier: [(id: String, list: WKContentRuleList)]] = [:]

    /// One in-flight update task PER list — a single handle would let
    /// refreshing one list cancel the other's download mid-flight.
    private var updateTasks: [String: Task<Void, Never>] = [:]
    /// v0.9.42 B-13：更新/回滚代次；回滚或新刷新递增以丢弃迟到更新。
    private var updateGeneration: [String: Int] = [:]
    /// v0.9.30 ①-1：订阅清单预览计划（仅内存，10 分钟过期）与最近已应用摘要。
    private struct StoredManifestPlan {
        let entries: [FilterListManifestCore.Entry]
        let preview: FilterListManifestCore.ManifestPreview
    }
    private var manifestPlans: [String: StoredManifestPlan] = [:]
    private var manifestAppliedPlans: [String] = []
    /// 本机列表配置版本（预览计划绑定；配置变化后旧计划 stale-plan）。
    private(set) var manifestRevision = 0
    private let metaKey = "filterLists.meta"
    private let customKey = "filterLists.custom"
    private nonisolated static let fetchSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        ProxyEnvironment.apply(to: config)
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    /// 规则列表 store。
    ///
    /// `WKContentRuleListStore.default()` 在个别环境下会返回 nil——表现是**所有**
    /// 列表都得到"Compilation failed"，而日志里没有任何编译错误（两个 compile 分支
    /// 都不会被走到）。兜底用基于目录的 store：编译只依赖它的缓存目录，编译出来的
    /// `WKContentRuleList` 是内存对象，注册到 controller 与 store 是谁无关。
    static func ruleListStore() -> WKContentRuleListStore? {
        if let store = WKContentRuleListStore.default() { return store }
        let dir = StorageRoot.directory
            .appendingPathComponent("ContentRuleLists", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Log.contentBlocking.error("default content-rule store unavailable — falling back to a directory store at \(dir.path, privacy: .public)")
        return WKContentRuleListStore(url: dir)
    }

    private init() {
        metas = DiskStore.load([String: ListMeta].self, key: metaKey) ?? [:]
        customDefinitions = (DiskStore.load([FilterListCore.CustomDefinition].self,
                                            key: customKey) ?? [])
            .filter { FilterListCore.isValidID($0.id) }
        recoverManifestImportIfNeeded()
        var initial = definitions.map { def in
            var state = def
            if let meta = metas[def.id] {
                state.isEnabled = meta.enabled
                state.lastUpdated = meta.lastUpdated
                state.ruleCount = meta.ruleCount
            }
            return state
        }
        for def in customDefinitions {
            if let state = customListState(def) { initial.append(state) }
        }
        lists = initial
        loadCachedCompilations()
    }

    private func customListState(_ def: FilterListCore.CustomDefinition) -> ListState? {
        let sourceURL: URL
        let subtitle: String
        switch def.kind {
        case .url:
            guard let raw = def.url,
                  case .success(let url) = FilterListCore.validateURL(raw) else { return nil }
            sourceURL = url
            subtitle = url.host ?? url.absoluteString
        case .local:
            sourceURL = rawFileURL(def.id)
            let file = def.fileName ?? "Local list.txt"
            subtitle = String(localized: "Local file") + " · " + file
        }
        var state = ListState(id: def.id, name: def.name, subtitle: subtitle,
                              sourceURL: sourceURL, isEnabled: true,
                              customKind: def.kind)
        if let meta = metas[def.id] {
            state.isEnabled = meta.enabled
            state.lastUpdated = meta.lastUpdated
            state.ruleCount = meta.ruleCount
        }
        return state
    }

    /// Loads rule lists WebKit persisted from previous runs; enabled lists
    /// with no cached compilation are fetched in the background.
    private func loadCachedCompilations() {
        guard let store = Self.ruleListStore() else {
            Log.contentBlocking.error("no content-rule store available — filter lists cannot load")
            return
        }
        for list in lists where list.isEnabled {
            let id = list.id
            Task { [weak self] in
                let cached = try? await store.contentRuleList(forIdentifier: Self.ruleListIdentifier(id))
                guard let cached else {
                    self?.refresh(id: id)
                    return
                }
                self?.install(id: id, compiled: cached, lastUpdated: self?.metas[id]?.lastUpdated,
                              ruleCount: self?.metas[id]?.ruleCount, distribute: true)
                self?.updateIfNeeded()
            }
        }
        updateIfNeeded()
        // 长驻会话：每 24h 重查一次（规则源每日更新——启动一次后 7 天不查
        // 会让规则陈旧到失去意义）。
        Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateIfNeeded()
            }
        }
    }

    // MARK: - Public API

    func apply(to config: WKWebViewConfiguration) {
        let controller = config.userContentController
        registered.removeAll { $0.controller == nil }
        guard !registered.contains(where: { $0.controller === controller }) else { return }
        registered.append(WeakController(controller: controller))
        for list in lists where list.isEnabled {
            if let compiledList = compiled[Self.ruleListIdentifier(list.id)] {
                controller.add(compiledList)
                addedRuleLists[ObjectIdentifier(controller), default: []].append((list.id, compiledList))
            }
        }
    }

    func setEnabled(_ enabled: Bool, for id: String) {
        guard let i = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[i].isEnabled = enabled
        metas[id, default: ListMeta()].enabled = enabled
        saveMeta()
        manifestRevision &+= 1
        if enabled {
            if let compiledList = compiled[Self.ruleListIdentifier(id)] {
                addEverywhere(id: id, list: compiledList)
            } else {
                refresh(id: id) // first enable — fetch and compile
            }
        } else {
            removeEverywhere(id: id)
        }
    }

    /// Fetches + converts + compiles a list. Skips when the cached
    /// compilation is younger than `updateInterval` unless `force`.
    func refresh(id: String, force: Bool = false) {
        guard let i = lists.firstIndex(where: { $0.id == id }) else { return }
        guard lists[i].isEnabled else { return }
        if lists[i].isUpdating { return }
        if !force,
           let last = lists[i].lastUpdated,
           Date().timeIntervalSince(last) < Self.updateInterval,
           compiled[Self.ruleListIdentifier(id)] != nil {
            return
        }
        let sourceURL = lists[i].sourceURL
        let isLocal = lists[i].customKind == .local
        lists[i].isUpdating = true
        lists[i].errorText = nil
        updateTasks[id]?.cancel()
        let generation = (updateGeneration[id] ?? 0) + 1
        updateGeneration[id] = generation
        updateTasks[id] = Task { [weak self] in
            if isLocal {
                await self?.updateLocalList(id: id, generation: generation)
            } else {
                await self?.updateList(id: id, sourceURL: sourceURL, generation: generation)
            }
        }
    }

    private func isCurrentUpdate(_ id: String, _ generation: Int) -> Bool {
        !Task.isCancelled && updateGeneration[id] == generation
    }

    func updateIfNeeded() {
        for list in lists where list.isEnabled && list.customKind != .local {
            let stale = list.lastUpdated == nil
                || Date().timeIntervalSince(list.lastUpdated!) >= Self.updateInterval
            if stale { refresh(id: list.id) }
        }
    }

    // MARK: - 自定义过滤列表（v0.9.29 ①-1）

    @discardableResult
    func addCustomList(name: String?, url: URL) async -> FilterListCore.AddResult {
        let validatedName: String
        switch FilterListCore.validateName(name ?? FilterListCore.defaultName(for: url)) {
        case .success(let value): validatedName = value
        case .failure(let failure):
            return FilterListCore.AddResult(created: false, id: "", name: name ?? "",
                                            kind: .url, compiled: false, error: failure.message)
        }
        guard case .success(let validatedURL) = FilterListCore.validateURL(url.absoluteString) else {
            return FilterListCore.AddResult(created: false, id: "", name: validatedName,
                                            kind: .url, compiled: false,
                                            error: FilterListCore.Failure.invalidURL.message)
        }
        let id = FilterListCore.newID()
        let def = FilterListCore.CustomDefinition(id: id, name: validatedName,
                                                  kind: .url, url: validatedURL.absoluteString)
        customDefinitions.append(def)
        saveCustom()
        metas[id, default: ListMeta()].enabled = true
        saveMeta()
        lists.append(ListState(id: id, name: validatedName,
                               subtitle: validatedURL.host ?? validatedURL.absoluteString,
                               sourceURL: validatedURL, isEnabled: true, isUpdating: true,
                               customKind: .url))
        manifestRevision &+= 1
        let generation = (updateGeneration[id] ?? 0) + 1
        updateGeneration[id] = generation
        await updateList(id: id, sourceURL: validatedURL, generation: generation)
        let updated = lists.first(where: { $0.id == id })
        let compiledOK = updated?.errorText == nil && (updated?.ruleCount ?? 0) > 0
        return FilterListCore.AddResult(
            created: true, id: id, name: validatedName, kind: .url,
            compiled: compiledOK, ruleCount: updated?.ruleCount,
            error: compiledOK ? nil : (updated?.errorText ?? "Compilation failed"))
    }

    @discardableResult
    func importCustomList(name: String?, text: Data, fileName: String) async -> FilterListCore.AddResult {
        let validatedName: String
        switch FilterListCore.validateName(name ?? FilterListCore.defaultName(forFileName: fileName)) {
        case .success(let value): validatedName = value
        case .failure(let failure):
            return FilterListCore.AddResult(created: false, id: "", name: name ?? "",
                                            kind: .local, compiled: false, error: failure.message)
        }
        let rawText: String
        switch FilterListCore.validateLocalText(text) {
        case .success(let value): rawText = value
        case .failure(let failure):
            return FilterListCore.AddResult(created: false, id: "", name: validatedName,
                                            kind: .local, compiled: false, error: failure.message)
        }
        let id = FilterListCore.newID()
        let safeName = FilterListCore.sanitizedFileName(fileName)
        do {
            try rawText.write(to: rawFileURL(id), atomically: true, encoding: .utf8)
        } catch {
            return FilterListCore.AddResult(created: false, id: "", name: validatedName,
                                            kind: .local, compiled: false,
                                            error: "could not write local filter list")
        }
        let def = FilterListCore.CustomDefinition(id: id, name: validatedName,
                                                  kind: .local, fileName: safeName)
        customDefinitions.append(def)
        saveCustom()
        metas[id, default: ListMeta()].enabled = true
        saveMeta()
        lists.append(ListState(id: id, name: validatedName,
                               subtitle: String(localized: "Local file") + " · " + safeName,
                               sourceURL: rawFileURL(id), isEnabled: true, isUpdating: true,
                               customKind: .local))
        manifestRevision &+= 1
        let generation = (updateGeneration[id] ?? 0) + 1
        updateGeneration[id] = generation
        await updateLocalList(id: id, generation: generation)
        let updated = lists.first(where: { $0.id == id })
        let compiledOK = updated?.errorText == nil && (updated?.ruleCount ?? 0) > 0
        return FilterListCore.AddResult(
            created: true, id: id, name: validatedName, kind: .local,
            compiled: compiledOK, ruleCount: updated?.ruleCount,
            error: compiledOK ? nil : (updated?.errorText ?? "Compilation failed"))
    }

    @discardableResult
    func removeCustomList(id: String) async -> Bool {
        guard FilterListCore.isValidID(id),
              customDefinitions.contains(where: { $0.id == id }) else { return false }
        updateTasks[id]?.cancel()
        updateTasks[id] = nil
        removeEverywhere(id: id)
        await removeStoredList(Self.ruleListIdentifier(id))
        compiled.removeValue(forKey: Self.ruleListIdentifier(id))
        try? FileManager.default.removeItem(at: rawFileURL(id))
        customDefinitions.removeAll { $0.id == id }
        saveCustom()
        metas.removeValue(forKey: id)
        saveMeta()
        lists.removeAll { $0.id == id }
        manifestRevision &+= 1
        return true
    }

    // MARK: - 过滤订阅清单迁移（v0.9.30 ①-1）

    /// 可导出的 URL 订阅（内置 + 自定义 URL）与本地列表遗漏计数。只读，
    /// 不触碰缓存/编译产物/本机 id/文件路径；本地列表需另行导入规则文件。
    func manifestExportEntries() -> (entries: [FilterListManifestCore.Entry], omittedLocalCount: Int) {
        let entries = lists.compactMap { list -> FilterListManifestCore.Entry? in
            guard list.customKind != .local else { return nil }
            return FilterListManifestCore.Entry(name: list.name,
                                                url: list.sourceURL.absoluteString,
                                                enabled: list.isEnabled)
        }
        let omitted = customDefinitions.filter { $0.kind == .local }.count
        return (entries, omitted)
    }

    /// 导出选定索引的订阅清单 JSON（selectedIndices 基于 manifestExportEntries 顺序）。
    func manifestExportData(selectedIndices: Set<Int>?) -> Data? {
        let all = manifestExportEntries().entries
        let chosen: [FilterListManifestCore.Entry]
        if let selectedIndices {
            chosen = all.enumerated().filter { selectedIndices.contains($0.offset) }.map(\.element)
        } else {
            chosen = all
        }
        return FilterListManifestCore.encode(FilterListManifestCore.makeManifest(entries: chosen))
    }

    private func manifestExistingLists() -> [FilterListManifestCore.ExistingList] {
        lists.compactMap { list in
            guard list.customKind != .local,
                  let key = FilterListManifestCore.normalizedURLKey(list.sourceURL.absoluteString)
            else { return nil }
            return FilterListManifestCore.ExistingList(name: list.name, normalizedURL: key)
        }
    }

    private var manifestTransactionURL: URL {
        let dir = StorageRoot.directory.appendingPathComponent("filters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("manifest-import-tx.json")
    }

    private func pruneManifestPlans(now: Date = Date()) {
        let expired = manifestPlans.compactMap { id, stored -> String? in
            stored.preview.expiresAt < now ? id : nil
        }
        for id in expired { manifestPlans.removeValue(forKey: id) }
        if manifestPlans.count > 24 {
            let ordered = manifestPlans.sorted { $0.value.preview.createdAt < $1.value.preview.createdAt }
            for item in ordered.prefix(manifestPlans.count - 24) {
                manifestPlans.removeValue(forKey: item.key)
            }
        }
    }

    /// 预览导入清单：不写盘、不联网、不改现有配置；绑定大纲摘要/baseRevision，
    /// 计划仅内存保留 10 分钟。
    func previewManifest(data: Data) -> Result<FilterListManifestCore.ManifestPreview,
                                               FilterListManifestCore.Failure> {
        pruneManifestPlans()
        switch FilterListManifestCore.parse(data) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let manifest):
            let plan = FilterListManifestCore.plan(entries: manifest.subscriptions,
                                                   existing: manifestExistingLists())
            let now = Date()
            let planID = "manifest-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let preview = FilterListManifestCore.ManifestPreview(
                planID: planID,
                digest: FilterListManifestCore.digest(entries: manifest.subscriptions),
                baseRevision: manifestRevision,
                createdAt: now,
                expiresAt: now.addingTimeInterval(FilterListManifestCore.planLifetime),
                entries: plan.entries,
                omittedLocalCount: customDefinitions.filter { $0.kind == .local }.count)
            manifestPlans[planID] = StoredManifestPlan(entries: manifest.subscriptions,
                                                       preview: preview)
            pruneManifestPlans(now: now)
            return .success(preview)
        }
    }

    /// 应用已预览的计划：apply 时按当前现有订阅重算分类，只接受原计划内
    /// 的 new 选择；配置变化/摘要不符/过期一律 stale-plan；事务标记保护
    /// definitions+meta 两个 key，重启只补齐本次记录的 ID 集合。
    func applyManifest(planID: String, digest: String?, selectedEntryIDs: [String],
                       enableImported: Bool) async -> FilterListManifestCore.ManifestApplyOutcome {
        pruneManifestPlans()
        if manifestAppliedPlans.contains(planID) {
            return .failure(code: "plan-already-applied", error: "plan already applied")
        }
        guard let stored = manifestPlans[planID] else {
            return .failure(code: "stale-plan", error: "plan not found or expired")
        }
        if let digest, digest != stored.preview.digest {
            return .failure(code: "stale-plan", error: "manifest digest changed")
        }
        guard stored.preview.baseRevision == manifestRevision else {
            manifestPlans.removeValue(forKey: planID)
            return .failure(code: "stale-plan", error: "configuration changed since preview")
        }
        let currentPlan = FilterListManifestCore.plan(entries: stored.entries,
                                                      existing: manifestExistingLists())
        let selected: [FilterListManifestCore.SelectedEntry]
        switch FilterListManifestCore.selectedNewEntries(plan: currentPlan,
                                                         selectedIDs: selectedEntryIDs) {
        case .failure(let failure):
            return .failure(code: failure.code, error: failure.message)
        case .success(let entries):
            selected = entries
        }
        var newDefinitions: [FilterListCore.CustomDefinition] = []
        var enabledMap: [String: Bool] = [:]
        var enabledIDs: [String] = []
        var newStates: [ListState] = []
        let existingIDs = Set(customDefinitions.map(\.id))
        for entry in selected {
            guard case .success(let url) = FilterListCore.validateURL(entry.url) else {
                return .failure(code: "invalid-selection", error: "invalid manifest URL")
            }
            var id = FilterListCore.newID()
            while existingIDs.contains(id) || newDefinitions.contains(where: { $0.id == id }) {
                id = FilterListCore.newID()
            }
            let def = FilterListCore.CustomDefinition(id: id, name: entry.name,
                                                      kind: .url, url: url.absoluteString)
            newDefinitions.append(def)
            let shouldEnable = enableImported && entry.sourceEnabled
            enabledMap[id] = shouldEnable
            if shouldEnable { enabledIDs.append(id) }
            newStates.append(ListState(
                id: id, name: entry.name,
                subtitle: url.host ?? url.absoluteString,
                sourceURL: url, isEnabled: shouldEnable, customKind: .url))
        }
        let marker = FilterListManifestCore.TransactionRecord(
            ids: newDefinitions.map(\.id),
            definitions: newDefinitions,
            enabled: enabledMap,
            backupDefinitions: customDefinitions,
            backupEnabled: metas.mapValues { $0.enabled })
        do {
            let data = try JSONEncoder().encode(marker)
            try data.write(to: manifestTransactionURL, options: .atomic)
        } catch {
            return .failure(code: "transaction-failed",
                            error: "could not write import transaction marker")
        }
        customDefinitions.append(contentsOf: newDefinitions)
        for (id, enabled) in enabledMap {
            var meta = metas[id] ?? ListMeta()
            meta.enabled = enabled
            metas[id] = meta
        }
        saveCustom()
        saveMeta()
        lists.append(contentsOf: newStates)
        manifestRevision &+= 1
        DiskStore.flushSync()
        try? FileManager.default.removeItem(at: manifestTransactionURL)
        manifestPlans.removeValue(forKey: planID)
        manifestAppliedPlans.append(planID)
        if manifestAppliedPlans.count > 20 {
            manifestAppliedPlans.removeFirst(manifestAppliedPlans.count - 20)
        }
        for id in enabledIDs { refresh(id: id) }
        return .success(applied: newDefinitions.count, enabled: enabledIDs.count,
                        newIDs: newDefinitions.map(\.id), enabledIDs: enabledIDs)
    }

    private func recoverManifestImportIfNeeded() {
        let url = manifestTransactionURL
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(FilterListManifestCore.TransactionRecord.self,
                                                      from: data) else { return }
        let result = FilterListManifestCore.recover(
            record: record,
            existingDefinitions: customDefinitions,
            existingMetaIDs: Set(metas.keys))
        if result.changed {
            customDefinitions = result.definitions
            for (id, enabled) in result.restoreEnabled {
                var meta = metas[id] ?? ListMeta()
                meta.enabled = enabled
                metas[id] = meta
            }
            saveCustom()
            saveMeta()
            DiskStore.flushSync()
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func saveCustom() {
        DiskStore.save(customDefinitions, key: customKey)
    }

    private func updateLocalList(id: String, generation: Int) async {
        guard let data = try? Data(contentsOf: rawFileURL(id)),
              let text = String(data: data, encoding: .utf8) else {
            if let i = lists.firstIndex(where: { $0.id == id }) {
                lists[i].isUpdating = false
                lists[i].errorText = "Local filter list file is missing"
            }
            return
        }
        guard let result = await compile(id: id, abp: text) else {
            if isCurrentUpdate(id, generation),
               let i = lists.firstIndex(where: { $0.id == id }) {
                lists[i].isUpdating = false
                lists[i].errorText = "Compilation failed"
            }
            return
        }
        guard isCurrentUpdate(id, generation) else { return }
        install(id: id, compiled: result.list, lastUpdated: Date(),
                ruleCount: result.count, distribute: true)
        markMeta(id: id, lastUpdated: Date(), ruleCount: result.count)
        if let i = lists.firstIndex(where: { $0.id == id }) {
            lists[i].isUpdating = false
            lists[i].errorText = nil
        }
        Log.contentBlocking.info("local filter list \(id, privacy: .public) compiled — \(result.count) rules")
    }

    // MARK: - Update pipeline

    private func updateList(id: String, sourceURL: URL, generation: Int) async {
        // 主源 + 镜像按序尝试（主源被墙/宕机/劫持成 HTML 时自动落镜像）。
        var candidates = [sourceURL]
        if let def = lists.first(where: { $0.id == id }) {
            candidates.append(contentsOf: def.mirrorURLs)
        }
        for candidate in candidates {
            do {
                if let result = try await fetchAndCompile(id: id, from: candidate, generation: generation) {
                    guard isCurrentUpdate(id, generation) else { return }
                    install(id: id, compiled: result.compiled,
                            lastUpdated: Date(), ruleCount: result.count,
                            distribute: true)
                    await MainActor.run { [weak self] in
                        guard let self, self.isCurrentUpdate(id, generation),
                              let i = self.lists.firstIndex(where: { $0.id == id }) else { return }
                        self.lists[i].isUpdating = false
                        self.lists[i].errorText = nil
                    }
                    Log.contentBlocking.info("filter list \(id, privacy: .public) updated from mirror/primary — \(result.count) rules")
                    return
                }
            } catch {
                if !isCurrentUpdate(id, generation) { return }
                Log.app.error("filter list update failed from \(candidate.absoluteString, privacy: .public): \(error.localizedDescription, privacy: .public)")
                continue
            }
        }
        await MainActor.run { [weak self] in
            guard let self, self.isCurrentUpdate(id, generation),
                  let i = self.lists.firstIndex(where: { $0.id == id }) else { return }
            self.lists[i].isUpdating = false
            self.lists[i].errorText = "All sources failed (primary + mirrors)"
        }
    }

    private struct FetchResult {
        let compiled: WKContentRuleList
        let count: Int
    }

    private func fetchAndCompile(id: String, from sourceURL: URL, generation: Int) async throws -> FetchResult? {
        do {
            var request = URLRequest(url: sourceURL)
            request.timeoutInterval = 30
            let (data, _) = try await Self.fetchSession.data(for: request)
            let abp = String(data: data, encoding: .utf8) ?? ""
            guard !abp.isEmpty else {
                throw NSError(domain: "FilterList", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Empty filter list"])
            }
            // 代理/门户可能把请求劫持成 HTML 错误页——非空但注定编译失败，
            // 提前拦下并报真实原因。
            let head = abp.prefix(2048).lowercased()
            if head.contains("<!doctype html") || head.contains("<html") {
                throw NSError(domain: "FilterList", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "Source returned an HTML page, not a rule list"])
            }

            guard isCurrentUpdate(id, generation) else { return nil }
            guard let result = await compile(id: id, abp: abp) else {
                throw NSError(domain: "FilterList", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "Compilation failed"])
            }
            guard isCurrentUpdate(id, generation) else { return nil }
            // v0.9.42 B-13：覆盖旧 raw 前保存历史（同内容不重复）；失败则不改 raw。
            if let oldData = try? Data(contentsOf: rawFileURL(id)),
               !oldData.isEmpty, oldData != Data(abp.utf8) {
                let oldRuleCount = lists.first(where: { $0.id == id })?.ruleCount
                let host = sourceURL.host ?? ""
                let captured = await Task.detached(priority: .utility) {
                    FilterListHistoryService.capture(
                        listID: id, rawData: oldData, reason: "update",
                        sourceHost: host, ruleCount: oldRuleCount)
                }.value
                if case .failure = captured {
                    throw NSError(domain: "FilterListHistory", code: 10,
                                  userInfo: [NSLocalizedDescriptionKey: "history-write-failed"])
                }
            }
            try? abp.write(to: rawFileURL(id), atomically: true, encoding: .utf8)
            markMeta(id: id, lastUpdated: Date(), ruleCount: result.count)
            return FetchResult(compiled: result.list, count: result.count)
        }
    }


    /// Compiles with element hiding; on failure retries blocking-only so one
    /// bad selector can't take the whole list down.
    /// WKContentRuleListStore's removal has no async import on this SDK —
    /// wrap the completion handler.
    private func removeStoredList(_ identifier: String) async {
        guard let store = Self.ruleListStore() else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeContentRuleList(forIdentifier: identifier) { _ in
                continuation.resume()
            }
        }
    }

    /// 一次转换 + 编译（带完整错误日志）。
    private func attempt(store: WKContentRuleListStore, identifier: String, abp: String, includeHiding: Bool) async -> (list: WKContentRuleList, ruleCount: Int)? {
        // R2-20：ABP→JSON 是纯函数但量巨大（EasyList 最多 60k 行、数 MB JSON），
        // sanitize 二分还会反复调它——挪到后台任务，只把结果带回主 actor 喂
        // WebKit 编译。
        let converted = await Task.detached(priority: .utility) {
            ABPRuleConverter.convert(abp, includeHiding: includeHiding)
        }.value
        guard converted.ruleCount > 0 else { return nil }
        do {
            guard let list = try await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: converted.json) else {
                return nil
            }
            return (list, converted.ruleCount)
        } catch {
            let ns = error as NSError
            Log.contentBlocking.error("filter list compile failed (\(includeHiding ? "full" : "blocking-only", privacy: .public)): \(ns.domain, privacy: .public)/\(ns.code, privacy: .public) — \(ns.userInfo, privacy: .public) — json \(converted.json.count, privacy: .public)B")
            return nil
        }
    }

    /// 编译失败时的**自愈**：二分找出 WebKit 不接受的规则丢掉，用剩下的重新编译。
    ///
    /// 列表里只要有一条正则/写法 WebKit 不认，整份列表就编译失败（实测 EasyList
    /// 全量因此一直"更新失败"）。逐层二分把坏行定位到很小的块再丢；代价只发生在
    /// 失败路径上（成功路径仍然只编译一次）。
    private func sanitize(store: WKContentRuleListStore, identifier: String, text: String, depth: Int = 0) async -> (kept: String, dropped: [String]) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count > 1, depth < 14 else {
            let meaningful = lines.filter { !$0.isEmpty && !$0.hasPrefix("!") && !$0.hasPrefix("[Adblock") }
            return ("", meaningful)
        }
        let mid = lines.count / 2
        var kept: [String] = []
        var dropped: [String] = []
        for chunk in [Array(lines[..<mid]), Array(lines[mid...])] {
            let chunkText = chunk.joined(separator: "\n")
            // 第十批：转换挪后台（二分深度 14 × 每层 2 块 = 主线程最多几十遍
            // 数 MB 转换）；probe 用完即删（此前每次自愈留一份 MB 级缓存残件）。
            let converted = await Task.detached(priority: .utility) {
                ABPRuleConverter.convert(chunkText, includeHiding: true)
            }.value
            if converted.ruleCount == 0 { continue }   // 整块都是注释/不支持的行
            let probeID = identifier + "-probe"
            await removeStoredList(probeID)
            let ok: Bool
            do {
                let probed = try await store.compileContentRuleList(forIdentifier: probeID, encodedContentRuleList: converted.json)
                await removeStoredList(probeID)
                ok = probed != nil
            } catch {
                ok = false
            }
            if ok {
                kept.append(contentsOf: chunk)
            } else {
                let (good, bad) = await sanitize(store: store, identifier: identifier, text: chunkText, depth: depth + 1)
                if !good.isEmpty {
                    kept.append(contentsOf: good.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
                }
                dropped.append(contentsOf: bad)
            }
        }
        return (kept.joined(separator: "\n"), dropped)
    }

    private func compile(id: String, abp: String) async -> (list: WKContentRuleList, count: Int)? {
        await compileWithIdentifier(Self.ruleListIdentifier(id), abp: abp, logName: id)
    }

    private func compileWithIdentifier(_ identifier: String, abp: String,
                                       logName: String) async -> (list: WKContentRuleList, count: Int)? {
        guard let store = Self.ruleListStore() else {
            Log.contentBlocking.error("filter list \(logName, privacy: .public) compile skipped: no content-rule store")
            return nil
        }
        await removeStoredList(identifier)
        if let result = await attempt(store: store, identifier: identifier, abp: abp, includeHiding: true) {
            return (result.list, result.ruleCount)
        }
        await removeStoredList(identifier)
        if let result = await attempt(store: store, identifier: identifier, abp: abp, includeHiding: false) {
            return (result.list, result.ruleCount)
        }
        // 两条路都失败：二分剔除 WebKit 不接受的规则，把剩下的编译出来（自愈）。
        await removeStoredList(identifier)
        let (kept, dropped) = await sanitize(store: store, identifier: identifier, text: abp)
        guard !dropped.isEmpty else { return nil }
        Log.contentBlocking.error("filter list \(logName, privacy: .public) dropped \(dropped.count, privacy: .public) unsupported rule(s); first: \(dropped.prefix(3).joined(separator: " | "), privacy: .public)")
        await removeStoredList(identifier)
        guard let result = await attempt(store: store, identifier: identifier, abp: kept, includeHiding: true) else {
            Log.contentBlocking.error("filter list \(logName, privacy: .public) still fails after dropping \(dropped.count, privacy: .public) rule(s)")
            return nil
        }
        return (result.list, result.ruleCount)
    }

    // MARK: - Controller distribution

    private func install(id: String, compiled: WKContentRuleList, lastUpdated: Date?, ruleCount: Int?, distribute: Bool = false) {
        _ = self.compiled.updateValue(compiled, forKey: Self.ruleListIdentifier(id))
        if let i = lists.firstIndex(where: { $0.id == id }) {
            lists[i].lastUpdated = lastUpdated ?? lists[i].lastUpdated
            lists[i].ruleCount = ruleCount ?? lists[i].ruleCount
        }
        // P1（第三轮补修）：启动期从持久缓存恢复的列表也要挂回 controller——
        // 此前 install 只写字典不分发，热启动（第二次启动起）已存在的 webview
        // 整会话无社区列表拦截（updateIfNeeded 见 lastUpdated 新鲜不 refresh，
        // 永远没有补挂机会）。
        if distribute, lists.first(where: { $0.id == id })?.isEnabled == true {
            addEverywhere(id: id, list: compiled)
        }
    }

    private func addEverywhere(id: String, list: WKContentRuleList) {
        removeEverywhere(id: id) // never add twice to the same controller
        for box in registered {
            guard let controller = box.controller else { continue }
            controller.add(list)
            addedRuleLists[ObjectIdentifier(controller), default: []].append((id, list))
        }
    }

    private func removeEverywhere(id: String) {
        for box in registered {
            guard let controller = box.controller else { continue }
            let key = ObjectIdentifier(controller)
            guard var added = addedRuleLists[key] else { continue }
            let matched = added.filter { $0.id == id }
            added.removeAll { $0.id == id }
            addedRuleLists[key] = added
            for entry in matched { controller.remove(entry.list) }
        }
    }

    // MARK: - 历史回滚（v0.9.42 B-13）

    /// 确认回滚：先 probe 编译历史文本，再保存当前为 before-rollback，
    /// 写旧 raw + canonical 重编译 + install；失败不换 active、不丢旧 raw。
    func restoreHistory(id: String, entryID: String, confirm: Bool,
                        now: Date = Date()) async -> Result<FilterListHistoryCore.RestoreReceipt, FilterListHistoryCore.RestoreError> {
        guard confirm else { return .failure(.confirmRequired) }
        guard FilterListHistoryCore.validID(entryID) else { return .failure(.invalidInput) }
        guard let listIndex = lists.firstIndex(where: { $0.id == id }) else {
            return .failure(.listNotFound)
        }
        let stored = await Task.detached(priority: .utility) {
            FilterListHistoryService.version(listID: id, entryID: entryID)
        }.value
        guard let stored else { return .failure(.historyNotFound) }
        guard stored.valid, let meta = stored.meta, let oldData = stored.data,
              let oldText = String(data: oldData, encoding: .utf8) else {
            return .failure(.invalidHistory)
        }
        updateTasks[id]?.cancel()
        updateTasks[id] = nil
        let generation = (updateGeneration[id] ?? 0) + 1
        updateGeneration[id] = generation

        let probeID = "filterlist-\(id)-restore-\(UUID().uuidString.prefix(8).lowercased())"
        let probe = await compileWithIdentifier(probeID, abp: oldText, logName: "\(id)-restore-probe")
        await removeStoredList(probeID)
        guard probe != nil else { return .failure(.compileFailed) }

        let currentData = try? Data(contentsOf: rawFileURL(id))
        var beforeID: String?
        var beforeCreated = false
        if let currentData, !currentData.isEmpty, currentData != oldData {
            let host = lists[listIndex].sourceURL.host ?? ""
            let ruleCount = lists[listIndex].ruleCount
            let captured = await Task.detached(priority: .utility) {
                FilterListHistoryService.capture(
                    listID: id, rawData: currentData, reason: "before-rollback",
                    sourceHost: host, ruleCount: ruleCount)
            }.value
            switch captured {
            case .success(let result):
                beforeID = result.meta.id
                beforeCreated = result.created
            case .failure:
                return .failure(.historyWriteFailed)
            }
        }
        do {
            try oldData.write(to: rawFileURL(id), options: .atomic)
        } catch {
            if let beforeID, beforeCreated {
                FilterListHistoryService.removeEntry(listID: id, entryID: beforeID)
            }
            return .failure(.writeFailed)
        }
        guard let result = await compile(id: id, abp: oldText) else {
            if let currentData, !currentData.isEmpty {
                try? currentData.write(to: rawFileURL(id), options: .atomic)
                if let currentText = String(data: currentData, encoding: .utf8),
                   let current = await compile(id: id, abp: currentText) {
                    install(id: id, compiled: current.list, lastUpdated: nil,
                            ruleCount: current.count, distribute: true)
                }
            } else {
                try? FileManager.default.removeItem(at: rawFileURL(id))
            }
            return .failure(.rollbackFailed)
        }
        install(id: id, compiled: result.list, lastUpdated: now,
                ruleCount: result.count, distribute: true)
        markMeta(id: id, lastUpdated: now, ruleCount: result.count)
        if let i = lists.firstIndex(where: { $0.id == id }) {
            lists[i].isUpdating = false
            lists[i].errorText = nil
            lists[i].ruleCount = result.count
            lists[i].lastUpdated = now
        }
        Log.contentBlocking.info("filter list \(id, privacy: .public) restored history \(entryID, privacy: .public) — \(result.count, privacy: .public) rules")
        return .success(FilterListHistoryCore.RestoreReceipt(
            id: id, entryID: meta.id, ruleCount: result.count,
            restoredAt: now, historyEntryID: beforeID))
    }

    /// 当前读取原始规则文本（v0.9.42 B-13 历史 diff / 接口只读，不触发缓存写入）。
    func rawText(for id: String) -> String? {
        guard !id.isEmpty, !id.contains("/"), !id.contains("..") else { return nil }
        guard let data = try? Data(contentsOf: rawFileURL(id)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Helpers

    nonisolated static func ruleListIdentifier(_ id: String) -> String {
        "filterlist-" + id
    }

    private func rawFileURL(_ id: String) -> URL {
        let dir = StorageRoot.directory.appendingPathComponent("filters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(id).txt")
    }

    private func markMeta(id: String, lastUpdated: Date, ruleCount: Int) {
        var meta = metas[id] ?? ListMeta()
        meta.enabled = lists.first(where: { $0.id == id })?.isEnabled ?? meta.enabled
        meta.lastUpdated = lastUpdated
        meta.ruleCount = ruleCount
        metas[id] = meta
        saveMeta()
    }

    private func saveMeta() {
        DiskStore.save(metas, key: metaKey)
    }
}
