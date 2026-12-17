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
                optional: plugin.optionalPermissions ?? [],
                granted: plugin.grantedOptionalPermissions)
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
        let granted = (body["grantedPermissions"] as? [String])
            ?? (body["granted"] as? [String])
        let assessment = ExtensionCapabilityCore.assess(
            declared: declared, hosts: hosts, optional: optional, granted: granted)
        return ["ok": true, "assessment": assessment.bridgeJSON]
    }

    static func extensionOptionalPermissions(_ body: [String: Any]) -> [String: Any] {
        guard let idRaw = AutomationServer.string(body, "id"),
              let id = UUID(uuidString: idRaw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard let store = AppState.live?.pluginStore,
              let plugin = store.plugins.first(where: { $0.id == id }) else {
            return ["ok": false, "code": "plugin-not-found", "error": "Error: plugin-not-found"]
        }
        let action = (AutomationServer.string(body, "action") ?? "grant").lowercased()
        var requested = (body["permissions"] as? [String]) ?? []
        if let single = AutomationServer.string(body, "permission"), !single.isEmpty {
            requested.append(single)
        }
        let before = plugin.grantedOptionalPermissions ?? []
        let result: Result<[String], ExtensionCapabilityCore.OptionalError>
        switch action {
        case "grant":
            result = store.grantOptionalPermissions(id, permissions: requested)
        case "revoke":
            result = store.revokeOptionalPermissions(id, permissions: requested)
        default:
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        switch result {
        case .failure(let error):
            return ["ok": false, "code": error.rawValue,
                    "error": "Error: \(error.rawValue)", "message": error.message]
        case .success(let granted):
            let current = store.plugins.first(where: { $0.id == id }) ?? plugin
            let state = ExtensionCapabilityCore.optionalState(
                optional: current.optionalPermissions ?? [],
                granted: current.grantedOptionalPermissions,
                declared: current.permissions)
            return ["ok": true, "id": id.uuidString,
                    "changed": granted != before,
                    "granted": granted,
                    "effective": state.effective,
                    "ungranted": state.ungranted,
                    "stale": state.stale]
        }
    }
}
