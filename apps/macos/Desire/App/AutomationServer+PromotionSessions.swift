import Foundation

extension AutomationServer {
    static func promotionAccountManage(_ body: [String: Any]) -> [String: Any] {
        let manager = PromotionAccountManagementStore.shared
        let raw = string(body, "id")
        let id = raw.flatMap(UUID.init(uuidString:))
        if raw != nil && id == nil { return ["ok": false, "error": "Error: invalid-account-id"] }
        let op = string(body, "op") ?? "list"
        if op == "list" {
            return ["ok": true, "accounts": manager.filtered(query: string(body, "query") ?? "",
                platform: string(body, "platform") ?? "", includeInactive: body["includeInactive"] as? Bool ?? true).map { account -> [String: Any] in
                var row = promotionAccountJSON(account)
                row["revision"] = account.effectiveUpdatedAt.timeIntervalSince1970
                row["sessionBound"] = PromotionAccountSessionStore.shared.session(for: account.id) != nil
                return row
            }]
        }
        var error: String?
        switch op {
        case "save":
            guard let domain = OperationDomain(rawValue: string(body, "domain") ?? "media") else {
                return ["ok": false, "error": "Error: invalid-account-domain"]
            }
            error = manager.save(id: id, expectedRevision: (body["revision"] as? Double).map(Date.init(timeIntervalSince1970:)),
                domain: domain, platform: string(body, "platform") ?? "", handle: string(body, "handle") ?? "",
                url: string(body, "url") ?? "", note: string(body, "note") ?? "")
        case "active":
            guard let id, let active = body["active"] as? Bool else { return ["ok": false, "error": "Error: account-and-active-required"] }
            error = manager.setActive(id, active: active)
        case "remove", "unbind":
            guard let id, PromotionStore.shared.accounts.contains(where: { $0.id == id }) else { return ["ok": false, "error": "Error: account-not-found"] }
            if op == "remove" { manager.remove(id) } else { manager.unbind(id) }
        default: error = "unknown-account-management-operation"
        }
        if let error { return ["ok": false, "error": "Error: " + error] }
        return ["ok": true]
    }

    static func promotionAccountSessions() -> [String: Any] {
        let store = PromotionAccountSessionStore.shared
        return ["sessions": store.sessions.filter { binding in
            PromotionStore.shared.accounts.contains { $0.id == binding.accountID }
        }.map { binding -> [String: Any] in
            let context = AccountExecutionContextService.currentReceipt(accountID: binding.accountID)
            return ["accountID": binding.accountID.uuidString, "containerID": binding.containerID.uuidString,
             "composerURL": binding.composerURL, "identitySelector": binding.identitySelector,
             "identityAttribute": binding.identityAttribute ?? "", "expectedIdentity": binding.expectedIdentity,
             "containerAvailable": ContainerStore.shared.container(for: binding.containerID) != nil,
             "bindingHash": PromotionPublicationCore.bindingHash(binding),
             "verification": "not-checked", "deviceLocal": true,
             "contextMode": context?["mode"] as? String ?? "unavailable",
             "contextReceipt": context as Any? ?? NSNull()]
        }]
    }

