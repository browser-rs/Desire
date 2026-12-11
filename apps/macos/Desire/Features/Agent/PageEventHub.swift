import Combine
import Foundation
import os

/// DPP 页面事件驱动回合（2026-10-02 二期）：
/// 页面按 DPP events 声明触发事件（MutationObserver → postMessage → 此处），
/// 事件驱动 Agent 自动开回合（复用 AgentScheduler.deliveryTarget）。
///
/// 三档自动化模式（per-site，UserDefaults 持久化）：
/// - off：事件只记日志，不触发回合
/// - draft：触发回合但 outbound 动作走审批（默认）
/// - auto：全自动（含 outbound，用户显式开启才可用）
///
/// 事件风暴防护：同 host + 同事件名 debounce 聚合、单 host 频率上限。
@MainActor
final class PageEventHub: ObservableObject {
    static let shared = PageEventHub()
    static let log = Log.agent

    struct PendingEvent: Identifiable {
        let id = UUID()
        let host: String
        let eventName: String
        let detail: [String: String]
        let timestamp: Date
    }

    /// 事件队列（去重后待处理）。
    @Published private(set) var pendingEvents: [PendingEvent] = []
    /// 决策流（v0.9.1 件 4）：每次事件到达都留一条——含**没派发**的原因
    /// （off/防抖/限频/无投递目标），供 DevTools/桥回答"为什么没触发"。
    struct EventDecision: Identifiable, Equatable {
        let id = UUID()
        let at: Date
        let host: String
        let name: String
        /// fired / suppressedOff / debounced / rateLimited / noDeliveryTarget
        let outcome: String
        let detail: [String: String]
        /// 防抖/限频时还需要等多久（秒）；其他情况 nil。
        var nextAllowedIn: TimeInterval?
    }
    @Published private(set) var decisions: [EventDecision] = []
    private static let decisionCap = 200
    /// per-site 自动化模式。
    @Published private(set) var siteModes: [String: String] = [:]

    /// 事件风暴防护：**滑动窗口**内同 host 事件数上限（此前是进程生命周期
    /// 累计 ≤10 且永不归零——每 host 累计 10 次后事件永久静默）。
    /// 策略常量/纯逻辑在 PageEventPolicy（进纯逻辑单测）。
    private var hostEventTimes: [String: [Date]] = [:]
    private var recentEvents: [String: Date] = [:]
    /// 已派发事件环形历史（0.6.7 DevTools DPP 检查器消费）。
    struct FiredEvent: Identifiable, Equatable {
        let id = UUID()
        let at: Date
        let host: String
        let name: String
        let detail: [String: String]
    }
    @Published private(set) var firedEvents: [FiredEvent] = []
    private static let firedEventsCap = 30

    private init() {
        siteModes = AppPrefs.defaults.dictionary(forKey: "dpp.eventModes") as? [String: String] ?? [:]
    }

    // MARK: - 模式

    static let modeOff = PageEventPolicy.modeOff
    static let modeDraft = PageEventPolicy.modeDraft
    static let modeAuto = PageEventPolicy.modeAuto

    func setMode(_ mode: String, for host: String) {
        let key = host.lowercased()
        siteModes[key] = mode
        AppPrefs.defaults.set(siteModes, forKey: "dpp.eventModes")
    }

    /// 移除站点的显式配置（回落到 DPP 配置的默认档）。
    func removeMode(for host: String) {
        siteModes.removeValue(forKey: host.lowercased())
        AppPrefs.defaults.set(siteModes, forKey: "dpp.eventModes")
    }

    func mode(for host: String) -> String {
        // 未显式设置过的站点回落到 DPP 配置的默认档（设置页/桥可改；
        // 旧版本此处硬编码 off）。
        siteModes[host.lowercased()] ?? DPPConfigStore.shared.defaultEventMode
    }

    /// 已提示过"事件被抑制"的 host（每 host 每会话只提示一次）。
    private var suppressionToastedHosts: Set<String> = []

    // MARK: - 事件接收

