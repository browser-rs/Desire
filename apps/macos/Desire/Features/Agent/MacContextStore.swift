import Combine
import Foundation

/// Mac 系统上下文缓存（v0.9.8 件 ②-1）。
///
/// 只在总开关开启时刷新；EventKit 未授权不弹窗（返回 nil），Notes/Mail 的
/// AppleScript 授权按既有懒请求纪律（用户开启对应源时才可能弹一次）。
/// 刷新在后台 Task 跑，提示词构建只读缓存，绝不阻塞回合。
@MainActor
final class MacContextStore: ObservableObject {
    static let shared = MacContextStore()

    @Published private(set) var snapshot: MacContextCore.Snapshot?
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var refreshing = false
    @Published private(set) var enabled: Bool
    @Published private(set) var calendarEnabled: Bool
    @Published private(set) var remindersEnabled: Bool
    @Published private(set) var notesEnabled: Bool
    @Published private(set) var mailEnabled: Bool

    static let cacheSeconds: TimeInterval = 300

    private var refreshTask: Task<Void, Never>?

    private enum Key {
        static let enabled = "macContext.enabled"
        static let calendar = "macContext.calendar"
        static let reminders = "macContext.reminders"
        static let notes = "macContext.notes"
        static let mail = "macContext.mail"
    }

    private init() {
        let defaults = AppPrefs.defaults
        enabled = defaults.object(forKey: Key.enabled) as? Bool ?? false
        calendarEnabled = defaults.object(forKey: Key.calendar) as? Bool ?? true
        remindersEnabled = defaults.object(forKey: Key.reminders) as? Bool ?? true
        notesEnabled = defaults.object(forKey: Key.notes) as? Bool ?? true
        mailEnabled = defaults.object(forKey: Key.mail) as? Bool ?? false
        if enabled { requestRefreshIfNeeded() }
    }

    // MARK: - 配置

    func update(enabled: Bool? = nil, calendar: Bool? = nil, reminders: Bool? = nil,
                notes: Bool? = nil, mail: Bool? = nil) {
        let defaults = AppPrefs.defaults
        var sourceChanged = false
        if let enabled, enabled != self.enabled {
            self.enabled = enabled
            defaults.set(enabled, forKey: Key.enabled)
            if enabled {
                requestRefreshIfNeeded()
            } else {
                refreshTask?.cancel()
                snapshot = nil
                lastRefresh = nil
                lastError = nil
            }
        }
        if let calendar, calendar != calendarEnabled {
            calendarEnabled = calendar
            defaults.set(calendar, forKey: Key.calendar)
            sourceChanged = true
        }
        if let reminders, reminders != remindersEnabled {
            remindersEnabled = reminders
            defaults.set(reminders, forKey: Key.reminders)
            sourceChanged = true
        }
        if let notes, notes != notesEnabled {
            notesEnabled = notes
            defaults.set(notes, forKey: Key.notes)
            sourceChanged = true
        }
        if let mail, mail != mailEnabled {
            mailEnabled = mail
            defaults.set(mail, forKey: Key.mail)
            sourceChanged = true
        }
        if enabled == true || sourceChanged {
            if sourceChanged {
                refreshTask?.cancel()
                refreshTask = Task { [weak self] in
                    await self?.refresh(force: true)
                }
            } else {
                requestRefreshIfNeeded()
            }
        }
    }

    /// 设置页「Refresh Now」/桥：强制刷新一次。
    func refreshNow() async {
        await refresh(force: true)
    }

    /// 提示词构建前调用：缓存过期才在后台刷新，不等结果。
    func requestRefreshIfNeeded() {
        guard enabled else { return }
        if let lastRefresh,
           Date().timeIntervalSince(lastRefresh) < Self.cacheSeconds,
           snapshot != nil {
            return
        }
        guard !refreshing else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refresh(force: false)
        }
    }

    /// 当前可注入的提示词块（只读缓存）；未开启或无数据返回 nil。
    var promptBlock: String? {
        guard enabled, let snapshot else { return nil }
        return MacContextCore.promptBlock(snapshot)
    }

    // MARK: - 刷新

    private func refresh(force: Bool) async {
        guard enabled, !refreshing else { return }
        if !force, let lastRefresh,
           Date().timeIntervalSince(lastRefresh) < Self.cacheSeconds,
           snapshot != nil {
            return
        }
        refreshing = true
        defer { refreshing = false }
        let now = Date()
        var next = MacContextCore.Snapshot(capturedAt: now)
        var problems: [String] = []

        if calendarEnabled {
            let start = Calendar.current.startOfDay(for: now)
            let end = Calendar.current.date(byAdding: .day, value: 2, to: start) ?? now
            if let events = await EventKitBridge.snapshotEvents(from: start, to: end, limit: 40) {
                next.events = events
            } else {
                problems.append("Calendar permission not granted")
            }
        }
        if remindersEnabled {
            if let reminders = await EventKitBridge.snapshotOpenReminders(limit: 40) {
                next.reminders = reminders
            } else {
                problems.append("Reminders permission not granted")
            }
        }
        if notesEnabled {
            do {
                let notes = try await NotesBridge.searchNotes(query: "", limit: 5, scanCap: 20)
                next.notes = notes.map { note in
                    MacContextCore.Note(
                        title: note.title,
                        folder: note.folder,
                        modified: nil,
                        excerpt: note.plainBody.map { String($0.prefix(400)) })
                }
            } catch {
                problems.append("Notes: \(error.localizedDescription)")
            }
        }
        if mailEnabled {
            do {
                next.mail = try await MailInboxBridge.recent(limit: 10)
            } catch {
                problems.append("Mail: \(error.localizedDescription)")
            }
        }

        guard enabled else { return }
        snapshot = next
        lastRefresh = now
        lastError = problems.isEmpty ? nil : problems.joined(separator: " · ")
    }

    // MARK: - 测试/诊断

    func seed(_ seeded: MacContextCore.Snapshot) {
        snapshot = seeded
        lastRefresh = Date()
        lastError = nil
    }

    func clearCache() {
        snapshot = nil
        lastRefresh = nil
        lastError = nil
    }

    private func encodedSnapshot() -> Any {
        guard let snapshot,
              let data = try? JSONEncoder().encode(snapshot),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return NSNull()
        }
        return object
    }

    func bridgeState() -> [String: Any] {
        [
            "enabled": enabled,
            "sources": [
                "calendar": calendarEnabled,
                "reminders": remindersEnabled,
                "notes": notesEnabled,
                "mail": mailEnabled,
            ],
            "refreshing": refreshing,
            "lastRefresh": lastRefresh?.timeIntervalSince1970 ?? 0,
            "error": lastError ?? "",
            "calendarAccess": EventKitBridge.access(.event).rawValue,
            "remindersAccess": EventKitBridge.access(.reminder).rawValue,
            "snapshot": encodedSnapshot(),
        ]
    }
}
