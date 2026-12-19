import Combine
import Darwin
import Foundation

/// 常驻等待队列的落盘（v0.9.17 ④-1）。
///
/// 只保存**还没拿到槽位**的回合：prompt/title/origin/优先级/入队时间。拿到槽位即
/// 移除；运行中的作业由 specs/checkpoints/租约负责恢复，不能进这条队列（否则重启
/// 会重复执行）。文件与 specs/checkpoints 同口径原子直写，不经 500ms 防抖。
@MainActor
final class ResidentQueueStore: ObservableObject {
    static let shared = ResidentQueueStore()

    enum EnqueueError: String, Error, Equatable {
        case queueFull = "queue-full"
        case duplicateQueued = "duplicate-queued"
        case sourceQueueLimit = "source-queue-limit"
        case sourcePaused = "source-paused"
    }

    enum BulkCancelError: String, Error, Equatable {
        case invalidInput = "invalid-input"
        case confirmRequired = "confirm-required"
    }

    struct BulkCancelResult: Equatable, Sendable {
        var sourceKey: String
        var removed: Int
        var skippedRunning: Int
        var skippedActive: Int
        var remainingForSource: Int
    }

    enum CancelError: String, Error, Equatable {
        case entryNotFound = "entry-not-found"
        case entryRunning = "entry-running"
        case claimActive = "claim-active"
        case cancelFailed = "cancel-failed"
    }

    struct Entry: Codable, Equatable, Sendable {
        var id: UUID
        var title: String
        var prompt: String
        var taskName: String
        var originRaw: String
        var priority: Int
        var enqueuedAt: Date
        /// v0.9.41 W-13：可选来源/去重键；旧 JSON 缺键为 nil。
        var sourceKey: String? = nil
        var dedupeKey: String? = nil

        init(id: UUID, title: String, prompt: String, taskName: String,
             originRaw: String, priority: Int, enqueuedAt: Date,
             sourceKey: String? = nil, dedupeKey: String? = nil) {
            self.id = id
            self.title = title
            self.prompt = prompt
            self.taskName = taskName
            self.originRaw = originRaw
            self.priority = priority
            self.enqueuedAt = enqueuedAt
            self.sourceKey = sourceKey
            self.dedupeKey = dedupeKey
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, prompt, taskName, originRaw, priority, enqueuedAt
            case sourceKey, dedupeKey
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            prompt = try c.decode(String.self, forKey: .prompt)
            taskName = try c.decode(String.self, forKey: .taskName)
            originRaw = try c.decode(String.self, forKey: .originRaw)
            priority = try c.decode(Int.self, forKey: .priority)
            enqueuedAt = try c.decode(Date.self, forKey: .enqueuedAt)
            sourceKey = try c.decodeIfPresent(String.self, forKey: .sourceKey)
            dedupeKey = try c.decodeIfPresent(String.self, forKey: .dedupeKey)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(prompt, forKey: .prompt)
            try c.encode(taskName, forKey: .taskName)
            try c.encode(originRaw, forKey: .originRaw)
            try c.encode(priority, forKey: .priority)
            try c.encode(enqueuedAt, forKey: .enqueuedAt)
            try c.encodeIfPresent(sourceKey, forKey: .sourceKey)
            try c.encodeIfPresent(dedupeKey, forKey: .dedupeKey)
        }
    }

    private static let key = "jobs.residentQueue"
    private static let pausedKey = "jobs.residentQueuePaused"
    private static let pausedSourcesKey = "jobs.residentQueuePausedSources"
    static let cap = 50

    @Published private(set) var entries: [Entry] = []
    /// 待跑队列暂停（v0.9.38 W-10）：只阻止尚未开始的条目出队，不取消/不停止运行中。
    @Published private(set) var isPaused: Bool = false
    /// 来源级暂停（v0.9.42 W-14）：新入队拒绝 source-paused，已排队等待者不启动。
    @Published private(set) var pausedSources: Set<String> = []

    private init() {
        isPaused = AppPrefs.defaults.bool(forKey: Self.pausedKey)
        pausedSources = Set(ResidentQueueSourceControlCore.validatedPauseSet(
            AppPrefs.defaults.stringArray(forKey: Self.pausedSourcesKey) ?? []))
        load()
    }

    func isSourcePaused(_ sourceKey: String?) -> Bool {
        ResidentQueueSourceControlCore.isPaused(sourceKey, in: pausedSources)
    }

    func setSourcePaused(_ rawKey: String, paused: Bool) -> Result<Void, ResidentQueueSourceControlCore.SourceError> {
        guard let source = ResidentQueueSourceControlCore.normalized(rawKey), !source.isEmpty else {
            return .failure(.invalidInput)
        }
        if paused {
            if !pausedSources.contains(source) && pausedSources.count >= ResidentQueueSourceControlCore.maxPausedSources {
                return .failure(.tooManyPausedSources)
            }
            pausedSources.insert(source)
        } else {
            pausedSources.remove(source)
        }
        AppPrefs.defaults.set(pausedSources.sorted(), forKey: Self.pausedSourcesKey)
        if !paused {
            BackgroundAgentRunner.shared.wakeQueueWaiters()
            ResidentJobCoordinator.shared.queuePauseChanged()
        }
        return .success(())
    }

