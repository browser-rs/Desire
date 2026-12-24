import Foundation

/// v0.9.53 新功能桥端点（集中扩展，避免把大块代码塞进主 dispatch）。
///
/// - B-26：`POST /bookmarks/export`、`/bookmarks/import/preview`、`/bookmarks/import/apply`、`/bookmarks/import/undo`
/// - F-24：`GET/POST /dpp/signing-key`；`/dpp/adapters/export` signed 扩展由主 dispatcher 处理
/// - W-25：`/agent/tasks/import` 响应扩展由主 dispatcher 处理
/// - V-25：`/video/edit exportqueue op=requeue|clear-finished` 由 VideoProCommands 处理
/// - I-24：`GET /image/batch-edit/presets`、`POST /image/batch-edit/presets/save|delete`
/// - O-26：`GET /documents/xlsx/print-setup`
/// - P-25：`POST /promotion/metrics/import/preview|apply|undo`、`GET /promotion/metrics/import/undo-status`、
///   DEBUG `POST /diag/promotion-metrics-undo/reset`
extension AutomationServer {
    static func v0953Endpoint(method: String, path: String, query: [String: String],
                              body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("POST", "/bookmarks/export"):
            return bookmarksExport(body: body)
        case ("POST", "/bookmarks/import/preview"):
            return bookmarksImportPreview(body: body)
        case ("POST", "/bookmarks/import/apply"):
            return bookmarksImportApply(body: body)
        case ("POST", "/bookmarks/import/undo"):
            return bookmarksImportUndo()
        case ("GET", "/dpp/signing-key"):
            return await dppSigningKeyInfo()
        case ("POST", "/dpp/signing-key"):
            return await dppSigningKeyAction(body: body)
        case ("GET", "/image/batch-edit/presets"):
            return imageBatchEditPresetsList()
        case ("POST", "/image/batch-edit/presets/save"):
            return imageBatchEditPresetsSave(body: body)
        case ("POST", "/image/batch-edit/presets/delete"):
            return imageBatchEditPresetsDelete(body: body)
        case ("GET", "/documents/xlsx/print-setup"):
            return xlsxPrintSetup(query: query)
        case ("POST", "/promotion/metrics/import/preview"):
            return await promotionMetricsImportPreview935(body: body)
        case ("POST", "/promotion/metrics/import/apply"):
            return await promotionMetricsImportApply935(body: body)
        case ("POST", "/promotion/metrics/import/undo"):
            return await promotionMetricsImportUndo935(body: body)
        case ("GET", "/promotion/metrics/import/undo-status"):
            return promotionMetricsImportUndoStatus935()
        case ("POST", "/diag/promotion-metrics-undo/reset"):
            #if DEBUG
            PromotionMetricsImportService.shared.resetForTesting()
            return ["ok": true]
            #else
            return nil
            #endif
        default:
            return nil
        }
    }

    static func v0953EndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        eps.append(epDict("POST", "/bookmarks/export",
                          "Export bookmarks to portable JSON (desire-bookmarks/1, tags+added+checksum), CSV (5 cols) or Netscape HTML (TAGS + ADD_DATE) (v0.9.53 B-26; never overwrites unless overwrite=true)",
                          params: ["path:string", "format?:json|csv|html", "overwrite?:bool"],
                          example: #"-d '{"path":"/tmp/bookmarks.json","format":"json"}'"#))
        eps.append(epDict("POST", "/bookmarks/import/preview",
                          "Read-only preview of a portable bookmark file (JSON/CSV/HTML): classifies new/duplicate/conflict/invalid with differences; zero writes (v0.9.53 B-26)",
                          params: ["path:string"], example: #"-d '{"path":"/tmp/bookmarks.json"}'"#))
        eps.append(epDict("POST", "/bookmarks/import/apply",
                          "Apply a previewed bookmark import (v0.9.53 B-26; confirm=true + planID/planHash; conflict rows default skip, optional merge unions tags and keeps id/folder; one undo available)",
                          params: ["planID:uuid", "planHash:string", "confirm:true",
                                   "resolutions?:[{index:int,action:\"skip\"|\"merge\"}]"],
                          example: #"-d '{"planID":"<uuid>","planHash":"<hash>","confirm":true}'"#))
        eps.append(epDict("POST", "/bookmarks/import/undo",
                          "Undo the last applied portable bookmark import (in-memory receipt; restores previous tree if unchanged) (v0.9.53 B-26)",
                          params: [], example: "-d '{}'"))
        eps.append(epDict("GET", "/dpp/signing-key",
                          "This Mac's DPP adapter signing key public info (v0.9.53 F-24; fingerprint/publicKey; never the private key; loads the app vault once)",
                          params: [], example: "…/dpp/signing-key"))
        eps.append(epDict("POST", "/dpp/signing-key",
                          "Create or rotate this Mac's DPP adapter signing key (v0.9.53 F-24; action ensure|rotate; rotate needs confirm=true; new fingerprint auto-trusted as 'This Mac'; private key never returned)",
                          params: ["action:ensure|rotate", "confirm?:bool"], example: #"-d '{"action":"ensure"}'"#))
        eps.append(epDict("GET", "/image/batch-edit/presets",
                          "List saved ImagePro batch edit presets (v0.9.53 I-24; metadata + inline adjustJSON; limit 50)",
                          params: [], example: "…/image/batch-edit/presets"))
        eps.append(epDict("POST", "/image/batch-edit/presets/save",
                          "Save or overwrite a named ImagePro batch edit preset (v0.9.53 I-24; validates format/quality/longEdge/cutout; same name updates and keeps id)",
                          params: ["name:string", "operation:object"], example: #"-d '{"name":"Web Batch","operation":{"format":"png","quality":0.9,"longEdge":1600,"cutout":false}}'"#))
        eps.append(epDict("POST", "/image/batch-edit/presets/delete",
                          "Delete a saved ImagePro batch edit preset by id (v0.9.53 I-24)",
                          params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#))
        eps.append(epDict("GET", "/documents/xlsx/print-setup",
                          "Read-only XLSX print setup (v0.9.53 O-26): Print_Area/Print_Titles, pageMargins, pageSetup orientation/scale, printOptions; applied row/column/section counts; never returns cell data",
                          params: ["path:string", "sheet?:int (1-based, default 1)"],
                          example: "…/documents/xlsx/print-setup?path=/tmp/book.xlsx&sheet=1"))
        eps.append(epDict("POST", "/promotion/metrics/import/preview",
                          "Read-only preview of a CSV/TSV metrics import with old→new diff (v0.9.53 P-25): classifies unchanged/replace/append/invalid per matched post; returns planID/planHash (10min TTL); zero writes",
                          params: ["text:string"], example: #"-d '{"text":"url,views,likes,date\nhttps://…,321,12,2026-12-24"}'"#))
        eps.append(epDict("POST", "/promotion/metrics/import/apply",
                          "Apply a previewed metrics import (v0.9.53 P-25; confirm=true + planID/planHash; stale check on posts; one-step undo available)",
                          params: ["planID:uuid", "planHash:string", "confirm:true"],
                          example: #"-d '{"planID":"<uuid>","planHash":"<hash>","confirm":true}'"#))
        eps.append(epDict("POST", "/promotion/metrics/import/undo",
                          "Undo the last applied metrics import (v0.9.53 P-25; confirm=true; restores impacted posts' metrics/metricHistory; undo-conflict when metrics changed)",
                          params: ["confirm:true"], example: #"-d '{"confirm":true}'"#))
        eps.append(epDict("GET", "/promotion/metrics/import/undo-status",
                          "Whether a metrics import undo is available (v0.9.53 P-25; read-only)",
                          params: [], example: "…/promotion/metrics/import/undo-status"))
        eps.append(epDict("POST", "/diag/promotion-metrics-undo/reset",
                          "DEBUG-only: clear in-memory metrics import plans and the undo record (v0.9.53 P-25)",
                          params: [], example: "-d '{}'"))
        return eps
    }

    private static func epDict(_ method: String, _ path: String, _ desc: String,
                               params: [String], example: String) -> [String: Any] {
        ["method": method, "path": path, "description": desc,
         "params": params, "example": example, "version": "v0.9.53"]
    }

    // MARK: - Helpers

    static func v0953Error(_ code: String, _ message: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code, "error": "Error: \(code)"]
        if let message, !message.isEmpty { out["message"] = message }
        return out
    }

    // MARK: - B-26 bookmarks

    private static func bookmarksExport(body: [String: Any]) -> [String: Any] {
        let path = Self.string(body, "path") ?? ""
        guard !path.isEmpty else { return v0953Error("invalid-input", "path is required") }
        let formatRaw = (Self.string(body, "format") ?? "json").lowercased()
        guard let format = BookmarkPortableCore.Format(rawValue: formatRaw) else {
            return v0953Error("invalid-input", "format must be json|csv|html")
        }
        let overwrite = (body["overwrite"] as? Bool) ?? false
        switch BookmarkPortableService.export(
            to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath),
            format: format, overwrite: overwrite) {
        case .success(let receipt):
            return ["ok": true, "path": receipt.path, "count": receipt.count,
                    "bytes": receipt.bytes, "format": receipt.format]
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        }
    }

    private static func bookmarksImportPreview(body: [String: Any]) -> [String: Any] {
        let path = Self.string(body, "path") ?? ""
        guard !path.isEmpty else { return v0953Error("invalid-input", "path is required") }
        switch BookmarkPortableService.preview(path: path) {
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        case .success(let plan):
            let entries: [[String: Any]] = plan.entries.prefix(200).map { entry in
                var row: [String: Any] = [
                    "index": entry.index, "title": entry.title, "url": entry.url,
                    "folder": entry.folder, "tags": entry.tags,
                    "status": entry.status.rawValue,
                    "differences": entry.differences,
                    "withinFile": entry.withinFile,
                ]
                if let code = entry.code { row["code"] = code }
                if let existingID = entry.existingID { row["existingID"] = existingID.uuidString }
                if let existingTitle = entry.existingTitle { row["existingTitle"] = existingTitle }
                if let added = entry.added { row["added"] = ISO8601DateFormatter().string(from: added) }
                return row
            }
            return ["ok": true, "planID": plan.planID.uuidString, "planHash": plan.packHash,
                    "sourceFormat": plan.sourceFormat, "storeFingerprint": plan.storeFingerprint,
                    "expiresAt": ISO8601DateFormatter().string(from: plan.expiresAt),
                    "counts": ["new": plan.counts.new, "duplicate": plan.counts.duplicate,
                               "conflict": plan.counts.conflict, "invalid": plan.counts.invalid],
                    "warnings": plan.warnings, "entries": entries,
                    "truncated": plan.entries.count > 200]
        }
    }

    private static func bookmarksImportApply(body: [String: Any]) -> [String: Any] {
        guard let rawPlanID = Self.string(body, "planID"), let planID = UUID(uuidString: rawPlanID) else {
            return v0953Error("invalid-input", "planID is required")
        }
        guard let planHash = Self.string(body, "planHash"), !planHash.isEmpty else {
            return v0953Error("invalid-input", "planHash is required")
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        var resolutions: [Int: String] = [:]
        if let raw = body["resolutions"] as? [[String: Any]] {
            for row in raw {
                guard let index = row["index"] as? Int, let action = row["action"] as? String else {
                    return v0953Error("invalid-resolution", "each resolution needs index and action")
                }
                resolutions[index] = action
            }
        }
        switch BookmarkPortableService.apply(planID: planID, planHash: planHash,
                                             confirm: confirm, resolutions: resolutions) {
        case .success(let receipt):
            return ["ok": true, "added": receipt.added, "merged": receipt.merged,
                    "skipped": receipt.skipped, "invalid": receipt.invalid,
                    "undoAvailable": receipt.undoAvailable]
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        }
    }

    private static func bookmarksImportUndo() -> [String: Any] {
        switch BookmarkPortableService.undo() {
        case .success(let receipt):
            return ["ok": true, "restored": receipt.restored]
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        }
    }

    // MARK: - F-24 DPP signing key

    private static func dppSigningKeyInfo() async -> [String: Any] {
        // Reading the vault may hit Keychain once (background load; never blocks main thread).
        let info = await AppSecretsVault.shared.dppSigningPublicKeyInfo()
        let hasKey = info != nil
        let fingerprint = info?.fingerprint
        let trusted = fingerprint.map { DPPAdapterTrustStore.shared.isTrusted($0) } ?? false
        var out: [String: Any] = ["ok": true, "exists": hasKey, "trustedSelf": trusted]
        if let info {
            out["fingerprint"] = info.fingerprint
            out["publicKeyBase64"] = info.publicKeyBase64
        }
        return out
    }

    private static func dppSigningKeyAction(body: [String: Any]) async -> [String: Any] {
        let action = (Self.string(body, "action") ?? "").lowercased()
        switch action {
        case "ensure":
            guard let info = await AppSecretsVault.shared.ensureDPPSigningKey() else {
                return v0953Error("vault-unavailable")
            }
            return ["ok": true, "action": "ensure", "fingerprint": info.fingerprint,
                    "publicKeyBase64": info.publicKeyBase64]
        case "rotate":
            guard (body["confirm"] as? Bool) == true else {
                return v0953Error("confirm-required")
            }
            guard let result = await AppSecretsVault.shared.rotateDPPSigningKey() else {
                return v0953Error("vault-unavailable")
            }
            var out: [String: Any] = ["ok": true, "action": "rotate",
                                      "fingerprint": result.info.fingerprint,
                                      "publicKeyBase64": result.info.publicKeyBase64]
            if let previous = result.previousFingerprint { out["previousFingerprint"] = previous }
            return out
        default:
            return v0953Error("invalid-input", "action must be ensure|rotate")
        }
    }

    // MARK: - I-24 image batch edit presets

    private static func presetJSON(_ preset: ImageBatchEditPresetCore.BatchPreset) -> [String: Any] {
        let op = preset.operation
        var out: [String: Any] = [
            "id": preset.id.uuidString, "name": preset.name,
            "format": op.format, "quality": op.quality,
            "cutout": op.cutout, "recursive": preset.recursive,
            "createdAt": ISO8601DateFormatter().string(from: preset.createdAt),
        ]
        if let edge = op.longEdge { out["longEdge"] = edge }
        if let name = op.presetName { out["presetName"] = name }
        if let filter = op.filterRaw { out["filterRaw"] = filter }
        if let adjust = op.adjustJSON { out["adjustJSON"] = adjust }
        return out
    }

    private static func imageBatchEditPresetsList() -> [String: Any] {
        let store = ImageBatchEditPresetStore.shared
        return ["ok": true, "count": store.presets.count, "limit": store.limit,
                "presets": store.presets.map(presetJSON)]
    }

    private static func batchOperation(from body: [String: Any]) -> ImageBatchEditManifestCore.Operation? {
        let opDict: [String: Any]
        if let nested = body["operation"] as? [String: Any] {
            opDict = nested
        } else {
            opDict = body
        }
        guard let format = opDict["format"] as? String else { return nil }
        let quality = (opDict["quality"] as? Double) ?? (opDict["quality"] as? NSNumber)?.doubleValue ?? 0.9
        let cutout = (opDict["cutout"] as? Bool) ?? false
        let recursive = (body["recursive"] as? Bool) ?? (opDict["recursive"] as? Bool) ?? false
        _ = recursive
        return ImageBatchEditManifestCore.Operation(
            format: format, quality: quality,
            longEdge: opDict["longEdge"] as? Int,
            presetName: opDict["presetName"] as? String,
            filterRaw: opDict["filterRaw"] as? String,
            cutout: cutout,
            adjustJSON: opDict["adjustJSON"] as? String)
    }

    private static func imageBatchEditPresetsSave(body: [String: Any]) -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty else {
            return v0953Error("invalid-name")
        }
        guard let op = batchOperation(from: body) else {
            return v0953Error("invalid-format")
        }
        let recursive = (body["recursive"] as? Bool) ?? ((body["operation"] as? [String: Any])?["recursive"] as? Bool) ?? false
        switch ImageBatchEditPresetStore.shared.save(name: name, operation: op, recursive: recursive) {
        case .success(let preset):
            return ["ok": true, "preset": presetJSON(preset),
                    "count": ImageBatchEditPresetStore.shared.presets.count]
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        }
    }

    private static func imageBatchEditPresetsDelete(body: [String: Any]) -> [String: Any] {
        if let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) {
            switch ImageBatchEditPresetStore.shared.delete(id: id) {
            case .success(let count):
                return ["ok": true, "count": count]
            case .failure(let failure):
                return v0953Error(failure.code, failure.message)
            }
        }
        if let name = Self.string(body, "name"), !name.isEmpty,
           let preset = ImageBatchEditPresetStore.shared.preset(named: name) {
            switch ImageBatchEditPresetStore.shared.delete(id: preset.id) {
            case .success(let count):
                return ["ok": true, "count": count]
            case .failure(let failure):
                return v0953Error(failure.code, failure.message)
            }
        }
        return v0953Error("preset-not-found")
    }

    // MARK: - O-26 XLSX print setup

    private struct PrintSetupFailure: Error {
        var code: String
        var message: String?
    }

    private static func readXLSXPrintSetup(path: String, sheet: Int) throws -> [String: Any] {
        let expanded = (path as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        guard !expanded.isEmpty, url.pathExtension.lowercased() == "xlsx" else {
            throw PrintSetupFailure(code: url.pathExtension.lowercased() == "xlsx" ? "invalid-input" : "not-xlsx")
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PrintSetupFailure(code: "not-found")
        }
        guard let workbookData = SpreadsheetReader.unzipEntry(url, "xl/workbook.xml"),
              let workbookXML = String(data: workbookData, encoding: .utf8) else {
            throw PrintSetupFailure(code: "malformed-workbook")
        }
        let refs = SpreadsheetReader.sheetRefs(of: url)
        guard sheet >= 1, sheet <= max(refs.count, SpreadsheetReader.sheetList(of: url).count) else {
            throw PrintSetupFailure(code: "invalid-sheet")
        }
        let sheetName: String
        let partPath: String
        if let ref = refs.first(where: { $0.ordinal == sheet }) {
            sheetName = ref.name
            partPath = ref.partPath
        } else if let list = SpreadsheetReader.sheetList(of: url).first(where: { $0.index == sheet }) {
            sheetName = list.name
            partPath = "xl/worksheets/sheet\(sheet).xml"
        } else {
            throw PrintSetupFailure(code: "invalid-sheet")
        }
        guard let sheetData = SpreadsheetReader.unzipEntry(url, partPath),
              let sheetXML = String(data: sheetData, encoding: .utf8) else {
            throw PrintSetupFailure(code: "malformed-workbook")
        }
        let setup = XLSXPrintSetupCore.parse(workbookXML: workbookXML, sheetXML: sheetXML,
                                             sheetZeroBased: sheet - 1, sheetName: sheetName)
        let buffer = SpreadsheetReader.readXLSX(from: url, sheetIndex: sheet,
                                                 maxRows: XLSXPrintSetupCore.maxRows,
                                                 maxCols: XLSXPrintSetupCore.maxCols)
        let values = buffer?.rows ?? []
        let rowNumbers = buffer?.rowNumbers ?? []
        let source = XLSXPrintSetupCore.RowSource(values: values, physicalRowNumbers: rowNumbers)
        let table = XLSXPrintSetupCore.makeTable(source: source, setup: setup, firstRowIsHeader: true)
        let html = XLSXPrintSetupCore.printHTML(table: table, setup: setup, pageTitle: sheetName)
        var setupJSON: [String: Any] = [
            "printAreas": setup.printAreas.map {
                ["ref": $0.ref, "firstRow": $0.firstRow, "firstCol": $0.firstCol,
                 "lastRow": $0.lastRow, "lastCol": $0.lastCol]
            },
            "titleRows": setup.titleRows.map { "\($0.lowerBound):\($0.upperBound)" },
            "titleColumns": setup.titleColumns.map {
                "\(XLSXPrintSetupCore.columnName($0.lowerBound)):\(XLSXPrintSetupCore.columnName($0.upperBound))"
            },
            "orientation": setup.orientation ?? NSNull(),
            "warnings": setup.warnings,
        ]
        if let v = setup.paperSize { setupJSON["paperSize"] = v }
        if let v = setup.fitToWidth { setupJSON["fitToWidth"] = v }
        if let v = setup.fitToHeight { setupJSON["fitToHeight"] = v }
        if let v = setup.scale { setupJSON["scale"] = v }
        if let m = setup.margins {
            setupJSON["margins"] = ["left": m.left, "right": m.right, "top": m.top,
                                    "bottom": m.bottom, "header": m.header, "footer": m.footer]
        }
        if let o = setup.printOptions {
            setupJSON["printOptions"] = ["horizontalCentered": o.horizontalCentered,
                                         "verticalCentered": o.verticalCentered,
                                         "gridLines": o.gridLines, "headings": o.headings]
        }
        return [
            "ok": true,
            "path": url.path,
            "sheet": sheet,
            "sheetName": sheetName,
            "setup": setupJSON,
            "applied": [
                "rowsIncluded": table.rowsIncluded,
                "columnsIncluded": table.columnsIncluded,
                "sectionCount": table.sections.count,
                "repeatedTitleRows": setup.titleRows.count,
                "titleColumns": table.titleColumnsSummary,
                "truncated": table.truncated,
                "htmlBytes": html.utf8.count,
                "warnings": table.warnings,
            ],
        ]
    }

    private static func xlsxPrintSetup(query: [String: String]) -> [String: Any] {
        let path = query["path"] ?? ""
        guard !path.isEmpty else { return v0953Error("invalid-input", "path is required") }
        let sheetRaw = Int(query["sheet"] ?? "") ?? 1
        do {
            return try readXLSXPrintSetup(path: path, sheet: sheetRaw)
        } catch let failure as PrintSetupFailure {
            return v0953Error(failure.code, failure.message)
        } catch {
            return v0953Error("malformed-workbook")
        }
    }

    // MARK: - P-25 promotion metrics import diff/undo

    private static func snapshotJSON(_ snapshot: PromotionMetricsImportPlanCore.Snapshot?) -> Any {
        guard let snapshot else { return NSNull() }
        var out: [String: Any] = [:]
        if let v = snapshot.views { out["views"] = v }
        if let v = snapshot.likes { out["likes"] = v }
        if let v = snapshot.comments { out["comments"] = v }
        if let v = snapshot.sourceKind { out["sourceKind"] = v }
        if let v = snapshot.sourceLabel { out["sourceLabel"] = v }
        if let v = snapshot.observedAt { out["observedAt"] = v.timeIntervalSince1970 }
        if let v = snapshot.windowStart { out["windowStart"] = v.timeIntervalSince1970 }
        if let v = snapshot.windowEnd { out["windowEnd"] = v.timeIntervalSince1970 }
        if let v = snapshot.note { out["note"] = v }
        if let v = snapshot.at { out["at"] = v.timeIntervalSince1970 }
        return out
    }

    private static func metricsPlanJSON(_ plan: PromotionMetricsImportPlanCore.Plan) -> [String: Any] {
        let entries: [[String: Any]] = plan.entries.map { entry in
            var row: [String: Any] = [
                "rowIndex": entry.rowIndex,
                "postTitle": entry.postTitle,
                "action": entry.action.rawValue,
                "before": snapshotJSON(entry.before),
                "after": snapshotJSON(entry.after),
                "notes": entry.notes,
            ]
            if let id = entry.postID { row["matchedPostID"] = id.uuidString }
            return row
        }
        return [
            "ok": true, "applied": false,
            "planID": plan.planID.uuidString, "planHash": plan.planHash,
            "expiresAt": plan.expiresAt.timeIntervalSince1970,
            "rows": plan.parsedRows, "matched": plan.matched, "unmatched": plan.counts.unmatched,
            "skipped": plan.skipped, "errors": plan.errors, "delimiter": plan.delimiter,
            "counts": ["replace": plan.counts.replace, "append": plan.counts.append,
                       "unchanged": plan.counts.unchanged, "invalid": plan.counts.invalid],
            "truncated": plan.truncated,
            "entries": entries,
            "previewCount": entries.count,
        ]
    }

    private static func metricsReceiptJSON(_ receipt: PromotionMetricsImportService.ApplyReceipt) -> [String: Any] {
        var out: [String: Any] = [
            "ok": true, "applied": true,
            "imported": receipt.imported, "replaced": receipt.replaced,
            "appended": receipt.appended, "unchanged": receipt.unchanged,
            "rows": receipt.imported + receipt.unchanged + receipt.skipped,
            "matched": receipt.imported + receipt.unchanged,
            "unmatched": receipt.unmatched,
            "skipped": receipt.skipped,
            "failed": receipt.failed,
            "undoAvailable": receipt.undoAvailable,
        ]
        if let planID = receipt.planID { out["planID"] = planID.uuidString }
        if let planHash = receipt.planHash { out["planHash"] = planHash }
        return out
    }

    private static func promotionMetricsImportPreview935(body: [String: Any]) async -> [String: Any] {
        let text = Self.string(body, "text") ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return v0953Error("invalid-input", "text is required")
        }
        switch PromotionMetricsImportService.shared.preview(text: text) {
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        case .success(let plan):
            return metricsPlanJSON(plan)
        }
    }

    private static func promotionMetricsImportApply935(body: [String: Any]) async -> [String: Any] {
        guard let rawPlanID = Self.string(body, "planID"), let planID = UUID(uuidString: rawPlanID) else {
            return v0953Error("invalid-input", "planID is required")
        }
        guard let planHash = Self.string(body, "planHash"), !planHash.isEmpty else {
            return v0953Error("invalid-input", "planHash is required")
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        switch PromotionMetricsImportService.shared.apply(planID: planID, planHash: planHash, confirm: confirm) {
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        case .success(let receipt):
            return metricsReceiptJSON(receipt)
        }
    }

    private static func promotionMetricsImportUndo935(body: [String: Any]) async -> [String: Any] {
        let confirm = (body["confirm"] as? Bool) ?? false
        switch PromotionMetricsImportService.shared.undo(confirm: confirm) {
        case .failure(let failure):
            return v0953Error(failure.code, failure.message)
        case .success(let receipt):
            return ["ok": true, "importID": receipt.importID.uuidString,
                    "restoredPosts": receipt.restoredPosts, "restoredRows": receipt.restoredRows,
                    "undoAvailable": false]
        }
    }

    private static func promotionMetricsImportUndoStatus935() -> [String: Any] {
        let service = PromotionMetricsImportService.shared
        let record = service.currentUndoRecord()
        var out: [String: Any] = ["ok": true, "undoAvailable": service.undoAvailable]
        if let record, service.undoAvailable {
            out["importID"] = record.importID.uuidString
            out["createdAt"] = record.createdAt.timeIntervalSince1970
            out["posts"] = record.posts.count
        }
        return out
    }

    // MARK: - W-25 task import error

    static func v0953TaskImportError(_ failure: TaskPortableCore.Failure) -> [String: Any] {
        v0953Error(failure.code, failure.message)
    }
}
