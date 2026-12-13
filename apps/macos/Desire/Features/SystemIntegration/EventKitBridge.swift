import EventKit
import Foundation

/// OS 级协作（2026-10-15）：把"帮我记个提醒 / 加进日历"落到系统「提醒事项」与
/// 「日历」。授权按既定纪律**懒请求**（只在工具真的要用时弹窗），请求带 30 秒
/// 超时——系统弹窗可能永远不渲染（adhoc 构建的已知形态），绝不能无限挂起回合。
/// 超时后弹窗仍在，用户稍后点「允许」即对后续调用生效。
/// 封闭实例（`--data-dir`）**不弹**系统授权窗、也**不碰**真机的提醒事项 / 日历
/// （2026-12-13）：读写走文件替身 `FileEventBacking`（`<dataDir>/eventkit.json`），
/// 授权按已通过算。纪律与回执文案在 `EventBridgeLogic`，真机与替身是同一份代码。
@MainActor
enum EventKitBridge {

    enum Kind {
        case reminder
        case event
    }

    enum Access: String {
        case granted, denied, restricted, notDetermined
    }

    enum RequestOutcome {
        case granted
        case denied
        case timedOut
        /// 封闭实例未授权、且不弹窗（见 `request`）。
        case suppressed
    }

    // MARK: - 后端：真机 EventKit / 封闭实例的文件替身

    /// "eventkit" | "file"——桥 `GET /system/integrations` 报给测试侧。
    static var backingName: String { fileBacking == nil ? "eventkit" : "file" }

    private static let fileBacking: FileEventBacking? = StorageRoot.isOverridden
        ? FileEventBacking(url: StorageRoot.directory.appendingPathComponent("eventkit.json"))
        : nil
    private static let eventKitBacking = EventKitBacking(store: EKEventStore())
    private static let backing: any EventBacking = fileBacking ?? eventKitBacking

    // MARK: - 授权

    static func access(_ kind: Kind) -> Access {
        // 文件替身不需要系统授权——按已通过算，与工具的实际可用性一致。
        if fileBacking != nil { return .granted }
        let raw = EKEventStore.authorizationStatus(for: kind == .reminder ? .reminder : .event)
        switch raw {
        case .fullAccess, .authorized, .writeOnly:
            return .granted
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .denied
        }
    }

