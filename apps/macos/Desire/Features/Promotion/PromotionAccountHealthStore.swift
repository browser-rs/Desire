import Combine
import Foundation

/// 运营账号健康检查结果本地持久化 Store（v0.9.52 P-24）。
///
/// 只存脱敏元数据（state/detail 截断/code/contextMode/bindingHashPrefix/checkedAt）；
/// 写前 `.bak`、临时写 + 读回 + 原子替换；损坏回退 `.bak` 并保留 corrupt 副本。
/// 不参与审批/发布授权，不进同步/业务包/备份。
@MainActor
final class PromotionAccountHealthStore: ObservableObject {
    static let shared = PromotionAccountHealthStore()
    static let key = "promotion.accountHealth"

    @Published private(set) var records: [PromotionAccountHealthStoreCore.Record] = []
    @Published private(set) var loadWarning: String?

    private let fm = FileManager.default

    private init() {
        load()
    }

    // MARK: - Paths

    private static var directory: URL {
        StorageRoot.directory.appendingPathComponent("Promotion", isDirectory: true)
    }

    private var fileURL: URL { Self.directory.appendingPathComponent("account-health.json", isDirectory: false) }
    private var backupURL: URL { Self.directory.appendingPathComponent("account-health.json.bak", isDirectory: false) }

    // MARK: - Load / persist

    private func load() {
        if let decoded = decode(at: fileURL) {
            records = decoded
            loadWarning = nil
            return
        }
        if let backup = decode(at: backupURL) {
            records = backup
            loadWarning = "corrupt-history"
            return
        }
        if fm.fileExists(atPath: fileURL.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            let corrupt = Self.directory.appendingPathComponent("account-health.json.corrupt-\(stamp)")
            try? fm.moveItem(at: fileURL, to: corrupt)
        }
        records = []
        loadWarning = fm.fileExists(atPath: fileURL.path) ? "corrupt-history" : nil
    }

    private func decode(at url: URL) -> [PromotionAccountHealthStoreCore.Record]? {
        guard let data = try? Data(contentsOf: url),
              case .success(let value) = PromotionAccountHealthStoreCore.decode(data) else {
            return nil
        }
        return value
    }

    private func persist(_ next: [PromotionAccountHealthStoreCore.Record]) -> Bool {
        do {
            try fm.createDirectory(at: Self.directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.directory.path)
            guard let data = PromotionAccountHealthStoreCore.encode(next) else { return false }
            let temp = Self.directory.appendingPathComponent(".account-health-\(UUID().uuidString).tmp")
            try data.write(to: temp, options: .atomic)
            guard let readBack = try? Data(contentsOf: temp),
                  case .success(let decoded) = PromotionAccountHealthStoreCore.decode(readBack) else {
                try? fm.removeItem(at: temp)
                return false
            }
            _ = decoded
            if fm.fileExists(atPath: fileURL.path) {
                if fm.fileExists(atPath: backupURL.path) { try? fm.removeItem(at: backupURL) }
                try? fm.copyItem(at: fileURL, to: backupURL)
                _ = try fm.replaceItemAt(fileURL, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: fileURL)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Recording

    /// 从一次健康评估写一条白名单元数据记录；按 `accountID+host` 合并，≤200 条。
    @discardableResult
    func record(assessment: PromotionAccountHealth.Assessment, host: String, accountID: UUID,
                now: Date = Date()) -> PromotionAccountHealthStoreCore.Record {
        let record = PromotionAccountHealthStoreCore.Record(
            accountID: accountID, host: host,
            state: assessment.state.rawValue,
            detail: assessment.detail,
            code: assessment.code,
            contextMode: assessment.contextMode,
            bindingHashPrefix: assessment.contextReceipt?.bindingHashPrefix,
            checkedAt: assessment.checkedAt ?? now)
        let merged = PromotionAccountHealthStoreCore.merge(existing: records, incoming: record)
        if persist(merged) {
            records = merged
            loadWarning = nil
        } else {
            records = merged
        }
        return record
    }

    func latest(accountID: UUID, host: String) -> PromotionAccountHealthStoreCore.Record? {
        PromotionAccountHealthStoreCore.latest(records, accountID: accountID, host: host)
    }

    func latestAnyAccount(host: String) -> PromotionAccountHealthStoreCore.Record? {
        PromotionAccountHealthStoreCore.latestAnyAccount(records, host: host)
    }

    func isStale(_ record: PromotionAccountHealthStoreCore.Record, now: Date = Date()) -> Bool {
        PromotionAccountHealthStoreCore.isStale(record, now: now)
    }

    // MARK: - Cleanup

    @discardableResult
    func clear(accountID: UUID? = nil) -> Int {
        let before = records.count
        let next = PromotionAccountHealthStoreCore.clear(records, accountID: accountID)
        if next != records, persist(next) {
            records = next
        } else if next != records {
            records = next
        }
        return before - records.count
    }

    /// 账号删除时清理其健康记录。
    func removeAccount(_ id: UUID) {
        let next = PromotionAccountHealthStoreCore.clear(records, accountID: id)
        guard next.count != records.count else { return }
        if persist(next) { records = next } else { records = next }
    }

    /// 启动/账号列表变化后清理已不存在的账号记录。
    @discardableResult
    func prune(liveAccountIDs: Set<UUID>) -> Int {
        let before = records.count
        let next = PromotionAccountHealthStoreCore.pruneDeletedAccounts(records, liveAccountIDs: liveAccountIDs)
        guard next.count != before else { return 0 }
        if persist(next) { records = next } else { records = next }
        return before - records.count
    }
}
