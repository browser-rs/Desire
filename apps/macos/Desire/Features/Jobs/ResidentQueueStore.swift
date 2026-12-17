import Darwin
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
        removeClaimFile(id)
        persist()
    }

    func clear() {
        guard !entries.isEmpty else { return }
        for entry in entries { removeClaimFile(entry.id) }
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

    // MARK: - 跨进程 claim（v0.9.36 W-04）

    typealias Claim = ResidentQueueTakeoverCore.Claim

    private var claimDirectory: URL {
        DiskStore.directory.appendingPathComponent("residentQueueClaims", isDirectory: true)
    }

    private func claimURL(_ id: UUID) -> URL {
        claimDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    func claim(for id: UUID) -> Claim? {
        guard let data = try? Data(contentsOf: claimURL(id)) else { return nil }
        return try? JSONDecoder().decode(Claim.self, from: data)
    }

    private func writeClaim(_ claim: Claim) {
        try? FileManager.default.createDirectory(
            at: claimDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(claim) {
            try? data.write(to: claimURL(claim.entryID), options: .atomic)
        }
    }

    private func removeClaimFile(_ id: UUID) {
        try? FileManager.default.removeItem(at: claimURL(id))
    }

    /// 申请条目级 claim：O_EXCL 创建，异主未过期返回 nil（busy）；旧主过期/boot
    /// 变化且不是 running 时才允许 takeover。running 永不自动重放。
    func claimEntry(_ id: UUID, ownerPID: Int32, bootID: String,
                    now: Date = Date(),
                    timeout: TimeInterval = ResidentQueueTakeoverCore.defaultTimeout) -> Claim? {
        guard entries.contains(where: { $0.id == id }) else { return nil }
        try? FileManager.default.createDirectory(
            at: claimDirectory, withIntermediateDirectories: true)
        let url = claimURL(id)
        let path = url.path
        for attempt in 0..<2 {
            let fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            if fd >= 0 {
                close(fd)
                let token = UUID().uuidString
                let decision = ResidentQueueTakeoverCore.decide(
                    existing: nil, entryID: id, ownerPID: ownerPID,
                    bootID: bootID, token: token, now: now, timeout: timeout)
                guard let claim = decision.claim else { return nil }
                writeClaim(claim)
                return claim
            }
            guard errno == EEXIST else { return nil }
            if let data = try? Data(contentsOf: url) {
                if let existing = try? JSONDecoder().decode(Claim.self, from: data) {
                    if existing.ownerPID == ownerPID, existing.bootID == bootID {
                        let renewed = ResidentQueueTakeoverCore.heartbeat(
                            existing, now: now, timeout: timeout)
                        writeClaim(renewed)
                        return renewed
                    }
                    let decision = ResidentQueueTakeoverCore.decide(
                        existing: existing, entryID: id, ownerPID: ownerPID,
                        bootID: bootID, token: UUID().uuidString, now: now,
                        timeout: timeout)
                    switch decision {
                    case .claimed(let claim), .renewed(let claim), .takeover(let claim):
                        writeClaim(claim)
                        return claim
                    case .busy:
                        return nil
                    }
                }
            }
            // 损坏/空的 claim：仅当 mtime 超过 timeout 才允许清理重试。
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            let modified = (attrs?[.modificationDate] as? Date) ?? Date()
            if attempt == 0, Date().timeIntervalSince(modified) > timeout {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            return nil
        }
        return nil
    }

    @discardableResult
    func markRunning(_ id: UUID, ownerPID: Int32, bootID: String,
                     now: Date = Date()) -> Bool {
        guard let existing = claim(for: id),
              ResidentQueueTakeoverCore.owns(existing, ownerPID: ownerPID, bootID: bootID),
              existing.state != .done else { return false }
        writeClaim(ResidentQueueTakeoverCore.markRunning(existing, now: now))
        return true
    }

    /// 只有 runner 已持久化 job spec（outcome.jobID 非 nil）才调用：完成并移除队列条目。
    @discardableResult
    func complete(_ id: UUID, ownerPID: Int32, bootID: String) -> Bool {
        guard let existing = claim(for: id),
              ResidentQueueTakeoverCore.owns(existing, ownerPID: ownerPID, bootID: bootID) else {
            return false
        }
        guard entries.contains(where: { $0.id == id }) else {
            removeClaimFile(id)
            return false
        }
        entries.removeAll { $0.id == id }
        removeClaimFile(id)
        persist()
        return true
    }

    /// runner 未持久化 spec 前失败/主动释放：条目留在 queued，清 claim 可重试。
    func releaseClaim(_ id: UUID, ownerPID: Int32, bootID: String) {
        guard let existing = claim(for: id),
              ResidentQueueTakeoverCore.owns(existing, ownerPID: ownerPID, bootID: bootID) else {
            return
        }
        removeClaimFile(id)
    }

    func debugWriteClaim(_ claim: Claim) {
        writeClaim(claim)
    }

    func statusRows() -> [[String: Any]] {
        let position = Dictionary(uniqueKeysWithValues:
            ordered().enumerated().map { ($1.id, $0 + 1) })
        let iso = ISO8601DateFormatter()
        return entries.map { entry in
            let current = claim(for: entry.id)
            let bootID = ResidentJobStore.shared.bootID
            let stale = current.map {
                ResidentQueueTakeoverCore.isStale($0, now: Date(), bootID: bootID)
            } ?? false
            var row: [String: Any] = [
                "id": entry.id.uuidString,
                "title": entry.title,
                "taskName": entry.taskName,
                "origin": entry.originRaw,
                "priority": entry.priority,
                "position": position[entry.id] ?? 0,
                "enqueuedAt": iso.string(from: entry.enqueuedAt),
                "state": current?.state.rawValue ?? ResidentQueueTakeoverCore.EntryState.queued.rawValue,
                "stale": stale,
            ]
            if let current {
                row["ownerPID"] = current.ownerPID
                row["claimedAt"] = iso.string(from: current.claimedAt)
                row["expiresAt"] = iso.string(from: current.expiresAt)
                row["claimToken"] = String(current.token.prefix(8))
            }
            return row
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
        let fm = FileManager.default
        let backup = fileURL.appendingPathExtension("bak")
        if fm.fileExists(atPath: fileURL.path) {
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: fileURL, to: backup)
        }
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
