import Combine
import Foundation
import os
import WebKit

/// Store + engine for page watches (0.1.10). A 20 s clock fires due
/// watches; each check loads the URL in an offscreen webview, extracts
/// normalized text, and diffs it against the previous snapshot. Changes
/// update the watch, post a system notification, and publish a
/// `pageWatchChanged` bridge event.
@MainActor
final class PageWatchStore: ObservableObject {
    static let shared = PageWatchStore()

    @Published private(set) var watches: [PageWatch] = []
    @Published private(set) var isChecking = false
    /// 每日摘要（v0.8.1）：到点把 24h 内变化/告警/错误汇总成一条通知。
    /// 由设置页或桥修改；跨启动记忆"今天已发过"。
    @Published var digestEnabled: Bool {
        didSet { defaults.set(digestEnabled, forKey: Self.digestEnabledKey) }
    }
    @Published var digestHour: Int {
        didSet { defaults.set(digestHour, forKey: Self.digestHourKey) }
    }

    private let defaults = AppPrefs.defaults
    private static let digestEnabledKey = "pageWatch.digest.enabled"
    private static let digestHourKey = "pageWatch.digest.hour"
    private static let lastDigestDayKey = "pageWatch.digest.lastDay"

    private var clock: Timer?
    /// 按 "profile|container" 键缓存（v0.9.3 件 3-1）。
    private var offscreenWebViews: [String: WKWebView] = [:]
    private static let log = Log.agent
    private static let storageKey = "page-watches"
    private static let maxTextLength = 20_000

    private init() {
        digestEnabled = AppPrefs.defaults.object(forKey: Self.digestEnabledKey) as? Bool ?? false
        let storedHour = AppPrefs.defaults.object(forKey: Self.digestHourKey) as? Int ?? 9
        digestHour = min(23, max(0, storedHour))
        watches = DiskStore.load([PageWatch].self, key: Self.storageKey) ?? []
        startClock()
    }

