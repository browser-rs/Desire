import Combine
import Foundation
import os

/// 运营发布节奏的本机持久化（v0.9.41 P-13）。
///
/// 只存账号 UUID 与整数策略，存 `storage/promotion.cadence.local.json`，不进同步域。
/// 文件存在但损坏/版本不支持时 fail-closed（configUnreadable），需显式 reset。
@MainActor
final class PromotionCadenceStore: ObservableObject {
    static let shared = PromotionCadenceStore()

    enum StoreError: String, Error, Equatable {
        case writeFailed = "write-failed"
        case configUnreadable = "cadence-config-unreadable"
    }

    private struct Stored: Codable {
        var accountID: UUID
        var maxPer24Hours: Int
        var maxPer7Days: Int
        var minIntervalMinutes: Int
        var updatedAt: Date?
    }

    private struct File: Codable {
        var version: Int
        var policies: [Stored]
    }

    @Published private(set) var policies: [UUID: PromotionCadenceCore.Policy] = [:]
    @Published private(set) var configUnreadable = false

    private static let version = 1
    private static let log = Log.agent

    private var fileURL: URL {
        DiskStore.directory.appendingPathComponent("promotion.cadence.local.json")
    }

    private var backupURL: URL {
        DiskStore.directory.appendingPathComponent("promotion.cadence.local.json.bak")
    }

    private init() {
        load()
    }

    private func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let file = try JSONDecoder().decode(File.self, from: data)
            guard file.version == Self.version else {
                configUnreadable = true
                return
            }
            var result: [UUID: PromotionCadenceCore.Policy] = [:]
            for row in file.policies {
                guard result[row.accountID] == nil else {
                    configUnreadable = true
                    return
                }
                let policy = PromotionCadenceCore.Policy(
                    maxPer24Hours: row.maxPer24Hours,
                    maxPer7Days: row.maxPer7Days,
                    minIntervalMinutes: row.minIntervalMinutes,
                    updatedAt: row.updatedAt)
                guard PromotionCadenceCore.validate(policy) == nil else {
                    configUnreadable = true
                    return
                }
                result[row.accountID] = policy
            }
            policies = result
        } catch {
            configUnreadable = true
            Self.log.error("promotion cadence file unreadable: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persist(_ map: [UUID: PromotionCadenceCore.Policy]) -> Bool {
        let rows = map.keys.sorted { $0.uuidString < $1.uuidString }.compactMap { id -> Stored? in
            guard let policy = map[id] else { return nil }
            return Stored(accountID: id, maxPer24Hours: policy.maxPer24Hours,
                          maxPer7Days: policy.maxPer7Days,
                          minIntervalMinutes: policy.minIntervalMinutes,
                          updatedAt: policy.updatedAt)
        }
        let file = File(version: Self.version, policies: rows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(file) else { return false }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: DiskStore.directory, withIntermediateDirectories: true)
            if fm.fileExists(atPath: fileURL.path) {
                try? fm.removeItem(at: backupURL)
                try? fm.copyItem(at: fileURL, to: backupURL)
            }
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            Self.log.error("promotion cadence write failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func policy(for accountID: UUID) -> PromotionCadenceCore.Policy? {
        policies[accountID]
    }

    /// 显式写入也用于修复损坏配置：先完整校验，再原子覆盖并保留 `.bak`。
    func set(_ policy: PromotionCadenceCore.Policy, for accountID: UUID) -> Result<Void, StoreError> {
        guard PromotionCadenceCore.validate(policy) == nil else { return .failure(.writeFailed) }
        var next = policies
        next[accountID] = policy
        guard persist(next) else { return .failure(.writeFailed) }
        policies = next
        configUnreadable = false
        return .success(())
    }

    func clear(accountID: UUID) -> Result<Void, StoreError> {
        guard !configUnreadable else { return .failure(.configUnreadable) }
        guard policies[accountID] != nil else { return .success(()) }
        var next = policies
        next.removeValue(forKey: accountID)
        guard persist(next) else { return .failure(.writeFailed) }
        policies = next
        return .success(())
    }

    /// 账号删除后清理本机策略；损坏配置保持 fail-closed，等待显式 reset。
    func removeAccount(_ accountID: UUID) {
        guard !configUnreadable else { return }
        _ = clear(accountID: accountID)
    }

    /// 损坏配置的显式恢复出口：重写空配置。
    func resetConfig() -> Result<Void, StoreError> {
        guard persist([:]) else { return .failure(.writeFailed) }
        policies = [:]
        configUnreadable = false
        return .success(())
    }

    /// 供测试/模拟：覆盖内存状态不写盘（不得用于生产路径）。
    func debugReplaceForTesting(_ map: [UUID: PromotionCadenceCore.Policy],
                                configUnreadable: Bool) {
        policies = map
        self.configUnreadable = configUnreadable
    }
}
