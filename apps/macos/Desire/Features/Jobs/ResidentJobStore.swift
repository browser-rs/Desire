import Combine
import Darwin
import Foundation

/// 常驻作业的本地台账（v0.9.13 ②-1/⑧-1）。
///
/// spec/checkpoint/ledger/lease 分键落盘；只存状态与哈希，不存工具参数原文。
/// 运行链（BackgroundAgentRunner/唤醒实例）通过这些方法交接，不直接读写文件。
@MainActor
final class ResidentJobStore: ObservableObject {
    static let shared = ResidentJobStore()

    @Published private(set) var specs: [ResidentJobSpec]
    @Published private(set) var checkpoints: [String: JobCheckpoint]
    @Published private(set) var ledger: [SideEffectLedgerEntry]
    @Published private(set) var leases: [String: ResidentJobLease]

    private static let specsKey = "jobs.residentSpecs"
    private static let checkpointsKey = "jobs.residentCheckpoints"
    private static let ledgerKey = "jobs.residentLedger"
    private static let leasesKey = "jobs.residentLeases"

    private init() {
        specs = DiskStore.load([ResidentJobSpec].self, key: Self.specsKey) ?? []
        checkpoints = DiskStore.load([String: JobCheckpoint].self, key: Self.checkpointsKey) ?? [:]
        ledger = DiskStore.load([SideEffectLedgerEntry].self, key: Self.ledgerKey) ?? []
        leases = DiskStore.load([String: ResidentJobLease].self, key: Self.leasesKey) ?? [:]
    }

    var ownerPID: Int32 {
        Int32(ProcessInfo.processInfo.processIdentifier)
    }

    var bootID: String {
        let boot = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
        return String(Int(boot))
    }

    func spec(for id: UUID) -> ResidentJobSpec? {
        specs.first { $0.id == id }
    }

    func checkpoint(for id: UUID) -> JobCheckpoint? {
        checkpoints[id.uuidString]
    }

    @discardableResult
    func upsert(_ spec: ResidentJobSpec) -> ResidentJobSpec {
        if let existing = specs.first(where: { $0.idempotencyKey == spec.idempotencyKey }),
           !(checkpoints[existing.id.uuidString].map(JobCheckpointCore.isTerminal) ?? false) {
            return existing
        }
        var next = spec
        next.updatedAt = Date()
        if let index = specs.firstIndex(where: { $0.id == spec.id }) {
            specs[index] = next
        } else {
            specs.append(next)
            if specs.count > 100 { specs.removeFirst(specs.count - 100) }
        }
        persistSpecsNow()
        return next
    }

    func removeSpec(_ id: UUID) {
        specs.removeAll { $0.id == id }
        checkpoints.removeValue(forKey: id.uuidString)
        leases.removeValue(forKey: id.uuidString)
        persistSpecsNow()
        persistCheckpointsNow()
        persistLeasesNow()
    }

    func updateCheckpoint(_ checkpoint: JobCheckpoint) {
        checkpoints[checkpoint.jobID.uuidString] = checkpoint
        // N1：检查点必须在工具执行前/后立刻落盘，不能等 DiskStore 的 500ms 防抖。
        persistCheckpointsNow()
    }

    func appendLedger(_ entry: SideEffectLedgerEntry) {
        ledger = SideEffectLedgerCore.append(entry, to: ledger)
        persistLedgerNow()
    }

    /// 待人工核对的未知副作用（v0.9.31 W-02）。
    var unknownRecoveryItems: [UnknownRecoveryCore.Item] {
        UnknownRecoveryCore.items(ledger: ledger, checkpoints: checkpoints, specs: specs)
    }

    /// 应用用户显式核对动作并立即落盘；未知/非法选择零写。
    @discardableResult
    func resolveUnknown(callID: String, jobID: String? = nil,
                        action: UnknownRecoveryCore.Action,
                        source: String) -> Result<UnknownRecoveryCore.ResolutionResult,
                                                 UnknownRecoveryCore.Failure> {
        let resolved = UnknownRecoveryCore.resolve(
            callID: callID, jobID: jobID, action: action,
            ledger: ledger, checkpoints: checkpoints, specs: specs, source: source)
        guard case .success(let result) = resolved else { return resolved }
        ledger = result.ledger
        for key in result.changedJobIDs {
            if let checkpoint = result.checkpoints[key] {
                checkpoints[key] = checkpoint
            }
        }
        persistLedgerNow()
        persistCheckpointsNow()
        return .success(result)
    }

    func reconciledLedgerAtLaunch() {
        ledger = SideEffectLedgerCore.reconciledAtLaunch(ledger)
        DiskStore.save(ledger, key: Self.ledgerKey)
    }

    /// 启动时把上一条进程留下的 running 检查点标 unknown/interrupted。
    @discardableResult
    func reconcileAtLaunch(now: Date = Date()) -> [ResidentJobSpec] {
        var changed = false
        for (key, checkpoint) in checkpoints {
            let next = JobCheckpointCore.reconciledAtLaunch(checkpoint, now: now)
            if next != checkpoint {
                checkpoints[key] = next
                changed = true
            }
        }
        if changed { persistCheckpoints() }
        reconciledLedgerAtLaunch()
        return specs.filter { spec in
            guard let checkpoint = checkpoints[spec.id.uuidString] else { return false }
            if case .doNotResume = ResidentJobCore.resumeDecision(
                spec: spec, checkpoint: checkpoint, now: now) {
                return false
            }
            return true
        }
    }