    /// 页面事件入口（desire-protocol.js 解析出 events 声明 →
    /// MutationObserver 只在匹配数 0→正 跳变时上报 → 这里防抖 + 限频）。
    func handleEvent(host: String, eventName: String, detail: [String: String],
                     declaredDebounce: TimeInterval? = nil) {
        // DPP 总开关关闭：事件入口整体静默（不 toast、不记队列）。
        guard DPPConfigStore.shared.enabled else {
            recordDecision(host: host, name: eventName, outcome: "disabled", detail: detail)
            return
        }
        let mode = mode(for: host)
        guard mode != Self.modeOff else {
            // 默认关闭：首次遭遇时 toast 提示（事件权限 = 通知权限模式），
            // 用户去设置/桥端点开启后记忆。
            recordDecision(host: host, name: eventName, outcome: "suppressedOff", detail: detail)
            if !suppressionToastedHosts.contains(host) {
                suppressionToastedHosts.insert(host)
                NotificationCenter.default.post(
                    name: Notification.Name("dppEventSuppressed"),
                    object: nil,
                    userInfo: ["host": host, "event": eventName])
                Self.log.info("DPP event suppressed (mode=off): \(host, privacy: .public)")
            }
            return
        }
        // 事件风暴防护 ①：同 host + 同事件名防抖（事件声明了 debounce 时按
        // 声明值执行、0.5–60s 收敛；未声明回默认 3s——v0.9.0 件 7）。
        let debounceKey = host + ":" + eventName
        let now = Date()
        let effectiveDebounce = DPPEventCore.clampedDebounce(declaredDebounce)
            ?? PageEventPolicy.debounceInterval
        if let last = recentEvents[debounceKey],
           now.timeIntervalSince(last) < effectiveDebounce {
            let remaining = effectiveDebounce - now.timeIntervalSince(last)
            recordDecision(host: host, name: eventName, outcome: "debounced",
                           detail: detail, nextAllowedIn: remaining)
            return
        }
        recentEvents[debounceKey] = now
        // 事件风暴防护 ②：单 host 滑动窗口限频（60s 内 ≤10 条）
        guard var times = PageEventPolicy.filterRateWindow(hostEventTimes[host] ?? [], now: now) else {
            let wait = PageEventPolicy.nextAllowedIn(hostEventTimes[host] ?? [], now: now)
            recordDecision(host: host, name: eventName, outcome: "rateLimited",
                           detail: detail, nextAllowedIn: wait)
            Self.log.info("DPP event dropped (rate window): \(host, privacy: .public)")
            return
        }
        times.append(now)
        hostEventTimes[host] = times
        // 检查器事件流（0.6.7）：只有真正派发的才记"fired"——此前限频拒收的
        // 也会先插进 firedEvents，检查器把没触发的事件显示成已触发。
        firedEvents.insert(FiredEvent(at: now, host: host, name: eventName, detail: detail), at: 0)
        if firedEvents.count > Self.firedEventsCap {
            firedEvents.removeLast(firedEvents.count - Self.firedEventsCap)
        }
        recordDecision(host: host, name: eventName, outcome: "fired", detail: detail)
        let detailText = detail.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        let journalID = DPPEventJournalStore.shared.append(
            watchID: DPPEventJournalStore.liveWatchID,
            host: host, event: eventName, detail: detailText,
            delivered: false, source: "live")

        let event = PendingEvent(host: host, eventName: eventName, detail: detail, timestamp: now)
        pendingEvents.append(event)
        // 环形上限：无 UI 消费者，纯诊断队列——长会话不无限增长。
        if pendingEvents.count > 100 {
            pendingEvents.removeFirst(pendingEvents.count - 100)
        }
        Self.log.info("DPP event: \(eventName, privacy: .public) on \(host, privacy: .public) (mode=\(mode, privacy: .public))")
        if triggerAgentTurn(for: event) {
            DPPEventJournalStore.shared.markDelivered(Set([journalID]))
        }
    }

    /// 决策流写入（最新在前，封顶 200）。
    private func recordDecision(host: String, name: String, outcome: String,
                                detail: [String: String],
                                nextAllowedIn: TimeInterval? = nil) {
        decisions.insert(EventDecision(at: Date(), host: host, name: name,
                                       outcome: outcome, detail: detail,
                                       nextAllowedIn: nextAllowedIn), at: 0)
        if decisions.count > Self.decisionCap {
            decisions.removeLast(decisions.count - Self.decisionCap)
        }
    }

    /// 事件驱动回合：组装 DPP 上下文 + 策略 prompt → 发给 agent。
    @discardableResult
    private func triggerAgentTurn(for event: PendingEvent) -> Bool {
        guard let session = AgentScheduler.shared.deliveryTarget else {
            recordDecision(host: event.host, name: event.eventName,
                           outcome: "noDeliveryTarget", detail: event.detail)
            Self.log.info("DPP event trigger: no delivery target")
            return false
        }
        Self.log.info("DPP event trigger: sending prompt to agent")
        let fence = EventFenceCore.fence(host: event.host, event: event.eventName,
                                        detail: event.detail)
        Self.log.info("DPP event fence: hits=\(fence.hits.count, privacy: .public) draft=\(fence.shouldDraft, privacy: .public)")
        session.registerEventTaint(fence, host: event.host, event: event.eventName)
        let effectiveMode = fence.shouldDraft
            ? PageEventPolicy.modeDraft : mode(for: event.host)
        let prompt = Self.buildEventPrompt(event: event, mode: effectiveMode,
                                           summary: Self.protocolSummary(for: session),
                                           warning: fence.warning)
        session.sendMessage(prompt, recordHistory: false, origin: .system)
        return true
    }

    /// 事件触发时把页面声明的视图/动作名带上——模型不必先探索就知道用
    /// 哪些工具响应（如 views [thread] → pageExtract("thread") 取新数据）。
    static func protocolSummary(for session: AgentSessionStore) -> String? {
        guard let dpp = session.boundTabManager?.selectedTab?.browser.effectiveProtocol else { return nil }
        var parts: [String] = []
        if !dpp.views.isEmpty {
            parts.append("views [\(dpp.views.keys.sorted().joined(separator: ", "))]")
        }
        if !dpp.actions.isEmpty {
            parts.append("actions [\(dpp.actions.map(\.name).joined(separator: ", "))]")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ") + " — use pageExtract/pageAction to respond"
    }

    static func buildEventPrompt(event: PendingEvent, mode: String,
                                 summary: String? = nil,
                                 warning: String? = nil) -> String {
        PageEventPolicy.eventPrompt(host: event.host, eventName: event.eventName,
                                    detail: event.detail, timestamp: event.timestamp, mode: mode,
                                    protocolSummary: summary, warning: warning)
    }
}
