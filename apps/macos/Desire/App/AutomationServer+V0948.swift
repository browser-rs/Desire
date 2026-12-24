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
        case ("POST", "/video/color-look-pack/export"):
            return videoColorLookPackExport(body)
        case ("POST", "/video/color-look-pack/preview"):
            return videoColorLookPackPreview(body)
        case ("POST", "/video/color-look-pack/apply"):
            return videoColorLookPackApply(body)
        case ("POST", "/diag/agent-draft"):
            #if DEBUG
            return agentDraftDebug(body: body)
            #else
            return nil
            #endif
        case ("POST", "/diag/image-batch-watermark/hold"):
            #if DEBUG
            return imageBatchWatermarkHold(body: body)
            #else
            return nil
            #endif
        case ("POST", "/diag/image-batch-watermark/preset"):
            #if DEBUG
            return imageBatchWatermarkPresetDebug(body)
            #else
            return nil
            #endif
        case ("POST", "/diag/dpp/update/preview-local"):
            #if DEBUG
            return dppLocalUpdatePreview(body: body)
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
        case .failure(let error as DPPAdapterStore.ImportError):
            return dppImportErrorResponse(error)
        case .failure(let error):
            return ["ok": false, "code": "preview-failed", "error": "Error: \(error.localizedDescription)"]
        case .success(let plan):
            return dppPlanJSON(plan)
        }
    }

    private static func dppImportErrorResponse(_ error: DPPAdapterStore.ImportError) -> [String: Any] {
        let code: String
        switch error {
        case .invalid: code = "invalid-input"
        case .notFound: code = "adapter-not-found"
        case .checksumMismatch: code = "checksum-mismatch"
        case .needsConfirmation: code = "confirm-required"
        case .unsignedRemote: code = "unsigned-remote"
        case .invalidSignature: code = "invalid-signature"
        case .untrustedKey: code = "untrusted-key"
        case .versionPinned: code = "version-pinned"
        case .backupFailed: code = "backup-failed"
        }
        return ["ok": false, "code": code, "error": "Error: \(code)",
                "message": error.localizedDescription]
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
        } catch let error as DPPAdapterStore.ImportError {
            return dppImportErrorResponse(error)
        } catch {
            return ["ok": false, "code": "install-failed", "error": "Error: \(error.localizedDescription)"]
        }
    }

    private static func spreadsheetSheets(query: [String: String]) -> [String: Any] {
        guard let path = query["path"], !path.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        do {
            let detailed = try XLSXSheetStructureService.inspectDetailed(path: path)
            let sheets = detailed.sheets
            return ["ok": true, "structureProtected": detailed.structureProtected,
                    "sheets": sheets.enumerated().map { index, s in
                ["key": s.partPath, "name": s.name, "sheetId": s.sheetID,
                 "ordinal": index + 1, "visibility": s.visibility.rawValue,
                 "visible": s.visibility == .visible, "protected": s.protected] as [String: Any]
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
        case "delete-preview":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            do {
                let preview = try XLSXSheetStructureService.previewDelete(path: path, ordinal: sheet)
                var payload: [String: Any] = [
                    "ok": true, "op": opName,
                    "referencingParts": preview.referencingParts,
                    "referenceCount": preview.referenceCount,
                ]
                if let unsupported = preview.unsupported { payload["unsupported"] = unsupported }
                if preview.truncated { payload["truncated"] = true }
                return payload
            } catch let failure as XLSXSheetStructureService.Failure {
                return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
            } catch {
                return ["ok": false, "code": "io-failed", "error": "Error: io-failed"]
            }
        case "move":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            let direction = Self.string(body, "direction") ?? "right"
            let to = (body["to"] as? Int) ?? (sheet + (direction == "left" ? -1 : 1))
            op = .move(sheet, to: to)
        case "hide":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            op = .hide(sheet)
        case "show":
            guard sheet >= 1 else { return ["ok": false, "code": "invalid-index", "error": "Error: invalid-index"] }
            op = .show(sheet)
        default:
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        do {
            // v0.9.52 O-25：delete 可选 rewriteReferences=true 将引用改写为 #REF!（默认 false 保持旧拒绝）。
            let rewrite = opName == "delete" && (body["rewriteReferences"] as? Bool == true)
            let outcome = try XLSXSheetStructureService.perform(
                path: path, op: op, output: Self.string(body, "outPath") ?? Self.string(body, "output"),
                rewriteReferences: rewrite)
            var payload: [String: Any] = [
                "ok": true, "op": opName, "output": outcome.outputURL.path,
                "sheets": outcome.sheets.enumerated().map { index, s in
                    ["key": s.partPath, "name": s.name, "sheetId": s.sheetID,
                     "ordinal": index + 1, "visibility": s.visibility.rawValue,
                     "visible": s.visibility == .visible] as [String: Any]
                },
            ]
            if let stats = outcome.formulaRewrite {
                payload["formulaRewrite"] = [
                    "rewrittenReferences": stats.rewrittenReferences,
                    "formulaElements": stats.formulaElements,
                    "definedNames": stats.definedNames,
                    "tableFormulas": stats.tableFormulas,
                    "conditionalFormulas": stats.conditionalFormulas,
                    "validationFormulas": stats.validationFormulas,
                    "changedParts": stats.changedParts,
                ]
            }
            return payload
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
            if var items = out["items"] as? [[String: Any]] {
                for idx in items.indices where idx < manifest.items.count {
                    let item = manifest.items[idx]
                    items[idx]["effectiveSource"] = ImageBatchWatermarkManifestCore.effectiveSource(for: item)
                    let effective = ImageBatchWatermarkManifestCore.effectiveParams(for: item, manifest: manifest)
                    if let paramsData = try? JSONEncoder().encode(effective),
                       let paramsObj = try? JSONSerialization.jsonObject(with: paramsData, options: [.fragmentsAllowed]) as? [String: Any] {
                        items[idx]["effectiveParams"] = paramsObj
                    }
                }
                out["items"] = items
            }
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

    private static func videoColorLookPackExport(_ body: [String: Any]) -> [String: Any] {
        guard let store = VideoEditorStore.resolve(body) else {
            return ["ok": false, "code": "no-session", "error": "Error: no-session"]
        }
        guard let rawParent = Self.string(body, "parent"), !rawParent.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let parent = URL(fileURLWithPath: (rawParent as NSString).expandingTildeInPath)
        do {
            let url = try VideoColorLookPackService.export(store: store, toParent: parent)
            let preview = try VideoColorLookPackService.preview(packURL: url)
            return ["ok": true, "path": url.path,
                    "packHash": preview.manifest.packHash,
                    "lookCount": preview.looks.count,
                    "lutCount": preview.manifest.luts.count]
        } catch let failure as VideoColorLookPackService.Failure {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        } catch {
            return ["ok": false, "code": "pack-failed", "error": "Error: pack-failed"]
        }
    }

    private static func videoColorLookPackPreview(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "packURL") ?? Self.string(body, "path"), !raw.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        do {
            let preview = try VideoColorLookPackService.preview(packURL: url)
            return ["ok": true, "packURL": url.path,
                    "packHash": preview.manifest.packHash,
                    "schema": preview.manifest.schema,
                    "lookCount": preview.looks.count,
                    "lutCount": preview.manifest.luts.count,
                    "looks": preview.looks.map { look -> [String: Any] in
                        var row: [String: Any] = ["name": look.name]
                        if let sha = look.lutSHA256 { row["lutSHA256"] = sha }
                        if let name = look.lutFileName { row["lutFileName"] = name }
                        if let bytes = look.lutBytes { row["lutBytes"] = bytes }
                        return row
                    },
                    "luts": preview.manifest.luts.map { ["sha256": $0.sha256, "fileName": $0.fileName, "bytes": $0.bytes] }]
        } catch let failure as VideoColorLookPackService.Failure {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        } catch {
            return ["ok": false, "code": "invalid-package", "error": "Error: invalid-package"]
        }
    }

    private static func videoColorLookPackApply(_ body: [String: Any]) -> [String: Any] {
        guard let store = VideoEditorStore.resolve(body) else {
            return ["ok": false, "code": "no-session", "error": "Error: no-session"]
        }
        guard let raw = Self.string(body, "packURL") ?? Self.string(body, "path"), !raw.isEmpty,
              let expected = Self.string(body, "expectedPackHash"), !expected.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let policyRaw = (Self.string(body, "policy") ?? "rename").lowercased()
        guard let policy = VideoColorLookPackCore.ConflictPolicy(rawValue: policyRaw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        let confirmReplace = body["confirmReplace"] as? Bool ?? false
        do {
            let preview = try VideoColorLookPackService.preview(packURL: url)
            let applied = try VideoColorLookPackService.apply(
                preview: preview, expectedPackHash: expected, policy: policy,
                confirmReplace: confirmReplace, store: store)
            return ["ok": true, "applied": applied,
                    "lookCount": store.project.colorLooks?.count ?? 0]
        } catch let failure as VideoColorLookPackService.Failure {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        } catch {
            return ["ok": false, "code": "pack-failed", "error": "Error: pack-failed"]
        }
    }

    #if DEBUG
    private static func imageBatchWatermarkHold(body: [String: Any]) -> [String: Any] {
        if body["clear"] as? Bool == true {
            ImageBatchWatermarkHold.shared.clear()
            return ["ok": true, "cleared": true]
        }
        if body["next"] as? Bool == true {
            ImageBatchWatermarkHold.shared.armNext()
            return ["ok": true, "next": true]
        }
        guard let raw = Self.string(body, "jobID") ?? Self.string(body, "job"),
              let job = UUID(uuidString: raw) else {
            return ["ok": false, "code": "invalid-job", "error": "Error: invalid-job"]
        }
        if body["release"] as? Bool == true {
            ImageBatchWatermarkHold.shared.release(job)
        } else {
            ImageBatchWatermarkHold.shared.hold(job)
        }
        return ["ok": true, "jobID": raw, "held": ImageBatchWatermarkHold.shared.isHeld(job)]
    }

    private static func imageBatchWatermarkPresetDebug(_ body: [String: Any]) -> [String: Any] {
        let store = ImageBatchWatermarkStore.shared
        let action = Self.string(body, "action") ?? "list"
        func rows() -> [[String: Any]] {
            store.presets.map { ["id": $0.id.uuidString, "name": $0.name,
                                 "text": $0.params.text, "kind": $0.params.kind.rawValue] }
        }
        switch action {
        case "save":
            guard let name = Self.string(body, "name"), !name.isEmpty else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            let params = watermarkParams((body["params"] as? [String: Any]) ?? [:])
            guard let saved = store.savePreset(name: name, params: params) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            return ["ok": true, "preset": ["id": saved.id.uuidString, "name": saved.name],
                    "presets": rows()]
        case "remove":
            guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            store.removePreset(id: id)
            return ["ok": true, "presets": rows()]
        default:
            return ["ok": true, "presets": rows()]
        }
    }

    private static func dppLocalUpdatePreview(body: [String: Any]) -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard let rawPath = Self.string(body, "path"), !rawPath.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard let current = DPPAdapterStore.shared.adapters.first(where: { $0.name == name }) else {
            return ["ok": false, "code": "adapter-not-found", "error": "Error: adapter-not-found"]
        }
        _ = current
        let path = (rawPath as NSString).expandingTildeInPath
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return ["ok": false, "code": "io-failed", "error": "Error: io-failed"]
        }
        let source = Self.string(body, "sourceURL")
            ?? "https://local.fixture.invalid/\(name).json"
        guard DPPAdapterUpdatePreviewCore.validSourceURL(source) != nil else {
            return ["ok": false, "code": "invalid-url", "error": "Error: invalid-url"]
        }
        do {
            let prepared = try DPPAdapterStore.shared.prepareUpdatePayload(data, sourceURL: source)
            switch DPPAdapterUpdatePreviewService.previewForTesting(name: name, prepared: prepared) {
            case .success(let plan):
                return dppPlanJSON(plan)
            case .failure(let failure as DPPAdapterUpdatePreviewCore.Failure):
                return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)"]
            case .failure(let error):
                return ["ok": false, "code": "preview-failed", "error": "Error: \(error.localizedDescription)"]
            }
        } catch let error as DPPAdapterStore.ImportError {
            return dppImportErrorResponse(error)
        } catch {
            return ["ok": false, "code": "preview-failed", "error": "Error: \(error.localizedDescription)"]
        }
    }

    private static func agentDraftDebug(body: [String: Any]) -> [String: Any] {
        guard let store = AgentScheduler.shared.deliveryTarget else {
            return ["ok": false, "code": "no-session", "error": "Error: no-session"]
        }
        let action = Self.string(body, "action") ?? "state"
        switch action {
        case "set":
            let text = Self.string(body, "text") ?? ""
            let rich = body["rich"] as? Bool == true
            var quoted: QuotedMessage?
            var images: [String] = []
            var attachments: [AttachmentCore.Attachment] = []
            if rich {
                quoted = QuotedMessage(messageID: UUID(), role: "assistant",
                                       excerpt: "quoted excerpt v0948")
                images = ["data:image/png;base64,AA=="]
                attachments = [AttachmentCore.Attachment(
                    id: UUID(), name: "draft-note.txt", kind: .text,
                    text: "draft attachment body v0948", truncated: false)]
            }
            store.updateCurrentInputDraft(text: text, quoted: quoted,
                                          images: images, attachments: attachments)
            return ["ok": true, "draft": store.restoredInputDraft()?.text ?? ""]
        case "seedQueue":
            let quote = QuotedMessage(messageID: UUID(), role: "assistant",
                                      excerpt: "queued quoted excerpt v0948")
            let attachment = AttachmentCore.Attachment(
                id: UUID(), name: "queued-note.txt", kind: .text,
                text: "queued attachment body v0948", truncated: false)
            let records = [
                AgentQueuedDraft(text: "queued rich v0948", images: ["data:image/png;base64,AA=="],
                                 attachments: [attachment], quote: quote,
                                 origin: "user", createdAt: Date()),
                AgentQueuedDraft(text: "queued system v0948", origin: "system", createdAt: Date()),
            ]
            store.debugSeedQueuedMessagesForE2E(records)
            return agentDraftState(store)
        case "clear":
            store.clearCurrentInputDraft()
            return ["ok": true]
        case "reset":
            store.clearCurrentInputDraft()
            store.debugClearQueuedMessagesForE2E()
            return ["ok": true]
        default:
            return agentDraftState(store)
        }
    }

    private static func agentDraftState(_ store: AgentSessionStore) -> [String: Any] {
        let draft = store.restoredInputDraft()
        var out: [String: Any] = ["ok": true,
                                  "conversationID": store.conversationId?.uuidString ?? NSNull(),
                                  "draft": draft?.text ?? ""]
        out["draftImageCount"] = draft?.images?.count ?? 0
        out["draftAttachmentCount"] = draft?.attachments?.count ?? 0
        out["draftQuote"] = draft?.quoted?.excerpt ?? ""
        out["queuedCount"] = store.queuedMessages.count
        out["queued"] = store.queuedMessages.map { q in
            ["id": q.id.uuidString,
             "text": q.text, "origin": q.origin == .system ? "system" : "user",
             "imageCount": q.images?.count ?? 0, "attachmentCount": q.attachments.count,
             "attachmentNames": q.attachments.map(\.name),
             "hasQuote": q.quote != nil,
             "quote": q.quote?.excerpt ?? ""] as [String: Any]
        }
        return out
    }
    #endif

    /// v0.9.48 新端点自描述（并入 GET / 的 endpointCatalog；tests/check-routes.py 同步扫描）。
    static func v0948EndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        func ep(_ method: String, _ path: String, _ description: String,
                params: [String] = [], example: String) {
            eps.append(["method": method, "path": path, "description": description,
                        "params": params,
                        "example": "curl -s \(method == "GET" ? "" : "-X \(method) ")\(Self.baseURL)\(path) → \(example)"])
        }
        ep("POST", "/bookmarks/redirects/preview", "Bookmark redirect plan preview (v0.9.48 B-18): validated/classified items + planID/counts/defaultSelectedIDs", params: ["entries?:[{id,title,oldURL,destination}]"], example: #"-d '{}'"#)
        ep("POST", "/bookmarks/redirects/apply", "Apply selected safe bookmark redirect updates (v0.9.48 B-18; planHash/stale/ID checks; zero writes on conflicts)", params: ["entries:[{id,title,oldURL,destination}]", "bookmarkIDs?:[uuid]", "planHash?:string", "confirm:true"], example: #"-d '{"entries":[],"confirm":true}'"#)
        ep("POST", "/bookmarks/redirects/undo", "Undo last bookmark redirect update once (v0.9.48 B-18; conflict returns ids, zero writes)", params: ["confirm:true"], example: #"-d '{"confirm":true}'"#)
        ep("POST", "/dpp/adapters/update/preview", "DPP adapter remote update preview (v0.9.48 F-19): single download, signature/pin states, diff/risk flags, 10-min in-memory plan", params: ["name:string"], example: #"-d '{"name":"v2ex"}'"#)
        ep("POST", "/dpp/adapters/update/apply", "Install a previewed DPP adapter update using the same payload (v0.9.48 F-19; confirm + expectedSHA256, no second download)", params: ["planID:uuid", "confirm:true", "expectedSHA256?:string"], example: #"-d '{"planID":"<uuid>","confirm":true}'"#)
        ep("GET", "/spreadsheet/sheets", "List XLSX worksheets resolved via workbook rels (v0.9.48 O-19): partPath key/name/sheetId/ordinal", params: ["path:string"], example: "…/spreadsheet/sheets?path=/tmp/book.xlsx")
        ep("POST", "/documents/spreadsheet/sheet-op", "XLSX worksheet add/duplicate/rename/delete/move/hide/show (v0.9.48 O-19; v0.9.52 O-25: op delete-preview read-only reference stats; op delete with rewriteReferences=true safely rewrites references to the deleted sheet as #REF! across worksheets/definedNames/tables/CF/DV, chart/pivot carriers fail-closed formula-unsupported; default false keeps formula-reference refusal; confirm=true required for delete)", params: ["path:string", "op:add|duplicate|rename|delete|delete-preview|move|hide|show", "outPath?:string", "sheet?:int", "name?:string", "after?:int", "direction?:left|right", "to?:int", "confirm?:bool", "rewriteReferences?:bool"], example: #"-d '{"path":"/tmp/book.xlsx","op":"delete","sheet":1,"confirm":true,"rewriteReferences":true}'"#)
        ep("GET", "/promotion/calendar/ics/preview", "Promotion calendar .ics preview counts/date range (v0.9.48 P-20; read-only, filter booleans)", params: ["drafts?:1", "published?:1", "campaigns?:1", "runbook?:1", "runbookDone?:1"], example: "…/promotion/calendar/ics/preview?drafts=1&runbook=1")
        ep("POST", "/promotion/calendar/ics/export", "Export promotion calendar RFC 5545 .ics (v0.9.48 P-20; atomic write, backup on overwrite, verification + SHA-256)", params: ["path:string (.ics)", "drafts?:bool", "published?:bool", "campaigns?:bool", "runbook?:bool", "runbookDone?:bool", "overwrite?:bool"], example: #"-d '{"path":"/tmp/calendar.ics"}'"#)
        ep("POST", "/image/batch-watermark/start", "Start ImagePro batch watermark job (v0.9.48 I-19; manifest tracked, avoids overwriting sources/outputs)", params: ["folder:string", "watermark?:object", "kind?:text|image", "text?:string", "imagePath?:string"], example: #"-d '{"folder":"/tmp/photos","watermark":{"kind":"text","text":"©"}}'"#)
        ep("GET", "/image/batch-watermark/manifest", "Read batch watermark manifest/summary (v0.9.48 I-19)", params: ["jobID:uuid"], example: "…/image/batch-watermark/manifest?jobID=<uuid>")
        ep("POST", "/image/batch-watermark/retry", "Retry only failed items of a finished batch watermark job (v0.9.48 I-19; new job, done outputs kept)", params: ["jobID:uuid"], example: #"-d '{"jobID":"<uuid>"}'"#)
        ep("POST", "/video/color-look-pack/export", "Export project color Looks as a portable directory pack with managed LUTs (v0.9.48 V-20)", params: ["parent:string", "session?:uuid", "file?:string"], example: #"-d '{"parent":"/tmp"}'"#)
        ep("POST", "/video/color-look-pack/preview", "Read-only preview of a color Look pack (v0.9.48 V-20): schema/hash/looks/LUT refs, no project writes", params: ["packURL:string"], example: #"-d '{"packURL":"/tmp/DesireColorLookPack-…"}'"#)
        ep("POST", "/video/color-look-pack/apply", "Apply a color Look pack with expectedPackHash + conflict policy (v0.9.48 V-20; replace needs confirmReplace, one undo step)", params: ["packURL:string", "expectedPackHash:string", "policy?:rename|skip|replace", "confirmReplace?:bool", "session?:uuid", "file?:string"], example: #"-d '{"packURL":"…","expectedPackHash":"…","policy":"rename"}'"#)
        ep("POST", "/diag/agent-draft", "DEBUG-only: inspect/set/seed/reset live input draft and full queued message fixture (v0.9.48 A-19)", params: ["action?:state|set|seedQueue|reset", "text?:string", "rich?:bool"], example: #"-d '{"action":"state"}'"#)
        ep("POST", "/diag/image-batch-watermark/hold", "DEBUG-only: hold a batch watermark after one item (next/clear/release/jobID; 10s auto-release; E2E cancel)", params: ["next?:bool", "clear?:bool", "jobID?:uuid", "release?:bool"], example: #"-d '{"next":true}'"#)
        ep("POST", "/diag/image-batch-watermark/preset", "DEBUG-only: list/save/remove local batch watermark presets (v0.9.48 I-19 E2E)", params: ["action?:list|save|remove", "name?:string", "params?:object", "id?:uuid"], example: #"-d '{"action":"list"}'"#)
        ep("POST", "/diag/dpp/update/preview-local", "DEBUG-only: DPP update preview using a local signed package instead of HTTPS download (v0.9.48 F-19 E2E)", params: ["name:string", "path:string", "sourceURL?:https URL"], example: #"-d '{"name":"demo","path":"/tmp/signed.json"}'"#)
        return eps
    }
}
