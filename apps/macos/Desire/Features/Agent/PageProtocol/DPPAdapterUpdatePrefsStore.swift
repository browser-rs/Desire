import Combine
import Foundation

/// DPP 更新忽略偏好本地存储（v0.9.49 F-20）。不参与同步/备份，不含密钥。
@MainActor
final class DPPAdapterUpdatePrefsStore: ObservableObject {
    static let shared = DPPAdapterUpdatePrefsStore()
    static let storageKey = "dpp.updatePrefs"

    @Published private(set) var prefs: DPPAdapterUpdatePrefsCore.Prefs

    private init() {
        if let data = DiskStore.load(DPPAdapterUpdatePrefsCore.Prefs.self, key: Self.storageKey) {
            prefs = data
        } else {
            prefs = DPPAdapterUpdatePrefsCore.Prefs()
        }
    }

    func ignoredDigest(for name: String) -> String? { prefs.ignored[name]?.digest }
    func ignoredEntry(for name: String) -> DPPAdapterUpdatePrefsCore.IgnoreEntry? { prefs.ignored[name] }
    func isIgnored(name: String, remoteDigest: String?) -> Bool {
        DPPAdapterUpdatePrefsCore.shouldIgnore(prefs, name: name, remoteDigest: remoteDigest)
    }

    @discardableResult
    func ignore(name: String, digest: String, version: Int? = nil,
                now: Date = Date()) -> Result<DPPAdapterUpdatePrefsCore.IgnoreEntry, DPPAdapterUpdatePrefsCore.Failure> {
        switch DPPAdapterUpdatePrefsCore.setIgnored(prefs, name: name, digest: digest,
                                                   version: version, now: now) {
        case .failure(let failure): return .failure(failure)
        case .success(let next):
            prefs = next
            if let data = DPPAdapterUpdatePrefsCore.encode(next) {
                DiskStore.saveData(data, key: Self.storageKey)
            }
            return .success(next.ignored[name]!)
        }
    }

    func clear(name: String) {
        let next = DPPAdapterUpdatePrefsCore.clear(prefs, name: name)
        guard next != prefs else { return }
        prefs = next
        if let data = DPPAdapterUpdatePrefsCore.encode(next) {
            DiskStore.saveData(data, key: Self.storageKey)
        }
    }

    func bridgeState() -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let rows: [[String: Any]] = prefs.ignored.keys.sorted().compactMap { name in
            guard let entry = prefs.ignored[name] else { return nil }
            var row: [String: Any] = ["name": name, "digest": entry.digest,
                                      "ignoredAt": formatter.string(from: entry.ignoredAt)]
            if let v = entry.version { row["version"] = v }
            return row
        }
        return ["ignored": rows]
    }
}
