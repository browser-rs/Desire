import Combine
import Foundation

extension Notification.Name {
    static let openPromotionCalendar = Notification.Name("desire.openPromotionCalendar")
}

/// 运营日历提醒 Store（v0.9.49 P-21）：本地配置/状态、60s tick、每日一次、
/// 走 ProactiveNotificationStore 免打扰/预算/脱敏闸；不发布/不改期/不联网。
@MainActor
final class PromotionReminderStore: ObservableObject {
    static let shared = PromotionReminderStore()
    private static let configKey = "promotion.reminderConfig"
    private static let stateKey = "promotion.reminderState"

    @Published private(set) var config: PromotionReminderCore.Config
    @Published private(set) var state: PromotionReminderCore.State
    @Published private(set) var lastSummary: PromotionReminderCore.Summary?
    @Published private(set) var lastOutcome: String?

    private var timer: Timer?
    private var started = false

    private init() {
        let rawConfig = AppPrefs.defaults.data(forKey: Self.configKey)
        config = PromotionReminderCore.decodeConfig(rawConfig) ?? PromotionReminderCore.Config()
        let rawState = AppPrefs.defaults.data(forKey: Self.stateKey)
        state = PromotionReminderCore.decodeState(rawState)
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        guard config.enabled else { return }
        scheduleTimer()
        runIfDue()
    }

    private func scheduleTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.runIfDue() }
        }
    }

    private func cancelTimer() {
        timer?.invalidate()
        timer = nil
    }

    @discardableResult
    func updateConfig(enabled: Bool? = nil, hour: Int? = nil, minute: Int? = nil)
        -> Result<PromotionReminderCore.Config, PromotionReminderCore.Failure> {
        let candidate = PromotionReminderCore.Config(
            enabled: enabled ?? config.enabled,
            hour: hour ?? config.hour,
            minute: minute ?? config.minute)
        guard let normalized = PromotionReminderCore.normalized(candidate) else {
            return .failure(.invalidTime)
        }
        config = normalized
        if let data = PromotionReminderCore.encodeConfig(normalized) {
            AppPrefs.defaults.set(data, forKey: Self.configKey)
        }
        if normalized.enabled {
            if started { scheduleTimer() }
        } else {
            cancelTimer()
        }
        return .success(normalized)
    }

    @discardableResult
    func runIfDue(now: Date = Date(), forceTime: Bool = false) -> String {
        let decision = PromotionReminderCore.decide(
            config: config, state: state,
            entries: PromotionCalendar.entries(posts: PromotionStore.shared.posts,
                                              campaigns: PromotionStore.shared.campaigns,
                                              now: now),
            now: now, forceTime: forceTime)
        switch decision {
        case .skipped(let reason):
            lastOutcome = reason
            return reason
        case .empty(let summary):
            lastSummary = summary
            state = PromotionReminderCore.markedEvaluated(
                state, day: summary.dayKey, outcome: "empty", now: now)
            persistState()
            lastOutcome = "empty"
            return "empty"
        case .notify(let summary):
            lastSummary = summary
            let body = Self.body(for: summary, now: now)
            let delivery = ProactiveNotificationStore.shared.deliverPromotionReminder(
                title: String(localized: "Operations calendar reminder"),
                body: body, dayKey: summary.dayKey)
            var nextState = PromotionReminderCore.markedDelivered(state, day: summary.dayKey, now: now)
            nextState.lastOutcome = delivery
            state = nextState
            persistState()
            lastOutcome = delivery
            return "notified"
        }
    }

    private func persistState() {
        if let data = PromotionReminderCore.encodeState(state) {
            AppPrefs.defaults.set(data, forKey: Self.stateKey)
        }
    }

    private static func body(for summary: PromotionReminderCore.Summary, now: Date) -> String {
        var lines: [String] = []
        if summary.overdue > 0 {
            lines.append(String(format: String(localized: "%lld overdue"), Int64(summary.overdue)))
        }
        lines.append(String(format: String(localized: "%lld due (%lld draft, %lld runbook)"),
                            Int64(summary.total), Int64(summary.draftCount), Int64(summary.runbookCount)))
        if !summary.previewTitles.isEmpty {
            lines.append(summary.previewTitles.map { "• " + $0 }.joined(separator: "\n"))
        }
        return lines.joined(separator: "\n")
    }
}
