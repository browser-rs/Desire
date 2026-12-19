import Foundation

/// 待跑队列 debug/自动化取证桥（v0.9.36 W-04）：只用于封闭实例测试，
/// 不暴露 prompt 正文，不新造生产执行路径。
extension AutomationServer {
    static func residentQueuePayload() -> [String: Any] {
        let store = ResidentQueueStore.shared
        let keys = store.entries.map {
            ResidentQueueDedupeCore.EntryKey(id: $0.id, sourceKey: $0.sourceKey,
                                             dedupeKey: $0.dedupeKey)
        }
        return ["ok": true, "count": store.entries.count,
                "cap": ResidentQueueControlCore.cap,
                "paused": store.isPaused,
                "pausedSources": store.pausedSources.sorted(),
                "perSourceCap": ResidentQueueDedupeCore.perSourcePendingCap,
                "sourceCounts": ResidentQueueDedupeCore.countsBySource(keys),
                "items": store.statusRows()]
    }

    static func residentQueuePause(_ body: [String: Any]) -> [String: Any] {
        guard let paused = body["paused"] as? Bool else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        ResidentQueueStore.shared.setPaused(paused)
        return ["ok": true, "paused": ResidentQueueStore.shared.isPaused]
    }

    static func residentQueueReorder(_ body: [String: Any]) -> [String: Any] {
        guard let rawID = string(body, "id"), let id = UUID(uuidString: rawID),
              let rawDirection = string(body, "direction"),
              let direction = ResidentQueueOrderCore.MoveDirection(rawValue: rawDirection.lowercased()) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let store = ResidentQueueStore.shared
        switch store.reorder(id: id, direction: direction) {
        case .success:
            var out = residentQueuePayload()
            out["id"] = id.uuidString
            out["direction"] = direction.rawValue
            return out
        case .failure(let error):
            return ["ok": false, "code": error.rawValue,
                    "error": "Error: \(error.rawValue)"]
        }
    }

    static func residentQueueCancel(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let store = ResidentQueueStore.shared
        let hadClaim = store.claim(for: id) != nil
        switch store.cancel(id) {
        case .success:
            return ["ok": true, "id": id.uuidString, "state": "cancelled",
                    "claimCleared": hadClaim]
        case .failure(let error):
            return ["ok": false, "code": error.rawValue,
                    "error": "Error: \(error.rawValue)"]
        }
    }

    static func residentQueueDebug(_ body: [String: Any]) -> [String: Any] {
        let store = ResidentQueueStore.shared
        let action = (string(body, "action") ?? "status").lowercased()
        func status() -> [String: Any] {
            ["ok": true, "bootID": ResidentJobStore.shared.bootID,
             "paused": store.isPaused,
             "queue": store.statusRows()]
        }
        guard action != "status" else { return status() }
        if action == "clear" {
            store.clear()
            return status()
        }
        guard let rawID = string(body, "id"), let id = UUID(uuidString: rawID) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        switch action {
        case "writeclaim":
            guard let stateRaw = string(body, "state"),
                  let state = ResidentQueueTakeoverCore.EntryState(rawValue: stateRaw.lowercased()) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            let now = Date()
            let age = max(0, (body["ageSeconds"] as? Double) ?? 0)
            let owner = Int32((body["ownerPID"] as? Int) ?? 99999)
            let boot = string(body, "bootID") ?? "old-boot"
            let token = string(body, "token") ?? UUID().uuidString
            let claim = ResidentQueueTakeoverCore.Claim(
                entryID: id, ownerPID: owner, bootID: boot, token: token, state: state,
                claimedAt: now.addingTimeInterval(-age),
                heartbeatAt: now.addingTimeInterval(-age))
            store.debugWriteClaim(claim)
            return status()
        case "claim":
            let owner = Int32((body["ownerPID"] as? Int) ?? Int(ResidentJobStore.shared.ownerPID))
            let boot = string(body, "bootID") ?? ResidentJobStore.shared.bootID
            let claim = store.claimEntry(id, ownerPID: owner, bootID: boot,
                                         now: Date())
            var out: [String: Any] = ["ok": claim != nil, "queue": store.statusRows()]
            if let claim { out["claim"] = claim.bridgeJSON }
            else { out["code"] = "claim-busy" }
            return out
        case "markrunning":
            let owner = Int32((body["ownerPID"] as? Int) ?? Int(ResidentJobStore.shared.ownerPID))
            let boot = string(body, "bootID") ?? ResidentJobStore.shared.bootID
            let ok = store.markRunning(id, ownerPID: owner, bootID: boot)
            var out = status()
            out["ok"] = ok
            return out
        case "complete":
            let owner = Int32((body["ownerPID"] as? Int) ?? Int(ResidentJobStore.shared.ownerPID))
            let boot = string(body, "bootID") ?? ResidentJobStore.shared.bootID
            let ok = store.complete(id, ownerPID: owner, bootID: boot)
            var out = status()
            out["ok"] = ok
            return out
        case "release":
            let owner = Int32((body["ownerPID"] as? Int) ?? Int(ResidentJobStore.shared.ownerPID))
            let boot = string(body, "bootID") ?? ResidentJobStore.shared.bootID
            store.releaseClaim(id, ownerPID: owner, bootID: boot)
            return status()
        default:
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
    }
    static func residentQueueSourcePause(_ body: [String: Any]) -> [String: Any] {
        guard let source = string(body, "sourceKey"), !source.isEmpty,
              let paused = body["paused"] as? Bool else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        switch ResidentQueueStore.shared.setSourcePaused(source, paused: paused) {
        case .failure(let error):
            return ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
        case .success:
            let normalized = ResidentQueueSourceControlCore.normalized(source) ?? source
            return ["ok": true, "sourceKey": normalized, "paused": paused,
                    "pausedSources": ResidentQueueStore.shared.pausedSources.sorted()]
        }
    }

    static func residentQueueSourceCancel(_ body: [String: Any]) -> [String: Any] {
        guard let source = string(body, "sourceKey"), !source.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard (body["confirm"] as? Bool) == true else {
            return ["ok": false, "code": "confirm-required", "error": "Error: confirm-required"]
        }
        switch ResidentQueueStore.shared.cancelPending(sourceKey: source, confirm: true) {
        case .failure(let error):
            return ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
        case .success(let result):
            return ["ok": true, "sourceKey": result.sourceKey, "removed": result.removed,
                    "skippedRunning": result.skippedRunning,
                    "skippedActive": result.skippedActive,
                    "remainingForSource": result.remainingForSource,
                    "queue": ResidentQueueStore.shared.statusRows()]
        }
    }

}
