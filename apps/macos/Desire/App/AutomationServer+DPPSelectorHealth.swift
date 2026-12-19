import Foundation

extension AutomationServer {
    private static func selectorHealthFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func selectorHealthFingerprint(_ adapter: DPPAdapter) -> String {
        DPPSelectorHealthCore.canonicalFingerprint(
            protocol: adapter.protocolBody, name: adapter.name,
            hosts: adapter.hosts, pathPrefixes: adapter.pathPrefixes)
    }

    static func dppSelectorHealthPayload(_ query: [String: String]) -> [String: Any] {
        let store = DPPSelectorHealthStore.shared
        let adapters = DPPAdapterStore.shared.adapters
        let limit = query["limit"].flatMap { Int($0) }.map { max(1, min($0, 100)) }
        if let rawName = query["name"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawName.isEmpty {
            guard let adapter = adapters.first(where: { $0.name == rawName }) else {
                return selectorHealthFailure("adapter-not-found")
            }
            let fingerprint = selectorHealthFingerprint(adapter)
            let all = store.entries(for: rawName)
            let rows = (limit.map { Array(all.prefix($0)) } ?? all).map {
                DPPSelectorHealthCore.bridgeJSON($0, freshFingerprint: fingerprint)
            }
            let staleCount = all.filter { $0.fingerprint != fingerprint }.count
            return ["ok": true, "name": rawName, "entries": rows,
                    "staleCount": staleCount, "invalidCount": 0,
                    "loadWarning": store.loadWarning ?? NSNull()]
        }
        var rows: [[String: Any]] = []
        for adapter in adapters.sorted(by: { $0.name < $1.name }) {
            guard let latest = store.entries(for: adapter.name).first else { continue }
            rows.append(DPPSelectorHealthCore.bridgeJSON(
                latest, freshFingerprint: selectorHealthFingerprint(adapter)))
        }
        if let limit { rows = Array(rows.prefix(limit)) }
        let staleCount = rows.filter { ($0["fresh"] as? Bool) == false }.count
        return ["ok": true, "entries": rows, "staleCount": staleCount,
                "invalidCount": 0, "loadWarning": store.loadWarning ?? NSNull()]
    }

    static func dppSelectorHealthClear(_ body: [String: Any]) -> [String: Any] {
        guard let name = string(body, "name")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return selectorHealthFailure("invalid-input")
        }
        guard (body["confirm"] as? Bool) == true else {
            return selectorHealthFailure("confirm-required")
        }
        guard let cleared = DPPSelectorHealthStore.shared.clear(adapterName: name) else {
            return selectorHealthFailure("write-failed")
        }
        return ["ok": true, "cleared": cleared]
    }
}