    /// 设置暂停并持久化到本机偏好；恢复时唤醒等待者并触发协调器续跑。
    func setPaused(_ paused: Bool) {
        guard isPaused != paused else { return }
        isPaused = paused
        AppPrefs.defaults.set(paused, forKey: Self.pausedKey)
        ResidentJobCoordinator.shared.queuePauseChanged()
    }

    func enqueue(title: String, prompt: String, taskName: String,
                 origin: ResidentJobSpec.Origin, priority: Int = 0,
                 enqueuedAt: Date = Date(),
                 sourceKey: String? = nil,
                 dedupeKey: String? = nil) -> Result<UUID, EnqueueError> {
        let source = ResidentQueueDedupeCore.normalized(sourceKey)
        let dedupe = ResidentQueueDedupeCore.normalized(dedupeKey)
        let current = entries.map {
            ResidentQueueDedupeCore.EntryKey(id: $0.id, sourceKey: $0.sourceKey,
                                             dedupeKey: $0.dedupeKey)
        }
        if let source, pausedSources.contains(source) {
            return .failure(.sourcePaused)
        }
        switch ResidentQueueDedupeCore.decide(
            current: current, cap: Self.cap,
            perSourceCap: ResidentQueueDedupeCore.perSourcePendingCap,
            sourceKey: source, dedupeKey: dedupe) {
        case .duplicate:
            return .failure(.duplicateQueued)
        case .queueFull:
            return .failure(.queueFull)
        case .sourceQueueLimit:
            return .failure(.sourceQueueLimit)
        case .enqueue:
            break
        }
        let entry = Entry(id: UUID(), title: String(title.prefix(160)),
                          prompt: prompt, taskName: String(taskName.prefix(120)),
                          originRaw: origin.rawValue, priority: priority,
                          enqueuedAt: enqueuedAt, sourceKey: source,
                          dedupeKey: dedupe)
        entries.append(entry)
        persist()
        return .success(entry.id)
    }

    /// 诊断/桥辅助：当前 pending 中该 dedupeKey 的条目 id。
    func duplicateID(for dedupeKey: String) -> UUID? {
        entries.first { $0.dedupeKey == dedupeKey }?.id
    }

    /// 供 runner 自己移除刚拿到槽位的条目（不用于用户取消）。
    func remove(_ id: UUID) {
        guard entries.contains(where: { $0.id == id }) else { return }
        entries.removeAll { $0.id == id }
        removeClaimFile(id)
        persist()
        BackgroundAgentRunner.shared.wakeQueueWaiters()
    }

