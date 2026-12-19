import Combine
import Foundation
import os

/// DPP 选择器健康证据本机存储（v0.9.41 F-12）。
///
/// 文件 `StorageRoot/dpp/selector-health.json`；原子写 + `.bak`；每适配器 ≤10 条、
/// ≤30 天、总 ≤256KB；损坏/未知版本只告警（`corrupt-selector-health`），不阻断 DPP。
/// 只在显式预览与已安装适配器指纹完全匹配时记录；替换/恢复/删除适配器时清空。
@MainActor
final class DPPSelectorHealthStore: ObservableObject {
    static let shared = DPPSelectorHealthStore()

    @Published private(set) var snapshots: [DPPSelectorHealthCore.Snapshot] = []
    @Published private(set) var loadWarning: String?

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "dpp-selector-health")

    private static var fileURL: URL {
        StorageRoot.directory
            .appendingPathComponent("dpp", isDirectory: true)
            .appendingPathComponent("selector-health.json")
    }

    private init() {
        load()
    }

    private func load() {
        let url = Self.fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            snapshots = []
            loadWarning = nil
            return
        }
        guard let data = try? Data(contentsOf: url),
              data.count <= DPPSelectorHealthCore.maxFileBytes,
              let file = try? JSONDecoder().decode(DPPSelectorHealthCore.File.self, from: data),
              file.version == 1 else {
            snapshots = []
            loadWarning = "corrupt-selector-health"
            return
        }
        snapshots = DPPSelectorHealthCore.prune(file.snapshots, now: Date())
        loadWarning = nil
    }

    private func persist(_ list: [DPPSelectorHealthCore.Snapshot]) -> Bool {
        let file = DPPSelectorHealthCore.File(version: 1, snapshots: list)
        guard let data = try? JSONEncoder().encode(file),
              data.count <= DPPSelectorHealthCore.maxFileBytes else { return false }
        let fm = FileManager.default
        let url = Self.fileURL
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) {
                let bak = url.appendingPathExtension("bak")
                try? fm.removeItem(at: bak)
                try? fm.copyItem(at: url, to: bak)
            }
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            Self.log.error("selector health persist failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 仅当已安装同名适配器的指纹与传入预览指纹一致时记录。
    @discardableResult
    func record(result: DPPStudioPreviewService.PreviewResult,
                adapterName: String, protocol proto: DesireProtocol,
                hosts: [String], pathPrefixes: [String],
                now: Date = Date()) -> Bool {
        guard let adapter = DPPAdapterStore.shared.adapters.first(where: { $0.name == adapterName }) else {
            Self.log.info("selector health record skipped: adapter not installed")
            return false
        }
        let installedFingerprint = DPPSelectorHealthCore.canonicalFingerprint(
            protocol: adapter.protocolBody, name: adapter.name,
            hosts: adapter.hosts, pathPrefixes: adapter.pathPrefixes)
        let inputFingerprint = DPPSelectorHealthCore.canonicalFingerprint(
            protocol: proto, name: adapterName, hosts: hosts, pathPrefixes: pathPrefixes)
        guard inputFingerprint == installedFingerprint else {
            Self.log.info("selector health record skipped: fingerprint mismatch")
            return false
        }
        let snapshot = DPPSelectorHealthCore.fromPreview(
            adapterName: adapterName, fingerprint: installedFingerprint,
            capturedAt: now, urlHost: result.urlHost,
            hostMatched: result.hostMatched, pathMatched: result.pathMatched,
            pageState: result.pageState, protocolValid: result.protocolValid,
            targets: result.targets, truncated: result.truncated)
        let next = DPPSelectorHealthCore.prune(
            DPPSelectorHealthCore.append(snapshot, to: snapshots), now: now)
        guard persist(next) else {
            Self.log.error("selector health persist failed")
            return false
        }
        snapshots = next
        loadWarning = nil
        return true
    }

    func entries(for adapterName: String?) -> [DPPSelectorHealthCore.Snapshot] {
        let filtered = adapterName.map { name in snapshots.filter { $0.adapterName == name } } ?? snapshots
        return filtered.sorted { a, b in
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    func latest(for adapterName: String) -> DPPSelectorHealthCore.Snapshot? {
        entries(for: adapterName).first
    }

    func latestFresh(for adapterName: String, fingerprint: String) -> DPPSelectorHealthCore.Snapshot? {
        DPPSelectorHealthCore.latestFresh(snapshots, adapterName: adapterName,
                                          fingerprint: fingerprint)
    }

    /// 清空一个适配器的全部证据；写盘失败返回 nil 且不改内存。
    func clear(adapterName: String) -> Int? {
        let remaining = snapshots.filter { $0.adapterName != adapterName }
        let removed = snapshots.count - remaining.count
        guard removed > 0 else { return 0 }
        guard persist(remaining) else { return nil }
        snapshots = remaining
        loadWarning = nil
        return removed
    }

    func invalidate(adapterName: String) {
        _ = clear(adapterName: adapterName)
    }
}
