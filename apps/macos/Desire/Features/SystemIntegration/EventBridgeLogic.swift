import Foundation

/// OS 协作（提醒 / 日历）的八个工具入口与"命中唯一才动手"的纪律，**与存取后端无关**
/// （v0.9.21 ⑧-3）。真机是 EventKit（`EventKitBacking`，只包 `EKEventStore`），封闭实例
/// （`--data-dir`）是文件替身（`FileEventBacking`，`<dataDir>/eventkit.json`）。两条路走
/// 同一份代码——后端只管存取，所以唯一命中、多条列候选、错误文案在两边完全一致。
/// 纪律函数只认值类型的快照（`ReminderView` / `EventView`），不碰 EK 对象。本文件纯逻辑，
/// 进 harness。
nonisolated struct ReminderView: Equatable, Sendable {
    /// 后端里的标识（真机 = `calendarItemIdentifier`）；新建时为空。
    var id: String
    var title: String?
    var notes: String?
    /// 到期时间。真机存的是日期分量（到分钟）。
    var due: Date?
    var isCompleted: Bool
    /// 所在列表：名称与标识（真机 = `EKCalendar` 的 title / calendarIdentifier）。
    var listTitle: String?
    var listID: String?
}

nonisolated struct EventView: Equatable, Sendable {
    /// 后端里的标识（真机 = `eventIdentifier`）；新建时为空。
    var id: String
    var title: String?
    var start: Date
    var end: Date
    var location: String?
    var notes: String?
    /// 所在日历：名称与标识。
    var calendarTitle: String?
    var calendarID: String?
}

/// 按名称找列表时搜哪些：提醒工具沿用"提醒列表 + 日历都算"（原 `matchList` 的口径），
/// 改日程只认日历。
nonisolated enum EventListScope: Sendable {
    case any
    case eventsOnly
}

/// 一个列表（提醒事项）或日历（日程）。
nonisolated struct EventList: Equatable, Sendable {
    let id: String
    let title: String
}

/// 后端只管存取，要求全是 async：EventKit 的类型只在主线程上可用，由它自己的隔离保证，
/// 纪律函数不需要知道这件事。
nonisolated protocol EventBacking: AnyObject {
    /// 新提醒该放进哪个列表：给了名字就按名字找（找不到用默认），没给用默认。
    func reminderList(named name: String?) async -> EventList?
    /// 新日程该放进哪个日历，口径同上。
    func eventCalendar(named name: String?) async -> EventList?
    /// 只按名字找、不落到默认——改已有条目时用，找不到就不换。
    func list(named name: String?, scope: EventListScope) async -> EventList?
    /// 未完成的提醒。
    func openReminders() async -> [ReminderView]
    /// 时间窗内的日程（顺序不保证，调用方自己排）。
    func events(from: Date, to: Date) async -> [EventView]
    /// 新建并保存。`list` 非 nil = 放进这个列表；返回存好后的样子（回执用）。
    func insert(_ reminder: ReminderView, list: EventList?) async throws -> ReminderView
    func insert(_ event: EventView, calendar: EventList?) async throws -> EventView
    /// 按 `id` 更新：标题 / 到期 / 完成 / 备注 / 列表全以快照为准。
    func update(_ reminder: ReminderView) async throws
    func update(_ event: EventView) async throws
    func remove(eventID: String) async throws
}

/// 后端拒绝了一次存取（条目已经不在了这类）。
nonisolated struct EventBackingFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - 工具入口与纪律

