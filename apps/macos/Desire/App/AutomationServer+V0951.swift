import Foundation

/// v0.9.51 新功能桥端点（集中扩展，避免改主 dispatch 大块）。
extension AutomationServer {
    static func v0951Endpoint(method: String, path: String, query: [String: String],
                              body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("GET", "/conversations/search/hits"):
            return await conversationSearchHits(query: query)
        case ("POST", "/webapps/pack/export"):
            return webAppPackExport(body: body)
        case ("POST", "/webapps/pack/preview"):
            return webAppPackPreview(body: body)
        case ("POST", "/webapps/pack/apply"):
            return webAppPackApply(body: body)
        case ("POST", "/webapps/pack/undo"):
            return webAppPackUndo()
        case ("GET", "/agent/task-pages"):
            return taskPagesSnapshot(query: query)
        case ("POST", "/agent/task-pages/takeover"):
            return taskPagesTakeover(body: body)
        case ("POST", "/agent/task-pages/handback"):
            return taskPagesHandback(body: body)
        case ("POST", "/agent/task-pages/keep"):
            return taskPagesKeep(body: body)
        case ("POST", "/agent/task-pages/finish"):
            return taskPagesFinish(body: body)
        case ("GET", "/agent/tasks/dst-report"):
            return scheduleDSTReport(query: query)
        case ("POST", "/video/look-library/pack/export"):
            return videoLookLibraryPackExport(body: body)
        case ("POST", "/video/look-library/pack/preview"):
            return videoLookLibraryPackPreview(body: body)
        case ("POST", "/video/look-library/pack/apply"):
            return videoLookLibraryPackApply(body: body)
        case ("POST", "/video/look-library/pack/undo"):
            return videoLookLibraryPackUndo()
        case ("POST", "/image/batch-watermark/override"):
            return imageBatchWatermarkOverride(body: body)
        case ("POST", "/image/batch-watermark/override/clear"):
            return imageBatchWatermarkOverrideClear(body: body)
        case ("POST", "/image/batch-watermark/base-operation"):
            return imageBatchWatermarkBaseOperation(body: body)
        case ("POST", "/promotion/calendar/ics/import/preview"):
            return promotionICSImportPreview(body: body)
        case ("POST", "/promotion/calendar/ics/import/apply"):
            return promotionICSImportApply(body: body)
        case ("GET", "/promotion/calendar/external"):
            return promotionExternalLayer()
        case ("POST", "/promotion/calendar/external/clear"):
            return promotionExternalClear(body: body)
        case ("POST", "/diag/webapp-pack/reset"):
            #if DEBUG
            WebAppPackService.resetForTesting()
            return ["ok": true]
            #else
            return nil
            #endif
        case ("POST", "/diag/video-look-library-pack/reset"):
            #if DEBUG
            VideoLookLibraryPackService.resetForTesting()
            return ["ok": true]
            #else
            return nil
            #endif
        case ("POST", "/diag/promotion-ics-import/reset"):
            #if DEBUG
            PromotionCalendarICSImportService.resetForTesting()
            return ["ok": true]
            #else
            return nil
            #endif
        default:
            return nil
        }
    }

    // MARK: - Helpers

    private static func v0951Str(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        return nil
    }

    private static func v0951Int(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func v0951Bool(_ raw: Any?) -> Bool {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String {
            let v = s.lowercased()
            return v == "1" || v == "true" || v == "yes"
        }
        return false
    }

    private static func v0951UUID(_ raw: Any?) -> UUID? {
        guard let s = raw as? String else { return nil }
        return UUID(uuidString: s)
    }

    private static func v0951Error(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func v0951ExpandedPath(_ raw: String) -> String {
        (raw as NSString).expandingTildeInPath
    }

    // MARK: - A-22

    private static func conversationSearchHits(query: [String: String]) async -> [String: Any] {
        let q = query["q"] ?? query["query"] ?? ""
        let limit = max(1, min(60, v0951Int(query["limit"]) ?? 30))
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let result = await AgentConversationSearchService.search(query: q, store: store, limit: limit)
        switch result {
        case .success(let outcome):
            return AgentConversationSearchService.payload(outcome)
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    // MARK: - B-24

    private static func webAppPackExport(body: [String: Any]) -> [String: Any] {
        guard let path = v0951Str(body["path"]), !path.isEmpty else { return v0951Error("invalid-input") }
        let overwrite = v0951Bool(body["overwrite"])
        switch WebAppPackService.export(to: URL(fileURLWithPath: v0951ExpandedPath(path)), overwrite: overwrite) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.path, "count": receipt.count,
                    "bytes": receipt.bytes, "sha256": receipt.sha256]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func webAppPackPlanPayload(_ plan: WebAppPackCore.Plan) -> [String: Any] {
        [
            "planID": plan.planID.uuidString,
            "packHash": plan.packHash,
            "storeFingerprint": plan.storeFingerprint,
            "orderWillChange": plan.orderWillChange,
            "warnings": plan.warnings,
            "counts": [
                "new": plan.counts.new, "unchanged": plan.counts.unchanged,
                "conflict": plan.counts.conflict, "invalid": plan.counts.invalid,
            ],
            "entries": plan.entries.map { entry -> [String: Any] in
                var d: [String: Any] = [
                    "index": entry.index, "name": entry.name, "startURL": entry.startURL,
                    "status": entry.status.rawValue, "differences": entry.differences,
                ]
                if let code = entry.code { d["code"] = code }
                if let id = entry.existingAppID { d["existingAppID"] = id.uuidString }
                if let name = entry.existingName { d["existingName"] = name }
                return d
            },
        ]
    }

    private static func webAppPackPreview(body: [String: Any]) -> [String: Any] {
        guard let path = v0951Str(body["path"]), !path.isEmpty else { return v0951Error("invalid-input") }
        switch WebAppPackService.preview(packURL: URL(fileURLWithPath: v0951ExpandedPath(path))) {
        case .success(let plan):
            var out = webAppPackPlanPayload(plan)
            out["ok"] = true
            return out
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func webAppPackApply(body: [String: Any]) -> [String: Any] {
        guard let planID = v0951UUID(body["planID"]) else { return v0951Error("invalid-input") }
        let confirm = v0951Bool(body["confirm"])
        var resolutions: [Int: String] = [:]
        if let raw = body["resolutions"] as? [[String: Any]] {
            for row in raw {
                guard let index = v0951Int(row["index"]), let action = v0951Str(row["action"]) else {
                    return v0951Error("invalid-resolution")
                }
                resolutions[index] = action
            }
        }
        let expectedHash = v0951Str(body["expectedPackHash"])
        switch WebAppPackService.apply(planID: planID, confirm: confirm,
                                       resolutions: resolutions, expectedPackHash: expectedHash) {
        case .success(let receipt):
            return ["ok": true, "added": receipt.added, "replaced": receipt.replaced,
                    "skipped": receipt.skipped, "unchanged": receipt.unchanged,
                    "invalid": receipt.invalid, "undoAvailable": receipt.undoAvailable]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func webAppPackUndo() -> [String: Any] {
        switch WebAppPackService.undo() {
        case .success(let receipt):
            return ["ok": true, "restored": receipt.restored, "count": receipt.count]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    // MARK: - F-21

    private static func taskPagesStore() -> ConversationStore {
        AppState.live?.conversationStore
            ?? AgentScheduler.shared.deliveryTarget?.conversationStore
            ?? ConversationStore()
    }

    private static func taskPagesEntryPayload(_ entry: TaskPageLedgerCore.Entry,
                                              titles: [UUID: String]) -> [String: Any] {
        var d: [String: Any] = [
            "tabID": entry.tabID.uuidString,
            "title": titles[entry.tabID] ?? "",
            "owner": entry.owner.rawValue,
            "state": entry.state.rawValue,
            "openedByAgent": entry.openedByAgent,
            "keepOnFinish": entry.keepOnFinish,
            "userTouched": entry.userTouched,
            "needsReobserve": entry.needsReobserve,
            "lastActor": entry.lastActor.rawValue,
        ]
        if let url = entry.lastURL { d["url"] = url }
        return d
    }

    private static func taskPagesPayload(_ ledger: TaskPageLedgerCore.Ledger) -> [String: Any] {
        let refs = TaskPageLedgerService.shared.allLiveTabRefs()
        let titles = Dictionary(uniqueKeysWithValues: refs.map { ($0.id, $0.title) })
        return [
            "ok": true,
            "conversationId": ledger.conversationID.uuidString,
            "entries": ledger.entries.map { taskPagesEntryPayload($0, titles: titles) },
            "counts": [
                "total": ledger.entries.count,
                "agentOpened": ledger.entries.filter { $0.openedByAgent }.count,
                "takeover": ledger.entries.filter { $0.state == .userTakeover }.count,
                "needsReobserve": ledger.entries.filter(\.needsReobserve).count,
                "finished": ledger.entries.filter { $0.state == .finished }.count,
                "orphaned": ledger.entries.filter { $0.state == .orphaned }.count,
            ],
        ]
    }

    private static func taskPagesConversationID(_ raw: Any?) -> UUID? {
        v0951UUID(raw) ?? AgentScheduler.shared.deliveryTarget?.conversationId
    }

    private static func taskPagesSnapshot(query: [String: String]) -> [String: Any] {
        guard let cid = taskPagesConversationID(query["conversationId"] ?? query["conversation"]) else {
            return v0951Error("conversation-not-found")
        }
        let store = taskPagesStore()
        guard store.conversation(for: cid) != nil else { return v0951Error("conversation-not-found") }
        let ledger = TaskPageLedgerService.shared.snapshot(conversationID: cid, store: store)
        return taskPagesPayload(ledger)
    }

    private static func taskPagesTakeover(body: [String: Any]) -> [String: Any] {
        guard let cid = taskPagesConversationID(body["conversationId"] ?? body["conversation"]),
              let tabID = v0951UUID(body["tabID"]) else { return v0951Error("invalid-input") }
        let store = taskPagesStore()
        guard store.conversation(for: cid) != nil else { return v0951Error("conversation-not-found") }
        switch TaskPageLedgerService.shared.takeOver(conversationID: cid, store: store, tabID: tabID) {
        case .success(let ledger): return taskPagesPayload(ledger)
        case .failure(let failure): return v0951Error(failure.code)
        }
    }

    private static func taskPagesHandback(body: [String: Any]) -> [String: Any] {
        guard let cid = taskPagesConversationID(body["conversationId"] ?? body["conversation"]),
              let tabID = v0951UUID(body["tabID"]) else { return v0951Error("invalid-input") }
        let store = taskPagesStore()
        guard store.conversation(for: cid) != nil else { return v0951Error("conversation-not-found") }
        switch TaskPageLedgerService.shared.handBack(conversationID: cid, store: store, tabID: tabID) {
        case .success(let ledger): return taskPagesPayload(ledger)
        case .failure(let failure): return v0951Error(failure.code)
        }
    }

    private static func taskPagesKeep(body: [String: Any]) -> [String: Any] {
        guard let cid = taskPagesConversationID(body["conversationId"] ?? body["conversation"]),
              let tabID = v0951UUID(body["tabID"]) else { return v0951Error("invalid-input") }
        let keep = v0951Bool(body["keep"])
        let store = taskPagesStore()
        guard store.conversation(for: cid) != nil else { return v0951Error("conversation-not-found") }
        switch TaskPageLedgerService.shared.markKept(conversationID: cid, store: store, tabID: tabID, keep: keep) {
        case .success(let ledger): return taskPagesPayload(ledger)
        case .failure(let failure): return v0951Error(failure.code)
        }
    }

    private static func taskPagesFinishPlanPayload(_ plan: TaskPageLedgerCore.FinishPlan,
                                                   dryRun: Bool) -> [String: Any] {
        let refs = TaskPageLedgerService.shared.allLiveTabRefs()
        let titles = Dictionary(uniqueKeysWithValues: refs.map { ($0.id, $0.title) })
        return [
            "ok": true,
            "dryRun": dryRun,
            "planID": plan.planID.uuidString,
            "signature": plan.signature,
            "closeCount": plan.closeIDs.count,
            "keepCount": plan.keepIDs.count,
            "items": plan.items.map { item -> [String: Any] in
                ["tabID": item.tabID.uuidString, "title": item.title,
                 "action": item.action.rawValue, "reason": item.reason]
            },
            "titles": Dictionary(uniqueKeysWithValues: titles.map { ($0.key.uuidString, $0.value) }),
        ]
    }

    private static func taskPagesFinish(body: [String: Any]) -> [String: Any] {
        guard let cid = taskPagesConversationID(body["conversationId"] ?? body["conversation"]) else {
            return v0951Error("conversation-not-found")
        }
        let store = taskPagesStore()
        guard store.conversation(for: cid) != nil else { return v0951Error("conversation-not-found") }
        var keep: Set<UUID> = []
        if let raw = body["keep"] as? [String] {
            for s in raw {
                guard let id = UUID(uuidString: s) else { return v0951Error("invalid-input") }
                keep.insert(id)
            }
        }
        let confirm = v0951Bool(body["confirm"])
        if !confirm {
            let plan = TaskPageLedgerService.shared.finishPlan(conversationID: cid, store: store, keep: keep)
            return taskPagesFinishPlanPayload(plan, dryRun: true)
        }
        guard let planID = v0951UUID(body["planID"]) else { return v0951Error("finish-confirm-required") }
        switch TaskPageLedgerService.shared.executeFinish(conversationID: cid, store: store,
                                                          planID: planID,
                                                          keep: body["keep"] == nil ? nil : keep,
                                                          confirm: true) {
        case .success(let receipt):
            return ["ok": true, "dryRun": false,
                    "planID": receipt.plan.planID.uuidString,
                    "closed": receipt.closedIDs.map(\.uuidString),
                    "kept": receipt.keptIDs.map(\.uuidString),
                    "failed": receipt.failed.map { ["tabID": $0.tabID.uuidString, "reason": $0.reason] }]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    // MARK: - W-23

    private static func scheduleDSTReport(query: [String: String]) -> [String: Any] {
        let days = query["days"].flatMap { Int($0) } ?? ScheduleDSTCore.defaultWindowDays
        let only = (query["onlyRisks"] ?? "").lowercased()
        let onlyFlag = only == "1" || only == "true" || only == "yes"
        let now = Date()
        if let raw = query["taskID"] ?? query["id"], !raw.isEmpty {
            guard let id = UUID(uuidString: raw),
                  let task = AgentScheduler.shared.tasks.first(where: { $0.id == id }) else {
                return v0951Error("task-not-found")
            }
            switch ScheduleDSTService.report(for: task, days: days, now: now) {
            case .failure(let failure):
                return v0951Error(failure.code)
            case .success(let report):
                let item = ScheduleDSTService.TaskReport(taskID: task.id, name: task.name,
                                                         enabled: task.isEnabled,
                                                         timeZone: task.timeZone, report: report)
                return ["ok": true,
                        "generatedAt": ISO8601DateFormatter().string(from: now),
                        "windowDays": days,
                        "truncated": false,
                        "tasks": [ScheduleDSTService.taskPayload(item)]]
            }
        }
        let result = ScheduleDSTService.reportAll(days: days, onlyRisks: onlyFlag, now: now)
        if result.invalidDays { return v0951Error("invalid-days") }
        return ["ok": true,
                "generatedAt": ISO8601DateFormatter().string(from: now),
                "windowDays": days,
                "truncated": result.truncated,
                "tasks": result.tasks.map(ScheduleDSTService.taskPayload)]
    }

    // MARK: - V-23

    private static func videoLookLibraryPackPreviewPayload(_ preview: VideoLookLibraryPackCore.Preview) -> [String: Any] {
        [
            "ok": true,
            "planID": preview.planID.uuidString,
            "packHash": preview.packHash,
            "libraryFingerprint": preview.libraryFingerprint,
            "capacityRemaining": preview.capacityRemaining,
            "canApply": preview.canApply,
            "counts": [
                "new": preview.counts.new, "identical": preview.counts.identical,
                "conflict": preview.counts.conflict, "invalid": preview.counts.invalid,
            ],
            "entries": preview.entries.map { entry -> [String: Any] in
                var d: [String: Any] = ["index": entry.index, "name": entry.name,
                                        "status": entry.status.rawValue]
                if let code = entry.code { d["code"] = code }
                if let existing = entry.existingLookName { d["existingLookName"] = existing }
                if let sha = entry.lutSHA256 { d["lutSHA256"] = sha }
                return d
            },
        ]
    }

    private static func videoLookLibraryPackExport(body: [String: Any]) -> [String: Any] {
        guard let parent = v0951Str(body["parent"]), !parent.isEmpty else { return v0951Error("invalid-input") }
        let overwrite = v0951Bool(body["overwrite"])
        switch VideoLookLibraryPackService.export(toParent: URL(fileURLWithPath: v0951ExpandedPath(parent)),
                                                   overwrite: overwrite) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.path, "lookCount": receipt.lookCount,
                    "lutCount": receipt.lutCount, "packHash": receipt.packHash,
                    "bytes": receipt.bytes]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func videoLookLibraryPackPreview(body: [String: Any]) -> [String: Any] {
        guard let raw = v0951Str(body["packURL"]) ?? v0951Str(body["path"]), !raw.isEmpty else {
            return v0951Error("invalid-input")
        }
        switch VideoLookLibraryPackService.preview(packURL: URL(fileURLWithPath: v0951ExpandedPath(raw))) {
        case .success(let preview):
            return videoLookLibraryPackPreviewPayload(preview)
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func videoLookLibraryPackApply(body: [String: Any]) -> [String: Any] {
        guard let planID = v0951UUID(body["planID"]) else { return v0951Error("invalid-input") }
        let confirm = v0951Bool(body["confirm"])
        let confirmReplace = v0951Bool(body["confirmReplace"])
        var resolutions: [Int: String] = [:]
        if let raw = body["resolutions"] as? [[String: Any]] {
            for row in raw {
                guard let index = v0951Int(row["index"]), let action = v0951Str(row["action"]) else {
                    return v0951Error("invalid-resolution")
                }
                resolutions[index] = action
            }
        }
        switch VideoLookLibraryPackService.apply(planID: planID, confirm: confirm,
                                                 confirmReplace: confirmReplace,
                                                 resolutions: resolutions,
                                                 expectedPackHash: v0951Str(body["expectedPackHash"])) {
        case .success(let receipt):
            return ["ok": true, "added": receipt.added, "renamed": receipt.renamed,
                    "replaced": receipt.replaced, "skipped": receipt.skipped,
                    "identical": receipt.identical, "invalid": receipt.invalid,
                    "undoAvailable": receipt.undoAvailable]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func videoLookLibraryPackUndo() -> [String: Any] {
        switch VideoLookLibraryPackService.undo() {
        case .success(let receipt):
            return ["ok": true, "restored": receipt.restored,
                    "removedLutFiles": receipt.removedLutFiles]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    // MARK: - I-22

    private static func decodeWatermarkParams(_ raw: Any?) -> ImageWatermarkParams? {
        guard let raw, JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let params = try? JSONDecoder().decode(ImageWatermarkParams.self, from: data) else {
            return nil
        }
        return params
    }

    private static func imageBatchWatermarkOverride(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0951UUID(body["jobID"]), let itemID = v0951UUID(body["itemID"]) else {
            return v0951Error("invalid-input")
        }
        let rawParams = body["params"]
        let params: ImageWatermarkParams?
        if rawParams == nil || rawParams is NSNull {
            params = nil
        } else if let decoded = decodeWatermarkParams(rawParams) {
            params = decoded
        } else {
            return v0951Error("invalid-input")
        }
        switch ImageBatchWatermarkStore.shared.setOverride(jobID: jobID, itemID: itemID, params: params) {
        case .success:
            return ["ok": true, "itemID": itemID.uuidString,
                    "override": params != nil,
                    "effectiveSource": params != nil ? "custom" : "batch"]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func imageBatchWatermarkOverrideClear(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0951UUID(body["jobID"]) else { return v0951Error("invalid-input") }
        if let itemID = v0951UUID(body["itemID"]) {
            switch ImageBatchWatermarkStore.shared.clearOverride(jobID: jobID, itemID: itemID) {
            case .success: return ["ok": true, "cleared": 1]
            case .failure(let failure): return v0951Error(failure.code)
            }
        }
        switch ImageBatchWatermarkStore.shared.clearAllOverrides(jobID: jobID) {
        case .success(let count): return ["ok": true, "cleared": count]
        case .failure(let failure): return v0951Error(failure.code)
        }
    }

    private static func imageBatchWatermarkBaseOperation(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0951UUID(body["jobID"]),
              let params = decodeWatermarkParams(body["params"]) else {
            return v0951Error("invalid-input")
        }
        switch ImageBatchWatermarkStore.shared.updateBaseOperation(jobID: jobID, params: params) {
        case .success(let affected):
            return ["ok": true, "affectedCount": affected]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    // MARK: - P-23

    private static func promotionICSImportPreview(body: [String: Any]) -> [String: Any] {
        guard let path = v0951Str(body["path"]), !path.isEmpty else { return v0951Error("invalid-input") }
        switch PromotionCalendarICSImportService.preview(path: path) {
        case .success(let report):
            var out = PromotionCalendarICSImportCore.reportPayload(report)
            out["ok"] = true
            return out
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func promotionICSImportApply(body: [String: Any]) -> [String: Any] {
        guard let path = v0951Str(body["path"]), !path.isEmpty else { return v0951Error("invalid-input") }
        let confirm = v0951Bool(body["confirm"])
        switch PromotionCalendarICSImportService.applyExternalLayer(path: path, confirm: confirm) {
        case .success(let receipt):
            return ["ok": true, "imported": receipt.imported, "scope": "external-layer",
                    "layer": [
                        "sourceName": receipt.layer.sourceName,
                        "sourceSHA256": receipt.layer.sourceSHA256,
                        "importedAt": ISO8601DateFormatter().string(from: receipt.layer.importedAt),
                        "eventCount": receipt.layer.events.count,
                    ]]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    private static func promotionExternalLayerPayload(_ layer: PromotionCalendarICSImportCore.ExternalLayer) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        return [
            "schema": layer.schema,
            "sourceName": layer.sourceName,
            "sourceSHA256": layer.sourceSHA256,
            "importedAt": iso.string(from: layer.importedAt),
            "events": layer.events.map { event -> [String: Any] in
                var d: [String: Any] = [
                    "uid": event.uid, "summary": event.summary,
                    "location": event.location, "notes": event.notes,
                    "start": iso.string(from: event.start), "end": iso.string(from: event.end),
                    "isAllDay": event.isAllDay, "floating": event.floating,
                ]
                if let tz = event.timeZoneID { d["timeZoneID"] = tz }
                return d
            },
        ]
    }

    private static func promotionExternalLayer() -> [String: Any] {
        guard let layer = PromotionCalendarICSImportService.externalLayer() else {
            return ["ok": true, "layer": NSNull()]
        }
        return ["ok": true, "layer": promotionExternalLayerPayload(layer)]
    }

    private static func promotionExternalClear(body: [String: Any]) -> [String: Any] {
        let confirm = v0951Bool(body["confirm"])
        switch PromotionCalendarICSImportService.clearExternalLayer(confirm: confirm) {
        case .success(let cleared):
            return ["ok": true, "cleared": cleared]
        case .failure(let failure):
            return v0951Error(failure.code)
        }
    }

    // MARK: - Catalog

    static func v0951EndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        func ep(_ method: String, _ path: String, _ description: String,
                params: [String] = [], example: String) {
            var entry: [String: Any] = ["method": method, "path": path,
                                        "description": description, "params": params,
                                        "example": example]
            entry["version"] = "v0.9.51"
            eps.append(entry)
        }
        ep("GET", "/conversations/search/hits",
           "Sidebar full-text search with message-level hits/snippets/archive flags (v0.9.51 A-22; read-only)",
           params: ["q:string", "limit?:int (1-60)"], example: "…/conversations/search/hits?q=meeting&limit=20")
        ep("POST", "/webapps/pack/export",
           "Export Web Apps configuration as a .desirewebapps pack (v0.9.51 B-24; no cookies/site data/history/launchers)",
           params: ["path:string", "overwrite?:bool"], example: #"-d '{"path":"/tmp/WebApps.desirewebapps"}'"#)
        ep("POST", "/webapps/pack/preview",
           "Preview a Web Apps configuration pack: new/unchanged/conflict/invalid, zero writes (v0.9.51 B-24)",
           params: ["path:string"], example: #"-d '{"path":"/tmp/WebApps.desirewebapps"}'"#)
        ep("POST", "/webapps/pack/apply",
           "Apply a previewed Web Apps pack with per-conflict skip/replace resolutions (v0.9.51 B-24; confirm+stale checks, one-step undo)",
           params: ["planID:uuid", "confirm:true", "resolutions?:[{index:int,action:skip|replace}]", "expectedPackHash?:string"],
           example: #"-d '{"planID":"<uuid>","confirm":true,"resolutions":[{"index":0,"action":"replace"}]}'"#)
        ep("POST", "/webapps/pack/undo",
           "Undo the last applied Web Apps configuration import (v0.9.51 B-24; config only, never deletes site data)",
           example: "-d '{}'")
        ep("GET", "/agent/task-pages",
           "Read a conversation's task page ownership ledger (v0.9.51 F-21; marks non-live tabs orphaned)",
           params: ["conversationId?:uuid"], example: "…/agent/task-pages?conversationId=<uuid>")
        ep("POST", "/agent/task-pages/takeover",
           "User explicitly takes over a task page (v0.9.51 F-21; blocks Agent mutating tools until handback)",
           params: ["conversationId:uuid", "tabID:uuid"], example: #"-d '{"conversationId":"<uuid>","tabID":"<uuid>"}'"#)
        ep("POST", "/agent/task-pages/handback",
           "Hand a taken-over page back to the Agent (v0.9.51 F-21; invalidates refs/requires re-observation)",
           params: ["conversationId:uuid", "tabID:uuid"], example: #"-d '{"conversationId":"<uuid>","tabID":"<uuid>"}'"#)
        ep("POST", "/agent/task-pages/keep",
           "Set keepOnFinish for a tracked task page (v0.9.51 F-21)",
           params: ["conversationId:uuid", "tabID:uuid", "keep:bool"], example: #"-d '{"conversationId":"<uuid>","tabID":"<uuid>","keep":true}'"#)
        ep("POST", "/agent/task-pages/finish",
           "Plan or execute task page finish (v0.9.51 F-21): without confirm returns dry-run close/keep plan; with confirm+planID closes only agent-opened untouched pages; user pages never close",
           params: ["conversationId:uuid", "keep?:[uuid]", "confirm?:bool", "planID?:uuid"],
           example: #"-d '{"conversationId":"<uuid>","keep":["<tab>"],"confirm":true,"planID":"<plan>"}'"#)
        ep("GET", "/agent/tasks/dst-report",
           "Read-only DST gap/overlap risk report for scheduled tasks (v0.9.51 W-23; never modifies tasks)",
           params: ["taskID?:uuid", "days?:int (1-400)", "onlyRisks?:1"], example: "…/agent/tasks/dst-report?days=365&onlyRisks=1")
        ep("POST", "/video/look-library/pack/export",
           "Export the global VideoPro Look library as a directory pack with verified LUT assets (v0.9.51 V-23)",
           params: ["parent:string", "overwrite?:bool"], example: #"-d '{"parent":"/tmp"}'"#)
        ep("POST", "/video/look-library/pack/preview",
           "Preview a global Look library pack: new/identical/conflict/invalid/capacity (v0.9.51 V-23; read-only)",
           params: ["packURL:string"], example: #"-d '{"packURL":"/tmp/DesireLookLibrary-…"}'"#)
        ep("POST", "/video/look-library/pack/apply",
           "Apply a previewed global Look library pack with rollback and one-step undo (v0.9.51 V-23; replace needs confirmReplace)",
           params: ["planID:uuid", "confirm:true", "confirmReplace?:bool", "resolutions?:[{index:int,action:skip|rename|replace}]", "expectedPackHash?:string"],
           example: #"-d '{"planID":"<uuid>","confirm":true,"resolutions":[{"index":0,"action":"rename"}]}'"#)
        ep("POST", "/video/look-library/pack/undo",
           "Undo the last global Look import and remove newly written unreferenced LUT files (v0.9.51 V-23)",
           example: "-d '{}'")
        ep("POST", "/image/batch-watermark/override",
           "Set or clear a per-image watermark override in a finished batch manifest (v0.9.51 I-22; running jobs reject with job-active)",
           params: ["jobID:uuid", "itemID:uuid", "params?:object|null"], example: ##"-d '{"jobID":"<uuid>","itemID":"<uuid>","params":{"kind":"text","text":"Custom","opacity":0.4,"scale":0.04,"position":8,"tile":false,"rotation":0,"tileSpacing":0.25,"colorHex":"#FFFFFF","imagePath":""}}'"##)
        ep("POST", "/image/batch-watermark/override/clear",
           "Clear one or all per-image watermark overrides in a finished batch manifest (v0.9.51 I-22)",
           params: ["jobID:uuid", "itemID?:uuid"], example: #"-d '{"jobID":"<uuid>"}'"#)
        ep("POST", "/image/batch-watermark/base-operation",
           "Update manifest base watermark params without touching per-item overrides (v0.9.51 I-22)",
           params: ["jobID:uuid", "params:object"], example: #"-d '{"jobID":"<uuid>","params":{"kind":"text","text":"Base"}}'"#)
        ep("POST", "/promotion/calendar/ics/import/preview",
           "Compare an external .ics with local promotion calendar entries (v0.9.51 P-23; read-only, RRULE not expanded)",
           params: ["path:string"], example: #"-d '{"path":"/tmp/team.ics"}'"#)
        ep("POST", "/promotion/calendar/ics/import/apply",
           "Store parsed external .ics events as a separate read-only external layer (v0.9.51 P-23; confirm=true; never edits local entries)",
           params: ["path:string", "confirm:true"], example: #"-d '{"path":"/tmp/team.ics","confirm":true}'"#)
        ep("GET", "/promotion/calendar/external",
           "Read the read-only external promotion calendar layer (v0.9.51 P-23)", example: "…/promotion/calendar/external")
        ep("POST", "/promotion/calendar/external/clear",
           "Clear the external read-only promotion calendar layer (v0.9.51 P-23; confirm=true)",
           params: ["confirm:true"], example: #"-d '{"confirm":true}'"#)
        ep("POST", "/diag/webapp-pack/reset",
           "DEBUG-only: clear pending Web Apps pack preview/undo state (v0.9.51 B-24 E2E)", example: "-d '{}'")
        ep("POST", "/diag/video-look-library-pack/reset",
           "DEBUG-only: clear pending global Look pack preview/undo state (v0.9.51 V-23 E2E)", example: "-d '{}'")
        ep("POST", "/diag/promotion-ics-import/reset",
           "DEBUG-only: delete the external promotion calendar layer for E2E (v0.9.51 P-23)", example: "-d '{}'")
        return eps
    }
}
