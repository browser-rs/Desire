import Foundation

/// 扩展能力契约桥（v0.9.36 B-06）：只读矩阵 + 已装评估 + manifest 预检。
extension AutomationServer {
    static func extensionCapabilities() -> [String: Any] {
        let plugins = AppState.live?.pluginStore.plugins ?? []
        var out: [String: Any] = [
            "ok": true,
            "matrix": ExtensionCapabilityCore.matrix.map(\.bridgeJSON),
        ]
        out["installed"] = plugins.map { plugin -> [String: Any] in
            let assessment = ExtensionCapabilityCore.assess(
                declared: plugin.permissions,
                hosts: plugin.hostPermissions ?? [],
                optional: plugin.optionalPermissions ?? [])
            return [
                "id": plugin.id.uuidString,
                "name": plugin.name,
                "legacyMode": assessment.legacyMode,
                "assessment": assessment.bridgeJSON,
            ]
        }
        return out
    }

    static func extensionCapabilitiesCheck(_ body: [String: Any]) -> [String: Any] {
        let declared: [String]?
        let hosts: [String]
        let optional: [String]
        if let manifest = body["manifest"] as? [String: Any] {
            let parsed = PluginPackageCore.permissions(fromManifest: manifest)
            declared = parsed.declared
            hosts = parsed.hosts
            optional = parsed.optional
        } else {
            declared = (body["permissions"] as? [String]) ?? []
            hosts = (body["hostPermissions"] as? [String])
                ?? (body["hosts"] as? [String]) ?? []
            optional = (body["optionalPermissions"] as? [String]) ?? []
        }
        let assessment = ExtensionCapabilityCore.assess(
            declared: declared, hosts: hosts, optional: optional)
        return ["ok": true, "assessment": assessment.bridgeJSON]
    }
}
