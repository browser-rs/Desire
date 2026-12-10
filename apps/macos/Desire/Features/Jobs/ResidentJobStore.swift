import Combine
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
        persistSpecs()
        return next
    }

    func removeSpec(_ id: UUID) {
        specs.removeAll { $0.id == id }
        checkpoints.removeValue(forKey: id.uuidString)
        leases.removeValue(forKey: id.uuidString)
        persistSpecs()
        persistCheckpoints()
        persistLeases()
    }

    func updateCheckpoint(_ checkpoint: JobCheckpoint) {
        checkpoints[checkpoint.jobID.uuidString] = checkpoint
        persistCheckpoints()
    }

    func appendLedger(_ entry: SideEffectLedgerEntry) {
        ledger = SideEffectLedgerCore.append(entry, to: ledger)
        DiskStore.save(ledger, key: Self.ledgerKey)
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
        persistLeases()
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
        switch ResidentLeaseCore.claim(existing: leases[key], jobID: jobID,
                                       ownerPID: ownerPID, bootID: bootID,
                                       now: now) {
        case .acquired(let lease), .renewed(let lease):
            leases[key] = lease
            persistLeases()
            return true
        case .busy:
            return false
        }
    }

    func heartbeatLease(for jobID: UUID, now: Date = Date()) {
        let key = jobID.uuidString
        guard let lease = leases[key], lease.ownerPID == ownerPID else { return }
        leases[key] = ResidentLeaseCore.heartbeat(lease, now: now)
        persistLeases()
    }

    func releaseLease(for jobID: UUID) {
        leases.removeValue(forKey: jobID.uuidString)
        persistLeases()
    }

    func ownsLease(for jobID: UUID) -> Bool {
        leases[jobID.uuidString]?.ownerPID == ownerPID
    }

    private func persistSpecs() {
        DiskStore.save(specs, key: Self.specsKey)
    }

    private func persistCheckpoints() {
        DiskStore.save(checkpoints, key: Self.checkpointsKey)
    }

    private func persistLeases() {
        DiskStore.save(leases, key: Self.leasesKey)
    }
}