    private func startClock() {
        clock?.invalidate()
        clock = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.evaluate() }
        }
    }

    // MARK: - Management

    @discardableResult
    func add(name: String, url: String, selector: String?, minutes: Int,
             aiAnalysis: Bool = false,
             numericSelector: String? = nil,
             alertAbove: Double? = nil, alertBelow: Double? = nil,
             conversationID: UUID? = nil,
             action: PageWatchAction? = nil,
             dppEventsEnabled: Bool = false) -> PageWatch? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedURL.isEmpty, let parsed = URL(string: trimmedURL) else { return nil }
        let context = OffscreenProfileContext.current()
        var watch = PageWatch(
            id: UUID(), name: trimmedName, url: parsed.absoluteString,
            selector: selector?.isEmpty == true ? nil : selector,
            intervalMinutes: max(5, minutes), isEnabled: true, createdAt: Date(),
            lastCheckedAt: nil, lastChangedAt: nil, previousText: nil,
            changeCount: 0, lastError: nil, aiAnalysis: aiAnalysis,
            profileID: context.profileID, containerID: context.containerID
        )
        let trimmedNumeric = numericSelector?.trimmingCharacters(in: .whitespaces)
        watch.numericSelector = (trimmedNumeric?.isEmpty == true) ? nil : trimmedNumeric
        watch.alertAbove = alertAbove
        watch.alertBelow = alertBelow
        watch.conversationID = conversationID
        watch.action = action
        watch.dppEventsEnabled = dppEventsEnabled
        watches.append(watch)
        save()
        return watch
    }

    /// 设置子页/桥：开关智能分析。
    func setAIAnalysis(_ enabled: Bool, for name: String) {
        guard let idx = watches.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) else { return }
        watches[idx].aiAnalysis = enabled
        save()
    }

    func remove(named name: String) -> Bool {
        let before = watches.count
        watches.removeAll { $0.name.lowercased() == name.lowercased() }
        let removed = watches.count < before
        if removed { save() }
        return removed
    }

    func setEnabled(_ enabled: Bool, for name: String) {
        guard let idx = watches.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) else { return }
        watches[idx].isEnabled = enabled
        save()
    }

    func find(named name: String) -> PageWatch? {
        watches.first { $0.name.lowercased() == name.lowercased() }
    }

    private func save() {
        DiskStore.save(watches, key: Self.storageKey)
    }

    // MARK: - Daily digest

    /// 设置页/桥：开关每日摘要并可选改小时（0–23）。
    func setDigest(enabled: Bool, hour: Int? = nil) {
        digestEnabled = enabled
        if let hour { digestHour = min(23, max(0, hour)) }
    }

    private var lastDigestDay: String? {
        get { defaults.string(forKey: Self.lastDigestDayKey) }
        set { defaults.set(newValue, forKey: Self.lastDigestDayKey) }
    }

    /// 每个时钟 tick 调一次：到点且今天未发过 → 把 24h 摘要作为 routine
    /// 通知投递（免打扰/预算照旧由通知策略收口）。**无变化不发**，但仍记
    /// “今天已处理”，避免每 20 秒重复判断。
    private func maybeDeliverDailyDigest(now: Date = Date()) {
        guard digestEnabled else { return }
        guard Calendar.current.component(.hour, from: now) >= digestHour else { return }
        let today = Self.dayKey(now)
        guard lastDigestDay != today else { return }
        lastDigestDay = today
        let summary = PageWatchDigest.make(watches: watches, now: now)
        guard summary.changed > 0 || summary.alerts > 0 || summary.errors > 0 else {
            Self.log.info("page watch daily digest: nothing to report")
            return
        }
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Page Watch daily digest"),
            body: summary.text,
            tier: .routine)
        Self.log.info("page watch daily digest delivered: \(summary.changed) changed, \(summary.alerts) alerts, \(summary.errors) errors")
    }

    private static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - Checks

    /// Fires every due, enabled watch — serialized (the offscreen webview
    /// is shared).
    private func evaluate() {
        maybeDeliverDailyDigest()
        guard !isChecking else { return }
        for idx in watches.indices where watches[idx].isEnabled {
            let watch = watches[idx]
            let last = watch.lastCheckedAt ?? watch.createdAt
            let due = Date().timeIntervalSince(last) >= Double(watch.intervalMinutes) * 60
            if due {
                Task { [weak self] in
                    _ = await self?.check(named: watch.name)
                }
                return // one check per clock tick; the rest run next tick
            }
        }
    }

    /// 唤醒启动/桥：立即跑一轮 due 检查（与 20s 时钟同一入口）。
    func checkDueNow() {
        evaluate()
    }

    /// Forces a check now. Returns whether the content CHANGED relative to
    /// the previous snapshot (first check establishes the baseline).
    @discardableResult
    func check(named name: String) async -> Bool {
        guard let idx = watches.firstIndex(where: { $0.name.lowercased() == name.lowercased() }),
              watches[idx].isEnabled else { return false }
        guard !isChecking else {
            Self.log.info("page watch: check skipped, another check is running")
            return false
        }
        isChecking = true
        defer { isChecking = false }

        // P1-6：await 前捕获 watch 快照与 id——检查最长 ~12s，期间增删会令
        // idx 失配（写穿到别的 watch，越界即崩）。写回全部按 id 定位；id 消失
        // = 该 watch 已被删，丢弃本次结果。
        let watch = watches[idx]
        let watchID = watch.id
        do {
            let pair = try await fetchTexts(url: URL(string: watch.url)!,
                                            selector: watch.selector,
                                            numericSelector: watch.numericSelector,
                                            profileID: watch.profileID,
                                            containerID: watch.containerID)
            let text = pair.text
            let normalized = normalize(text)
            await collectDPPEventsIfNeeded(watch: watch)
            guard let cur = watches.firstIndex(where: { $0.id == watchID }) else {
                Self.log.info("page watch '\(watch.name, privacy: .public)' removed during check — discarding result")
                return false
            }
            watches[cur].lastCheckedAt = Date()
            watches[cur].lastError = nil

            let baseline = watch.previousText
            let changed = baseline != nil && baseline != normalized
            // 数值解析提前（v0.9.1 件 5）：变更记录要带同一次检查的 value，
            // 数值历史/跨线告警继续复用同一个结果，避免重复解析。
            let parsedValue: Double? = watch.watchesNumbers
                ? pair.numeric.flatMap(NumericWatch.parseValue(from:))
                : nil
            if changed, let baseline {
                watches[cur].changeCount += 1
                watches[cur].lastChangedAt = Date()
                watches[cur].previousText = String(normalized.prefix(Self.maxTextLength))
                let change = PageWatchDiff.diff(baseline: baseline, current: normalized)
                if let change {
                    let record = PageWatch.ChangeRecord(
                        at: Date(),
                        addedLines: change.addedLines,
                        removedLines: change.removedLines,
                        addedChars: change.addedChars,
                        removedChars: change.removedChars,
                        excerpt: change.excerpt,
                        value: parsedValue)
                    watches[cur].history = PageWatchDiff.appending(record, to: watches[cur].history)
                }
                let diff = "chars \(baseline.count) → \(normalized.count)"
                    + (change.map { " (+\($0.addedLines)/−\($0.removedLines) lines)" } ?? "")
                save()
                notifyChange(watch: watches[cur], diff: diff)
                BridgeEventBus.shared.publish("pageWatchChanged", [
                    "name": watches[cur].name,
                    "url": watches[cur].url,
                    "changeCount": watches[cur].changeCount,
                    "diff": diff,
                ])
                // v0.7.5 智能监视：opt-in 的 AI 分析（后台静默回合，结果写回
                // lastAnalysis 并补发带分析的通知）。
                if watches[cur].wantsAIAnalysis {
                    let oldText = baseline
                    let name = watches[cur].name
                    let url = watches[cur].url
                    Task { @MainActor [weak self] in
                        await self?.runAnalysis(watchID: watchID, name: name, url: url,
                                                oldText: oldText, newText: normalized)
                    }
                }
            } else if baseline == nil {
                watches[cur].previousText = String(normalized.prefix(Self.maxTextLength))
                save()
            } else {
                save()
            }

            // 数值盯梢（v0.7.18）：无论文本是否变化都记一笔（封顶 60）；
            // 跨阈值只在**穿越**那一刻告警一次（与 diff 通知同一分级管线）。
            var numericAlertFired = false
            if watch.watchesNumbers {
                if let value = parsedValue {
                    let point = PageWatch.ValuePoint(at: Date(), value: value)
                    watches[cur].valueHistory = NumericWatch.appendCap(watches[cur].valueHistory ?? [], point)
                    if let alert = NumericWatch.crossingAlert(previous: watch.latestValue, new: value,
                                                              above: watch.alertAbove, below: watch.alertBelow) {
                        watches[cur].lastAlert = NumericWatch.alertText(alert, value: value)
                        watches[cur].lastAlertAt = Date()
                        numericAlertFired = true
                        notifyNumericAlert(watch: watches[cur], value: value)
                        BridgeEventBus.shared.publish("pageWatchNumericAlert", [
                            "name": watches[cur].name,
                            "url": watches[cur].url,
                            "value": value,
                            "alert": watches[cur].lastAlert ?? "",
                        ])
                    }
                    save()
                } else if let numericSelector = watch.numericSelector {
                    watches[cur].lastError = "numeric selector not found: \(numericSelector)"
                    save()
                }
            }
            // 变化/跨线 → 配置的 Agent 动作（v0.9.6 件 ④-1）。判定在纯逻辑里，
            // 这里只负责把命中结果投递出去（suggest 只通知，run 才执行）。
            if let latest = watches.first(where: { $0.id == watchID }) {
                maybeTriggerAction(watch: latest, text: normalized,
                                   changed: changed, numericAlert: numericAlertFired)
            }
            return changed
        } catch {
            guard let cur = watches.firstIndex(where: { $0.id == watchID }) else { return false }
            watches[cur].lastCheckedAt = Date()
            watches[cur].lastError = error.localizedDescription
            save()
            Self.log.error("page watch '\(watch.name, privacy: .public)' failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 事件型 watch：额外开一个带消息 handler 的离屏 webview，注入
    /// desire-protocol.js 后观察 8 秒；事件写入 journal，由隐藏实例 drain。
    /// 普通 watch 完全不走这条路径（零额外开销）。
    private func collectDPPEventsIfNeeded(watch: PageWatch) async {
        guard watch.dppEventsEnabled == true,
              let url = URL(string: watch.url) else { return }
        let collector = PageWatchEventCollector()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = OffscreenProfileContext.dataStore(
            profileID: watch.profileID, containerID: watch.containerID)
        let controller = WKUserContentController()
        controller.add(collector, name: "desireProtocolEvent")
        config.userContentController = controller
        let webview = WKWebView(frame: .zero, configuration: config)
        webview.load(URLRequest(url: url))
        for _ in 0..<120 {
            if !webview.isLoading { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))
        let script = UserScriptLoader.load("desire-protocol")
        if script.isEmpty {
            Self.log.error("page watch dpp: desire-protocol.js is missing from the bundle")
        } else {
            do {
                let result = try await webview.callAsyncJavaScript(
                    script, arguments: ["hostExtraEvents": ""],
                    in: nil, contentWorld: .page)
                let raw = (result as? String) ?? ""
                Self.log.info("page watch dpp: protocol script ran, result \(raw.count, privacy: .public) bytes")
            } catch {
                Self.log.error("page watch dpp: protocol script failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // 观察窗：让 MutationObserver 看到检查期间的变化。
        try? await Task.sleep(for: .seconds(8))
        for event in collector.events {
            let detail = event.detail.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }.joined(separator: "&")
            DPPEventJournalStore.shared.append(
                watchID: watch.id,
                host: event.host.isEmpty ? (url.host ?? "") : event.host,
                event: event.name, detail: detail, delivered: false)
        }
        if !collector.events.isEmpty {
            Self.log.info("page watch '\(watch.name, privacy: .public)' collected \(collector.events.count, privacy: .public) DPP event(s)")
        }
    }

    /// Whitespace-collapsed comparison key.
    private func normalize(_ text: String) -> String {
        // 噪声过滤（0.8.1）：时间戳/相对时间/计数不参与 diff，避免
        // “每 20 秒都变”的假更新（见 PageWatchNoise）。
        PageWatchNoise.normalize(text)
    }

    // MARK: - Offscreen fetch

    /// 离屏 webview 按档案/容器键缓存（v0.9.3 件 3-1）：同一实例里可能同时有
    /// 不同档案的监视，不能共用一个 Default webview（那会把登录态混在一起）。
    private func offscreenWebview(profileID: UUID?, containerID: UUID?) -> WKWebView {
        let key = "\(profileID?.uuidString ?? "-")|\(containerID?.uuidString ?? "-")"
        if let cached = offscreenWebViews[key] { return cached }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = OffscreenProfileContext.dataStore(profileID: profileID,
                                                                    containerID: containerID)
        let webview = WKWebView(frame: .zero, configuration: config)
        offscreenWebViews[key] = webview
        return webview
    }

    private func fetchText(url: URL, selector: String?) async throws -> String {
        let pair = try await fetchTexts(url: url, selector: selector, numericSelector: nil,
                                        profileID: nil, containerID: nil)
        return pair.text
    }

    /// 一把加载、两路取文（v0.7.18 数值盯梢：diff 文本 + 数值文本共用一次
    /// 离屏装载，别为盯一个价格把页面加载两遍）。数值选择器未命中返回
    /// numeric=nil（不炸整次检查；调用侧记 lastError）。
    private func fetchTexts(url: URL, selector: String?, numericSelector: String?,
                            profileID: UUID?, containerID: UUID?) async throws -> (text: String, numeric: String?) {
        let webview = offscreenWebview(profileID: profileID, containerID: containerID)
        webview.load(URLRequest(url: url))
        // Poll isLoading: up to 12 s.
        for _ in 0..<120 {
            if !webview.isLoading { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(300)) // let late JS render
        func selectorLiteral(_ raw: String) -> String {
            raw.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        }
        let textExpr: String
        if let selector, !selector.isEmpty {
            textExpr = "(function(){var el=document.querySelector('\(selectorLiteral(selector))');return el?(el.innerText||el.textContent||''):'__NO_MATCH__';})()"
        } else {
            textExpr = "(document.body ? document.body.innerText : '')"
        }
        let numericExpr: String
        if let numericSelector, !numericSelector.isEmpty {
            numericExpr = "(function(){var el=document.querySelector('\(selectorLiteral(numericSelector))');return el?(el.innerText||el.textContent||''):null;})()"
        } else {
            numericExpr = "null"
        }
        let js = """
        (function(){
          return JSON.stringify({ text: \(textExpr), numeric: \(numericExpr) });
        })()
        """
        let raw: Any = await withCheckedContinuation { continuation in
            webview.evaluateJavaScript(js) { value, _ in
                continuation.resume(returning: value ?? "")
            }
        }
        guard let rawString = raw as? String,
              let data = rawString.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw WatchError.selectorNotFound(selector ?? "")
        }
        let text = (object["text"] as? String) ?? ""
        if text == "__NO_MATCH__" {
            throw WatchError.selectorNotFound(selector ?? "")
        }
        return (text, object["numeric"] as? String)
    }

    enum WatchError: LocalizedError {
        case selectorNotFound(String)
        var errorDescription: String? {
            switch self {
            case .selectorNotFound(let selector): return "selector not found: \(selector)"
            }
        }
    }

    // MARK: - AI 分析（v0.7.5 智能监视）

    /// 变化发生 → 提取变化片段 → 静默 agent 回合分析 → 写回 lastAnalysis
    /// 并补发带分析的通知。回合走 deliverScheduled（自动排队，不打断进行中
    /// 的用户回合），完成 hook 里按 id 写回（期间可能被删）。
    private func runAnalysis(watchID: UUID, name: String, url: String,
                             oldText: String, newText: String) async {
        guard let target = AgentScheduler.shared.deliveryTarget else { return }
        guard let idx = watches.firstIndex(where: { $0.id == watchID }) else { return }
        watches[idx].lastAnalysis = "分析中…"
        save()

        let region = PageWatchDiff.extractChangedRegion(old: oldText, new: newText, context: 240)
        let clipped = region.count > 1500 ? "\(region.prefix(1500))…[truncated]" : region
        let prompt = """
        页面「\(name)」（\(url)）的内容监测器捕获到以下变化片段：

        \(clipped)

        请用不超过三句话说明这次变化的内容，并在最后单独一行给出结论：值得关注 或 仅例行更新。
        """
        target.deliverScheduled(prompt, from: "PageWatch · \(name)") { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let idx = self.watches.firstIndex(where: { $0.id == watchID }) else { return }
                guard outcome.success,
                      let answer = target.messages.last(where: { $0.role == .assistant })?.content,
                      !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.watches[idx].lastAnalysis = "分析失败：\(outcome.error ?? "empty answer")"
                    self.save()
                    return
                }
                let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                self.watches[idx].lastAnalysis = trimmed
                self.save()
                self.notifyAnalysis(watch: self.watches[idx], analysis: trimmed)
            }
        }
    }

    /// 带分析的系统通知（变化时刻的裸通知之外的增值信息）。走主动通知收口
    /// （routine：免打扰时段/超预算时合并进摘要）。
    private func notifyAnalysis(watch: PageWatch, analysis: String) {
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Page watch · AI analysis"),
            body: "\(watch.name)：\(analysis.prefix(180))",
            tier: .routine)
    }

    // MARK: - Notification

    /// 数值跨阈值通知（routine 档：免打扰/预算由通知策略收口，不绕过分级）。
    private func notifyNumericAlert(watch: PageWatch, value: Double) {
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Page watch “\(watch.name)”"),
            body: watch.lastAlert ?? String(format: "%.2f", value),
            tier: .routine)
        appendConversationNote(
            watch,
            text: String(localized: "Page watch “\(watch.name)” alert: \(watch.lastAlert ?? String(format: "%.2f", value))"))
        Self.log.info("page watch '\(watch.name, privacy: .public)' numeric alert: \(value, privacy: .public)")
    }

    private func notifyChange(watch: PageWatch, diff: String) {
        ProactiveNotificationStore.shared.deliver(
            title: String(localized: "Page changed"),
            body: "\(watch.name) (\(diff))",
            tier: .routine)
        appendConversationNote(
            watch,
            text: String(localized: "Page watch “\(watch.name)” changed (\(diff)). URL: \(watch.url)"))
    }

    // MARK: - 变化 → 动作（v0.9.6 件 ④-1）

    private func maybeTriggerAction(watch: PageWatch, text: String,
                                    changed: Bool, numericAlert: Bool) {
        guard let action = watch.action, !action.value.isEmpty else { return }
        let now = Date()
        let hash = PageWatchActionCore.contentHash(text)
        let minutes = Calendar.current.component(.hour, from: now) * 60
            + Calendar.current.component(.minute, from: now)
        let input = PageWatchActionCore.Input(
            hasBaseline: watch.previousText != nil,
            changed: changed,
            numericAlert: numericAlert,
            action: action,
            lastActionAt: watch.lastActionAt,
            actionCountToday: PageWatchActionCore.countToday(
                storedDay: watch.actionDay, storedCount: watch.actionCount, now: now),
            lastActionHash: watch.lastActionHash,
            currentHash: hash,
            now: now,
            quietHours: ProactiveNotificationStore.shared.policy
                .isQuietTime(minutesSinceMidnight: minutes),
            budgetBlocked: CostBudgetMonitor.budgetBlocked())
        let decision = PageWatchActionCore.evaluate(input)
        switch decision.outcome {
        case .skip(let reason):
            if [.quietHours, .budget, .cooldown, .dailyCap].contains(reason) {
                Self.log.info("page watch '\(watch.name, privacy: .public)' action skipped: \(reason.rawValue, privacy: .public)")
            }
        case .suggest, .run:
            guard let idx = watches.firstIndex(where: { $0.id == watch.id }) else { return }
            watches[idx].lastActionAt = now
            watches[idx].actionDay = PageWatchActionCore.dayKey(now)
            watches[idx].actionCount = input.actionCountToday + 1
            watches[idx].lastActionHash = hash
            watches[idx].lastActionResult = decision.outcome == .run
                ? "running \(action.kind.rawValue)" : "suggested"
            save()
            BridgeEventBus.shared.publish("pageWatchAction", [
                "name": watches[idx].name,
                "url": watches[idx].url,
                "kind": action.kind.rawValue,
                "mode": action.mode.rawValue,
                "value": String(action.value.prefix(200)),
            ])
            deliver(action: action, watch: watches[idx], text: text)
        }
    }

    private func deliver(action: PageWatchAction, watch: PageWatch, text: String) {
        if action.mode == .suggest {
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Page watch action suggested"),
                body: "\(watch.name) — \(action.kind.rawValue): \(action.displayValue)",
                tier: .routine)
            appendConversationNote(
                watch,
                text: String(localized: "Page watch “\(watch.name)” suggests \(action.kind.rawValue): \(action.value) (URL: \(watch.url))"))
            return
        }
        switch action.kind {
        case .prompt:
            deliverPromptAction(action, watch: watch, text: text)
        case .jobTemplate:
            startTemplateAction(action, watch: watch)
        case .workflow:
            runWorkflowAction(action, watch: watch)
        }
    }

    private func deliverPromptAction(_ action: PageWatchAction, watch: PageWatch, text: String) {
        guard let target = AgentScheduler.shared.deliveryTarget else {
            updateActionResult(watchID: watch.id, text: "failed — no agent session")
            return
        }
        let excerpt = watch.history?.last?.excerpt
            ?? String(text.prefix(1200))
        let clipped = excerpt.count > 1500 ? "\(excerpt.prefix(1500))…[truncated]" : excerpt
        let prompt = """
        页面监视「\(watch.name)」检测到变化（\(watch.url)）。

        变化摘录：
        \(clipped)

        请执行这个动作：
        \(action.value)
        """
        updateActionResult(watchID: watch.id, text: "running prompt")
        target.deliverScheduled(prompt, from: "PageWatch · \(watch.name)") { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if outcome.success {
                    let answer = target.messages.last(where: { $0.role == .assistant })?.content ?? ""
                    self.updateActionResult(
                        watchID: watch.id,
                        text: "done — \(answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))")
                } else {
                    self.updateActionResult(watchID: watch.id,
                                            text: "failed — \(outcome.error ?? "unknown")")
                }
            }
        }
    }

    private func startTemplateAction(_ action: PageWatchAction, watch: PageWatch) {
        guard let template = JobTemplateStore.shared.template(named: action.value) else {
            updateActionResult(watchID: watch.id, text: "failed — no template “\(action.value)”")
            return
        }
        updateActionResult(watchID: watch.id, text: "running template “\(template.name)”")
        Task { @MainActor [weak self] in
            let result = await BackgroundCommandStore.shared.start(
                tool: template.tool, args: template.args,
                title: template.name, cwd: template.cwd,
                timeoutMinutes: template.timeoutMinutes,
                conversationID: nil, report: .notify,
                maxAttempts: template.maxAttempts,
                retryOn: template.retryOn, priority: template.priority,
                completion: { [weak self] jobID, state in
                    Task { @MainActor [weak self] in
                        self?.updateActionResult(
                            watchID: watch.id,
                            text: "\(state.rawValue) — job \(jobID.uuidString.prefix(8))")
                    }
                })
            if case .failure(let error) = result {
                self?.updateActionResult(watchID: watch.id,
                                         text: "failed — \(error.message)")
            }
        }
    }

    private func runWorkflowAction(_ action: PageWatchAction, watch: PageWatch) {
        guard let workflow = WorkflowStore.shared.workflows
            .first(where: { $0.name == action.value }) else {
            updateActionResult(watchID: watch.id, text: "failed — no workflow “\(action.value)”")
            return
        }
        updateActionResult(watchID: watch.id, text: "running workflow “\(workflow.name)”")
        Task { @MainActor [weak self] in
            let result = await WorkflowScheduledRunner.run(workflow)
            let failed = result.results.first(where: { !$0.ok })
            self?.updateActionResult(
                watchID: watch.id,
                text: result.ok
                    ? "workflow ok (\(result.results.count) steps)"
                    : "workflow failed — \(failed?.message ?? "unknown")")
        }
    }

    private func updateActionResult(watchID: UUID, text: String) {
        guard let idx = watches.firstIndex(where: { $0.id == watchID }) else { return }
        watches[idx].lastActionResult = String(text.prefix(300))
        save()
    }

    /// v0.8.40：监视结果写回绑定的 Agent 会话（只写摘要，不自动起回合）。
    func appendConversationNote(_ watch: PageWatch, text: String) {
        guard let conversationID = watch.conversationID else { return }
        if let session = AgentScheduler.shared.liveSessions()
            .compactMap(\.store)
            .first(where: { $0.conversationId == conversationID }) {
            session.appendExternalNote(text)
            return
        }
        guard let app = AppState.live,
              var conversation = app.conversationStore.conversation(for: conversationID) else {
            return
        }
        conversation.messages.append(AgentMessage(role: .system, content: text))
        conversation.updatedAt = Date()
        app.conversationStore.save(conversation)
    }
}
