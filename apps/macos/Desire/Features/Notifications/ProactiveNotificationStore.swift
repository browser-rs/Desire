import Combine
import Foundation
import os
@preconcurrency import UserNotifications

/// 主动通知的收口（2026-10-09）：urgent 永远直推；routine 过「免打扰时段 +
/// 每日预算」闸——扣下的合并成一条摘要，免打扰结束（60s 定时器检查）或桥
/// flush 时补推。授权保持 TCC 懒请求约定（只在真正要发时请求）。
///
/// 摘要队列只在内存（免打扰中重启的极少场景下丢失，可接受）；预算计数按
/// 日期落 UserDefaults。
@MainActor
final class ProactiveNotificationStore: ObservableObject {
    static let shared = ProactiveNotificationStore()

    @Published var policy: NotificationPolicy {
        didSet {
            guard policy != oldValue else { return }
            if let data = try? JSONEncoder().encode(policy) {
                AppPrefs.defaults.set(data, forKey: "proactiveNotificationPolicy")
            }
        }
    }
    /// 被扣下的 routine 通知（摘要素材，最旧先弃）。
    @Published private(set) var heldLines: [String] = []

    /// 夜间批处理档开关（v0.8.11）：手机可临时改。
    func setNightOwl(_ enabled: Bool) {
        policy.nightOwlEnabled = enabled
    }

    var heldCount: Int { heldLines.count }
    /// 今天已直推的 routine 条数（预算依据）。
    @Published private(set) var routineDeliveredToday: Int = 0

    private static let heldLinesCap = 30
    private var flushTimer: Timer?

