import Foundation

/// v0.9.50 新功能桥端点（集中扩展，避免改主 dispatch 大块）。
extension AutomationServer {
    static func v0950Endpoint(method: String, path: String, query: [String: String],
                              body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("POST", "/agent/schedules/timezone/preview"):
            return scheduleTimeZonePreview(body: body)
        case ("POST", "/agent/schedules/timezone/apply"):
            return scheduleTimeZoneApply(body: body)
        case ("POST", "/agent/schedules/timezone/undo"):
            return scheduleTimeZoneUndo(body: body)
        case ("GET", "/video/color-look-library"):
            return videoLookLibraryList()
        case ("POST", "/video/color-look-library/save"):
            return videoLookLibrarySave(body: body)
        case ("POST", "/video/color-look-library/rename"):
            return videoLookLibraryRename(body: body)
        case ("POST", "/video/color-look-library/remove"):
            return videoLookLibraryRemove(body: body)
        case ("POST", "/video/color-look-library/apply"):
            return videoLookLibraryApply(body: body)
        case ("POST", "/video/color-look-library/copy-to-project"):
            return videoLookLibraryCopy(body: body)
        case ("POST", "/image/presets/pack/v2/export"):
            return imagePresetPackV2Export(body: body)
        case ("POST", "/image/presets/pack/v2/preview"):
            return imagePresetPackV2Preview(body: body)
        case ("POST", "/image/presets/pack/v2/apply"):
            return imagePresetPackV2Apply(body: body)
        case ("POST", "/image/presets/pack/v2/undo"):
            return imagePresetPackV2Undo()
        case ("POST", "/image/presets/pack/v2/verify"):
            return imagePresetPackV2Verify(body: body)
        case ("POST", "/diag/promotion-reminder/reset"):
            #if DEBUG
            return promotionReminderReset(body: body)
            #else
            return nil
            #endif
        case ("POST", "/diag/action-plan/preview"):
            #if DEBUG
            return actionPlanPreviewDebug(body: body)
            #else
            return nil
            #endif
        case ("POST", "/diag/action-plan/reset"):
            #if DEBUG
            ActionPlanPreviewService.shared.resetForTesting()
            return ["ok": true]
            #else
            return nil
            #endif
        case ("POST", "/diag/tool-direct"):
            #if DEBUG
            return await debugToolDirect(body: body)
            #else
            return nil
            #endif
        case ("POST", "/diag/video-colorlook-library/reset"):
            #if DEBUG
            return videoLookLibraryReset()
            #else
            return nil
            #endif
        default:
            return nil
        }
    }

    private static func fail(_ code: String, _ message: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)", "message": message]
    }

    private static func uuid(_ body: [String: Any], key: String) -> UUID? {
        guard let raw = Self.string(body, key) else { return nil }
        return UUID(uuidString: raw)
    }

    // MARK: - P-22

    #if DEBUG
    private static func promotionReminderReset(body: [String: Any]) -> [String: Any] {
        PromotionReminderStore.shared.resetForTesting(clearConfig: body["clearConfig"] as? Bool ?? false)
        var out = promotionReminderStateForDebug()
        out["ok"] = true
        return out
    }

    private static func promotionReminderStateForDebug() -> [String: Any] {
        let store = PromotionReminderStore.shared
        let cfg = store.config
        return [
            "config": ["enabled": cfg.enabled, "hour": cfg.hour, "minute": cfg.minute,
                       "slots": cfg.slots.map { ["id": $0.id, "hour": $0.hour, "minute": $0.minute] },
                       "weekdays": cfg.weekdays],
            "state": ["lastEvaluatedDay": store.state.lastEvaluatedDay.map { $0 as Any } ?? NSNull(),
                      "lastDeliveredDay": store.state.lastDeliveredDay.map { $0 as Any } ?? NSNull(),
                      "lastOutcome": store.state.lastOutcome.map { $0 as Any } ?? NSNull(),
                      "handledSlotKeys": store.state.handledSlotKeys ?? []],
        ]
    }
    #endif

    // MARK: - W-22 schedule time zone / batch offset

    private static func scheduleTimeZoneRequest(_ body: [String: Any]) -> (ScheduleTimeZoneCore.Request?, String?) {
        var ids: [UUID]? = nil
        if let rawIDs = body["taskIDs"] {
            guard let list = rawIDs as? [String] else { return (nil, "invalid-input") }
            var out: [UUID] = []
            for raw in list {
                guard let id = UUID(uuidString: raw) else { return (nil, "invalid-input") }
                out.append(id)
            }
            ids = out
        }
        var names: [String]? = nil
        if let rawNames = body["names"] as? [String], !rawNames.isEmpty {
            names = rawNames
        }
        let setZone = body["setTimeZone"] as? Bool ?? false
        let zone: String?
        if let raw = body["timeZone"] as? String {
            zone = raw
        } else if body["timeZone"] is NSNull {
            zone = nil
        } else {
            zone = nil
        }
        var shift: Int? = nil
        if let raw = body["shiftMinutes"] as? Int {
            shift = raw
        } else if let raw = body["shiftMinutes"] as? Double {
            shift = Int(raw)
        }
        return (ScheduleTimeZoneCore.Request(taskIDs: ids, names: names,
                                             setTimeZone: setZone, timeZone: zone,
                                             shiftMinutes: shift), nil)
    }

    private static func scheduleTimeZoneItemJSON(_ item: ScheduleTimeZoneCore.PlanItem) -> [String: Any] {
        var out: [String: Any] = [
            "taskID": item.taskID.uuidString,
            "name": item.name,
            "oldRecurrence": ScheduleTimeZoneCore.recurrenceText(item.oldRecurrence),
            "newRecurrence": ScheduleTimeZoneCore.recurrenceText(item.newRecurrence),
            "oldNextRun": item.oldNextRun?.timeIntervalSince1970 ?? NSNull(),
            "newNextRun": item.newNextRun?.timeIntervalSince1970 ?? NSNull(),
            "action": item.action,
        ]
        out["oldTimeZone"] = item.oldTimeZone ?? NSNull()
        out["newTimeZone"] = item.newTimeZone ?? NSNull()
        if let reason = item.reason { out["reason"] = reason }
        return out
    }

    private static func scheduleTimeZonePreview(body: [String: Any]) -> [String: Any] {
        let parsed = scheduleTimeZoneRequest(body)
        if let code = parsed.1 { return fail(code, String(localized: "The schedule request is invalid.")) }
        guard let request = parsed.0 else { return fail("invalid-input", String(localized: "The schedule request is invalid.")) }
        switch AgentScheduler.shared.buildScheduleBatchPlan(request: request) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let plan):
            return [
                "ok": true,
                "planID": plan.planID.uuidString,
                "planHash": plan.planHash,
                "updateCount": plan.updateCount,
                "skipCount": plan.skipCount,
                "items": plan.items.map(scheduleTimeZoneItemJSON),
            ]
        }
    }

    private static func scheduleTimeZoneApply(body: [String: Any]) -> [String: Any] {
        guard let planID = uuid(body, key: "planID"),
              let hash = Self.string(body, "planHash") else {
            return fail("invalid-input", String(localized: "planID and planHash are required."))
        }
        var selected: [UUID]? = nil
        if let raw = body["selectedTaskIDs"] {
            guard let list = raw as? [String] else {
                return fail("invalid-input", String(localized: "selectedTaskIDs must be an array of ids."))
            }
            var ids: [UUID] = []
            for item in list {
                guard let id = UUID(uuidString: item) else { return fail("invalid-input", String(localized: "selectedTaskIDs must be an array of ids.")) }
                ids.append(id)
            }
            selected = ids
        }
        switch AgentScheduler.shared.applyScheduleBatchPlan(planID: planID, planHash: hash,
                                                            selectedTaskIDs: selected) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let result):
            guard let token = AgentScheduler.shared.lastScheduleBatchUndoToken?.uuidString else {
                return fail("undo-missing", String(localized: "There is no recent schedule edit to undo."))
            }
            return ["ok": true, "updated": result.updated, "skipped": result.skipped,
                    "undoToken": token]
        }
    }

    private static func scheduleTimeZoneUndo(body: [String: Any]) -> [String: Any] {
        guard let token = uuid(body, key: "undoToken") else {
            return fail("invalid-input", String(localized: "undoToken is required."))
        }
        switch AgentScheduler.shared.undoLastScheduleBatch(token: token) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let restored):
            return ["ok": true, "restored": restored]
        }
    }

    // MARK: - V-22 global color Look library

    private static func lookJSON(_ look: TimelineCore.ColorLook,
                                 library: VideoLookLibraryStore) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(look),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return ["id": look.id.uuidString, "name": look.name]
        }
        obj["id"] = look.id.uuidString
        obj["name"] = look.name
        obj["lutStatus"] = library.lutStatus(for: look)
        return obj
    }

    private static func videoLookLibraryList() -> [String: Any] {
        let library = VideoLookLibraryStore.shared
        return ["ok": true,
                "looks": library.looks.map { lookJSON($0, library: library) },
                "count": library.looks.count,
                "limit": VideoLookLibraryCore.maxLooks]
    }

    private static func videoLookLibrarySave(body: [String: Any]) -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty else {
            return fail("invalid-name", String(localized: "A Look name is required."))
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return fail("invalid-input", String(localized: "No active VideoPro project."))
        }
        let library = VideoLookLibraryStore.shared
        let result: Result<TimelineCore.ColorLook, VideoLookLibraryCore.Failure>
        if let rawLook = Self.string(body, "projectLookID"), let lookID = UUID(uuidString: rawLook) {
            result = library.saveFromProjectLook(lookID, in: store, name: name)
        } else {
            let rawClip = Self.string(body, "clipID") ?? Self.string(body, "clip")
            let clipID = rawClip.flatMap(UUID.init(uuidString:)) ?? store.selectedClipID
            guard let clipID, let (_, clip) = TimelineCore.clip(store.project, withID: clipID) else {
                return fail("clip-not-found", String(localized: "Pick a clip with a color grade first."))
            }
            let grade = clip.colorGrade ?? TimelineCore.ColorGrade()
            result = library.save(name: name, grade: grade)
        }
        switch result {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let look):
            var out = lookJSON(look, library: library)
            out["ok"] = true
            out["count"] = library.looks.count
            return out
        }
    }

    private static func videoLookLibraryRename(body: [String: Any]) -> [String: Any] {
        guard let id = uuid(body, key: "id"), let newName = Self.string(body, "newName") else {
            return fail("invalid-input", String(localized: "id and newName are required."))
        }
        let library = VideoLookLibraryStore.shared
        switch library.rename(id: id, newName: newName) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let look):
            var out = lookJSON(look, library: library)
            out["ok"] = true
            return out
        }
    }

    private static func videoLookLibraryRemove(body: [String: Any]) -> [String: Any] {
        guard let id = uuid(body, key: "id") else {
            return fail("invalid-input", String(localized: "id is required."))
        }
        switch VideoLookLibraryStore.shared.remove(id: id) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success:
            return ["ok": true, "count": VideoLookLibraryStore.shared.looks.count]
        }
    }

    private static func videoLookLibraryApply(body: [String: Any]) -> [String: Any] {
        guard let id = uuid(body, key: "id") else {
            return fail("invalid-input", String(localized: "id is required."))
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return fail("invalid-input", String(localized: "No active VideoPro project."))
        }
        var clipIDs: [UUID]? = nil
        if let raw = body["clipIDs"] {
            guard let list = raw as? [String] else {
                return fail("invalid-input", String(localized: "clipIDs must be an array of UUIDs."))
            }
            var ids: [UUID] = []
            for item in list {
                guard let uuid = UUID(uuidString: item) else {
                    return fail("invalid-input", String(localized: "clipIDs must be an array of UUIDs."))
                }
                ids.append(uuid)
            }
            clipIDs = ids
        }
        switch VideoLookLibraryStore.shared.apply(id: id, to: store, clipIDs: clipIDs) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let outcome):
            return ["ok": true, "applied": outcome.appliedIDs.count,
                    "unchanged": outcome.unchangedIDs.count,
                    "skipped": outcome.skippedNonVisualIDs.count,
                    "changed": outcome.changed, "undoAvailable": outcome.changed > 0]
        }
    }

    private static func videoLookLibraryCopy(body: [String: Any]) -> [String: Any] {
        guard let id = uuid(body, key: "id") else {
            return fail("invalid-input", String(localized: "id is required."))
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return fail("invalid-input", String(localized: "No active VideoPro project."))
        }
        switch VideoLookLibraryStore.shared.copyToProject(id: id, into: store) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let look):
            let lookObject: Any = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(look))) ?? NSNull()
            return ["ok": true, "look": lookObject]
        }
    }

    #if DEBUG
    private static func videoLookLibraryReset() -> [String: Any] {
        VideoLookLibraryStore.shared.resetForTesting()
        return ["ok": true, "count": 0]
    }
    #endif

    // MARK: - I-21 image preset pack v2

    private static func imagePresetPackV2Export(body: [String: Any]) -> [String: Any] {
        guard let parent = Self.string(body, "parent"), !parent.isEmpty else {
            return fail("invalid-input", String(localized: "A parent folder is required."))
        }
        switch ImagePresetPackV2Service.export(parent: parent) {
        case .failure(let failure): return fail(failure.code, failure.message)
        case .success(let payload): return payload
        }
    }

    private static func imagePresetPackV2Preview(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return fail("invalid-input", String(localized: "A preset pack path is required."))
        }
        switch ImagePresetPackV2Service.preview(path: path,
                                                policyRaw: Self.string(body, "policy")) {
        case .failure(let failure): return fail(failure.code, failure.message)
        case .success(let preview): return ImagePresetPackV2Service.previewJSON(preview)
        }
    }

    private static func imagePresetPackV2Apply(body: [String: Any]) -> [String: Any] {
        guard let planID = uuid(body, key: "planID"),
              let hash = Self.string(body, "planHash") else {
            return fail("invalid-input", String(localized: "planID and planHash are required."))
        }
        let confirm = body["confirmReplace"] as? Bool ?? false
        switch ImagePresetPackV2Service.apply(planID: planID, planHash: hash, confirmReplace: confirm) {
        case .failure(let failure): return fail(failure.code, failure.message)
        case .success(let result):
            return ["ok": true, "applied": result.appliedCount, "skipped": result.skippedCount,
                    "undoAvailable": result.undoAvailable,
                    "resultingCounts": ImagePresetPackV2Service.countsJSON(result.preview.resultingCounts)]
        }
    }

    private static func imagePresetPackV2Undo() -> [String: Any] {
        switch ImagePresetPackV2Service.undo() {
        case .failure(let failure): return fail(failure.code, failure.message)
        case .success(let result):
            return ["ok": true, "restoredCount": result.restored,
                    "restored": result.restored, "removedAssetCount": result.removedAssets]
        }
    }

    private static func imagePresetPackV2Verify(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return fail("invalid-input", String(localized: "A preset pack path is required."))
        }
        switch ImagePresetPackV2Service.verify(path: path) {
        case .failure(let failure): return fail(failure.code, failure.message)
        case .success(let payload): return payload
        }
    }

    // MARK: - A-21 diagnostics

    #if DEBUG
    private static func actionPlanPreviewDebug(body: [String: Any]) -> [String: Any] {
        guard let tool = Self.string(body, "tool"), !tool.isEmpty else {
            return fail("invalid-input", String(localized: "tool is required."))
        }
        let args: String
        if let raw = body["arguments"] as? String {
            args = raw
        } else if let dict = body["arguments"] as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
                  let text = String(data: data, encoding: .utf8) {
            args = text
        } else {
            args = "{}"
        }
        switch ActionPlanPreviewService.shared.previewForDiagnostics(tool: tool, arguments: args) {
        case .failure(let failure):
            return fail(failure.code, failure.message)
        case .success(let preview):
            let snapshot = ActionPlanPreviewCore.Snapshot(preview: preview, shownAt: Date())
            var out = ActionPlanPreviewService.shared.snapshotJSON(snapshot)
            out["ok"] = true
            return out
        }
    }
    #endif

    #if DEBUG
    private static func debugToolDirect(body: [String: Any]) async -> [String: Any] {
        guard let tool = Self.string(body, "tool"), !tool.isEmpty else {
            return fail("invalid-input", String(localized: "tool is required."))
        }
        let argsObj = (body["args"] as? [String: Any]) ?? [:]
        let argsJSON: String
        if let raw = body["arguments"] as? String {
            argsJSON = raw
        } else if let data = try? JSONSerialization.data(withJSONObject: argsObj, options: [.sortedKeys]),
                  let text = String(data: data, encoding: .utf8) {
            argsJSON = text
        } else {
            argsJSON = "{}"
        }
        guard let session = AgentScheduler.shared.deliveryTarget else {
            return fail("no-session", String(localized: "No live Agent session."))
        }
        guard let webView = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.webView else {
            return fail("no-tab", String(localized: "No active tab."))
        }
        let call = AgentToolCall(id: "diag-\(UUID().uuidString.prefix(8))", type: "function",
                                 function: AgentToolFunction(name: tool, arguments: argsJSON))
        let result = await session.toolProvider.execute(call, in: webView)
        return ["ok": true, "tool": tool, "result": result]
    }
    #endif

    // MARK: - Catalog

    static func v0950EndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        func ep(_ method: String, _ path: String, _ description: String,
                params: [String] = [], example: String) {
            var entry: [String: Any] = ["method": method, "path": path, "description": description]
            if !params.isEmpty { entry["params"] = params }
            entry["example"] = example
            eps.append(entry)
        }
        ep("POST", "/agent/schedules/timezone/preview",
           "Preview batch timezone / minute-offset changes for selected scheduled tasks (v0.9.50 W-22); returns planID/planHash/items; zero writes",
           params: ["taskIDs?:[uuid]", "names?:[string]", "setTimeZone?:bool", "timeZone?:string|null", "shiftMinutes?:int (multiple of 5, -720…720)"],
           example: #"-d '{"taskIDs":["<uuid>"],"setTimeZone":true,"timeZone":"Asia/Shanghai","shiftMinutes":30}'"#)
        ep("POST", "/agent/schedules/timezone/apply",
           "Apply a previewed schedule timezone/offset plan atomically (v0.9.50 W-22); returns undoToken; stale plans zero-write",
           params: ["planID:uuid", "planHash:string", "selectedTaskIDs?:[uuid]"],
           example: #"-d '{"planID":"<uuid>","planHash":"<sha>"}'"#)
        ep("POST", "/agent/schedules/timezone/undo",
           "Undo the last applied schedule timezone/offset batch when tasks are unchanged (v0.9.50 W-22)",
           params: ["undoToken:uuid"], example: #"-d '{"undoToken":"<uuid>"}'"#)
        ep("GET", "/video/color-look-library",
           "List the local global VideoPro Color Look library with LUT health (v0.9.50 V-22)",
           example: "…/video/color-look-library")
        ep("POST", "/video/color-look-library/save",
           "Save a clip grade or project Look into the global library (v0.9.50 V-22; validates/imports LUT, ≤100 Looks)",
           params: ["name:string", "clipID?:uuid", "projectLookID?:uuid", "session?:uuid", "file?:string"],
           example: #"-d '{"name":"Warm Film","clipID":"<uuid>"}'"#)
        ep("POST", "/video/color-look-library/rename",
           "Rename a global Look (v0.9.50 V-22; unique case-insensitive)", params: ["id:uuid", "newName:string"],
           example: #"-d '{"id":"<uuid>","newName":"Night"}'"#)
        ep("POST", "/video/color-look-library/remove",
           "Delete a global Look (v0.9.50 V-22; projects keep their own copies)", params: ["id:uuid"],
           example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/video/color-look-library/apply",
           "Apply a global Look to selected video clips in one undo step (v0.9.50 V-22)",
           params: ["id:uuid", "clipIDs?:[uuid]", "session?:uuid", "file?:string"],
           example: #"-d '{"id":"<uuid>","clipIDs":["<uuid>"]}'"#)
        ep("POST", "/video/color-look-library/copy-to-project",
           "Copy a global Look into the current project as a new project Look (v0.9.50 V-22; 50-look cap)",
           params: ["id:uuid", "session?:uuid", "file?:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/image/presets/pack/v2/export",
           "Export ImagePro presets (adjust/export/text/brush/watermark) as a unified desire-image-presets/2 directory pack with managed image assets (v0.9.50 I-21)",
           params: ["parent:string"], example: #"-d '{"parent":"/tmp"}'"#)
        ep("POST", "/image/presets/pack/v2/preview",
           "Read-only preview of a v2 directory pack or legacy v1 JSON/watermark directory pack (v0.9.50 I-21; planID/hash/assets/conflicts)",
           params: ["path:string", "policy?:rename|skip|replace"], example: #"-d '{"path":"/tmp/DesireImagePresetPack-…"}'"#)
        ep("POST", "/image/presets/pack/v2/apply",
           "Apply a previewed ImagePro preset pack to all five stores with rollback and one-step undo (v0.9.50 I-21; replace needs confirmReplace)",
           params: ["planID:uuid", "planHash:string", "confirmReplace?:bool"],
           example: #"-d '{"planID":"<uuid>","planHash":"<sha>"}'"#)
        ep("POST", "/image/presets/pack/v2/undo",
           "Undo the last applied ImagePro preset pack and remove newly written unreferenced assets (v0.9.50 I-21)",
           example: "-d '{}'")
        ep("POST", "/image/presets/pack/v2/verify",
           "Read-only verification of an ImagePro preset pack (v1 JSON, v1 watermark directory or v2 directory) (v0.9.50 I-21)",
           params: ["path:string"], example: #"-d '{"path":"/tmp/DesireImagePresetPack-…"}'"#)
        ep("POST", "/diag/promotion-reminder/reset",
           "DEBUG-only: clear reminder state (and optionally config) for multi-slot E2E (v0.9.50 P-22)",
           params: ["clearConfig?:bool"], example: #"-d '{"clearConfig":true}"#)
        ep("POST", "/diag/video-colorlook-library/reset",
           "DEBUG-only: clear the global VideoPro Look library for E2E (v0.9.50 V-22)", example: "-d '{}'")
        ep("POST", "/diag/action-plan/preview",
           "DEBUG-only: build a redacted action-plan preview for a preview-capable tool without writing or creating a ticket (v0.9.50 A-21)",
           params: ["tool:string", "arguments?:string|object"], example: #"-d '{"tool":"saveSkill","arguments":{"name":"Demo","description":"d","instructions":"x"}}'"#)
        ep("POST", "/diag/action-plan/reset",
           "DEBUG-only: clear pending action-plan previews/tickets (v0.9.50 A-21 E2E)", example: "-d '{}'")
        ep("POST", "/diag/tool-direct",
           "DEBUG-only: execute one Agent tool directly on the active webview and return the full untruncated result (v0.9.50 F-22 E2E)",
           params: ["tool:string", "args?:object", "arguments?:string"], example: #"-d '{"tool":"getPageSnapshot","args":{"scope":"viewport"}}'"#)
        return eps
    }
}
