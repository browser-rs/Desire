import Combine
import Foundation
import os

/// 事件触发器宿主（v0.9.19 ④-1）：文件夹监控（DispatchSource，去抖 + 节流）
/// 与 `desire://task/<name>` 深链都汇到 `AgentScheduler.triggerEvent`。
@MainActor
final class TaskTriggerCenter: ObservableObject {
    static let shared = TaskTriggerCenter()
    private static let log = Logger(subsystem: "me.siwi.Desire", category: "triggers")

    private final class FolderMonitor {
        let taskID: UUID
        let path: String
        var source: DispatchSourceFileSystemObject?
        var debounceTask: Task<Void, Never>?

        init(taskID: UUID, path: String) {
            self.taskID = taskID
            self.path = path
        }
    }

    private var monitors: [UUID: FolderMonitor] = [:]
    private var observer: AnyCancellable?
    private var started = false

    private init() {}

    /// 观察任务表：增删/改名/开关/改触发配置都会重建监控。
    func start() {
        guard !started else { return }
        started = true
        observer = AgentScheduler.shared.$tasks
            .sink { [weak self] _ in
                Task { @MainActor in self?.reload() }
            }
        reload()
    }

    func reload() {
        let wanted = AgentScheduler.shared.tasks.filter {
            $0.isEnabled && $0.trigger?.kind == .folder
        }
        let wantedIDs = Set(wanted.map(\.id))
        for (id, monitor) in monitors where !wantedIDs.contains(id) {
            monitor.debounceTask?.cancel()
            monitor.source?.cancel()
            monitors.removeValue(forKey: id)
        }
        for task in wanted {
            let path = (task.trigger?.value ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else { continue }
            if let existing = monitors[task.id] {
                if existing.path == path { continue }
                existing.debounceTask?.cancel()
                existing.source?.cancel()
                monitors.removeValue(forKey: task.id)
            }
            startMonitor(taskID: task.id, path: path)
        }
        WebhookTriggerServer.shared.reload()
    }

    private func startMonitor(taskID: UUID, path: String) {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else {
            if let task = AgentScheduler.shared.tasks.first(where: { $0.id == taskID }) {
                TriggerDecisionLogStore.shared.record(
                    surface: TriggerDecisionLogCore.Surface.task,
                    targetID: task.id, targetName: task.name,
                    source: TriggerDecisionLogCore.Source.folder,
                    outcome: TriggerDecisionLogCore.Outcome.ignored,
                    reasonCode: "path-unreadable")
            }
            Self.log.info("folder trigger path unavailable: \(path, privacy: .public)")
            return
        }
        let monitor = FolderMonitor(taskID: taskID, path: path)
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend],
            queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.scheduleFolderFire(taskID: taskID) }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        monitor.source = source
        monitors[taskID] = monitor
        Self.log.info("folder trigger armed for '\(taskID.uuidString, privacy: .public)' at \(path, privacy: .public)")
    }

    private func scheduleFolderFire(taskID: UUID) {
        guard let monitor = monitors[taskID] else { return }
        let configured = AgentScheduler.shared.tasks
            .first(where: { $0.id == taskID })?.trigger?.debounceSeconds
        let delay = EventTriggerCore.debounceSeconds(configured)
        monitor.debounceTask?.cancel()
        monitor.debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.fire(taskID: taskID, kind: .folder)
        }
    }

    private func triggerSource(_ kind: EventTriggerCore.TriggerKind) -> String {
        switch kind {
        case .folder: return TriggerDecisionLogCore.Source.folder
        case .deeplink: return TriggerDecisionLogCore.Source.deeplink
        case .feed: return TriggerDecisionLogCore.Source.feed
        case .webhook: return TriggerDecisionLogCore.Source.webhook
        case .manual: return TriggerDecisionLogCore.Source.manual
        }
    }

    /// 触发一次（节流后）。返回是否真的投递。
    @discardableResult
    func fire(taskID: UUID, kind: EventTriggerCore.TriggerKind,
              force: Bool = false, context: String? = nil) -> Bool {
        fireWithDecision(taskID: taskID, kind: kind, force: force, context: context).fired
    }

    /// 触发一次并带回本次 runID（v0.9.46 W-18）：决策日志唯一在
    /// fired/throttled/disabled 处记一次，副手/响应复用同一 runID。
    @discardableResult
    func fireWithDecision(taskID: UUID, kind: EventTriggerCore.TriggerKind,
                          force: Bool = false, context: String? = nil)
        -> (fired: Bool, runID: UUID?) {
        guard let task = AgentScheduler.shared.tasks.first(where: { $0.id == taskID }) else {
            return (false, nil)
        }
        let source = triggerSource(kind)
        guard task.isEnabled else {
            TriggerDecisionLogStore.shared.record(
                surface: TriggerDecisionLogCore.Surface.task,
                targetID: task.id, targetName: task.name, source: source,
                outcome: TriggerDecisionLogCore.Outcome.disabled,
                reasonCode: TriggerDecisionLogCore.Outcome.disabled)
            return (false, nil)
        }
        let minInterval = EventTriggerCore.minIntervalSeconds(task.trigger?.minIntervalSeconds,
                                                              kind: kind)
        guard force || EventTriggerCore.shouldFire(lastTriggeredAt: task.lastTriggeredAt,
                                                    now: Date(),
                                                    minInterval: minInterval) else {
            TriggerDecisionLogStore.shared.record(
                surface: TriggerDecisionLogCore.Surface.task,
                targetID: task.id, targetName: task.name, source: source,
                outcome: TriggerDecisionLogCore.Outcome.throttled,
                reasonCode: TriggerDecisionLogCore.Outcome.throttled)
            Self.log.info("trigger throttled: \(task.name, privacy: .public)")
            return (false, nil)
        }
        AgentScheduler.shared.noteTriggered(taskID: taskID)
        let runID = AgentScheduler.shared.triggerEvent(
            taskID: taskID, reason: kind.rawValue, context: context)
        if let runID {
            TriggerDecisionLogStore.shared.record(
                surface: TriggerDecisionLogCore.Surface.task,
                targetID: task.id, targetName: task.name, source: source,
                outcome: TriggerDecisionLogCore.Outcome.fired,
                reasonCode: TriggerDecisionLogCore.Outcome.fired,
                runID: runID)
        }
        return (true, runID)
    }

    /// 订阅源抓取到新文章（v0.9.20 ④-1）：命中 .feed 触发器的启用任务各投递
    /// 一次——上下文只带标题/链接/摘要（不可信块），正文由 Agent 自己按需读。
    func feedDidUpdate(feedURL: String, newItems: [FeedItem]) {
        guard !newItems.isEmpty else { return }
        let formatter = ISO8601DateFormatter()
        let rows = newItems.map {
            TaskConditionCore.FeedItemInput(
                title: $0.title, link: $0.link, summary: $0.summary,
                author: $0.author, publishedAt: formatter.string(from: $0.publishedAt))
        }
        for task in AgentScheduler.shared.tasks where task.isEnabled {
            guard let trigger = task.trigger, trigger.kind == .feed,
                  trigger.value.caseInsensitiveCompare(feedURL) == .orderedSame else { continue }
            // 关键词 / 排除词 / 条件（v0.9.21 ④-2，v0.9.26 ④-1）：先筛再组上下文；全被滤掉
            // 就不投递、不占节流，并记下最近跳过原因。
            let mode = EventTriggerCore.KeywordMode(rawValue: trigger.keywordMode ?? "any") ?? .any
            let filtered = TaskConditionCore.evaluateFeed(
                items: rows, keywords: trigger.keywords, keywordMode: mode,
                excludeKeywords: trigger.excludeKeywords, conditions: trigger.conditions)
            AgentScheduler.shared.noteFeedDrops(taskID: task.id, count: filtered.dropped)
            guard !filtered.kept.isEmpty else {
                let reason = filtered.reasons.isEmpty ? "filtered"
                    : filtered.reasons.prefix(3).joined(separator: "; ")
                AgentScheduler.shared.noteSkipReason(taskID: task.id, reason: reason)
                TriggerDecisionLogStore.shared.record(
                    surface: TriggerDecisionLogCore.Surface.task,
                    targetID: task.id, targetName: task.name,
                    source: TriggerDecisionLogCore.Source.feed,
                    outcome: TriggerDecisionLogCore.Outcome.filtered,
                    reasonCode: TriggerDecisionLogCore.Outcome.filtered,
                    detail: filtered.dropped > 0 ? "dropped \(filtered.dropped)" : nil)
                Self.log.info("feed filtered out \(filtered.dropped, privacy: .public) item(s) for \(task.name, privacy: .public)")
                continue
            }
            let context = EventTriggerCore.feedContext(
                filtered.kept.map { ($0.title, $0.link, $0.summary) }, feedURL: feedURL)
            guard !context.isEmpty else { continue }
            fire(taskID: task.id, kind: .feed, context: context)
        }
    }

    /// `desire://task/<name>`：找启用的同名深链任务并触发。
    @discardableResult
    func handleDeeplink(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let candidates = AgentScheduler.shared.tasks.filter { task in
            guard let trigger = task.trigger, trigger.kind == .deeplink else { return false }
            return trigger.value.caseInsensitiveCompare(trimmed) == .orderedSame
                || task.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        if let task = candidates.first(where: { $0.isEnabled }) {
            return fire(taskID: task.id, kind: .deeplink)
        }
        if let task = candidates.first(where: { !$0.isEnabled }) {
            TriggerDecisionLogStore.shared.record(
                surface: TriggerDecisionLogCore.Surface.task,
                targetID: task.id, targetName: task.name,
                source: TriggerDecisionLogCore.Source.deeplink,
                outcome: TriggerDecisionLogCore.Outcome.disabled,
                reasonCode: TriggerDecisionLogCore.Outcome.disabled)
        }
        return false
    }

    /// 桥 `GET /agent/tasks/triggers`：可查的触发面（不含路径正文）。
    var summary: [[String: Any]] {
        AgentScheduler.shared.tasks.compactMap { task in
            guard let trigger = task.trigger else { return nil }
            var armed = monitors[task.id] != nil
            if trigger.kind == .webhook {
                armed = WebhookTriggerServer.shared.listening
            }
            var row: [String: Any] = [
                "name": task.name,
                "kind": trigger.kind.rawValue,
                "value": trigger.value,
                "enabled": task.isEnabled,
                "armed": armed,
            ]
            if trigger.kind == .webhook, let token = trigger.token,
               let url = WebhookTriggerServer.shared.url(for: token) {
                row["webhookURL"] = url
            }
            if trigger.kind == .webhook {
                if let secret = trigger.signingSecret, !secret.isEmpty {
                    row["signingRequired"] = true
                    row["signingSecretHint"] = WebhookSignatureCore.secretHint(secret)
                    row["requireTimestamp"] = trigger.requireTimestamp == true
                    if let previous = trigger.previousSigningSecret, !previous.isEmpty {
                        row["previousSecretHint"] = WebhookSignatureCore.secretHint(previous)
                        if let expires = trigger.previousSecretExpiresAt {
                            row["previousSecretExpiresAt"] = expires.timeIntervalSince1970
                        }
                    }
                } else {
                    row["signingRequired"] = false
                    row["requireTimestamp"] = false
                }
            }
            if let last = task.lastTriggeredAt {
                row["lastTriggeredAt"] = last.timeIntervalSince1970
            }
            if let keywords = trigger.keywords, !keywords.isEmpty {
                row["keywords"] = keywords
                row["keywordMode"] = trigger.keywordMode ?? "any"
            }
            if let exclude = trigger.excludeKeywords, !exclude.isEmpty {
                row["excludeKeywords"] = exclude
            }
            if let conditions = trigger.conditions, !conditions.isEmpty {
                row["conditions"] = conditions.map { rule -> [String: Any] in
                    var item: [String: Any] = ["path": rule.path, "op": rule.op]
                    if let value = rule.value { item["value"] = value }
                    if let cs = rule.caseSensitive { item["caseSensitive"] = cs }
                    return item
                }
            }
            if let skip = trigger.lastSkipReason {
                row["lastSkipReason"] = skip
            }
            return row
        }
    }
}
