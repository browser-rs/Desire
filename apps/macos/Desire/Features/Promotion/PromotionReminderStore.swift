import Combine
import Foundation

extension Notification.Name {
    static let openPromotionCalendar = Notification.Name("desire.openPromotionCalendar")
}

/// 运营日历提醒 Store（v0.9.49 P-21，v0.9.50 P-22 多时段/星期）：
/// 本地配置/状态、60s tick、每时段每日一次、走 ProactiveNotificationStore
/// 免打扰/预算/脱敏闸；不发布/不改期/不联网。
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

    private func applyConfig(_ candidate: PromotionReminderCore.Config)
        -> Result<PromotionReminderCore.Config, PromotionReminderCore.Failure> {
        if let failure = PromotionReminderCore.validate(config: candidate) {
            return .failure(failure)
        }
        guard let normalized = PromotionReminderCore.normalized(candidate) else {
            return .failure(.invalidInput)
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

    /// v0.9.50 P-22：显式多时段 + 星期掩码。
    @discardableResult
    func updateConfig(enabled: Bool, slots: [PromotionReminderCore.Slot],
                      weekdays: [Int]) -> Result<PromotionReminderCore.Config, PromotionReminderCore.Failure> {
        applyConfig(.init(enabled: enabled, slots: slots, weekdays: weekdays))
    }

    /// v0.9.49 兼容：单时段配置（桥旧参数/旧调用）；生成单时段全星期配置。
    @discardableResult
    func updateConfig(enabled: Bool? = nil, hour: Int? = nil, minute: Int? = nil)
        -> Result<PromotionReminderCore.Config, PromotionReminderCore.Failure> {
        let candidate = PromotionReminderCore.Config(
            enabled: enabled ?? config.enabled,
            hour: hour ?? config.hour,
            minute: minute ?? config.minute)
        return applyConfig(candidate)
    }

    @discardableResult
    func runIfDue(now: Date = Date(), forceTime: Bool = false,
                  forcedSlotID: String? = nil) -> String {
        let day = PromotionReminderCore.dayKey(now)
        var working = PromotionReminderCore.prunedState(state, day: day)
        if working.handledSlotKeys != state.handledSlotKeys {
            state = working
            persistState()
        }
        let entries = PromotionCalendar.entries(posts: PromotionStore.shared.posts,
                                                campaigns: PromotionStore.shared.campaigns,
                                                now: now)
        let decision = PromotionReminderCore.decideForSlot(
            config: config, state: working, entries: entries,
            now: now, forceTime: forceTime, forcedSlotID: forcedSlotID)
        switch decision {
        case .skipped(let reason):
            lastOutcome = reason
            return reason
        case .empty(let summary, let slot):
            lastSummary = summary
            let day = summary.dayKey
            let handled = PromotionReminderCore.handledKeys(working, day: day, config: config)
                .union(PromotionReminderCore.keysThrough(config: config, selected: slot, day: day))
            working.lastEvaluatedDay = day
            working.lastOutcome = "empty"
            working.lastFiredAt = now
            working.handledSlotKeys = Array(handled).sorted()
            state = working
            persistState()
            lastOutcome = "empty"
            return "empty"
        case .notify(let summary, let slot):
            lastSummary = summary
            let body = Self.body(for: summary, now: now)
            let delivery = ProactiveNotificationStore.shared.deliverPromotionReminder(
                title: String(localized: "Operations calendar reminder"),
                body: body, dayKey: summary.dayKey, slotID: slot.id)
            let handled = PromotionReminderCore.handledKeys(working, day: summary.dayKey, config: config)
                .union(PromotionReminderCore.keysThrough(config: config, selected: slot, day: summary.dayKey))
            working.lastEvaluatedDay = summary.dayKey
            working.lastDeliveredDay = summary.dayKey
            working.lastOutcome = delivery
            working.lastFiredAt = now
            working.handledSlotKeys = Array(handled).sorted()
            state = working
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

    #if DEBUG
    /// E2E：清空状态（可选清配置）以验证多时段/迁移。
    func resetForTesting(clearConfig: Bool = false) {
        let day = PromotionReminderCore.dayKey(Date())
        state = PromotionReminderCore.prunedState(.init(), day: day)
        persistState()
        lastSummary = nil
        lastOutcome = nil
        if clearConfig {
            config = PromotionReminderCore.Config()
            if let data = PromotionReminderCore.encodeConfig(config) {
                AppPrefs.defaults.set(data, forKey: Self.configKey)
            }
            cancelTimer()
        }
    }
    #endif
}
