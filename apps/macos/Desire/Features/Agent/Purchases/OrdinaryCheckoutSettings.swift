import Foundation

/// 普通页面消费授权的本地开关与站点允许清单（v0.9.17 ③-1）。
/// 默认开启；允许清单里的 host（含子域）跳过识别，仍受 DPP 规则约束。
@MainActor
enum OrdinaryCheckoutSettings {
    static var enabled: Bool {
        AppPrefs.defaults.object(forKey: OrdinaryCheckoutCore.enabledKey) as? Bool ?? true
    }

    static var allowHosts: [String] {
        AppPrefs.defaults.stringArray(forKey: OrdinaryCheckoutCore.allowHostsKey) ?? []
    }

    static func setEnabled(_ value: Bool) {
        AppPrefs.defaults.set(value, forKey: OrdinaryCheckoutCore.enabledKey)
    }

    static func setAllowHosts(_ hosts: [String]) {
        var seen = Set<String>()
        let clean = hosts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
        AppPrefs.defaults.set(clean, forKey: OrdinaryCheckoutCore.allowHostsKey)
    }

    static func hostAllowed(_ host: String) -> Bool {
        OrdinaryCheckoutCore.hostAllowed(host, allow: allowHosts)
    }
}