    /// 懒请求 + 30 秒超时（超时返回 .timedOut，弹窗不主动关）。
    static func request(_ kind: Kind) async -> RequestOutcome {
        switch access(kind) {
        case .granted: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined:
            // 走文件替身的封闭实例在 `access` 那里就已经是 .granted，到不了这里；留着兜底——
            // 真到了也不弹窗（用户 2026-12-13：测试必须全自动，不要人点「允许」）。
            if StorageRoot.isOverridden { return .suppressed }
        }
        /// 只在主 actor 上读写（两个 resume 来源都固定回主 actor）。
        final class Gate: @unchecked Sendable {
            var done = false
        }
        let gate = Gate()
        return await withCheckedContinuation { continuation in
            let finish: @MainActor (RequestOutcome) -> Void = { outcome in
                guard !gate.done else { return }
                gate.done = true
                continuation.resume(returning: outcome)
            }
            // 两个 resume 来源都固定回主 actor 执行——gate 无需锁。
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(30))
                finish(.timedOut)
            }
            let completion: @Sendable (Bool, (any Error)?) -> Void = { granted, _ in
                Task { @MainActor in finish(granted ? .granted : .denied) }
            }
            if kind == .reminder {
                eventKitBacking.store.requestFullAccessToReminders(completion: completion)
            } else {
                eventKitBacking.store.requestFullAccessToEvents(completion: completion)
            }
        }
    }

    /// 可用性闸：nil = 可用；非 nil = 直接可返回给模型的 `Error:` 文案。
    static func ensuringAccess(_ kind: Kind) async -> String? {
        switch await request(kind) {
        case .granted:
            return nil
        case .denied:
            let item = kind == .reminder ? "提醒事项" : "日历"
            return "Error: 用户未授权访问「\(item)」——需在 系统设置 ▸ 隐私与安全性 ▸ \(item) 里为 Desire 打开后重试。"
        case .timedOut:
            let item = kind == .reminder ? "提醒事项" : "日历"
            return "Error: 「\(item)」的授权弹窗还在等待确认（已等 30 秒）——请在系统弹窗里点「允许」后重试。"
        case .suppressed:
            let item = kind == .reminder ? "提醒事项" : "日历"
            return "Error: 当前是封闭测试实例，不弹「\(item)」的系统授权窗（未授权）。"
        }
    }

    // MARK: - 提醒（纪律在 EventBridgeLogic）

    static func addReminder(title: String, notes: String?, due: Date?, listName: String?) async -> String {
        if let problem = await ensuringAccess(.reminder) { return problem }
        return await EventBridgeLogic.addReminder(backing, title: title, notes: notes, due: due, listName: listName)
    }

    static func listReminders(limit: Int) async -> String {
        if let problem = await ensuringAccess(.reminder) { return problem }
        return EventBridgeLogic.listReminders(limit: limit, open: await openReminders())
    }

    /// 提醒完成："带伞那条标完成"。
    static func completeReminder(title: String) async -> String {
        if let problem = await ensuringAccess(.reminder) { return problem }
        return await EventBridgeLogic.completeReminder(backing, title: title, open: await openReminders())
    }

    /// 改一条未完成提醒（标题 / 到期 / 备注 / 列表）。
    static func updateReminder(title: String, newTitle: String?, due: Date?,
                               notes: String?, listName: String?) async -> String {
        if let problem = await ensuringAccess(.reminder) { return problem }
        return await EventBridgeLogic.updateReminder(backing, title: title, newTitle: newTitle, due: due,
                                                     notes: notes, listName: listName,
                                                     open: await openReminders())
    }

    // MARK: - 日历

    static func addEvent(title: String, start: Date, end: Date?, durationMinutes: Int?,
                         location: String?, notes: String?, calendarName: String?) async -> String {
        if let problem = await ensuringAccess(.event) { return problem }
        return await EventBridgeLogic.addEvent(backing, title: title, start: start, end: end,
                                               durationMinutes: durationMinutes, location: location,
                                               notes: notes, calendarName: calendarName)
    }

    /// 改一个日程。命中唯一才动手。
    static func updateEvent(title: String, from: Date, to: Date,
                            newTitle: String?, start: Date?, end: Date?, durationMinutes: Int?,
                            location: String?, notes: String?, calendarName: String?) async -> String {
        if let problem = await ensuringAccess(.event) { return problem }
        return await EventBridgeLogic.updateEvent(backing, title: title,
                                                  events: await events(from: from, to: to),
                                                  newTitle: newTitle, start: start, end: end,
                                                  durationMinutes: durationMinutes, location: location,
                                                  notes: notes, calendarName: calendarName)
    }

    /// 删一个日程。**不可逆**——工具分级 dangerous（每次显式确认）。
    static func deleteEvent(title: String, from: Date, to: Date) async -> String {
        if let problem = await ensuringAccess(.event) { return problem }
        return await EventBridgeLogic.deleteEvent(backing, title: title,
                                                  events: await events(from: from, to: to))
    }

    /// 某时间窗内的日程（默认由调用方给窗；升序、cap）。
    static func listEvents(from: Date, to: Date, limit: Int) async -> String {
        if let problem = await ensuringAccess(.event) { return problem }
        return EventBridgeLogic.listEvents(from: from, to: to, limit: limit,
                                           events: await events(from: from, to: to))
    }

    private static func openReminders() async -> [ReminderView] {
        await backing.openReminders()
    }

    private static func events(from: Date, to: Date) async -> [EventView] {
        await backing.events(from: from, to: to)
    }

    // MARK: - 结构化快照（v0.9.8 件 ②-1，Mac Context）

    /// 日历快照：**已授权**才返回；未授权 / 未决定返回 nil（后台刷新绝不弹授权）。
    static func snapshotEvents(from: Date, to: Date, limit: Int = 40)
        async -> [MacContextCore.Event]? {
        guard access(.event) == .granted, to > from else { return nil }
        return await events(from: from, to: to)
            .sorted { $0.start < $1.start }
            .prefix(max(1, limit))
            .map { event in
                MacContextCore.Event(
                    title: event.title ?? "(untitled)",
                    start: event.start,
                    end: event.end,
                    location: event.location?.isEmpty == false ? event.location : nil,
                    calendar: event.calendarTitle)
            }
    }

    /// 未完成提醒快照：**已授权**才返回；未授权返回 nil（不弹授权）。
    static func snapshotOpenReminders(limit: Int = 40) async -> [MacContextCore.Reminder]? {
        guard access(.reminder) == .granted else { return nil }
        let open = await openReminders()
        return open
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            .prefix(max(1, limit))
            .map { reminder in
                MacContextCore.Reminder(
                    title: reminder.title ?? "(untitled)",
                    due: reminder.due,
                    list: reminder.listTitle)
            }
    }
}

// MARK: - 真机后端：只包 EKEventStore 的存取

/// EventKit 的类型只在主线程上可用（SDK 里标了 MainActor），所以整个后端在主 actor 上；
/// `EventBacking` 的要求都是 async，这里同步实现即可，调用方会切过来。
@MainActor
final class EventKitBacking: EventBacking {
    let store: EKEventStore

    init(store: EKEventStore) {
        self.store = store
    }

    func reminderList(named name: String?) -> EventList? {
        list(named: name, scope: .any) ?? defaultList(for: .reminder)
    }

