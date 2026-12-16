import Foundation

extension AutomationServer {
    static func promotionAccountSessions() -> [String: Any] {
        let store = PromotionAccountSessionStore.shared
        return ["sessions": store.sessions.filter { binding in
            PromotionStore.shared.accounts.contains { $0.id == binding.accountID }
        }.map { binding -> [String: Any] in
            ["accountID": binding.accountID.uuidString, "containerID": binding.containerID.uuidString,
             "composerURL": binding.composerURL, "identitySelector": binding.identitySelector,
             "identityAttribute": binding.identityAttribute ?? "", "expectedIdentity": binding.expectedIdentity,
             "containerAvailable": ContainerStore.shared.container(for: binding.containerID) != nil,
             "verification": "not-checked", "deviceLocal": true]
        }]
    }

    static func promotionAccountSessionAction(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = string(body, "accountID"), let id = UUID(uuidString: raw) else {
            return ["ok": false, "error": "Error: account-required"]
        }
        let store = PromotionAccountSessionStore.shared
        switch string(body, "op") ?? "" {
        case "verify":
            let value = await PromotionIdentityStore.shared.verify(id)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            let data = (try? encoder.encode(value)) ?? Data()
            let observation = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            return ["ok": value.identityMatched, "observation": observation,
                    "error": value.identityMatched ? "" : "Error: " + value.code]
        case "bind":
            if let error = store.bind(accountID: id, composerURL: string(body, "composerURL") ?? "",
                selector: string(body, "identitySelector") ?? "",
                attribute: string(body, "identityAttribute"), identity: string(body, "expectedIdentity") ?? "") {
                return ["ok": false, "error": "Error: " + error]
            }
            return ["ok": true, "containerID": store.session(for: id)?.containerID.uuidString ?? ""]
        case "open":
            guard let tab = store.open(accountID: id, url: string(body, "url")) else {
                return ["ok": false, "error": "Error: account-session-unavailable-or-origin-mismatch"]
            }
            return ["ok": true, "tabID": tab.id.uuidString,
                    "index": TabSessionCoordinator.shared.activeTabManager?.tabs.firstIndex(where: { $0.id == tab.id }) ?? -1]
        case "unbind":
            store.unbind(id)
            return ["ok": true, "cookiesRetained": true]
        default:
            return ["ok": false, "error": "Error: unknown-session-operation"]
        }
    }
}
