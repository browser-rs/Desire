import Foundation

/// 封闭实例（`--data-dir`）里提醒 / 日历的**文件替身**（v0.9.21 ⑧-3）。
/// `FileEventStore` 是纯数据（Codable，落 `<dataDir>/eventkit.json`，随数据目录删除）；
/// `FileEventBacking` 把它接到 `EventBridgeLogic`——只替换 `EKEventStore` 的存取，
/// 纪律与回执文案和真机是同一份代码。**只在 `StorageRoot.isOverridden` 时启用**：
/// 封闭实例绝不碰用户真机的提醒事项 / 日历。本文件纯逻辑，进 harness。
nonisolated struct FileReminderRecord: Codable, Equatable, Sendable {
    var id: String
    var title: String
    var notes: String?
    var due: Date?
    var isCompleted: Bool
    /// 所在列表（名称即标识）。
    var list: String?

    init(id: String, title: String = "", notes: String? = nil, due: Date? = nil,
         isCompleted: Bool = false, list: String? = nil) {
        self.id = id
        self.title = title
        self.notes = notes
        self.due = due
        self.isCompleted = isCompleted
        self.list = list
    }

    private enum CodingKeys: String, CodingKey { case id, title, notes, due, isCompleted, list }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        due = try container.decodeIfPresent(Date.self, forKey: .due)
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        list = try container.decodeIfPresent(String.self, forKey: .list)
    }
}

nonisolated struct FileEventRecord: Codable, Equatable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var location: String?
    var notes: String?
    /// 所在日历（名称即标识）。
    var calendar: String?

    init(id: String, title: String = "", start: Date, end: Date,
         location: String? = nil, notes: String? = nil, calendar: String? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.location = location
        self.notes = notes
        self.calendar = calendar
    }

    private enum CodingKeys: String, CodingKey { case id, title, start, end, location, notes, calendar }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        start = try container.decode(Date.self, forKey: .start)
        end = try container.decode(Date.self, forKey: .end)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        calendar = try container.decodeIfPresent(String.self, forKey: .calendar)
    }
}

/// 提醒与日程的集合。只有两个列表：默认的提醒列表与默认日历——真机上名字随系统语言
/// 与账号而异，替身固定用英文；别的名字找不到就落到默认（与真机找不到时一样）。
nonisolated struct FileEventStore: Codable, Equatable, Sendable {
    static let remindersList = "Reminders"
    static let calendarTitle = "Calendar"

    private(set) var reminders: [FileReminderRecord] = []
    private(set) var events: [FileEventRecord] = []
    private var nextID = 1

    init() {}

    /// 从盘上的内容恢复；读不出来（nil / 坏文件）= 从空的开始。
    init(contentsOf url: URL) {
        self.init(data: try? Data(contentsOf: url))
    }

    init(data: Data?) {
        guard let data else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var store = try? decoder.decode(FileEventStore.self, from: data) else { return }
        let highest = (store.reminders.map(\.id) + store.events.map(\.id))
            .compactMap { Int($0.dropFirst()) }.max() ?? 0
        store.nextID = max(store.nextID, highest + 1)
        self = store
    }

    /// 写盘用（读的那端是上面 `init(data:)`——日期都是 ISO 8601）。
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    private enum CodingKeys: String, CodingKey { case reminders, events, nextID }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reminders = try container.decodeIfPresent([FileReminderRecord].self, forKey: .reminders) ?? []
        events = try container.decodeIfPresent([FileEventRecord].self, forKey: .events) ?? []
        nextID = try container.decodeIfPresent(Int.self, forKey: .nextID) ?? 1
    }

    // MARK: 改

    /// 新建一条还没入库的提醒——`upsert` 之前它不属于这里（与没保存的 `EKReminder` 同义）。
    mutating func newReminder() -> FileReminderRecord {
        defer { nextID += 1 }
        return FileReminderRecord(id: "r\(nextID)")
    }

    mutating func newEvent() -> FileEventRecord {
        defer { nextID += 1 }
        return FileEventRecord(id: "e\(nextID)", start: Date(), end: Date())
    }

    mutating func upsert(_ reminder: FileReminderRecord) {
        if let index = reminders.firstIndex(where: { $0.id == reminder.id }) {
            reminders[index] = reminder
        } else {
            reminders.append(reminder)
        }
    }

    mutating func upsert(_ event: FileEventRecord) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.append(event)
        }
    }

    mutating func removeEvent(id: String) {
        events.removeAll { $0.id == id }
    }

    // MARK: 查

    func reminder(id: String) -> FileReminderRecord? {
        reminders.first { $0.id == id }
    }

    func event(id: String) -> FileEventRecord? {
        events.first { $0.id == id }
    }

    func openReminders() -> [FileReminderRecord] {
        reminders.filter { !$0.isCompleted }
    }

    /// 与时间窗有交集的日程（真机 `predicateForEvents` 取的是落在窗内或跨过窗口的那些）。
    func events(from: Date, to: Date) -> [FileEventRecord] {
        events.filter { $0.start < to && $0.end > from }
    }

    /// 按名称找列表 / 日历（大小写不敏感、忽略首尾空白）；没有这个名字的返回 nil。
    static func named(_ name: String?, scope: EventListScope) -> String? {
        guard let name else { return nil }
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else { return nil }
        if wanted == calendarTitle.lowercased() { return calendarTitle }
        if scope == .any, wanted == remindersList.lowercased() { return remindersList }
        return nil
    }
}