    /// 优雅退出：把在跑检查点标 interrupted/unknown，并释放本进程租约。
    func handoffAtQuit(now: Date = Date()) {
        var changed = false
        for (key, checkpoint) in checkpoints {
            let next = JobCheckpointCore.interruptedAtQuit(checkpoint, now: now)
            if next != checkpoint {
                checkpoints[key] = next
                changed = true
            }
        }
        if changed { persistCheckpoints() }
        leases = leases.filter { $0.value.ownerPID != ownerPID }
        persistLeasesNow()
    }

    /// 续跑唤醒时刻：有可自动续的作业时返回 now+10s，否则 nil。
    func nextResumeFire(now: Date = Date()) -> Date? {
        let hasAutoResume = specs.contains { spec in
            guard let checkpoint = checkpoints[spec.id.uuidString] else { return false }
            if case .autoResume = ResidentJobCore.resumeDecision(
                spec: spec, checkpoint: checkpoint, now: now) {
                return true
            }
            return false
        }
        return hasAutoResume ? now.addingTimeInterval(10) : nil
    }

    func claimLease(for jobID: UUID, now: Date = Date()) -> Bool {
        let key = jobID.uuidString
        // N3：跨进程 O_EXCL 租约文件——两个实例同时 claim 时只有一个能建文件。
        guard crossProcessClaim(jobID: jobID, now: now) else { return false }
        switch ResidentLeaseCore.claim(existing: leases[key], jobID: jobID,
                                       ownerPID: ownerPID, bootID: bootID,
                                       now: now) {
        case .acquired(let lease), .renewed(let lease):
            leases[key] = lease
            persistLeasesNow()
            writeLeaseFile(lease)
            return true
        case .busy:
            return false
        }
    }

    func heartbeatLease(for jobID: UUID, now: Date = Date()) {
        let key = jobID.uuidString
        guard let lease = leases[key], lease.ownerPID == ownerPID else { return }
        let next = ResidentLeaseCore.heartbeat(lease, now: now)
        leases[key] = next
        persistLeasesNow()
        writeLeaseFile(next)
    }

    func releaseLease(for jobID: UUID) {
        leases.removeValue(forKey: jobID.uuidString)
        persistLeasesNow()
        try? FileManager.default.removeItem(at: leaseFile(jobID))
    }

    private func leaseDirectory() -> URL {
        DiskStore.directory.appendingPathComponent("residentLeases", isDirectory: true)
    }

    private func leaseFile(_ jobID: UUID) -> URL {
        leaseDirectory().appendingPathComponent("\(jobID.uuidString).json")
    }

    /// 用 O_CREAT|O_EXCL 原子建租约文件；已存在且 stale 才删除重试。
    private func crossProcessClaim(jobID: UUID, now: Date) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: leaseDirectory(), withIntermediateDirectories: true)
        let path = leaseFile(jobID).path
        for _ in 0..<2 {
            let fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            if fd >= 0 {
                close(fd)
                return true
            }
            guard errno == EEXIST,
                  let data = try? Data(contentsOf: leaseFile(jobID)),
                  let existing = try? JSONDecoder().decode(ResidentJobLease.self, from: data) else {
                return false
            }
            if existing.ownerPID == ownerPID, existing.bootID == bootID {
                return true
            }
            guard ResidentLeaseCore.isStale(existing, now: now, bootID: bootID, timeout: 60) else {
                return false
            }
            try? fm.removeItem(at: leaseFile(jobID))
        }
        return false
    }

    private func writeLeaseFile(_ lease: ResidentJobLease) {
        try? FileManager.default.createDirectory(
            at: leaseDirectory(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(lease) {
            try? data.write(to: leaseFile(lease.jobID), options: .atomic)
        }
    }

    func ownsLease(for jobID: UUID) -> Bool {
        leases[jobID.uuidString]?.ownerPID == ownerPID
    }

    private func persistSpecs() {
        DiskStore.save(specs, key: Self.specsKey)
    }

    /// N15：规格也必须先于运行可见——SIGKILL 后重启不能只剩检查点没有作业。
    private func persistSpecsNow() {
        let url = DiskStore.directory.appendingPathComponent("\(Self.specsKey).json")
        if let data = try? JSONEncoder().encode(specs) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func persistCheckpoints() {
        DiskStore.save(checkpoints, key: Self.checkpointsKey)
    }

    private func persistCheckpointsNow() {
        let url = DiskStore.directory.appendingPathComponent("\(Self.checkpointsKey).json")
        if let data = try? JSONEncoder().encode(checkpoints) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func persistLedgerNow() {
        let url = DiskStore.directory.appendingPathComponent("\(Self.ledgerKey).json")
        if let data = try? JSONEncoder().encode(ledger) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func persistLeases() {
        DiskStore.save(leases, key: Self.leasesKey)
    }

    private func persistLeasesNow() {
        let url = DiskStore.directory.appendingPathComponent("\(Self.leasesKey).json")
        if let data = try? JSONEncoder().encode(leases) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
