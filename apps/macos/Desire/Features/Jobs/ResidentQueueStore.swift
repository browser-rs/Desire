import Foundation

/// 常驻等待队列的落盘（v0.9.17 ④-1）。
///
/// 只保存**还没拿到槽位**的回合：prompt/title/origin/优先级/入队时间。拿到槽位即
/// 移除；运行中的作业由 specs/checkpoints/租约负责恢复，不能进这条队列（否则重启
/// 会重复执行）。文件与 specs/checkpoints 同口径原子直写，不经 500ms 防抖。
@MainActor
final class ResidentQueueStore {
    static let shared = ResidentQueueStore()

    struct Entry: Codable, Equatable, Sendable {
        var id: UUID
        var title: String
        var prompt: String
        var taskName: String
        var originRaw: String
        var priority: Int
        var enqueuedAt: Date
    }

    private static let key = "jobs.residentQueue"
    static let cap = 50

    private(set) var entries: [Entry] = []

    private init() {
        load()
    }

    func enqueue(title: String, prompt: String, taskName: String,
                 origin: ResidentJobSpec.Origin, priority: Int = 0,
                 enqueuedAt: Date = Date()) -> UUID {
        let entry = Entry(id: UUID(), title: String(title.prefix(160)),
                          prompt: prompt, taskName: String(taskName.prefix(120)),
                          originRaw: origin.rawValue, priority: priority,
                          enqueuedAt: enqueuedAt)
        entries.append(entry)
        if entries.count > Self.cap {
            entries.removeFirst(entries.count - Self.cap)
        }
        persist()
        return entry.id
    }

    func remove(_ id: UUID) {
        guard entries.contains(where: { $0.id == id }) else { return }
        entries.removeAll { $0.id == id }
        persist()
    }

    func clear() {
        guard !entries.isEmpty else { return }
        entries.removeAll()
        persist()
    }

    /// 队列顺序：priority 小优先，同优先级按入队时间（与 `ResidentQueueCore` 一致）。
    func ordered() -> [Entry] {
        entries.sorted {
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.enqueuedAt != $1.enqueuedAt { return $0.enqueuedAt < $1.enqueuedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func statusRows() -> [[String: Any]] {
        let position = Dictionary(uniqueKeysWithValues:
            ordered().enumerated().map { ($1.id, $0 + 1) })
        let iso = ISO8601DateFormatter()
        return entries.map { entry in
            [
                "id": entry.id.uuidString,
                "title": entry.title,
                "taskName": entry.taskName,
                "origin": entry.originRaw,
                "priority": entry.priority,
                "position": position[entry.id] ?? 0,
                "enqueuedAt": iso.string(from: entry.enqueuedAt),
            ]
        }
    }

    // MARK: - 落盘

    private var fileURL: URL {
        DiskStore.directory.appendingPathComponent("\(Self.key).json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Entry].self, from: data) else {
            entries = []
            return
        }
        entries = Array(decoded.prefix(Self.cap))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