    init() {
        if let data = AppPrefs.defaults.data(forKey: "proactiveNotificationPolicy"),
           let decoded = try? JSONDecoder().decode(NotificationPolicy.self, from: data) {
            policy = decoded
        } else {
            policy = NotificationPolicy()
        }
        rollDayIfNeeded()
        // 启动时把持久化的通知动作配置灌入类别注册缓存（首次真正发通知时注册）。
        Self.updateCategoryDescriptors(Self.categoryDescriptors(for: NotificationActionStore.shared.config))
        // 免打扰结束后主动补推摘要：每次 deliver 里也顺手 flush（幂等），
        // 定时器兜"结束后再没有新通知"的场景。
        flushTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.flushDigest()
            }
        }
    }

    // MARK: - 入口

    func deliver(title: String, body: String, tier: NotificationTier) {
        let safeBody = policy.previewsRedacted
            ? String(localized: "Open Desire for details.") : body
        if admit(title: title, body: safeBody, tier: tier) {
            deliverNow(title: title, body: safeBody)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: tier.rawValue, outcome: "delivered")
        } else {
            hold(title: title, body: safeBody)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: tier.rawValue, outcome: "held")
        }
    }

    /// 运营日历提醒（v0.9.49 P-21）：走同一 admit/免打扰/预算/脱敏闸与通知历史；
    /// 固定 identifier 按天去重；点击路由到运营工作台日历。
    @discardableResult
    func deliverPromotionReminder(title: String, body: String, dayKey: String,
                                  slotID: String? = nil) -> String {
        let safeBody = policy.previewsRedacted
            ? String(localized: "Open Desire for details.") : body
        if admit(title: title, body: safeBody, tier: .routine) {
            deliverPromotionNow(title: title, body: safeBody, dayKey: dayKey, slotID: slotID)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: NotificationTier.routine.rawValue,
                outcome: "delivered", source: "promotion")
            return "delivered"
        } else {
            hold(title: title, body: safeBody)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: NotificationTier.routine.rawValue,
                outcome: "held", source: "promotion")
            return "held"
        }
    }

    private func deliverPromotionNow(title: String, body: String, dayKey: String,
                                     slotID: String?) {
        Self.registerCategoriesIfNeeded()
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                Self.postPromotion(title: title, body: body, dayKey: dayKey, slotID: slotID)
            case .notDetermined:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
                    guard granted else { return }
                    Self.postPromotion(title: title, body: body, dayKey: dayKey, slotID: slotID)
                }
            default:
                break
            }
        }
    }

    private nonisolated static func postPromotion(title: String, body: String, dayKey: String,
                                                  slotID: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["deepLink": "promotion.calendar"]
        let cleanSlot = (slotID ?? "").unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
            .map(String.init).joined()
        let identifier = cleanSlot.isEmpty
            ? "desire.promotion.reminder.\(dayKey)"
            : "desire.promotion.reminder.\(dayKey).\(cleanSlot)"
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: identifier, content: content, trigger: nil))
    }

    /// 通知闸：锁屏 → 进摘要（解锁后摘要在下次 tick 或手动 flush 时补推，v0.8.80 批 6）；
    /// routine → 专注模式不弹、当日预算满了也进摘要（v0.8.24——用户在工作台里不该被
    /// "后台任务完成"打断）；urgent 直发。返回 true = 直推，false = 扣下。
    private func admit(title: String, body: String, tier: NotificationTier) -> Bool {
        if SessionGuard.isScreenLocked() {
            return false
        }
        switch tier {
        case .urgent:
            return true
        case .routine:
            if AppModeStore.shared.mode == .agentFocus {
                return false
            }
            rollDayIfNeeded()
            if policy.shouldHoldRoutine(sentToday: routineDeliveredToday,
                                        minutesSinceMidnight: Self.minutesNow()) {
                return false
            }
            routineDeliveredToday += 1
            AppPrefs.defaults.set(routineDeliveredToday, forKey: "notificationCountValue")
            return true
        }
    }

    /// 补推摘要。force=false 只在非免打扰时段执行（定时器路径）；force=true
    /// 无条件推（桥手动 flush）。返回本条摘要覆盖的条数（0 = 没有积压）。
    @discardableResult
    func flushDigest(force: Bool = false) -> Int {
        guard !heldLines.isEmpty else { return 0 }
        if !force && policy.isQuietTime(minutesSinceMidnight: Self.minutesNow()) { return 0 }
        let plan = NotificationPolicy.digestPlan(lines: heldLines)
        var body = plan.included.map { "• " + $0 }.joined(separator: "\n")
        if plan.extraCount > 0 {
            body += "\n" + String(localized: "…and \(plan.extraCount) more")
        }
        let title = String(localized: "Notification Digest")
        deliverNow(title: title, body: body)
        NotificationHistoryStore.shared.record(
            title: title, body: body, tier: NotificationTier.routine.rawValue, outcome: "digest")
        heldLines.removeAll()
        return plan.included.count + plan.extraCount
    }

    // MARK: - 内部

    private func hold(title: String, body: String) {
        heldLines.append("\(title): \(body)")
        if heldLines.count > Self.heldLinesCap {
            heldLines.removeFirst(heldLines.count - Self.heldLinesCap)
        }
    }

    /// **自动化测试的当日预算重置**（v0.8.72 批 4）：同一天多轮 190 套件
    /// 会把 routine 预算烧满——预算满后所有 routine 通知全被扣，MUSCLE11 的
    /// "聚合一行"断言就吃到前面积压的扣留行（count ≥2 ≠ 1）。仅自动化桥
    /// 暴露（--automation 才有桥），生产用户无此入口。
    func resetBudgetAndHeldForTesting() {
        heldLines.removeAll()
        NotificationHistoryStore.shared.clearAll()
        routineDeliveredToday = 0
        AppPrefs.defaults.set(0, forKey: "notificationCountValue")
        AppPrefs.defaults.set(Self.dayKey(Date()), forKey: "notificationCountDay")
    }

    /// 跨天时清零当日预算计数（deliver 路径幂等调用）。
    private func rollDayIfNeeded() {
        let today = Self.dayKey(Date())
        if AppPrefs.defaults.string(forKey: "notificationCountDay") == today {
            routineDeliveredToday = AppPrefs.defaults.integer(forKey: "notificationCountValue")
        } else {
            routineDeliveredToday = 0
            AppPrefs.defaults.set(today, forKey: "notificationCountDay")
            AppPrefs.defaults.set(0, forKey: "notificationCountValue")
        }
    }

    private func deliverNow(title: String, body: String) {
        Self.registerCategoriesIfNeeded()
        // 不把 UNUserNotificationCenter 捕获进 @Sendable 回调——需要时各自取 .current()。
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                Self.post(title: title, body: body)
            case .notDetermined:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
                    guard granted else { return }
                    Self.post(title: title, body: body)
                }
            default:
                break
            }
        }
    }

    struct CategoryActionDescriptor: Sendable {
        let id: String
        let title: String
        let foreground: Bool
    }

    struct CategoryDescriptor: Sendable {
        let category: String
        let actions: [CategoryActionDescriptor]
    }

    private nonisolated static let categoriesLock = NSLock()
    private nonisolated(unsafe) static var _categoriesRegistered = false
    private nonisolated(unsafe) static var _categoryDescriptors: [CategoryDescriptor] = []

    /// 固定 4 类全量生成（即使某类动作全隐藏也保留空 actions 的 category）。
    nonisolated static func categoryDescriptors(for config: NotificationActionCore.Config)
        -> [CategoryDescriptor] {
        NotificationActionCore.Category.allCases.map { category in
            CategoryDescriptor(
                category: category.rawValue,
                actions: NotificationActionCore.enabledActions(category: category, config: config)
                    .map { descriptor in
                        CategoryActionDescriptor(
                            id: descriptor.id,
                            title: localizedActionTitle(descriptor.titleKey),
                            foreground: descriptor.foreground)
                    })
        }
    }

    private nonisolated static func localizedActionTitle(_ key: String) -> String {
        switch key {
        case "Open": return String(localized: "Open")
        case "Show in Finder": return String(localized: "Show in Finder")
        case "Open Result": return String(localized: "Open Result")
        case "Show Jobs": return String(localized: "Show Jobs")
        case "Retry": return String(localized: "Retry")
        case "Ignore": return String(localized: "Ignore")
        case "Open Folder": return String(localized: "Open Folder")
        default: return key
        }
    }

    private nonisolated static func updateCategoryDescriptors(_ descriptors: [CategoryDescriptor]) {
        categoriesLock.lock()
        _categoryDescriptors = descriptors
        categoriesLock.unlock()
    }

    /// 主线程：动作配置变更后重建缓存并强制重新注册全部 4 个类别。
    func refreshCategories() {
        Self.updateCategoryDescriptors(Self.categoryDescriptors(for: NotificationActionStore.shared.config))
        Self.registerCategoriesIfNeeded(force: true)
    }

    private nonisolated static func registerCategoriesIfNeeded(force: Bool = false) {
        categoriesLock.lock()
        defer { categoriesLock.unlock() }
        if !force && _categoriesRegistered { return }
        _categoriesRegistered = true
        let descriptors = _categoryDescriptors.isEmpty
            ? Self.categoryDescriptors(for: NotificationActionCore.Config())
            : _categoryDescriptors
        let categories = descriptors.map { descriptor -> UNNotificationCategory in
            let actions = descriptor.actions.map { action -> UNNotificationAction in
                UNNotificationAction(identifier: action.id, title: action.title,
                                     options: action.foreground ? [.foreground] : [])
            }
            return UNNotificationCategory(identifier: descriptor.category, actions: actions,
                                          intentIdentifiers: [], options: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories))
    }

    /// 后台任务完成通知（v0.8.39）：沿用 routine 的免打扰/预算闸，失败 urgent。
    /// 同一 job 用固定 identifier 覆盖，不堆叠。
    func deliverJob(title: String, body: String, tier: NotificationTier,
                    jobID: UUID, artifact: String?) {
        let safeBody = policy.previewsRedacted
            ? String(localized: "Open Desire for details.") : body
        if admit(title: title, body: safeBody, tier: tier) {
            deliverJobNow(title: title, body: safeBody, jobID: jobID, artifact: artifact)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: tier.rawValue, outcome: "delivered",
                source: "jobs")
        } else {
            hold(title: title, body: safeBody)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: tier.rawValue, outcome: "held",
                source: "jobs")
        }
    }

    private func deliverJobNow(title: String, body: String,
                               jobID: UUID, artifact: String?) {
        Self.registerCategoriesIfNeeded()
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                Self.postJob(title: title, body: body, jobID: jobID, artifact: artifact)
            case .notDetermined:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
                    guard granted else { return }
                    Self.postJob(title: title, body: body, jobID: jobID, artifact: artifact)
                }
            default:
                break
            }
        }
    }

    private nonisolated static func postJob(title: String, body: String,
                                            jobID: UUID, artifact: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = "JOB_COMPLETE"
        var info: [String: Any] = ["deepLink": "jobs", "jobID": jobID.uuidString]
        if let artifact, !artifact.isEmpty { info["artifact"] = artifact }
        content.userInfo = info
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "desire.job.\(jobID.uuidString)",
            content: content, trigger: nil))
    }

    private nonisolated static func post(title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["deepLink": "agent"]
        center.add(UNNotificationRequest(
            identifier: "desire.agent.\(UUID().uuidString)", content: content, trigger: nil))
    }

    /// 下载完成通知（v0.8.5）：带"打开 / Show in Finder"操作按钮。
    private nonisolated static func postDownloadComplete(title: String, body: String, filePath: String) {
        registerCategoriesIfNeeded()
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = "DOWNLOAD_COMPLETE"
        content.userInfo = ["deepLink": "downloads", "filePath": filePath]
        center.add(UNNotificationRequest(
            identifier: "desire.download.\(UUID().uuidString)", content: content, trigger: nil))
    }

    /// 定时任务失败通知（v0.8.82）：带 Retry/Ignore 动作；urgent 档，
    /// 锁屏时仍进摘要（与 deliver 同口径）。
    func deliverTaskFailure(title: String, body: String, taskName: String) {
        if SessionGuard.isScreenLocked() {
            hold(title: title, body: body)
            return
        }
        Self.registerCategoriesIfNeeded()
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                Self.postTask(title: title, body: body, taskName: taskName)
            case .notDetermined:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
                    guard granted else { return }
                    Self.postTask(title: title, body: body, taskName: taskName)
                }
            default:
                break
            }
        }
    }

    /// 任务失败通知的 category/userInfo（模拟端点与真实投递共用，避免测试
    /// 断言一份只在测试里构造的载荷）。
    nonisolated static func taskNotificationPayload(taskName: String)
        -> (category: String, userInfo: [String: Any]) {
        ("SCHEDULED_TASK_FAILED", ["deepLink": "agent", "taskName": taskName])
    }

    /// 批量成片完成（v0.8.91 件 13）：带"打开文件夹 / Show in Finder"动作的通知，
    /// 走与 deliver 相同的闸（锁屏进摘要；routine 受专注模式与当日预算约束）。
    func deliverFolder(title: String, body: String, tier: NotificationTier, folder: String) {
        let safeBody = policy.previewsRedacted
            ? String(localized: "Open Desire for details.") : body
        if admit(title: title, body: safeBody, tier: tier) {
            postWhenAuthorized { Self.postFolder(title: title, body: safeBody, folder: folder) }
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: tier.rawValue, outcome: "delivered",
                source: "folder")
        } else {
            hold(title: title, body: safeBody)
            NotificationHistoryStore.shared.record(
                title: title, body: safeBody, tier: tier.rawValue, outcome: "held",
                source: "folder")
        }
    }

    nonisolated static func folderNotificationPayload(folder: String)
        -> (category: String, userInfo: [String: Any]) {
        ("EXPLAINER_BATCH_COMPLETE", ["deepLink": "jobs", "folder": folder])
    }

    private nonisolated static func postFolder(title: String, body: String, folder: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let payload = Self.folderNotificationPayload(folder: folder)
        content.categoryIdentifier = payload.category
        content.userInfo = payload.userInfo
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "desire.explainer.\(UUID().uuidString)", content: content, trigger: nil))
    }

    /// 授权检查后投递：已授权直接发；没问过就就地请求（通知授权只在真要发时懒请求）。
    private func postWhenAuthorized(_ post: @escaping @Sendable () -> Void) {
        Self.registerCategoriesIfNeeded()
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                post()
            case .notDetermined:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
                    guard granted else { return }
                    post()
                }
            default:
                break
            }
        }
    }

    private nonisolated static func postTask(title: String, body: String, taskName: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let payload = Self.taskNotificationPayload(taskName: taskName)
        content.categoryIdentifier = payload.category
        content.userInfo = payload.userInfo
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "desire.task.\(UUID().uuidString)", content: content, trigger: nil))
    }

    private static func minutesNow() -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    private static func dayKey(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }
}