    func eventCalendar(named name: String?) -> EventList? {
        list(named: name, scope: .any) ?? defaultList(for: .event)
    }

    private func defaultList(for kind: EKEntityType) -> EventList? {
        let calendar: EKCalendar? = kind == .reminder
            ? store.defaultCalendarForNewReminders()
            : store.defaultCalendarForNewEvents
        return calendar.map { EventList(id: $0.calendarIdentifier, title: $0.title) }
    }

    /// 按名称匹配提醒列表（title 大小写不敏感）。
    func list(named name: String?, scope: EventListScope) -> EventList? {
        guard let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let calendars = scope == .eventsOnly
            ? store.calendars(for: .event)
            : store.calendars(for: .reminder) + store.calendars(for: .event)
        return calendars.first { $0.title.lowercased() == wanted }
            .map { EventList(id: $0.calendarIdentifier, title: $0.title) }
    }

    // 这一条自己也是 async：协议要求是非隔离的，见证会被当成非隔离——所以显式标回主 actor。
    @MainActor
    func openReminders() async -> [ReminderView] {
        // 读取是回调式的；闭包本身不隔离，store 先取出来。
        let eventStore = store
        let predicate = eventStore.predicateForReminders(in: nil)
        let all: [EKReminder] = await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                let compacted = (reminders ?? []).compactMap { $0 }
                Task { @MainActor in continuation.resume(returning: compacted) }
            }
        }
        var views: [ReminderView] = []
        for item in all where !item.isCompleted { views.append(Self.view(item)) }
        return views
    }

    func events(from: Date, to: Date) -> [EventView] {
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        var views: [EventView] = []
        for item in store.events(matching: predicate) { views.append(Self.view(item)) }
        return views
    }

    func insert(_ reminder: ReminderView, list: EventList?) throws -> ReminderView {
        let item = EKReminder(eventStore: store)
        Self.apply(reminder, to: item)
        if let list, let target = store.calendar(withIdentifier: list.id) { item.calendar = target }
        if let due = reminder.due { item.addAlarm(EKAlarm(absoluteDate: due)) }
        try store.save(item, commit: true)
        return Self.view(item)
    }

    func insert(_ event: EventView, calendar: EventList?) throws -> EventView {
        let item = EKEvent(eventStore: store)
        Self.apply(event, to: item)
        if let calendar, let target = store.calendar(withIdentifier: calendar.id) { item.calendar = target }
        try store.save(item, span: .thisEvent, commit: true)
        return Self.view(item)
    }

    /// 按标识重新取一遍再改（不沿用先前读出来的对象，省得它是旧的）。
    func update(_ reminder: ReminderView) throws {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else {
            throw EventBackingFailure(message: "reminder \(reminder.id) is gone")
        }
        Self.apply(reminder, to: item)
        if let id = reminder.listID, let target = store.calendar(withIdentifier: id) {
            item.calendar = target
        }
        try store.save(item, commit: true)
    }

    func update(_ event: EventView) throws {
        guard let item = store.event(withIdentifier: event.id) else {
            throw EventBackingFailure(message: "event \(event.id) is gone")
        }
        Self.apply(event, to: item)
        if let id = event.calendarID, let target = store.calendar(withIdentifier: id) {
            item.calendar = target
        }
        try store.save(item, span: .thisEvent, commit: true)
    }

    func remove(eventID: String) throws {
        guard let item = store.event(withIdentifier: eventID) else {
            throw EventBackingFailure(message: "event \(eventID) is gone")
        }
        try store.remove(item, span: .thisEvent, commit: true)
    }

    // EK 对象 ↔ 快照

    private static func view(_ item: EKReminder) -> ReminderView {
        ReminderView(id: item.calendarItemIdentifier, title: item.title, notes: item.notes,
                     due: item.dueDateComponents?.date, isCompleted: item.isCompleted,
                     listTitle: item.calendar?.title, listID: item.calendar?.calendarIdentifier)
    }

    private static func view(_ item: EKEvent) -> EventView {
        EventView(id: item.eventIdentifier, title: item.title, start: item.startDate,
                  end: item.endDate, location: item.location, notes: item.notes,
                  calendarTitle: item.calendar?.title, calendarID: item.calendar?.calendarIdentifier)
    }

    /// 到期时间只存到分钟（与提醒事项 App 一致）。
    private static func apply(_ view: ReminderView, to item: EKReminder) {
        item.title = view.title
        item.notes = view.notes
        item.dueDateComponents = view.due.map {
            Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0)
        }
        item.isCompleted = view.isCompleted
    }

    private static func apply(_ view: EventView, to item: EKEvent) {
        item.title = view.title
        item.startDate = view.start
        item.endDate = view.end
        item.location = view.location
        item.notes = view.notes
    }
}
