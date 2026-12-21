import Foundation

/// v0.9.48 新功能桥端点（集中扩展，避免改主 dispatch 大块）。
extension AutomationServer {
    static func v0948Endpoint(method: String, path: String, query: [String: String],
                              body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("POST", "/bookmarks/redirects/preview"):
            return bookmarkRedirectPreview(body)
        case ("POST", "/bookmarks/redirects/apply"):
            return bookmarkRedirectApply(body)
        case ("POST", "/bookmarks/redirects/undo"):
            return bookmarkRedirectUndo(body)
        case ("POST", "/dpp/adapters/update/preview"):
            return await dppUpdatePreview(body)
        case ("POST", "/dpp/adapters/update/apply"):
            return dppUpdateApply(body)
        case ("GET", "/spreadsheet/sheets"):
            return spreadsheetSheets(query: query)
        case ("POST", "/documents/spreadsheet/sheet-op"):
            return spreadsheetSheetOp(body: body)
        case ("GET", "/promotion/calendar/ics/preview"):
            return promotionICSPreview(query: query)
        case ("POST", "/promotion/calendar/ics/export"):
            return promotionICSExport(body: body)
        case ("POST", "/image/batch-watermark/start"):
            return imageBatchWatermarkStart(body: body)
        case ("GET", "/image/batch-watermark/manifest"):
            return imageBatchWatermarkManifest(query: query)
        case ("POST", "/image/batch-watermark/retry"):
            return imageBatchWatermarkRetry(body: body)
        case ("POST", "/diag/agent-draft"):
            #if DEBUG
            return agentDraftDebug(body: body)
            #else
            return nil
            #endif
        default:
            return nil
        }
    }

    private static func planJSON(_ plan: BookmarkRedirectPlanCore.Plan) -> [String: Any] {
        [
            "planID": plan.planID,
            "counts": plan.counts,
            "defaultSelectedIDs": plan.defaultSelectedIDs.map(\.uuidString).sorted(),
            "items": plan.items.map { item in
                ["id": item.id.uuidString, "title": item.title,
                 "oldURL": item.oldURL, "destination": item.destination,
                 "classification": item.classification.rawValue,
                 "selectable": item.selectable] as [String: Any]
            },
        ]
    }

    private static func redirectEntries(_ body: [String: Any]) -> [BookmarkRedirectPlanCore.Entry] {
        ((body["entries"] as? [[String: Any]]) ?? []).compactMap { row in
            guard let id = UUID(uuidString: row["id"] as? String ?? ""),
                  let old = row["oldURL"] as? String,
                  let dest = row["destination"] as? String else { return nil }
            return BookmarkRedirectPlanCore.Entry(id: id, title: row["title"] as? String ?? "",
                                                  oldURL: old, destination: dest)
        }
    }

    private static func bookmarkRedirectPreview(_ body: [String: Any]) -> [String: Any] {
        guard let store = AppState.live?.bookmarkStore else {
            return ["ok": false, "code": "unavailable", "error": "Error: unavailable"]
        }
        var entries = redirectEntries(body)
        if entries.isEmpty {
            entries = BookmarkLinkChecker.shared.redirected.compactMap { row in
                let id = row.bookmarkID ?? store.find(url: row.url)?.id
                guard let id else { return nil }
                return BookmarkRedirectPlanCore.Entry(id: id, title: row.title,
                                                      oldURL: row.url, destination: row.destination)
            }
        }
        guard !entries.isEmpty else {
            return ["ok": false, "code": "no-report", "error": "Error: no-report"]
        }
        switch store.makeRedirectPlan(entries: entries) {
        case .failure(let error):
            return ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
        case .success(let plan):
            var out = planJSON(plan)
            out["ok"] = true
            return out
        }
    }

    private static func bookmarkRedirectApply(_ body: [String: Any]) -> [String: Any] {
        guard let store = AppState.live?.bookmarkStore else {
            return ["ok": false, "code": "unavailable", "error": "Error: unavailable"]
        }
        let entries = redirectEntries(body)
        guard !entries.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let ids = Set((body["bookmarkIDs"] as? [String] ?? []).compactMap(UUID.init(uuidString:)))
        let confirm = body["confirm"] as? Bool ?? false
        let planHash = body["planHash"] as? String ?? ""
        switch store.makeRedirectPlan(entries: entries) {
        case .failure(let error):
            return ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
        case .success(let plan):
            switch store.applyRedirectPlan(plan, planID: planHash.isEmpty ? plan.planID : planHash,
                                           selected: ids, confirm: confirm) {
            case .success(let count):
                return ["ok": true, "updated": count, "canUndo": store.canUndoRedirectUpdate]
            case .failure(let error):
                return ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
            }
        }
    }

    private static func bookmarkRedirectUndo(_ body: [String: Any]) -> [String: Any] {
        guard let store = AppState.live?.bookmarkStore else {
            return ["ok": false, "code": "unavailable", "error": "Error: unavailable"]
        }
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "code": "confirm-required", "error": "Error: confirm-required"]
        }
        switch store.undoLastRedirectUpdate() {
        case .success(let count):
            return ["ok": true, "restored": count]
        case .failure(let error):
            var out: [String: Any] = ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
            if case .conflict(let ids) = error { out["ids"] = ids.map(\.uuidString).sorted() }
            return out
        }
    }

    private static func dppPlanJSON(_ plan: DPPAdapterUpdatePreviewService.Plan) -> [String: Any] {
        let r = plan.report
        func diff(_ d: DPPAdapterHistoryDiffCore.NamedDiff) -> [String: Any] {
            ["added": d.added, "removed": d.removed, "changed": d.changed, "truncated": d.truncated]
        }
        var out: [String: Any] = [
            "ok": true,
            "planID": plan.planID.uuidString,
            "name": plan.name,
            "sourceURL": plan.sourceURL,
            "rawSHA256": plan.rawSHA256,
            "signatureState": plan.signatureState,
            "pinState": plan.pinState,
            "riskFlags": r.riskFlags.map { ["code": $0.code, "severity": $0.severity, "detail": $0.detail] },
            "downloadChanged": r.downloadChanged,
            "diff": ["hosts": diff(r.hosts), "pathPrefixes": diff(r.pathPrefixes),
                     "actions": diff(r.actions), "views": diff(r.views)],
        ]
        if let fp = plan.signerFingerprint { out["signerFingerprint"] = fp }
        return out
    }

    private static func dppUpdatePreview(_ body: [String: Any]) async -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        switch await DPPAdapterUpdatePreviewService.preview(name: name) {
        case .failure(let failure as DPPAdapterUpdatePreviewCore.Failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        case .failure(let error):
            return ["ok": false, "code": "preview-failed", "error": "Error: \(error.localizedDescription)"]
        case .success(let plan):
            return dppPlanJSON(plan)
        }
    }

    private static func dppUpdateApply(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "planID"), let id = UUID(uuidString: raw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let confirm = body["confirm"] as? Bool ?? false
        do {
            let installed = try DPPAdapterUpdatePreviewService.apply(
                planID: id, confirm: confirm,
                expectedSHA256: Self.string(body, "expectedSHA256"))
            var installedRow: [String: Any] = ["name": installed.name,
                                               "packageHash": installed.packageHash ?? ""]
            if let version = installed.version { installedRow["version"] = version }
            else { installedRow["version"] = NSNull() }
            return ["ok": true, "installed": installedRow]
        } catch let failure as DPPAdapterUpdatePreviewCore.Failure {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        } catch {
            return ["ok": false, "code": "install-failed", "error": "Error: \(error.localizedDescription)"]
        }
    }

    private static func spreadsheetSheets(query: [String: String]) -> [String: Any] {
        guard let path = query["path"], !path.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        do {
            let sheets = try XLSXSheetStructureService.inspect(path: path)
            return ["ok": true, "sheets": sheets.enumerated().map { index, s in
                ["key": s.partPath, "name": s.name, "sheetId": s.sheetID, "ordinal": index + 1]
            }]
        } catch let failure as XLSXSheetStructureService.Failure {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        } catch {
            return ["ok": false, "code": "io-failed", "error": "Error: io-failed"]
        }
    }

    private static func spreadsheetSheetOp(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), let opName = Self.string(body, "op") else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let sheet = (body["sheet"] as? Int) ?? Int(Self.string(body, "sheet") ?? "") ?? 0
        let name = Self.string(body, "name")
        let op: XLSXSheetStructureService.Op
        switch opName {
        case "add":
            let after = (body["after"] as? Int) ?? Int(Self.string(body, "after") ?? "")
            op = .add(name: name, after: after)
        case "duplicate":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            op = .duplicate(sheet, name: name)
        case "rename":
            guard sheet >= 1, let name, !name.isEmpty else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            op = .rename(sheet, name: name)
        case "delete":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            guard body["confirm"] as? Bool == true else {
                return ["ok": false, "code": "confirm-required", "error": "Error: confirm-required"]
            }
            op = .delete(sheet)
        case "move":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            let direction = Self.string(body, "direction") ?? "right"
            let to = (body["to"] as? Int) ?? (sheet + (direction == "left" ? -1 : 1))
            op = .move(sheet, to: to)
        default:
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        do {
            let outcome = try XLSXSheetStructureService.perform(
                path: path, op: op, output: Self.string(body, "outPath") ?? Self.string(body, "output"))
            return ["ok": true, "op": opName, "output": outcome.outputURL.path,
                    "sheets": outcome.sheets.enumerated().map { index, s in
                        ["key": s.partPath, "name": s.name, "sheetId": s.sheetID, "ordinal": index + 1]
                    }]
        } catch let failure as XLSXSheetStructureService.Failure {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        } catch {
            return ["ok": false, "code": "io-failed", "error": "Error: io-failed"]
        }
    }

    private static func icsOptions(_ dict: [String: Any]) -> PromotionCalendarICSCore.Options {
        var o = PromotionCalendarICSCore.Options()
        if let v = dict["drafts"] as? Bool { o.drafts = v }
        if let v = dict["published"] as? Bool { o.published = v }
        if let v = dict["campaigns"] as? Bool { o.campaigns = v }
        if let v = dict["runbook"] as? Bool { o.runbook = v }
        if let v = dict["runbookDone"] as? Bool { o.runbookDone = v }
        return o
    }

    private static func icsOptions(query: [String: String]) -> PromotionCalendarICSCore.Options {
        var dict: [String: Any] = [:]
        for (k, v) in query {
            if ["drafts", "published", "campaigns", "runbook", "runbookDone"].contains(k) {
                dict[k] = v == "1" || v.lowercased() == "true"
            }
        }
        return icsOptions(dict)
    }

    private static func promotionICSPreview(query: [String: String]) -> [String: Any] {
        let preview = PromotionCalendarICSService.preview(options: icsOptions(query: query))
        var out: [String: Any] = [
            "ok": true, "total": preview.counts.total,
            "drafts": preview.counts.drafts, "published": preview.counts.published,
            "campaigns": preview.counts.campaigns, "runbook": preview.counts.runbook,
            "truncated": preview.truncated,
        ]
        let fmt = ISO8601DateFormatter()
        if let first = preview.firstDate { out["firstDate"] = fmt.string(from: first) }
        if let last = preview.lastDate { out["lastDate"] = fmt.string(from: last) }
        return out
    }

    private static func promotionICSExport(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let options = icsOptions(body)
        let overwrite = body["overwrite"] as? Bool ?? false
        switch PromotionCalendarICSService.export(path: path, options: options, overwrite: overwrite) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.path, "bytes": receipt.bytes,
                    "events": receipt.events, "sha256": receipt.sha256]
        case .failure(let failure):
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
        }
    }

    private static func watermarkParams(_ raw: [String: Any]) -> ImageWatermarkParams {
        let kind: ImageWatermarkParams.Kind = (raw["kind"] as? String)?.lowercased() == "image" ? .image : .text
        var p = ImageWatermarkParams(kind: kind,
                                     text: raw["text"] as? String ?? "",
                                     imagePath: raw["imagePath"] as? String ?? "",
                                     position: raw["position"] as? Int ?? 8)
        if let v = raw["opacity"] as? Double { p.opacity = v }
        if let v = raw["scale"] as? Double { p.scale = v }
        if let v = raw["rotation"] as? Double { p.rotation = v }
        if let v = raw["tile"] as? Bool { p.tile = v }
        if let v = raw["tileSpacing"] as? Double { p.tileSpacing = v }
        if let v = raw["colorHex"] as? String { p.colorHex = v }
        return p
    }

    private static func imageBatchWatermarkStart(body: [String: Any]) -> [String: Any] {
        guard let folder = Self.string(body, "folder"), !folder.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let params = watermarkParams((body["watermark"] as? [String: Any]) ?? body)
        let resolved = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
        switch ImageBatchWatermarkStore.shared.start(folder: resolved, params: params, conversationID: nil) {
        case .success(let jobID):
            return ["ok": true, "jobID": jobID.uuidString]
        case .failure(let error):
            return ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
        }
    }

    private static func imageBatchWatermarkManifest(query: [String: String]) -> [String: Any] {
        guard let raw = query["jobID"], let id = UUID(uuidString: raw),
              let job = JobStore.shared.job(id: id), job.source == "image-batch-watermark",
              let artifact = job.artifactURL else {
            return ["ok": false, "code": "invalid-job", "error": "Error: invalid-job"]
        }
        let outDir = URL(fileURLWithPath: artifact)
        switch ImageBatchWatermarkStore.loadManifest(outputDir: outDir) {
        case .failure(let error):
            return ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
        case .success(let manifest):
            guard let data = ImageBatchWatermarkManifestCore.encode(manifest),
                  let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else {
                return ["ok": false, "code": "manifest-invalid", "error": "Error: manifest-invalid"]
            }
            var out = obj
            out["ok"] = true
            out["jobState"] = job.state.rawValue
            return out
        }
    }

    private static func imageBatchWatermarkRetry(body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "jobID"), let id = UUID(uuidString: raw) else {
            return ["ok": false, "code": "invalid-job", "error": "Error: invalid-job"]
        }
        switch ImageBatchWatermarkStore.shared.retryFailed(jobID: id) {
        case .success(let outcome):
            return ["ok": true, "jobID": outcome.jobID.uuidString, "retried": outcome.retried]
        case .failure(let error):
            return ["ok": false, "code": error.code, "error": "Error: \(error.code)"]
        }
    }

    #if DEBUG
    private static func agentDraftDebug(body: [String: Any]) -> [String: Any] {
        guard let store = AgentScheduler.shared.deliveryTarget else {
            return ["ok": false, "code": "no-session", "error": "Error: no-session"]
        }
        let action = Self.string(body, "action") ?? "state"
        switch action {
        case "set":
            let text = Self.string(body, "text") ?? ""
            store.updateCurrentInputDraft(text: text, quoted: nil, images: [], attachments: [])
            return ["ok": true, "draft": store.restoredInputDraft()?.text ?? ""]
        case "clear":
            store.clearCurrentInputDraft()
            return ["ok": true]
        default:
            var out: [String: Any] = ["ok": true,
                                      "conversationID": store.conversationId?.uuidString ?? NSNull(),
                                      "draft": store.restoredInputDraft()?.text ?? ""]
            out["queuedCount"] = store.queuedMessages.count
            out["queued"] = store.queuedMessages.map { q in
                ["text": q.text, "origin": q.origin == .system ? "system" : "user",
                 "imageCount": q.images?.count ?? 0, "attachmentCount": q.attachments.count,
                 "hasQuote": q.quote != nil] as [String: Any]
            }
            return out
        }
    }
    #endif
}
