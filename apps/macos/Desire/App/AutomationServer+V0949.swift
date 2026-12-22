import Foundation

/// v0.9.49 新功能桥端点（集中扩展，避免改主 dispatch 大块）。
extension AutomationServer {
    static func v0949Endpoint(method: String, path: String, query: [String: String],
                              body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("GET", "/bookmarks/health/schedule"):
            return bookmarkHealthScheduleState()
        case ("POST", "/bookmarks/health/schedule"):
            return bookmarkHealthScheduleSet(body: body)
        case ("POST", "/bookmarks/health/report"):
            return bookmarkHealthReportExport(body: body)
        case ("GET", "/agent/drafts"):
            return agentDraftCenterList(query: query)
        case ("POST", "/agent/drafts/discard"):
            return agentDraftCenterDiscard(body: body)
        case ("GET", "/dpp/adapters/update-prefs"):
            return dppUpdatePrefsPayload()
        case ("POST", "/dpp/adapters/update-prefs"):
            return dppUpdatePrefsSet(body: body)
        case ("POST", "/video/color-look/apply-batch"):
            return videoColorLookApplyBatch(body: body)
        case ("POST", "/image/batch-watermark/presets/export"):
            return imageWatermarkPresetExport(body: body)
        case ("POST", "/image/batch-watermark/presets/preview"):
            return imageWatermarkPresetPreview(body: body)
        case ("POST", "/image/batch-watermark/presets/apply"):
            return imageWatermarkPresetApply(body: body)
        case ("POST", "/image/batch-watermark/presets/undo"):
            return imageWatermarkPresetUndo()
        case ("GET", "/promotion/reminders"):
            return promotionRemindersState()
        case ("POST", "/promotion/reminders"):
            return promotionRemindersSet(body: body)
        case ("POST", "/diag/bookmark-health/run-scheduled"):
            #if DEBUG
            return bookmarkHealthRunScheduled()
            #else
            return nil
            #endif
        case ("POST", "/diag/conversation-drafts"):
            #if DEBUG
            return agentConversationDraftsDebug(body: body)
            #else
            return nil
            #endif
        case ("POST", "/diag/promotion-reminder/evaluate"):
            #if DEBUG
            return promotionReminderEvaluate(body: body)
            #else
            return nil
            #endif
        default:
            return nil
        }
    }

    // MARK: - B-22

    private static func bookmarkHealthSchedulePayload() -> [String: Any] {
        let monitor = BookmarkHealthMonitor.shared
        let schedule = monitor.schedule
        let formatter = ISO8601DateFormatter()
        var out: [String: Any] = [
            "enabled": schedule.enabled,
            "frequency": schedule.frequency.rawValue,
            "weekday": schedule.weekday,
            "hour": schedule.hour,
            "minute": schedule.minute,
            "limit": schedule.limit,
        ]
        if let next = BookmarkHealthScheduleCore.nextRun(after: Date(), schedule: schedule) {
            out["nextRunAt"] = next.timeIntervalSince1970
            out["nextRunISO"] = formatter.string(from: next)
        } else {
            out["nextRunAt"] = NSNull()
        }
        if let last = monitor.lastScheduledAt {
            out["lastScheduledAt"] = last.timeIntervalSince1970
            out["lastScheduledISO"] = formatter.string(from: last)
        } else {
            out["lastScheduledAt"] = NSNull()
        }
        out["lastRunOutcome"] = monitor.lastRunOutcome ?? NSNull()
        out["lastReportAt"] = BookmarkLinkChecker.shared.lastReportAt?.timeIntervalSince1970 ?? NSNull()
        return out
    }

    private static func bookmarkHealthScheduleState() -> [String: Any] {
        ["ok": true, "schedule": bookmarkHealthSchedulePayload()]
    }

    private static func bookmarkHealthScheduleSet(body: [String: Any]) -> [String: Any] {
        let current = BookmarkHealthMonitor.shared.schedule
        let freqRaw = Self.string(body, "frequency") ?? current.frequency.rawValue
        guard let freq = BookmarkHealthScheduleCore.Frequency(rawValue: freqRaw) else {
            return ["ok": false, "code": "invalid-schedule", "error": "Error: invalid-schedule"]
        }
        let candidate = BookmarkHealthScheduleCore.Schedule(
            enabled: body["enabled"] as? Bool ?? current.enabled,
            frequency: freq,
            weekday: (body["weekday"] as? Int) ?? current.weekday,
            hour: (body["hour"] as? Int) ?? current.hour,
            minute: (body["minute"] as? Int) ?? current.minute,
            limit: (body["limit"] as? Int) ?? current.limit)
        switch BookmarkHealthMonitor.shared.updateSchedule(candidate) {
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        case .success:
            return bookmarkHealthScheduleState()
        }
    }

    private static func bookmarkHealthReportExport(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "code": "invalid-path", "error": "Error: invalid-path"]
        }
        let overwrite = body["overwrite"] as? Bool ?? false
        let confirm = body["confirm"] as? Bool ?? false
        switch BookmarkHealthReportService.export(to: path, overwrite: overwrite, confirm: confirm) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.path, "sha256": receipt.sha256,
                    "bytes": receipt.bytes, "checked": receipt.checked, "dead": receipt.dead,
                    "redirected": receipt.redirected, "limit": receipt.limit,
                    "generatedAt": receipt.generatedAt.timeIntervalSince1970]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        }
    }

    #if DEBUG
    private static func bookmarkHealthRunScheduled() -> [String: Any] {
        let monitor = BookmarkHealthMonitor.shared
        guard monitor.schedule.enabled else {
            return ["ok": false, "code": "disabled", "error": "Error: disabled"]
        }
        monitor.runIfDue(force: true)
        let checker = BookmarkLinkChecker.shared
        return ["ok": true, "running": checker.isRunning, "queued": checker.total,
                "schedule": bookmarkHealthSchedulePayload()]
    }
    #endif

    // MARK: - A-20

    private static func agentDraftCenterPayload(query: String, allProfiles: Bool) -> [String: Any] {
        guard let app = AppState.live else {
            return ["ok": false, "code": "app-not-ready", "error": "Error: app-not-ready"]
        }
        let session = AgentScheduler.shared.deliveryTarget ?? AgentScheduler.shared.liveSessions().last?.store
        let profileID = session?.profileID
        let rows = AgentConversationDraftCenterService.snapshot(
            conversationStore: app.conversationStore, query: query,
            profileID: profileID, allProfiles: allProfiles)
        let items: [[String: Any]] = rows.map { row in
            let s = row.summary
            var item: [String: Any] = [
                "conversationID": s.conversationID.uuidString,
                "title": s.title,
                "updatedAt": s.updatedAt.timeIntervalSince1970,
                "hasDraft": s.hasDraft,
                "draftImageCount": s.draftImageCount,
                "draftAttachmentCount": s.draftAttachmentCount,
                "queuedCount": s.queuedCount,
                "queued": s.queued.map { q -> [String: Any] in
                    ["textPreview": q.textPreview, "imageCount": q.imageCount,
                     "attachmentCount": q.attachmentCount, "hasQuote": q.hasQuote,
                     "origin": q.origin]
                },
                "active": row.live != nil,
            ]
            if let preview = s.draftPreview { item["draftPreview"] = preview }
            if let live = row.live { item["window"] = live.window; item["busy"] = live.busy }
            return item
        }
        return ["ok": true, "count": items.count, "items": items]
    }

    private static func agentDraftCenterList(query: [String: String]) -> [String: Any] {
        return agentDraftCenterPayload(query: query["query"] ?? "",
                                       allProfiles: query["allProfiles"] == "1")
    }

    private static func agentDraftCenterDiscard(body: [String: Any]) -> [String: Any] {
        guard let app = AppState.live else {
            return ["ok": false, "code": "app-not-ready", "error": "Error: app-not-ready"]
        }
        guard let raw = Self.string(body, "conversationID"), let id = UUID(uuidString: raw),
              let mode = Self.string(body, "mode") else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        switch AgentConversationDraftCenterService.discard(
            conversationStore: app.conversationStore, conversationID: id,
            modeRaw: mode, confirm: body["confirm"] as? Bool ?? false) {
        case .success(let cleared):
            return ["ok": true, "conversationID": cleared.conversationID.uuidString,
                    "draft": cleared.draftCleared, "queued": cleared.queuedCleared]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.errorDescription ?? failure.code]
        }
    }

    #if DEBUG
    private static func agentConversationDraftsDebug(body: [String: Any]) -> [String: Any] {
        guard let app = AppState.live else {
            return ["ok": false, "code": "app-not-ready", "error": "Error: app-not-ready"]
        }
        let store = app.conversationStore
        let action = Self.string(body, "action") ?? "seed"
        if action == "clear" {
            if let raw = Self.string(body, "conversationID"), let id = UUID(uuidString: raw) {
                store.delete(id)
            } else {
                store.conversations.filter { conv in
                    conv.title.hasPrefix("v0949-draft-")
                }.map(\.id).forEach { store.delete($0) }
            }
            DiskStore.flushSync()
            return ["ok": true]
        }
        guard action == "seed" else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let id = Self.string(body, "conversationID").flatMap(UUID.init(uuidString:)) ?? UUID()
        let title = Self.string(body, "title") ?? "v0949-draft-\(id.uuidString.prefix(8))"
        let now = Date()
        var conv = Conversation(id: id, title: title, createdAt: now, updatedAt: now, messages: [])
        let draftText = Self.string(body, "draft") ?? ""
        if !draftText.isEmpty {
            var images: [String]? = nil
            if body["rich"] as? Bool == true {
                images = ["data:image/png;base64,AA=="]
            }
            var quote: QuotedMessage? = nil
            if body["quote"] as? Bool == true {
                quote = QuotedMessage(messageID: UUID(), role: "assistant", excerpt: "quoted fixture preview")
            }
            var attachments: [AttachmentCore.Attachment]? = nil
            if body["rich"] as? Bool == true {
                attachments = [AttachmentCore.Attachment(id: UUID(), name: "fixture.txt", kind: .text,
                                                          text: "SECRET_ATTACHMENT_BODY", truncated: false)]
            }
            conv.inputDraft = AgentInputDraft(text: draftText, quoted: quote, images: images,
                                              attachments: attachments, updatedAt: now)
        }
        let queuedTexts = body["queued"] as? [String] ?? []
        if body["legacy"] as? Bool == true {
            conv.queuedMessages = queuedTexts
        } else if !queuedTexts.isEmpty {
            let records = queuedTexts.enumerated().map { idx, text in
                AgentQueuedDraft(text: text, origin: idx == 0 ? "user" : "system", createdAt: now)
            }
            conv.queuedDraftRecords = records
        }
        store.saveWithBackup(conv)
        DiskStore.flushSync()
        return ["ok": true, "conversationID": id.uuidString, "title": title]
    }
    #endif

    // MARK: - F-20

    private static func dppUpdatePrefsPayload() -> [String: Any] {
        var out: [String: Any] = ["ok": true]
        out.merge(DPPAdapterUpdatePrefsStore.shared.bridgeState()) { _, new in new }
        return out
    }

    private static func dppUpdatePrefsSet(body: [String: Any]) -> [String: Any] {
        guard let action = Self.string(body, "action"), let name = Self.string(body, "name") else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let store = DPPAdapterUpdatePrefsStore.shared
        switch action {
        case "ignore":
            guard DPPAdapterStore.shared.adapters.contains(where: { $0.name == name }) else {
                return ["ok": false, "code": "adapter-not-found", "error": "Error: adapter-not-found"]
            }
            guard let digest = Self.string(body, "digest") else {
                return ["ok": false, "code": "invalid-digest", "error": "Error: invalid-digest"]
            }
            let version = body["version"] as? Int
            switch store.ignore(name: name, digest: digest, version: version) {
            case .failure(let failure):
                return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
            case .success:
                return dppUpdatePrefsPayload()
            }
        case "clear":
            store.clear(name: name)
            return dppUpdatePrefsPayload()
        default:
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
    }

    // MARK: - V-21

    private static func videoColorLookApplyBatch(body: [String: Any]) -> [String: Any] {
        guard let store = VideoEditorStore.resolve(body) else {
            return ["ok": false, "code": "no-session", "error": "Error: no-session"]
        }
        guard let rawLook = Self.string(body, "lookID"), let lookID = UUID(uuidString: rawLook) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        var clipIDs: [UUID]? = nil
        if let rawList = body["clipIDs"] as? [String] {
            var parsed: [UUID] = []
            for raw in rawList {
                guard let id = UUID(uuidString: raw) else {
                    return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
                }
                parsed.append(id)
            }
            clipIDs = parsed
        }
        switch store.applyColorLookBatch(lookID, clipIDs: clipIDs) {
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        case .success(let outcome):
            return ["ok": true, "applied": outcome.appliedIDs.count,
                    "unchanged": outcome.unchangedIDs.count,
                    "skipped": outcome.skippedNonVisualIDs.count,
                    "changed": outcome.changed,
                    "undoAvailable": store.canUndo]
        }
    }

    // MARK: - I-20

    private static func imageWatermarkPresetExport(body: [String: Any]) -> [String: Any] {
        guard let parent = Self.string(body, "parent"), !parent.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        switch ImageWatermarkPresetPackService.export(toParent: parent) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.url.path, "presetCount": receipt.presetCount,
                    "assetCount": receipt.assetCount, "contentHash": receipt.contentHash]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        }
    }

    private static func imageWatermarkPresetPreview(body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "packURL"), !raw.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let policyRaw = Self.string(body, "policy") ?? "rename"
        guard let policy = ImageWatermarkPresetPackCore.ConflictPolicy(rawValue: policyRaw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        switch ImageWatermarkPresetPackService.preview(packURL: url, policy: policy) {
        case .success(let preview):
            return ["ok": true, "planID": preview.planID.uuidString, "planHash": preview.planHash,
                    "policy": preview.policy.rawValue, "contentHash": preview.contentHash,
                    "counts": preview.counts, "resultingCount": preview.resultingCount,
                    "requiresConfirmReplace": preview.requiresConfirmReplace,
                    "presetCount": preview.presetCount, "assetCount": preview.assetCount,
                    "items": preview.items.map { item in
                        var row: [String: Any] = ["index": item.index, "name": item.name,
                                                  "finalName": item.finalName, "action": item.action]
                        if let existing = item.existingName { row["existingName"] = existing }
                        if let sha = item.assetSHA { row["assetSHA"] = sha }
                        return row
                    }]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        }
    }

    private static func imageWatermarkPresetApply(body: [String: Any]) -> [String: Any] {
        guard let rawPlan = Self.string(body, "planID"), let planID = UUID(uuidString: rawPlan),
              let planHash = Self.string(body, "planHash") else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let confirmReplace = body["confirmReplace"] as? Bool ?? false
        switch ImageWatermarkPresetPackService.apply(planID: planID, planHash: planHash,
                                                     confirmReplace: confirmReplace) {
        case .success(let receipt):
            return ["ok": true, "presetCount": receipt.presetCount,
                    "added": receipt.preview.counts["add"] ?? 0,
                    "renamed": receipt.preview.counts["rename"] ?? 0,
                    "replaced": receipt.preview.counts["replace"] ?? 0,
                    "skipped": receipt.preview.counts["skip"] ?? 0,
                    "undoAvailable": receipt.undoAvailable]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        }
    }

    private static func imageWatermarkPresetUndo() -> [String: Any] {
        switch ImageWatermarkPresetPackService.undoLastApply() {
        case .success(let receipt):
            return ["ok": true, "restoredCount": receipt.restoredCount,
                    "removedAssetCount": receipt.removedAssetCount]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        }
    }

    // MARK: - P-21

    private static func promotionRemindersState() -> [String: Any] {
        let store = PromotionReminderStore.shared
        let cfg = store.config
        let entries = PromotionCalendar.entries(posts: PromotionStore.shared.posts,
                                                campaigns: PromotionStore.shared.campaigns,
                                                now: Date())
        let queue = PromotionCalendar.todayQueue(entries, now: Date())
        var state: [String: Any] = [
            "lastEvaluatedDay": store.state.lastEvaluatedDay ?? NSNull(),
            "lastDeliveredDay": store.state.lastDeliveredDay ?? NSNull(),
            "lastOutcome": store.state.lastOutcome ?? NSNull(),
            "handledSlotKeys": store.state.handledSlotKeys ?? [],
        ]
        if let fired = store.state.lastFiredAt {
            state["lastFiredAt"] = fired.timeIntervalSince1970
        }
        let slots: [[String: Any]] = cfg.slots.map {
            ["id": $0.id, "hour": $0.hour, "minute": $0.minute]
        }
        return ["ok": true,
                "config": ["enabled": cfg.enabled, "hour": cfg.hour, "minute": cfg.minute,
                           "slots": slots, "weekdays": cfg.weekdays],
                "state": state,
                "todayDue": queue.count,
                "todayOverdue": queue.filter(\.overdue).count,
                "lastOutcome": store.lastOutcome ?? NSNull()]
    }

    private static func promotionRemindersSet(body: [String: Any]) -> [String: Any] {
        let store = PromotionReminderStore.shared
        let current = store.config
        let enabled = body["enabled"] as? Bool ?? current.enabled
        let result: Result<PromotionReminderCore.Config, PromotionReminderCore.Failure>
        if body["slots"] != nil || body["weekdays"] != nil {
            var slots = current.slots
            if let rawSlots = body["slots"] {
                guard let array = rawSlots as? [[String: Any]] else {
                    return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
                }
                var parsed: [PromotionReminderCore.Slot] = []
                for row in array {
                    guard let h = row["hour"] as? Int, let m = row["minute"] as? Int else {
                        return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
                    }
                    let id = (row["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                        ?? PromotionReminderCore.Slot(hour: h, minute: m).id
                    parsed.append(PromotionReminderCore.Slot(id: id, hour: h, minute: m))
                }
                slots = parsed
            }
            var weekdays = current.weekdays
            if let rawDays = body["weekdays"] {
                guard let array = rawDays as? [Int] else {
                    return ["ok": false, "code": "invalid-weekday", "error": "Error: invalid-weekday"]
                }
                weekdays = array
            }
            result = store.updateConfig(enabled: enabled, slots: slots, weekdays: weekdays)
        } else if body["hour"] != nil || body["minute"] != nil {
            let hour = body["hour"] as? Int ?? current.hour
            let minute = body["minute"] as? Int ?? current.minute
            result = store.updateConfig(enabled: enabled, hour: hour, minute: minute)
        } else {
            result = store.updateConfig(enabled: enabled, slots: current.slots,
                                        weekdays: current.weekdays)
        }
        switch result {
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        case .success:
            break
        }
        var payload = promotionRemindersState()
        payload["ok"] = true
        if body["runNow"] as? Bool == true {
            let outcome = store.runIfDue(forceTime: body["forceTime"] as? Bool ?? false,
                                         forcedSlotID: body["slotID"] as? String)
            payload["runOutcome"] = outcome
            let updated = promotionRemindersState()
            for (k, v) in updated where k != "ok" { payload[k] = v }
        }
        return payload
    }

    #if DEBUG
    private static func promotionReminderEvaluate(body: [String: Any]) -> [String: Any] {
        let store = PromotionReminderStore.shared
        var now = Date()
        if let raw = body["now"] as? Double {
            now = Date(timeIntervalSince1970: raw)
        } else if let raw = body["now"] as? Int {
            now = Date(timeIntervalSince1970: TimeInterval(raw))
        } else if let text = body["now"] as? String, let parsed = Double(text) {
            now = Date(timeIntervalSince1970: parsed)
        }
        let outcome = store.runIfDue(now: now, forceTime: body["force"] as? Bool ?? true,
                                     forcedSlotID: body["slotID"] as? String)
        var payload = promotionRemindersState()
        payload["runOutcome"] = outcome
        return payload
    }
    #endif

    /// v0.9.49 新端点自描述（并入 GET / 的 endpointCatalog）。
    static func v0949EndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        func ep(_ method: String, _ path: String, _ description: String,
                params: [String] = [], example: String) {
            eps.append(["method": method, "path": path, "description": description,
                        "params": params,
                        "example": "curl -s \(method == "GET" ? "" : "-X \(method) ")\(Self.baseURL)\(path) → \(example)"])
        }
        ep("GET", "/bookmarks/health/schedule", "Bookmark health schedule/config/next/last state (v0.9.49 B-22; no bookmark list)", example: "…/bookmarks/health/schedule")
        ep("POST", "/bookmarks/health/schedule", "Save bookmark health schedule (v0.9.49 B-22; daily/weekly, hour/minute/limit; disabled by default)", params: ["enabled?:bool", "frequency?:daily|weekly", "weekday?:int(1-7)", "hour?:int", "minute?:int", "limit?:50|100|200"], example: #"-d '{"enabled":true,"frequency":"weekly","weekday":2,"hour":9,"minute":0,"limit":100}'"#)
        ep("POST", "/bookmarks/health/report", "Export self-verifying bookmark health report JSON (v0.9.49 B-22; anomalies only, hash verified, backup/confirm overwrite)", params: ["path:string", "overwrite?:bool", "confirm?:bool"], example: #"-d '{"path":"/tmp/health.json"}'"#)
        ep("POST", "/diag/bookmark-health/run-scheduled", "DEBUG-only: run the enabled bookmark health schedule now via the monitor path (v0.9.49 B-22 E2E)", example: "-d '{}'")
        ep("GET", "/agent/drafts", "List conversation drafts/queued messages (v0.9.49 A-20; previews/counts only, no base64/attachment bodies)", params: ["query?:string", "allProfiles?:1"], example: "…/agent/drafts")
        ep("POST", "/agent/drafts/discard", "Discard draft/queue/all for an inactive conversation with confirmation (v0.9.49 A-20; active conversations rejected)", params: ["conversationID:uuid", "mode:draft|queue|all", "confirm:true"], example: #"-d '{"conversationID":"<uuid>","mode":"all","confirm":true}'"#)
        ep("POST", "/diag/conversation-drafts", "DEBUG-only: seed/clear conversation draft fixtures (v0.9.49 A-20 E2E)", params: ["action?:seed|clear", "conversationID?:uuid", "title?:string", "draft?:string", "queued?:[string]", "rich?:bool", "quote?:bool", "legacy?:bool"], example: #"-d '{"action":"seed","draft":"hello","queued":["queued"]}'"#)
        ep("GET", "/dpp/adapters/update-prefs", "DPP ignored update preferences (v0.9.49 F-20; per-adapter normalized digest)", example: "…/dpp/adapters/update-prefs")
        ep("POST", "/dpp/adapters/update-prefs", "Ignore or clear a DPP adapter update by normalized remote digest (v0.9.49 F-20; does not install/trust)", params: ["action:ignore|clear", "name:string", "digest?:string", "version?:int"], example: #"-d '{"action":"ignore","name":"demo","digest":"<sha256>"}'"#)
        ep("POST", "/video/color-look/apply-batch", "Apply a project Color Look to selected video clips in one undo step (v0.9.49 V-21; non-video skipped, missing target zero-write)", params: ["lookID:uuid", "clipIDs?:[uuid]", "session?:uuid", "file?:string"], example: #"-d '{"lookID":"<uuid>","clipIDs":["<uuid>"]}'"#)
        ep("POST", "/image/batch-watermark/presets/export", "Export batch watermark presets as a directory pack with managed image assets (v0.9.49 I-20; no absolute paths)", params: ["parent:string"], example: #"-d '{"parent":"/tmp"}'"#)
        ep("POST", "/image/batch-watermark/presets/preview", "Read-only preview of a watermark preset pack with conflict policy (v0.9.49 I-20; planID/TTL/hash)", params: ["packURL:string", "policy?:rename|skip|replace"], example: #"-d '{"packURL":"/tmp/DesireWatermarkPresetPack-…","policy":"rename"}'"#)
        ep("POST", "/image/batch-watermark/presets/apply", "Apply a previewed watermark preset pack (v0.9.49 I-20; replace needs confirmReplace, one-step undo)", params: ["planID:uuid", "planHash:string", "confirmReplace?:bool"], example: #"-d '{"planID":"<uuid>","planHash":"<sha256>"}'"#)
        ep("POST", "/image/batch-watermark/presets/undo", "Undo the last applied watermark preset pack (v0.9.49 I-20; restores presets, cleans new unreferenced assets)", example: "-d '{}'")
        ep("GET", "/promotion/reminders", "Operations calendar reminder config/state (v0.9.49 P-21 / v0.9.50 P-22 slots/weekdays; no titles)", example: "…/promotion/reminders")
        ep("POST", "/promotion/reminders", "Configure operations calendar reminder: slots≤4 + weekdays 1=Sun…7=Sat (v0.9.50 P-22) or legacy hour/minute; optionally run now; respects notification gate", params: ["enabled?:bool", "slots?:[{id?,hour,minute}]", "weekdays?:[int]", "hour?:int", "minute?:int", "runNow?:bool", "forceTime?:bool", "slotID?:string"], example: #"-d '{"enabled":true,"slots":[{"hour":9,"minute":0},{"hour":18,"minute":0}],"weekdays":[2,3,4,5,6]}'"#)
        ep("POST", "/diag/promotion-reminder/evaluate", "DEBUG-only: evaluate reminder at an injected time (v0.9.49 P-21 / v0.9.50 P-22 slotID; forceTime defaults true)", params: ["now?:epoch", "force?:bool", "slotID?:string"], example: #"-d '{"now":1790000000,"slotID":"<slotID>"}'"#)
        return eps
    }
}