nonisolated final class FileEventBacking: EventBacking {
    private var store: FileEventStore
    /// 每次改动后调用（写盘）；nil = 只在内存里（harness）。
    private let persist: ((FileEventStore) -> Void)?
    /// 写过几次盘——没改动就不该写。
    private(set) var persistCount = 0

    init(store: FileEventStore = FileEventStore(), persist: ((FileEventStore) -> Void)? = nil) {
        self.store = store
        self.persist = persist
    }

    /// 盘上的那一份：读得出来就接着用，之后每次改动原子写回。
    convenience init(url: URL) {
        self.init(store: FileEventStore(contentsOf: url), persist: { store in
            guard let data = try? store.encoded() else { return }
            try? data.write(to: url, options: .atomic)
        })
    }

    /// 当前内容（诊断与测试用）。
    var snapshot: FileEventStore { store }

    func reminderList(named name: String?) async -> EventList? {
        namedList(name, scope: .any)
            ?? EventList(id: FileEventStore.remindersList, title: FileEventStore.remindersList)
    }

    func eventCalendar(named name: String?) async -> EventList? {
        namedList(name, scope: .any)
            ?? EventList(id: FileEventStore.calendarTitle, title: FileEventStore.calendarTitle)
    }

    func list(named name: String?, scope: EventListScope) async -> EventList? {
        namedList(name, scope: scope)
    }

    private func namedList(_ name: String?, scope: EventListScope) -> EventList? {
        FileEventStore.named(name, scope: scope).map { EventList(id: $0, title: $0) }
    }

    func openReminders() async -> [ReminderView] {
        store.openReminders().map(Self.view)
    }

    func events(from: Date, to: Date) async -> [EventView] {
        store.events(from: from, to: to).map(Self.view)
    }

    func insert(_ reminder: ReminderView, list: EventList?) async throws -> ReminderView {
        var record = store.newReminder()
        Self.apply(reminder, to: &record, list: list?.title)
        store.upsert(record)
        commit()
        return Self.view(record)
    }

    func insert(_ event: EventView, calendar: EventList?) async throws -> EventView {
        var record = store.newEvent()
        Self.apply(event, to: &record, calendar: calendar?.title)
        store.upsert(record)
        commit()
        return Self.view(record)
    }

    func update(_ reminder: ReminderView) async throws {
        guard var record = store.reminder(id: reminder.id) else {
            throw EventBackingFailure(message: "reminder \(reminder.id) is gone")
        }
        Self.apply(reminder, to: &record, list: reminder.listTitle)
        store.upsert(record)
        commit()
    }

    func update(_ event: EventView) async throws {
        guard var record = store.event(id: event.id) else {
            throw EventBackingFailure(message: "event \(event.id) is gone")
        }
        Self.apply(event, to: &record, calendar: event.calendarTitle)
        store.upsert(record)
        commit()
    }

    func remove(eventID: String) async throws {
        guard store.event(id: eventID) != nil else {
            throw EventBackingFailure(message: "event \(eventID) is gone")
        }
        store.removeEvent(id: eventID)
        commit()
    }

    private func commit() {
        persistCount += 1
        persist?(store)
    }

    // 记录 ↔ 快照

    private static func view(_ record: FileReminderRecord) -> ReminderView {
        ReminderView(id: record.id, title: record.title.isEmpty ? nil : record.title,
                     notes: record.notes, due: record.due, isCompleted: record.isCompleted,
                     listTitle: record.list, listID: record.list)
    }

    private static func view(_ record: FileEventRecord) -> EventView {
        EventView(id: record.id, title: record.title.isEmpty ? nil : record.title,
                  start: record.start, end: record.end, location: record.location,
                  notes: record.notes, calendarTitle: record.calendar, calendarID: record.calendar)
    }

    private static func apply(_ view: ReminderView, to record: inout FileReminderRecord, list: String?) {
        record.title = view.title ?? ""
        record.notes = view.notes
        record.due = view.due
        record.isCompleted = view.isCompleted
        record.list = list
    }

    private static func apply(_ view: EventView, to record: inout FileEventRecord, calendar: String?) {
        record.title = view.title ?? ""
        record.start = view.start
        record.end = view.end
        record.location = view.location
        record.notes = view.notes
        record.calendar = calendar
    }
}