    static func promotionAccountSessionAction(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = string(body, "accountID"), let id = UUID(uuidString: raw) else {
            return ["ok": false, "error": "Error: account-required"]
        }
        let store = PromotionAccountSessionStore.shared
        switch string(body, "op") ?? "" {
        case "setup":
            guard let account = PromotionStore.shared.accounts.first(where: { $0.id == id }) else { return ["ok": false, "error": "Error: account-not-found"] }
            let action = string(body, "action") ?? "status"
            guard ["status", "save", "open", "verify"].contains(action) else { return ["ok": false, "error": "Error: unknown-setup-action"] }
            let hash = string(body, "expectedBindingHash")
            let revision = body["expectedAccountRevision"] as? Double
            guard action == "status" || (hash != nil && revision != nil) else { return ["ok": false, "error": "Error: setup-guards-required"] }
            let setup = PromotionSessionSetupStore(account: account, bindingHash: hash, revision: revision)
            if let value = string(body, "composerURL") { setup.draft.composerURL = value }
            if let value = string(body, "identitySelector") { setup.draft.selector = value }
            if let value = string(body, "identityAttribute") { setup.draft.attribute = value }
            if let value = string(body, "expectedIdentity") { setup.draft.identity = value }
            var tab: Tab?
            var observation: PromotionIdentityObservation?
            switch action {
            case "save": _ = setup.save()
            case "open": tab = setup.open()
            case "verify": observation = await setup.verify()
            default: break
            }
            var result: [String: Any] = ["ok": setup.error == nil, "code": setup.code,
                "canUseSavedBinding": setup.canUseSavedBinding, "bindingHash": setup.bindingHash,
                "accountRevision": setup.revision, "error": setup.error.map { "Error: " + $0 } ?? ""]
            if let observation {
                let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .secondsSince1970
                if let data = try? encoder.encode(observation), let value = try? JSONSerialization.jsonObject(with: data) { result["observation"] = value }
                if let entry = PromotionIdentityHistoryStore.shared.latest(for: id) {
                    result["identityHistory"] = ["id": entry.id.uuidString,
                                                 "changeKind": entry.changeKind.rawValue]
                }
            }
            if let tab {
                result["tabID"] = tab.id.uuidString
                result["index"] = TabSessionCoordinator.shared.activeTabManager?.tabs.firstIndex(where: { $0.id == tab.id }) ?? -1
            }
            if let context = AccountExecutionContextService.currentReceipt(accountID: id) {
                result["contextMode"] = context["mode"] as? String ?? ""
                result["contextReceipt"] = context
            }
            return result
        case "verify":
            let value = await PromotionIdentityStore.shared.verify(id)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            let data = (try? encoder.encode(value)) ?? Data()
            let observation = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            var response: [String: Any] = ["ok": value.identityMatched, "observation": observation,
                    "error": value.identityMatched ? "" : "Error: " + value.code]
            if let entry = PromotionIdentityHistoryStore.shared.latest(for: id) {
                response["identityHistory"] = ["id": entry.id.uuidString,
                                               "changeKind": entry.changeKind.rawValue]
            }
            if let context = AccountExecutionContextService.currentReceipt(accountID: id) {
                response["contextMode"] = context["mode"] as? String ?? ""
                response["contextReceipt"] = context
            }
            return response
        case "bind":
            if let error = store.bind(accountID: id, composerURL: string(body, "composerURL") ?? "",
                selector: string(body, "identitySelector") ?? "",
                attribute: string(body, "identityAttribute"), identity: string(body, "expectedIdentity") ?? "",
                expectedBindingHash: string(body, "expectedBindingHash"), expectedAccountRevision: body["expectedAccountRevision"] as? Double) {
                return ["ok": false, "error": "Error: " + error]
            }
            return ["ok": true, "containerID": store.session(for: id)?.containerID.uuidString ?? ""]
        case "open":
            switch AccountExecutionContextService.openScopedTab(
                accountID: id, url: string(body, "url"), reason: "bridge-session-open") {
            case .failure(let failure):
                return ["ok": false, "error": "Error: " + failure.code,
                        "code": failure.code, "contextMode": "account"]
            case .success(let scoped):
                let tab = scoped.tab
                let receipt = AccountExecutionContextService.receiptJSON(for: scoped.context)
                return ["ok": true, "tabID": tab.id.uuidString,
                        "index": TabSessionCoordinator.shared.activeTabManager?.tabs.firstIndex(where: { $0.id == tab.id }) ?? -1,
                        "contextMode": scoped.context.mode.rawValue,
                        "contextReceipt": receipt]
            }
        case "unbind":
            store.unbind(id)
            return ["ok": true, "cookiesRetained": true]
        default:
            return ["ok": false, "error": "Error: unknown-session-operation"]
        }
    }
}

extension AutomationServer {
    static func promotionIdentityHistory(_ query: [String: String]) -> [String: Any] {
        let store = PromotionIdentityHistoryStore.shared
        let requestedLimit = Int(query["limit"] ?? "") ?? 50
        let limit = max(1, min(requestedLimit, PromotionIdentityHistoryCore.maxTotalEntries))
        let accountID: UUID?
        if let raw = query["account"], !raw.isEmpty {
            guard let parsed = UUID(uuidString: raw) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            guard PromotionStore.shared.accounts.contains(where: { $0.id == parsed }) else {
                return ["ok": false, "code": "account-not-found", "error": "Error: account-not-found"]
            }
            accountID = parsed
        } else {
            accountID = nil
        }
        let current = PromotionAccountSessionStore.shared
        let all = accountID.map { store.entries(for: $0, limit: limit) }
            ?? Array(store.entries.prefix(limit))
        let formatter = ISO8601DateFormatter()
        let rows: [[String: Any]] = all.map { entry in
            let binding = accountID == entry.accountID
                ? current.session(for: entry.accountID).map(PromotionPublicationCore.bindingHash)
                : current.session(for: entry.accountID).map(PromotionPublicationCore.bindingHash)
            var row: [String: Any] = [
                "id": entry.id.uuidString,
                "accountID": entry.accountID.uuidString,
                "bindingHash": entry.bindingHash,
                "origin": entry.origin,
                "checkedAt": entry.checkedAt.timeIntervalSince1970,
                "checkedAtISO": formatter.string(from: entry.checkedAt),
                "identityMatched": entry.identityMatched,
                "source": entry.source,
                "code": entry.code,
                "changeKind": entry.changeKind.rawValue,
                "currentBinding": binding == entry.bindingHash,
            ]
            if let stableID = entry.stableID { row["stableID"] = stableID }
            return row
        }
        var out: [String: Any] = ["ok": true, "count": rows.count, "entries": rows]
        if let accountID { out["account"] = accountID.uuidString }
        if let warning = store.loadWarning { out["warning"] = warning }
        return out
    }

    static func promotionIdentityHistoryClear(_ body: [String: Any]) -> [String: Any] {
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "code": "confirm-required", "error": "Error: confirm-required"]
        }
        let accountID: UUID?
        if let raw = string(body, "account"), !raw.isEmpty {
            guard let parsed = UUID(uuidString: raw) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            guard PromotionStore.shared.accounts.contains(where: { $0.id == parsed }) else {
                return ["ok": false, "code": "account-not-found", "error": "Error: account-not-found"]
            }
            accountID = parsed
        } else {
            accountID = nil
        }
        let removed = PromotionIdentityHistoryStore.shared.clear(accountID: accountID)
        let remaining = PromotionIdentityHistoryStore.shared.entries.count
        return ["ok": true, "removed": removed, "remaining": remaining]
    }
}
