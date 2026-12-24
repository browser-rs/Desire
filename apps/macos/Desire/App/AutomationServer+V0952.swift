import Foundation

/// v0.9.52 新功能桥端点（集中扩展，避免把大块代码塞进主 dispatch）。
extension AutomationServer {
    static func v0952Endpoint(method: String, path: String, query: [String: String],
                              body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("POST", "/agent/tasks/update"):
            return updateAgentTask(body: body)
        case ("POST", "/reading-list/export"):
            return readingListExport(body: body)
        case ("POST", "/reading-list/import/preview"):
            return readingListImportPreview(body: body)
        case ("POST", "/reading-list/import/apply"):
            return readingListImportApply(body: body)
        case ("POST", "/reading-list/import/undo"):
            return readingListImportUndo()
        case ("POST", "/dpp/studio/drafts/compare"):
            return dppStudioDraftCompare(body: body)
        case ("POST", "/dpp/studio/drafts/cleanup"):
            return dppStudioDraftCleanup(body: body)
        case ("POST", "/video/edit/draft/list"):
            return videoDraftList(body: body)
        case ("POST", "/image/batch-edit/override"):
            return imageBatchEditOverride(body: body)
        case ("POST", "/image/batch-edit/override/clear"):
            return imageBatchEditOverrideClear(body: body)
        case ("POST", "/image/batch-edit/base-operation"):
            return imageBatchEditBaseOperation(body: body)
        case ("POST", "/image/batch-edit/resume"):
            return imageBatchEditResume(body: body)
        case ("GET", "/promotion/accounts/health"):
            return promotionAccountHealthList()
        case ("POST", "/promotion/accounts/health/clear"):
            return promotionAccountHealthClear(body: body)
        case ("POST", "/promotion/accounts/health/check"):
            return await promotionAccountHealthCheck(body: body)
        case ("GET", "/diag/skills-section"):
            #if DEBUG
            return skillsSectionDebug()
            #else
            return nil
            #endif
        case ("POST", "/diag/reading-list-pack/reset"):
            #if DEBUG
            ReadingListPortableService.resetForTesting()
            return ["ok": true]
            #else
            return nil
            #endif
        default:
            return nil
        }
    }

    static func v0952EndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        eps.append(epDict("POST", "/agent/tasks/update",
                          "Edit a scheduled task in place (v0.9.52 W-24): whitelisted fields only (name/prompt/recurrence/isEnabled/timeZone/chainTo/dependsOn/contextPackIDs/deferQuiet/retries/dailyTokenBudget/trigger); preserves id/createdAt/runtime/webhook secrets on same-kind edits; rename rewrites graph references; one config-history capture",
                          params: ["id?:uuid", "name?:string (locate by name)", "newName?:string", "prompt?:string",
                                   "minutes?:int", "hour?:int", "minute?:int", "weekday?:int", "monthlyDay?:int",
                                   "onceAt?:ISO-8601", "enabled?:bool", "timeZone?:string", "chainTo?:string",
                                   "dependsOn?:[string]", "contextPackIDs?:[uuid]", "deferQuiet?:bool",
                                   "retries?:int", "dailyTokenBudget?:int", "trigger?:object"],
                          example: #"-d '{"id":"<uuid>","prompt":"New prompt","hour":18,"minute":0}'"#))
        eps.append(epDict("POST", "/reading-list/export",
                          "Export reading list to .desire-readinglist JSON or Netscape HTML (v0.9.52 B-25; scope all|filtered|unread; no offline copies/progress/ids; never overwrites unless overwrite=true)",
                          params: ["path:string", "scope?:all|filtered|unread", "format?:json|html",
                                   "query?:string", "filter?:all|unread|offline", "tag?:string", "overwrite?:bool"],
                          example: #"-d '{"path":"/tmp/reading.desire-readinglist","scope":"all"}'"#))
        eps.append(epDict("POST", "/reading-list/import/preview",
                          "Read-only preview of a reading-list pack (JSON or HTML): classifies new/duplicate/conflict/invalid with existing ids and differences; zero writes",
                          params: ["path:string"], example: #"-d '{"path":"/tmp/reading.desire-readinglist"}'"#))
        eps.append(epDict("POST", "/reading-list/import/apply",
                          "Apply a previewed reading-list import (confirm=true; conflict rows default skip, optional replace keeps id/isRead/progress/cache and updates title/tags/summary); one undo available",
                          params: ["planID:uuid", "confirm:true", "resolutions?:[{index:int,action:\"skip\"|\"replace\"}]"],
                          example: #"-d '{"planID":"<uuid>","confirm":true}'"#))
        eps.append(epDict("POST", "/reading-list/import/undo",
                          "Undo the last applied reading-list import (in-memory receipt; restores previous items exactly)",
                          params: [], example: "-d '{}'"))
        eps.append(epDict("POST", "/dpp/studio/drafts/compare",
                          "Read-only diff/risk between two local DPP Studio drafts (v0.9.52 F-23; reuses adapter history diff; protocol-unreadable flagged; zero writes)",
                          params: ["a:sha256", "b:sha256"], example: #"-d '{"a":"<key1>","b":"<key2>"}'"#))
        eps.append(epDict("POST", "/dpp/studio/drafts/cleanup",
                          "Delete only corrupt/invalid local DPP Studio draft files (v0.9.52 F-23; confirm=true; valid drafts and adapters untouched)",
                          params: ["confirm:true"], example: #"-d '{"confirm":true}'"#))
        eps.append(epDict("POST", "/video/edit/draft/list",
                          "List VideoPro local drafts metadata only (v0.9.52 V-24; keyHash/title/modified/bytes/corrupt/current; never project bodies)",
                          params: [], example: "-d '{}'"))
        eps.append(epDict("POST", "/image/batch-edit/override",
                          "Set a per-image operation override on a non-done item of an inactive image batch edit job (v0.9.52 I-23; validates format/quality/longEdge/cutout)",
                          params: ["jobID:uuid", "itemID:uuid", "operation:object"], example: #"-d '{"jobID":"<uuid>","itemID":"<uuid>","operation":{"format":"png","quality":1,"cutout":true}}'"#))
        eps.append(epDict("POST", "/image/batch-edit/override/clear",
                          "Clear one item's override (v0.9.52 I-23; non-done, inactive job only)",
                          params: ["jobID:uuid", "itemID:uuid"], example: #"-d '{"jobID":"<uuid>","itemID":"<uuid>"}'"#))
        eps.append(epDict("POST", "/image/batch-edit/base-operation",
                          "Change the base operation of an inactive image batch edit job (v0.9.52 I-23; overrides stay)",
                          params: ["jobID:uuid", "operation:object"], example: #"-d '{"jobID":"<uuid>","operation":{"format":"jpeg","quality":0.8}}'"#))
        eps.append(epDict("POST", "/image/batch-edit/resume",
                          "Start a new job continuing only cancelled/pending items of a cancelled image batch edit (v0.9.52 I-23; done outputs kept, failed items not retried)",
                          params: ["jobID:uuid"], example: #"-d '{"jobID":"<uuid>"}'"#))
        eps.append(epDict("GET", "/promotion/accounts/health",
                          "Persisted operations account health checks (v0.9.52 P-24): metadata only (state/detail/code/contextMode/bindingHashPrefix/checkedAt/stale), one record per accountID+host, <=200",
                          params: [], example: "…/promotion/accounts/health"))
        eps.append(epDict("POST", "/promotion/accounts/health/clear",
                          "Clear persisted account health records for one account or all (v0.9.52 P-24; confirm=true)",
                          params: ["confirm:true", "account?:uuid"], example: #"-d '{"confirm":true}'"#))
        eps.append(epDict("POST", "/promotion/accounts/health/check",
                          "Run one read-only account health check in the account's isolated container and persist the metadata result (v0.9.52 P-24; never publishes or reads cookies into the record)",
                          params: ["accountID:uuid", "host:string"], example: #"-d '{"accountID":"<uuid>","host":"x.com"}'"#))
        eps.append(epDict("GET", "/diag/skills-section",
                          "DEBUG-only: the exact <skills> block the prompt builder would insert from currently enabled skills, plus its size (v0.9.52 A-23 E2E)",
                          params: [], example: "…/diag/skills-section"))
        eps.append(epDict("POST", "/diag/reading-list-pack/reset",
                          "DEBUG-only: clear pending reading-list preview/undo state (v0.9.52 B-25 E2E)",
                          params: [], example: "-d '{}'"))
        return eps
    }

    private static func epDict(_ method: String, _ path: String, _ desc: String,
                               params: [String], example: String) -> [String: Any] {
        ["method": method, "path": path, "description": desc,
         "params": params, "example": example, "version": "v0.9.52"]
    }

    // MARK: - Helpers

    private static func v0952Str(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return nil
    }

    private static func v0952Bool(_ raw: Any?) -> Bool? {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        return nil
    }

    private static func v0952UUID(_ raw: Any?) -> UUID? {
        guard let s = raw as? String, !s.isEmpty else { return nil }
        return UUID(uuidString: s)
    }

    private static func v0952OverrideError(_ failure: ImageBatchEditManifestCore.OverrideFailure) -> [String: Any] {
        var out = v0952Error(failure.code)
        if let reason = failure.reason { out["reason"] = reason }
        return out
    }

    private static func v0952Error(_ code: String, _ message: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code, "error": "Error: \(code)"]
        if let message, !message.isEmpty { out["message"] = message }
        return out
    }

    private static func v0952ExpandedPath(_ raw: String) -> String {
        (raw as NSString).expandingTildeInPath
    }

    private static func skillsSectionDebug() -> [String: Any] {
        let skills = SkillStore.shared.enabledSkills.map { ($0.name, $0.description) }
        let section = AgentPromptBuilder.skillsSection(skills) ?? ""
        return ["ok": true, "chars": section.count,
                "count": skills.count, "disabledCount": SkillStore.shared.disabledNames.count,
                "text": section]
    }

    // MARK: - W-24 task update

    private static func updateAgentTask(body: [String: Any]) -> [String: Any] {
        let scheduler = AgentScheduler.shared
        let task: AgentScheduler.ScheduledTask?
        if let id = v0952UUID(body["id"]) {
            task = scheduler.tasks.first(where: { $0.id == id })
        } else if let name = Self.string(body, "name"), !name.isEmpty {
            task = scheduler.tasks.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
        } else {
            task = nil
        }
        guard let task else { return v0952Error("task-not-found") }

        var edit = AgentScheduler.TaskEdit()
        if let newName = Self.string(body, "newName") { edit.name = newName }
        if let prompt = body["prompt"] as? String { edit.prompt = prompt }
        if let enabled = v0952Bool(body["enabled"]) { edit.isEnabled = enabled }
        if let tz = body["timeZone"] as? String { edit.timeZone = .some(tz.isEmpty ? nil : tz) }
        if body.keys.contains("chainTo") {
            let chain = Self.string(body, "chainTo")
            edit.chainTo = .some((chain?.isEmpty ?? true) ? nil : chain)
        }
        if let deps = body["dependsOn"] as? [String] { edit.dependsOn = .some(deps) }
        if let packs = body["contextPackIDs"] as? [String] {
            var parsed: [UUID] = []
            for raw in packs {
                guard let id = UUID(uuidString: raw) else { return v0952Error("invalid-input") }
                parsed.append(id)
            }
            edit.contextPackIDs = .some(parsed)
        }
        if let quiet = v0952Bool(body["deferQuiet"]) { edit.deferInQuietHours = .some(quiet) }
        if let retries = body["retries"] as? Int {
            edit.retryLimit = .some(retries == 0 ? nil : retries)
        }
        if let budget = body["dailyTokenBudget"] as? Int {
            edit.dailyTokenBudget = .some(budget <= 0 ? nil : budget)
        }
        // Recurrence: onceAt > monthlyDay+hour+minute > minutes > hour+minute+weekday > hour+minute
        if let minutes = body["minutes"] as? Int {
            edit.recurrence = .everyMinutes(minutes)
        } else if let hour = body["hour"] as? Int, let minute = body["minute"] as? Int {
            if let monthlyDay = body["monthlyDay"] as? Int {
                edit.recurrence = .monthly(day: monthlyDay, hour: hour, minute: minute)
            } else if let weekday = body["weekday"] as? Int {
                edit.recurrence = .weekly(weekday: weekday, hour: hour, minute: minute)
            } else {
                edit.recurrence = .daily(hour: hour, minute: minute)
            }
        } else if let onceAt = Self.string(body, "onceAt"), !onceAt.isEmpty {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let at = formatter.date(from: onceAt) ?? ISO8601DateFormatter().date(from: onceAt) else {
                return v0952Error("invalid-recurrence", "onceAt must be ISO-8601")
            }
            edit.recurrence = .once(at: at)
        } else if let decimals = body["onceAt"] as? NSNumber {
            edit.recurrence = .once(at: Date(timeIntervalSince1970: decimals.doubleValue))
        }
        // Trigger
        if body.keys.contains("trigger") {
            if body["trigger"] is NSNull {
                edit.trigger = .some(nil)
            } else if let row = body["trigger"] as? [String: Any] {
                guard let rawKind = row["kind"] as? String,
                      let kind = AgentScheduler.ScheduledTask.TaskTrigger.Kind(rawValue: rawKind) else {
                    return v0952Error("invalid-input", "trigger.kind must be folder|deeplink|feed|webhook")
                }
                let rawValue = (Self.string(row, "value") ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if kind != .webhook, rawValue.isEmpty {
                    return v0952Error("invalid-input", "trigger.value is required")
                }
                var trigger = AgentScheduler.ScheduledTask.TaskTrigger(kind: kind, value: rawValue)
                if let debounce = row["debounceSeconds"] as? Int { trigger.debounceSeconds = debounce }
                if let interval = row["minIntervalSeconds"] as? Int { trigger.minIntervalSeconds = interval }
                if kind == .feed {
                    let keywords = (row["keywords"] as? [String] ?? [])
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    trigger.keywords = keywords.isEmpty ? nil : keywords
                    trigger.keywordMode = (row["keywordMode"] as? String) ?? "any"
                }
                if kind == .webhook {
                    if let raw = row["signingSecret"] as? String,
                       !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        guard let normalized = WebhookSignatureCore.normalizedSecret(raw) else {
                            return v0952Error("invalid-input", "invalid signingSecret (32-128 hex chars)")
                        }
                        trigger.signingSecret = normalized
                    } else if (row["requireSignature"] as? Bool) == true
                                || (row["requireTimestamp"] as? Bool) == true {
                        trigger.signingSecret = WebhookSignatureCore.newSecret()
                    }
                    if (row["requireTimestamp"] as? Bool) == true { trigger.requireTimestamp = true }
                }
                Self.applyTaskConditionConfig(&trigger, from: row)
                if let failure = TaskConditionCore.validate(conditions: trigger.conditions,
                                                             exclude: trigger.excludeKeywords) {
                    return v0952Error("invalid-input", failure.rawValue)
                }
                if kind == .feed, FeedStore.shared.feed(url: rawValue) == nil {
                    return v0952Error("invalid-input", "feed trigger needs a subscribed feed")
                }
                edit.trigger = .some(trigger)
            } else {
                return v0952Error("invalid-input", "trigger must be an object or null")
            }
        }
        switch scheduler.update(id: task.id, edit: edit) {
        case .failure(let failure):
            return v0952Error(failure.code, failure.message)
        case .success(let updated):
            var row: [String: Any] = ["ok": true, "updated": [
                "id": updated.id.uuidString, "name": updated.name,
                "recurrence": updated.recurrenceText,
                "enabled": updated.isEnabled,
                "timeZone": updated.timeZone ?? NSNull(),
                "chainTo": updated.chainTo ?? NSNull(),
                "dependsOn": updated.dependsOn ?? NSNull(),
                "contextPackIDs": (updated.contextPackIDs ?? []).map(\.uuidString),
            ]]
            // 不返回 webhook token/signingSecret（与 GET /agent/tasks 脱敏口径一致）。
            if let trigger = updated.trigger {
                row["trigger"] = ["kind": trigger.kind.rawValue, "value": trigger.value]
            }
            return row
        }
    }

    // MARK: - B-25 reading list

    private static func readingListExport(body: [String: Any]) -> [String: Any] {
        let path = Self.string(body, "path") ?? ""
        guard !path.isEmpty else { return v0952Error("invalid-input", "path is required") }
        let scope = (Self.string(body, "scope") ?? "all").lowercased()
        let format = (Self.string(body, "format") ?? "json").lowercased()
        let query = Self.string(body, "query") ?? ""
        let filterRaw = (Self.string(body, "filter") ?? "all").lowercased()
        guard let scopeValue = ReadingListPortableCore.Scope(rawValue: scope) else {
            return v0952Error("invalid-input", "scope must be all|filtered|unread")
        }
        guard let formatValue = ReadingListPortableCore.Format(rawValue: format) else {
            return v0952Error("invalid-input", "format must be json|html")
        }
        guard let filter = ReadingListFilter(rawValue: filterRaw) else {
            return v0952Error("invalid-input", "filter must be all|unread|offline")
        }
        let overwrite = v0952Bool(body["overwrite"]) ?? false
        let tag = Self.string(body, "tag")
        switch ReadingListPortableService.export(
            to: URL(fileURLWithPath: v0952ExpandedPath(path)),
            scope: scopeValue, format: formatValue, query: query, filter: filter, tag: tag,
            overwrite: overwrite) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.path, "count": receipt.count,
                    "bytes": receipt.bytes, "sha256": receipt.sha256, "format": receipt.format]
        case .failure(let failure):
            return v0952Error(failure.code, failure.message)
        }
    }

    private static func readingListImportPreview(body: [String: Any]) -> [String: Any] {
        let path = Self.string(body, "path") ?? ""
        guard !path.isEmpty else { return v0952Error("invalid-input", "path is required") }
        switch ReadingListPortableService.preview(packURL: URL(fileURLWithPath: v0952ExpandedPath(path))) {
        case .success(let plan):
            return ["ok": true, "planID": plan.planID.uuidString, "packHash": plan.packHash,
                    "storeFingerprint": plan.storeFingerprint,
                    "counts": ["new": plan.counts.new, "duplicate": plan.counts.duplicate,
                               "conflict": plan.counts.conflict, "invalid": plan.counts.invalid],
                    "entries": plan.entries.map { entry -> [String: Any] in
                        var row: [String: Any] = ["index": entry.index, "title": entry.title,
                                                  "url": entry.url, "status": entry.status.rawValue]
                        if let code = entry.code { row["code"] = code }
                        if let existingID = entry.existingID { row["existingID"] = existingID.uuidString }
                        if let existingTitle = entry.existingTitle { row["existingTitle"] = existingTitle }
                        if !entry.differences.isEmpty { row["differences"] = entry.differences }
                        return row
                    }]
        case .failure(let failure):
            return v0952Error(failure.code, failure.message)
        }
    }

    private static func readingListImportApply(body: [String: Any]) -> [String: Any] {
        guard let planID = v0952UUID(body["planID"]) else { return v0952Error("invalid-input") }
        let confirm = v0952Bool(body["confirm"]) ?? false
        var resolutions: [Int: String] = [:]
        if let rows = body["resolutions"] as? [[String: Any]] {
            for row in rows {
                guard let index = (row["index"] as? NSNumber)?.intValue ?? Int(Self.string(row, "index") ?? ""),
                      let action = Self.string(row, "action") else {
                    return v0952Error("invalid-resolution")
                }
                resolutions[index] = action
            }
        }
        switch ReadingListPortableService.apply(planID: planID, confirm: confirm,
                                                resolutions: resolutions) {
        case .success(let receipt):
            return ["ok": true, "added": receipt.added, "replaced": receipt.replaced,
                    "skipped": receipt.skipped, "invalid": receipt.invalid,
                    "undoAvailable": receipt.undoAvailable]
        case .failure(let failure):
            return v0952Error(failure.code, failure.message)
        }
    }

    private static func readingListImportUndo() -> [String: Any] {
        switch ReadingListPortableService.undo() {
        case .success(let receipt):
            return ["ok": true, "restored": receipt.restored, "count": receipt.count]
        case .failure(let failure):
            return v0952Error(failure.code, failure.message)
        }
    }

    // MARK: - F-23 DPP draft compare / cleanup

    private static func dppStudioDraftCompare(body: [String: Any]) -> [String: Any] {
        guard let aKey = Self.string(body, "a"), let bKey = Self.string(body, "b") else {
            return v0952Error("invalid-input", "a and b draft keys are required")
        }
        switch DPPStudioDraftService.compare(aKey: aKey, bKey: bKey) {
        case .success(let payload):
            return payload
        case .failure(let error):
            return v0952Error(error.code)
        }
    }

    private static func dppStudioDraftCleanup(body: [String: Any]) -> [String: Any] {
        guard v0952Bool(body["confirm"]) == true else {
            return v0952Error("confirm-required")
        }
        switch DPPStudioDraftService.cleanupCorrupt() {
        case .success(let removed):
            return ["ok": true, "removed": removed]
        case .failure(let error):
            return v0952Error(error.code)
        }
    }

    // MARK: - V-24 VideoPro draft list

    private static func videoDraftList(body: [String: Any]) -> [String: Any] {
        let currentKey = VideoDraftLibrary.currentDraftKey()
        let items = VideoDraftLibrary.items(currentDraftKey: currentKey)
        return ["ok": true,
                "currentKey": currentKey,
                "corruptCount": items.filter(\.corrupt).count,
                "drafts": items.map { item -> [String: Any] in
                    var row: [String: Any] = ["keyHash": item.keyHash, "title": item.title,
                                              "bytes": item.bytes, "corrupt": item.corrupt,
                                              "current": item.isCurrent]
                    if let modified = item.modified {
                        row["modified"] = ISO8601DateFormatter().string(from: modified)
                    }
                    if let projectPath = item.projectPath, !projectPath.isEmpty {
                        row["projectPath"] = projectPath
                    }
                    return row
                }]
    }

    // MARK: - I-23 image batch edit overrides / resume

    private static func imageBatchEditOperation(from raw: Any?) -> ImageBatchEditManifestCore.Operation? {
        guard let dict = raw as? [String: Any],
              let format = dict["format"] as? String else { return nil }
        let quality = (dict["quality"] as? NSNumber)?.doubleValue ?? 0.9
        let longEdge = (dict["longEdge"] as? NSNumber)?.intValue
        let preset = dict["presetName"] as? String
        let filter = dict["filterRaw"] as? String
        let cutout = v0952Bool(dict["cutout"]) ?? false
        let adjust = dict["adjustJSON"] as? String
        return ImageBatchEditManifestCore.Operation(
            format: format, quality: quality, longEdge: longEdge,
            presetName: preset, filterRaw: filter, cutout: cutout, adjustJSON: adjust)
    }

    private static func imageBatchEditOverride(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0952UUID(body["jobID"]), let itemID = v0952UUID(body["itemID"]) else {
            return v0952Error("invalid-input")
        }
        guard let operation = imageBatchEditOperation(from: body["operation"]) else {
            return v0952Error("invalid-input", "operation with format is required")
        }
        switch ImageBatchEditStore.shared.updateOverride(jobID: jobID, itemID: itemID, operation: operation) {
        case .success:
            return ["ok": true, "jobID": jobID.uuidString, "itemID": itemID.uuidString]
        case .failure(let failure):
            return v0952OverrideError(failure)
        }
    }

    private static func imageBatchEditOverrideClear(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0952UUID(body["jobID"]), let itemID = v0952UUID(body["itemID"]) else {
            return v0952Error("invalid-input")
        }
        switch ImageBatchEditStore.shared.updateOverride(jobID: jobID, itemID: itemID, operation: nil) {
        case .success:
            return ["ok": true, "jobID": jobID.uuidString, "itemID": itemID.uuidString]
        case .failure(let failure):
            return v0952OverrideError(failure)
        }
    }

    private static func imageBatchEditBaseOperation(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0952UUID(body["jobID"]) else { return v0952Error("invalid-input") }
        guard let operation = imageBatchEditOperation(from: body["operation"]) else {
            return v0952Error("invalid-input", "operation with format is required")
        }
        switch ImageBatchEditStore.shared.updateBaseOperation(jobID: jobID, operation: operation) {
        case .success(let affected):
            return ["ok": true, "jobID": jobID.uuidString, "affected": affected]
        case .failure(let failure):
            return v0952OverrideError(failure)
        }
    }

    private static func imageBatchEditResume(body: [String: Any]) -> [String: Any] {
        guard let jobID = v0952UUID(body["jobID"]) else { return v0952Error("invalid-input") }
        switch ImageBatchEditStore.shared.resume(jobID: jobID) {
        case .success(let outcome):
            return ["ok": true, "jobID": outcome.jobID.uuidString,
                    "retryOf": outcome.retryOf.uuidString, "resumed": outcome.retried,
                    "kept": outcome.kept]
        case .failure(let failure):
            return v0952Error(failure.code)
        }
    }

    // MARK: - P-24 promotion account health

    private static func promotionAccountHealthList() -> [String: Any] {
        let store = PromotionAccountHealthStore.shared
        let now = Date()
        return ["ok": true,
                "count": store.records.count,
                "loadWarning": store.loadWarning ?? NSNull(),
                "records": store.records.map { record -> [String: Any] in
                    var row: [String: Any] = [
                        "accountID": record.accountID.uuidString,
                        "host": record.host,
                        "state": record.state,
                        "detail": record.detail,
                        "checkedAt": ISO8601DateFormatter().string(from: record.checkedAt),
                        "stale": PromotionAccountHealthStoreCore.isStale(record, now: now),
                    ]
                    if let code = record.code { row["code"] = code }
                    if let mode = record.contextMode { row["contextMode"] = mode }
                    if let prefix = record.bindingHashPrefix { row["bindingHashPrefix"] = prefix }
                    return row
                }]
    }

    private static func promotionAccountHealthClear(body: [String: Any]) -> [String: Any] {
        guard v0952Bool(body["confirm"]) == true else {
            return v0952Error("confirm-required")
        }
        var account: UUID?
        if let raw = body["account"], !(raw is NSNull) {
            guard let id = v0952UUID(raw) else { return v0952Error("invalid-input") }
            account = id
        }
        let cleared = PromotionAccountHealthStore.shared.clear(accountID: account)
        return ["ok": true, "cleared": cleared]
    }

    private static func promotionAccountHealthCheck(body: [String: Any]) async -> [String: Any] {
        guard let accountID = v0952UUID(body["accountID"]),
              let host = Self.string(body, "host"), !host.isEmpty else {
            return v0952Error("invalid-input", "accountID and host are required")
        }
        guard let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID }) else {
            return v0952Error("no-such-account")
        }
        guard let channel = PromotionChannel.presets.first(where: {
            PromotionStore.canonicalHost(of: $0) == PromotionAccountHealthStoreCore.normalizedHost(host)
        }) ?? PromotionChannel.presets.first(where: { $0.id == host.lowercased() }) else {
            return v0952Error("invalid-input", "unknown host")
        }
        let adapter = DPPAdapterStore.shared.adapters.first { !host.isEmpty && $0.matchesHost(host) }
        let assessment = await PromotionAccountHealthChecker.check(
            channel: channel, accountID: accountID, adapter: adapter)
        let record = PromotionAccountHealthStore.shared.record(
            assessment: assessment, host: host, accountID: accountID)
        return ["ok": true, "record": [
            "accountID": record.accountID.uuidString,
            "host": record.host,
            "state": record.state,
            "detail": record.detail,
            "checkedAt": ISO8601DateFormatter().string(from: record.checkedAt),
        ], "displayName": account.handle]
    }
}