    /// 用户/桥取消排队条目：运行中或活跃异主 claim 拒绝。
    func cancel(_ id: UUID, ownerPID: Int32? = nil, bootID: String? = nil,
                now: Date = Date()) -> Result<Void, CancelError> {
        guard entries.contains(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        let currentBoot = bootID ?? ResidentJobStore.shared.bootID
        let claim = self.claim(for: id)
        let corruptFile = claim == nil && hasClaimFile(id)
        if corruptFile {
            let url = claimURL(id)
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = (attrs?[.modificationDate] as? Date) ?? Date()
            if now.timeIntervalSince(modified) <= ResidentQueueTakeoverCore.defaultTimeout {
                return .failure(.claimActive)
            }
            // 过期损坏 claim：清理后允许取消。
            removeClaimFile(id)
        } else {
            let decision = ResidentQueueControlCore.cancelDecision(
                claim: claim, now: now, bootID: currentBoot)
            if case .denied(let code) = decision {
                return .failure(code == "entry-running" ? .entryRunning : .claimActive)
            }
        }
        entries.removeAll { $0.id == id }
        removeClaimFile(id)
        persist()
        BackgroundAgentRunner.shared.wakeQueueWaiters()
        return .success(())
    }

    func clearCancellable(now: Date = Date()) -> (removed: Int, skippedRunning: Int, skippedActive: Int) {
        var keep: [Entry] = []
        var removed = 0
        var skippedRunning = 0
        var skippedActive = 0
        let boot = ResidentJobStore.shared.bootID
        for entry in entries {
            let claim = self.claim(for: entry.id)
            let corrupt = claim == nil && hasClaimFile(entry.id)
            if corrupt {
                let url = claimURL(entry.id)
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let modified = (attrs?[.modificationDate] as? Date) ?? Date()
                if now.timeIntervalSince(modified) > ResidentQueueTakeoverCore.defaultTimeout {
                    removed += 1
                    removeClaimFile(entry.id)
                    continue
                }
                skippedActive += 1
                keep.append(entry)
                continue
            }
            let decision = ResidentQueueControlCore.cancelDecision(
                claim: claim, now: now, bootID: boot)
            switch decision {
            case .allowed:
                removed += 1
                removeClaimFile(entry.id)
            case .denied(let code):
                if code == "entry-running" { skippedRunning += 1 } else { skippedActive += 1 }
                keep.append(entry)
            }
        }
        if removed > 0 {
            entries = keep
            persist()
            BackgroundAgentRunner.shared.wakeQueueWaiters()
        }
        return (removed, skippedRunning, skippedActive)
    }

    /// 按来源取消剩余可取消项（v0.9.42 W-14）：不改 running/活跃异主 claim，
    /// stale/corrupt claim 与 clearCancellable 同规则；返回计数与剩余同源数。
    func cancelPending(sourceKey rawKey: String, confirm: Bool,
                       now: Date = Date()) -> Result<BulkCancelResult, BulkCancelError> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let source = ResidentQueueSourceControlCore.normalized(rawKey), !source.isEmpty else {
            return .failure(.invalidInput)
        }
        let boot = ResidentJobStore.shared.bootID
        var keep: [Entry] = []
        var removed = 0
        var skippedRunning = 0
        var skippedActive = 0
        for entry in entries {
            guard entry.sourceKey == source else {
                keep.append(entry)
                continue
            }
            let claim = self.claim(for: entry.id)
            let corrupt = claim == nil && hasClaimFile(entry.id)
            if corrupt {
                let url = claimURL(entry.id)
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let modified = (attrs?[.modificationDate] as? Date) ?? Date()
                if now.timeIntervalSince(modified) > ResidentQueueTakeoverCore.defaultTimeout {
                    removed += 1
                    removeClaimFile(entry.id)
                    continue
                }
                skippedActive += 1
                keep.append(entry)
                continue
            }
            let decision = ResidentQueueControlCore.cancelDecision(
                claim: claim, now: now, bootID: boot)
            switch decision {
            case .allowed:
                removed += 1
                removeClaimFile(entry.id)
            case .denied(let code):
                if code == "entry-running" { skippedRunning += 1 } else { skippedActive += 1 }
                keep.append(entry)
            }
        }
        if removed > 0 {
            entries = keep
            persist()
            BackgroundAgentRunner.shared.wakeQueueWaiters()
        }
        let remaining = entries.filter { $0.sourceKey == source }.count
        return .success(BulkCancelResult(
            sourceKey: source, removed: removed, skippedRunning: skippedRunning,
            skippedActive: skippedActive, remainingForSource: remaining))
    }

    /// DEBUG/测试清理：强制清空队列与 claim 文件（不经用户取消路径）。
    func clear() {
        guard !entries.isEmpty else { return }
        for entry in entries { removeClaimFile(entry.id) }
        entries.removeAll()
        persist()
        BackgroundAgentRunner.shared.wakeQueueWaiters()
    }

    private func hasClaimFile(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: claimURL(id).path)
    }

    /// 手动重排（v0.9.39 W-11）：仅无 claim/非 running 条目可移动；重写当前顺序
    /// 的连续 priority（0..N-1），持久化并保持精确可见顺序。
    func reorder(id: UUID, direction: ResidentQueueOrderCore.MoveDirection) -> Result<Void, ResidentQueueOrderCore.MoveError> {
        guard entries.contains(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        let claim = self.claim(for: id)
        let decision = ResidentQueueControlCore.cancelDecision(
            claim: claim, now: Date(), bootID: ResidentJobStore.shared.bootID)
        var denied: [UUID: ResidentQueueOrderCore.MoveError] = [:]
        if case .denied(let code) = decision {
            denied[id] = code == "entry-running" ? .entryRunning : .claimActive
        }
        let items = entries.map {
            ResidentQueueOrderCore.Item(id: $0.id, priority: $0.priority,
                                       enqueuedAt: $0.enqueuedAt)
        }
        switch ResidentQueueOrderCore.moved(items, id: id, direction: direction, denied: denied) {
        case .failure(let error):
            return .failure(error)
        case .success(let priorities):
            entries = entries.map { entry in
                var updated = entry
                if let priority = priorities[entry.id] { updated.priority = priority }
                return updated
            }
            persist()
            return .success(())
        }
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
        objectWillChange.send()
    }

    private func removeClaimFile(_ id: UUID) {
        try? FileManager.default.removeItem(at: claimURL(id))
        objectWillChange.send()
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
        BackgroundAgentRunner.shared.wakeQueueWaiters()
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
                "cancellable": current == nil || (stale && current?.state != .running),
            ]
            if let source = entry.sourceKey {
                row["sourceKey"] = source
                row["sourcePaused"] = pausedSources.contains(source)
            }
            if let dedupe = entry.dedupeKey { row["dedupeKey"] = dedupe }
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
