import Combine
import Foundation
import os

/// 统一作业账本（v0.8.2）：跨运营/发布/扫描/后续后台任务的交付视图。
/// 与各子系统自己的状态分开——这里只回答“我让它做的事到哪了、产物在哪、
/// 有没有回执”。新作业通过 `start`/`update`/`finish` 写入；旧子系统等后续
/// 通过 adapter 读取（本批先接发布准备与提及扫描）。
@MainActor
final class JobStore: ObservableObject {
    static let shared = JobStore()

    @Published private(set) var jobs: [JobRecord] = []
    /// 待推送 tombstone（v0.8.10 第十二同步域）：dismiss/清理产生的删除，
    /// push applied 后由 SyncStore 清除。
    @Published private(set) var pendingDeletions: [UUID: Date] = [:]

    private static let storageKey = "ops.jobs"
    private static let maxJobs = 300

    /// tombstone 持久化条目（数组形式——DiskStore 存字典会带裸键稳定性问题）。
    nonisolated struct SyncTombstoneEntry: Codable {
        let id: UUID
        let at: Date
    }

    private static let tombstoneKey = "ops.jobs.tombstones"

    private init() {
        jobs = DiskStore.load([JobRecord].self, key: Self.storageKey) ?? []
        let entries = DiskStore.load([SyncTombstoneEntry].self, key: Self.tombstoneKey) ?? []
        pendingDeletions = SyncRetention.prune(
            Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.at) }), domain: SyncDomain.jobs.rawValue).kept
    }

    // MARK: - 同步（v0.8.10 第十二域）

    /// 同步 upsert：远端赢 LWW 时整条落位（按 id 找不到就插）。
    /// 不走 start/update——那些会盖新戳、触发"本地赢"的反转。
    func upsertForSync(_ record: JobRecord) {
        if let idx = jobs.firstIndex(where: { $0.id == record.id }) {
            jobs[idx] = record
        } else {
            jobs.insert(record, at: 0)
            trim()
        }
        pendingDeletions.removeValue(forKey: record.id)   // 复活清 tombstone
        save()
    }

    /// 同步删除：远端 tombstone 命中本地条目 → 移除（记对方戳，防回灌）。
    func removeForSync(id: UUID) {
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs.remove(at: idx)
            save()
        }
    }

    /// push applied 后清 tombstone（SyncStore 回调）。
    func clearPendingDeletions(serverIDs: Set<UUID>) {
        guard !serverIDs.isEmpty else { return }
        for id in serverIDs { pendingDeletions.removeValue(forKey: id) }
        DiskStore.save(Array(pendingDeletions.map { SyncTombstoneEntry(id: $0.key, at: $0.value) }),
                       key: Self.tombstoneKey)
    }

    // MARK: - 查询

    func job(id: UUID) -> JobRecord? { jobs.first { $0.id == id } }

    /// 旧子系统的只读投影（下载/批量/导出/定时/Agent/crew）。
    /// 1 秒缓存：Jobs 面板一次渲染会取多份列表，避免反复扫全部 store。
    private var adapterCache: (at: Date, jobs: [JobRecord])?

    var adapterJobs: [JobRecord] {
        if let cache = adapterCache, Date().timeIntervalSince(cache.at) < 1 {
            return cache.jobs
        }
        let jobs = JobAdapter.jobs(from: ActivityCenter.build(ActivityCenterCollector.liveInputs()))
        adapterCache = (Date(), jobs)
        return jobs
    }

    /// 账本 + 旧子系统投影，统一按更新时间倒序。
    var allJobs: [JobRecord] {
        (jobs + adapterJobs).sorted { $0.updatedAt > $1.updatedAt }
    }

    var active: [JobRecord] {
        allJobs.filter { $0.state.isActive }
    }

    var needsReview: [JobRecord] {
        allJobs.filter { $0.state == .needsReview || $0.state == .needsApproval }
    }

    var failed: [JobRecord] {
        allJobs.filter { $0.state == .failed }
    }

    var finished: [JobRecord] {
        allJobs.filter { $0.state == .done || $0.state == .cancelled }
    }

    /// 上次退出时被中断的作业（v0.9.8 件 ④-2）。
    var interrupted: [JobRecord] {
        allJobs.filter { $0.interrupted == true && $0.state == .failed }
    }

    /// 启动恢复：保留“被中断”标记与可恢复性，而不是一律当普通失败。
    func markInterrupted(_ id: UUID, resumable: Bool, detail: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let now = Date()
        jobs[index].state = .failed
        jobs[index].detail = detail
        jobs[index].error = String(localized: "Interrupted by app restart.")
        jobs[index].interrupted = true
        jobs[index].resumable = resumable
        jobs[index].updatedAt = now
        jobs[index].finishedAt = now
        save()
    }

    // MARK: - 写入

    @discardableResult
    func start(title: String, kind: JobRecord.Kind, detail: String = "",
               source: String? = nil, externalID: String? = nil,
               conversationID: UUID? = nil, logFile: String? = nil,
               retryOf: UUID? = nil, traceID: UUID? = nil) -> UUID {
        let now = Date()
        let jobID = UUID()
        let job = JobRecord(id: jobID, title: title, kind: kind, state: .running,
                            detail: detail, source: source, externalID: externalID,
                            conversationID: conversationID, logFile: logFile,
                            retryOf: retryOf,
                            createdAt: now, updatedAt: now,
                            traceID: traceID ?? jobID)
        jobs.insert(job, at: 0)
        trim()
        save()
        return job.id
    }

    /// **静默产物登记**（v0.8.64 批 3）：Agent 直接写出的文件（writeFile 等）
    /// 不走 start/update 生命周期——按 artifactURL 落一条**已完成**的 job，
    /// 产物中心（ArtifactIndex 派生）/Remote 产物卡因此可见。同路径重复写
    /// 只盖新戳（重跑语义）；**不走 recordTerminal/通知**——写文件是常态
    /// 动作，不轰炸值守账本。
    func registerArtifactJob(title: String, kind: JobRecord.Kind,
                             artifactURL: String, conversationID: UUID?) {
        let now = Date()
        if let idx = jobs.firstIndex(where: {
            $0.artifactURL == artifactURL && $0.kind == kind && !$0.state.isActive
        }) {
            jobs[idx].title = title
            jobs[idx].state = .done
            jobs[idx].updatedAt = now
            jobs[idx].finishedAt = now
            if let conversationID { jobs[idx].conversationID = conversationID }
        } else {
            let record = JobRecord(title: title, kind: kind, state: .done,
                                   artifactURL: artifactURL,
                                   conversationID: conversationID,
                                   createdAt: now, updatedAt: now, finishedAt: now)
            jobs.insert(record, at: 0)
            trim()
        }
        save()
    }

    func update(_ id: UUID, state: JobRecord.State? = nil,
                detail: String? = nil, progress: Double? = nil,
                artifactURL: String? = nil, receipt: String? = nil,
                error: String? = nil, exitCode: Int32? = nil) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        if let state {
            jobs[idx].state = state
            if !state.isActive, jobs[idx].finishedAt == nil {
                jobs[idx].finishedAt = Date()
            }
        }
        if let detail { jobs[idx].detail = detail }
        if let progress { jobs[idx].progress = max(0, min(1, progress)) }
        if let artifactURL { jobs[idx].artifactURL = artifactURL }
        if let receipt { jobs[idx].receipt = receipt }
        if let error { jobs[idx].error = error }
        if let exitCode { jobs[idx].exitCode = exitCode }
        jobs[idx].updatedAt = Date()
        save()
    }

    func finish(_ id: UUID, state: JobRecord.State,
                detail: String? = nil,
                receipt: String? = nil, artifactURL: String? = nil,
                error: String? = nil, exitCode: Int32? = nil) {
        update(id, state: state, detail: detail, progress: 1,
               artifactURL: artifactURL, receipt: receipt, error: error,
               exitCode: exitCode)
    }

    /// 命令 runner 建好日志文件后回填路径（v0.8.39）。
    func setLogFile(_ id: UUID, path: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].logFile = path
        jobs[index].updatedAt = Date()
        save()
    }

    /// 取消/丢弃（不声称底层任务已停止；仅从活动视图移除）。
    func dismiss(_ id: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }),
              jobs[idx].state.isActive else { return }
        jobs[idx].state = .cancelled
        jobs[idx].detail = String(localized: "Dismissed — the underlying task may still be running.")
        jobs[idx].updatedAt = Date()
        jobs[idx].finishedAt = Date()
        pendingDeletions[jobs[idx].id] = Date()
        save()
    }

    func delete(_ id: UUID) {
        jobs.removeAll { $0.id == id }
        save()
    }

    func clearFinished() {
        jobs.removeAll { $0.state == .done || $0.state == .cancelled }
        save()
    }

    /// 发布成功回写：找到该帖最新的活动发布作业，标 done 并记 URL。
    func completePublishJob(for postID: UUID, url: String?) {
        guard let idx = jobs.firstIndex(where: {
            $0.kind == .publish && $0.externalID == postID.uuidString
                && $0.state.isActive
        }) else { return }
        jobs[idx].state = .done
        jobs[idx].artifactURL = url
        jobs[idx].receipt = url.map { String(localized: "Published: \($0)") }
            ?? String(localized: "Marked published")
        jobs[idx].updatedAt = Date()
        jobs[idx].finishedAt = Date()
        save()
    }

    private func trim() {
        if jobs.count > Self.maxJobs {
            // 只淘汰最旧的终态作业；活动作业绝不因容量被丢。
            let terminal = jobs.filter(\.isTerminal).sorted { $0.updatedAt < $1.updatedAt }
            let overflow = jobs.count - Self.maxJobs
            let doomed = Set(terminal.prefix(max(0, overflow)).map(\.id))
            jobs.removeAll { doomed.contains($0.id) }
        }
    }

    private func save() {
        DiskStore.save(jobs, key: Self.storageKey)
        DiskStore.save(Array(pendingDeletions.map { SyncTombstoneEntry(id: $0.key, at: $0.value) }),
                       key: Self.tombstoneKey)
    }
}
