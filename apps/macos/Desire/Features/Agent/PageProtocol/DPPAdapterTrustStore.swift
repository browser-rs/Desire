import Combine
import Foundation

/// DPP 适配包发布者信任与版本钉住（v0.9.15 ③-1）。
///
/// 只存公钥指纹/标签/钉住版本，不存私钥；URL 安装只接受已信任指纹。
@MainActor
final class DPPAdapterTrustStore: ObservableObject {
    static let shared = DPPAdapterTrustStore()

    struct KeyRecord: Codable, Equatable {
        var fingerprint: String
        var label: String
        var trustedAt: Date
    }

    @Published private(set) var keys: [String: KeyRecord] = [:]
    @Published private(set) var pins: [String: Int] = [:]

    private static let keysKey = "dpp.adapterTrustKeys"
    private static let pinsKey = "dpp.adapterPins"

    private init() {
        keys = DiskStore.load([String: KeyRecord].self, key: Self.keysKey) ?? [:]
        pins = DiskStore.load([String: Int].self, key: Self.pinsKey) ?? [:]
    }

    func isTrusted(_ fingerprint: String) -> Bool {
        keys[fingerprint.lowercased()] != nil
    }

    func record(for fingerprint: String) -> KeyRecord? {
        keys[fingerprint.lowercased()]
    }

    func trust(fingerprint: String, label: String = "") {
        let key = fingerprint.lowercased()
        keys[key] = KeyRecord(fingerprint: key,
                              label: label.isEmpty ? key : label,
                              trustedAt: Date())
        DiskStore.save(keys, key: Self.keysKey)
    }

    func revoke(fingerprint: String) {
        keys.removeValue(forKey: fingerprint.lowercased())
        DiskStore.save(keys, key: Self.keysKey)
    }

    func pin(adapter name: String, version: Int) {
        pins[name] = version
        DiskStore.save(pins, key: Self.pinsKey)
    }

    func unpin(adapter name: String) {
        pins.removeValue(forKey: name)
        DiskStore.save(pins, key: Self.pinsKey)
    }

    func pinnedVersion(adapter name: String) -> Int? {
        pins[name]
    }

    func bridgeState() -> [String: Any] {
        [
            "keys": keys.values.sorted { $0.fingerprint < $1.fingerprint }.map {
                ["fingerprint": $0.fingerprint, "label": $0.label,
                 "trustedAt": $0.trustedAt.timeIntervalSince1970] as [String: Any]
            },
            "pins": pins,
        ]
    }
}