nonisolated enum EventBridgeLogic {

    // MARK: 提醒

    static func addReminder(_ backing: any EventBacking, title: String, notes: String?,
                            due: Date?, listName: String?) async -> String {
        guard !title.isEmpty else { return "Error: missing title" }
        var reminder = ReminderView(id: "", title: title, notes: nil, due: nil,
                                    isCompleted: false, listTitle: nil, listID: nil)
        if let notes, !notes.isEmpty { reminder.notes = notes }
        reminder.due = due
        let list = await backing.reminderList(named: listName)
        let saved: ReminderView
        do {
            saved = try await backing.insert(reminder, list: list)
        } catch {
            return failure("save", error)
        }
        var line = "Reminder added: \(title)"
        if let due { line += " · due \(SystemIntegrationDates.describe(due))（已带闹钟）" }
        if let list = saved.listTitle, !list.isEmpty { line += " · list \(list)" }
        return line
    }

    /// 按到期时间升序；没有到期时间的排最后。
    static func listReminders(limit: Int, open: [ReminderView]) -> String {
        let sorted = open.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        guard !sorted.isEmpty else { return "No open reminders." }
        let cap = min(max(1, limit), 40)
        let lines = sorted.prefix(cap).map { reminder -> String in
            var line = "· \(reminder.title ?? "(untitled)")"
            if let due = reminder.due { line += " — due \(SystemIntegrationDates.describe(due))" }
            if let list = reminder.listTitle, !list.isEmpty { line += " [\(list)]" }
            return line
        }
        return "Open reminders (\(sorted.count), showing \(min(cap, sorted.count))):\n"
            + lines.joined(separator: "\n")
    }

    /// 提醒完成："带伞那条标完成"。匹配 open 且标题包含（大小写不敏感）——
    /// 多条命中不猜、列出来让模型问用户。
    static func completeReminder(_ backing: any EventBacking, title: String,
                                 open: [ReminderView]) async -> String {
        let found = uniqueReminder(title: title, in: open)
        if let problem = found.problem { return problem }
        guard var reminder = found.match else { return "Error: missing title" }
        reminder.isCompleted = true
        do {
            try await backing.update(reminder)
        } catch {
            return failure("save", error)
        }
        var line = "Reminder completed: \(reminder.title ?? title)"
        if let due = reminder.due { line += "（原 due \(SystemIntegrationDates.describe(due))）" }
        return line
    }

    /// 改一条未完成提醒（标题 / 到期 / 备注 / 列表）。命中唯一才动手。
    static func updateReminder(_ backing: any EventBacking, title: String, newTitle: String?,
                               due: Date?, notes: String?, listName: String?,
                               open: [ReminderView]) async -> String {
        let found = uniqueReminder(title: title, in: open)
        if let problem = found.problem { return problem }
        guard var reminder = found.match else { return "Error: missing title" }
        var changes: [String] = []
        if let newTitle, !newTitle.isEmpty, newTitle != reminder.title {
            changes.append("title '\(reminder.title ?? "")' → '\(newTitle)'")
            reminder.title = newTitle
        }
        if let due {
            changes.append("due → \(SystemIntegrationDates.describe(due))")
            reminder.due = due
        }
        if let notes, notes != (reminder.notes ?? "") {
            changes.append("notes updated")
            reminder.notes = notes.isEmpty ? nil : notes
        }
        if let listName, let target = await backing.list(named: listName, scope: .any),
           target.id != reminder.listID {
            changes.append("list → \(target.title)")
            reminder.listID = target.id
            reminder.listTitle = target.title
        }
        guard !changes.isEmpty else {
            return "No changes requested for '\(reminder.title ?? title)'."
        }
        do {
            try await backing.update(reminder)
        } catch {
            return failure("save", error)
        }
        return "Reminder updated: \(reminder.title ?? title)（\(changes.joined(separator: "; "))）"
    }

    /// 命中唯一的提醒；命中 0 条 / 多条 / 没给标题时 `match` 为 nil，`problem` 是可直接
    /// 返回给模型的那句话。
    private static func uniqueReminder(title: String, in open: [ReminderView])
        -> (match: ReminderView?, problem: String?) {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else { return (nil, "Error: missing title") }
        let matches = open.filter { ($0.title ?? "").lowercased().contains(wanted) }
        if matches.isEmpty { return (nil, "No open reminder matches '\(title)'.") }
        if matches.count > 1 {
            let lines = matches.prefix(8).map { "· \($0.title ?? "(untitled)")" }
            return (nil, "Error: \(matches.count) open reminders match '\(title)' — be more specific:\n"
                + lines.joined(separator: "\n"))
        }
        return (matches[0], nil)
    }

    // MARK: 日程

    static func addEvent(_ backing: any EventBacking, title: String, start: Date, end: Date?,
                         durationMinutes: Int?, location: String?, notes: String?,
                         calendarName: String?) async -> String {
        guard !title.isEmpty else { return "Error: missing title" }
        let resolvedEnd: Date = end
            ?? start.addingTimeInterval(TimeInterval(max(5, durationMinutes ?? 60)) * 60)
        guard resolvedEnd > start else { return "Error: end must be after start" }
        let event = EventView(id: "", title: title, start: start, end: resolvedEnd,
                              location: (location?.isEmpty == false) ? location : nil,
                              notes: (notes?.isEmpty == false) ? notes : nil,
                              calendarTitle: nil, calendarID: nil)
        let calendar = await backing.eventCalendar(named: calendarName)
        let saved: EventView
        do {
            saved = try await backing.insert(event, calendar: calendar)
        } catch {
            return failure("save", error)
        }
        var line = "Event added: \(title) · \(SystemIntegrationDates.describe(start)) – "
            + "\(SystemIntegrationDates.describe(resolvedEnd))"
        if let calendar = saved.calendarTitle, !calendar.isEmpty { line += " · calendar \(calendar)" }
        return line
    }

    /// 改一个日程（标题 / 时间 / 时长 / 地点 / 备注 / 日历）。命中唯一才动手：
    /// 0 命中 / 多命中的处理与 `completeReminder` 同款纪律（多命中列候选让模型问用户，
    /// 绝不猜）。
    static func updateEvent(_ backing: any EventBacking, title: String, events: [EventView],
                            newTitle: String?, start: Date?, end: Date?, durationMinutes: Int?,
                            location: String?, notes: String?, calendarName: String?) async -> String {
        let found = uniqueEvent(title: title, in: events)
        if let problem = found.problem { return problem }
        guard var event = found.match else { return "Error: missing title" }
        var changes: [String] = []
        if let newTitle, !newTitle.isEmpty, newTitle != event.title {
            changes.append("title '\(event.title ?? "")' → '\(newTitle)'")
            event.title = newTitle
        }
        if let start {
            changes.append("start → \(SystemIntegrationDates.describe(start))")
            let wasDuration = event.end.timeIntervalSince(event.start)
            event.start = start
            if let end {
                event.end = end
            } else if let durationMinutes {
                event.end = start.addingTimeInterval(TimeInterval(durationMinutes * 60))
            } else {
                event.end = start.addingTimeInterval(wasDuration > 0 ? wasDuration : 3600)
            }
        } else if let end {
            changes.append("end → \(SystemIntegrationDates.describe(end))")
            event.end = end
        } else if let durationMinutes {
            changes.append("duration → \(durationMinutes)min")
            event.end = event.start.addingTimeInterval(TimeInterval(durationMinutes * 60))
        }
        if let location, location != (event.location ?? "") {
            changes.append("location → '\(location)'")
            event.location = location.isEmpty ? nil : location
        }
        if let notes, notes != (event.notes ?? "") {
            changes.append("notes updated")
            event.notes = notes.isEmpty ? nil : notes
        }
        if let calendarName, let target = await backing.list(named: calendarName, scope: .eventsOnly),
           target.id != event.calendarID {
            changes.append("calendar → \(target.title)")
            event.calendarID = target.id
            event.calendarTitle = target.title
        }
        guard !changes.isEmpty else {
            return "No changes requested for '\(event.title ?? title)'."
        }
        do {
            try await backing.update(event)
        } catch {
            return failure("save", error)
        }
        return "Event updated: \(event.title ?? title)（\(changes.joined(separator: "; "))）"
    }

    /// 删一个日程。**不可逆**——工具分级 dangerous（每次显式确认），且命中不唯一一律
    /// 拒绝（删错对象比删不掉更糟）。
    static func deleteEvent(_ backing: any EventBacking, title: String,
                            events: [EventView]) async -> String {
        let found = uniqueEvent(title: title, in: events)
        if let problem = found.problem { return problem }
        guard let event = found.match else { return "Error: missing title" }
        let summary = "\(event.title ?? title) @ \(SystemIntegrationDates.describe(event.start))"
        do {
            try await backing.remove(eventID: event.id)
        } catch {
            return failure("delete", error)
        }
        return "Event deleted: \(summary)"
    }

    /// 时间窗内的日程（升序、cap）。
    static func listEvents(from: Date, to: Date, limit: Int, events: [EventView]) -> String {
        guard to > from else { return "Error: 'to' must be after 'from'" }
        let sorted = events.sorted { $0.start < $1.start }
        guard !sorted.isEmpty else {
            return "No calendar events between \(SystemIntegrationDates.describe(from)) and "
                + "\(SystemIntegrationDates.describe(to))."
        }
        let cap = min(max(1, limit), 50)
        let lines = sorted.prefix(cap).map { event -> String in
            var line = "· \(shortTime(event.start))–"
                + "\(shortTime(event.end)) \(event.title ?? "(untitled)")"
            if let calendar = event.calendarTitle, !calendar.isEmpty { line += " [\(calendar)]" }
            if let location = event.location, !location.isEmpty { line += " @\(location)" }
            return line
        }
        return "Calendar events (\(sorted.count), showing \(min(cap, sorted.count))) "
            + "\(SystemIntegrationDates.describe(from)) → \(SystemIntegrationDates.describe(to)):\n"
            + lines.joined(separator: "\n")
    }

    /// 命中唯一的日程；口径同 `uniqueReminder`。
    private static func uniqueEvent(title: String, in events: [EventView])
        -> (match: EventView?, problem: String?) {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else { return (nil, "Error: missing title") }
        let matches = events
            .filter { ($0.title ?? "").lowercased().contains(wanted) }
            .sorted { $0.start < $1.start }
        if matches.isEmpty { return (nil, "No calendar event matches '\(title)' in that window.") }
        if matches.count > 1 {
            let lines = matches.prefix(8).map { event in
                "· \(shortTime(event.start)) \(event.title ?? "(untitled)")"
            }
            return (nil, "Error: \(matches.count) events match '\(title)' — be more specific "
                + "(pass `date`):\n" + lines.joined(separator: "\n"))
        }
        return (matches[0], nil)
    }

    // MARK: 内部

    /// 回执里日程的短时间（本地时区，到分钟）。
    private static func shortTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// 存取失败统一成 `Error: … failed — …`。
    private static func failure(_ action: String, _ error: any Error) -> String {
        "Error: \(action) failed — \(error.localizedDescription)"
    }
}
