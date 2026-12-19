import CoreFoundation
import CoreGraphics
import Foundation

/// 自定义图像模板服务（v0.9.43 I-14）。
///
/// 覆盖模板保存/删除/应用为新文档/从当前文档捕获、`desire-image-templates/1`
/// 包导出/导入预览/冲突应用。只改模板 Store 或新建文档；导入不触碰当前文档/工程。
@MainActor
enum ImageTemplateService {
    private static let fm = FileManager.default

    // MARK: - Errors / messages

    static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func failure(_ error: ImageTemplateCore.Failure) -> [String: Any] {
        failure(error.rawValue)
    }

    static func cancelled() -> [String: Any] {
        ["ok": false, "cancelled": true, "code": "cancelled", "error": "Error: cancelled"]
    }

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input":
            return String(localized: "The path or input is invalid.")
        case "invalid-template":
            return String(localized: "The template is invalid.")
        case "invalid-name":
            return String(localized: "Invalid name")
        case "canvas-too-large":
            return String(localized: "The canvas is too large.")
        case "too-many-templates":
            return String(localized: "The template limit is 50.")
        case "too-many-layers":
            return String(localized: "A template can have at most 12 starter layers.")
        case "unsupported-schema":
            return String(localized: "The preset pack schema is not supported.")
        case "file-too-large":
            return String(localized: "The preset pack is larger than 1 MB.")
        case "invalid-pack":
            return String(localized: "The file is not a valid preset pack.")
        case "no-templates":
            return String(localized: "No templates to export.")
        case "output-exists":
            return String(localized: "The output file already exists.")
        case "confirm-required":
            return String(localized: "Replacing existing templates requires confirmation.")
        case "pack-changed":
            return String(localized: "The preset pack changed after preview.")
        case "write-failed":
            return String(localized: "Could not write the preset pack.")
        case "cancelled":
            return String(localized: "Cancelled")
        default:
            return String(localized: "The preset operation failed.")
        }
    }

    // MARK: - Payload helpers

    private static func isoString(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    static func summary(_ template: ImageTemplateCore.Template) -> [String: Any] {
        var out: [String: Any] = [
            "id": template.id.uuidString,
            "name": template.name,
            "width": template.width,
            "height": template.height,
            "starterLayerCount": template.starterLayers.count,
            "createdAt": isoString(template.createdAt),
            "updatedAt": isoString(template.updatedAt),
        ]
        if let background = template.backgroundHex {
            out["backgroundHex"] = background
        }
        return out
    }

    private static func savedPayload(_ template: ImageTemplateCore.Template)
        -> [String: Any] {
        [
            "ok": true,
            "id": template.id.uuidString,
            "template": summary(template),
            "count": ImageTemplateStore.shared.templates.count,
        ]
    }

    static func listPayload() -> [String: Any] {
        let store = ImageTemplateStore.shared
        var out: [String: Any] = [
            "ok": true,
            "templates": store.templates.map(summary),
            "count": store.templates.count,
            "builtinCount": ImageEditorTemplate.all.count,
        ]
        if let warning = store.loadWarning {
            out["loadWarning"] = warning
        }
        return out
    }

    // MARK: - Path / pack reading

    private static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0"), !trimmed.hasSuffix("/") else {
            return nil
        }
        return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL.path
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
    }

    private struct PackReadError: Error {
        let failure: ImageTemplateCore.Failure
    }

    private static func readPack(_ raw: String)
        -> Result<(Data, ImageTemplateCore.Pack), PackReadError> {
        guard let path = normalizedPath(raw) else {
            return .failure(PackReadError(failure: .invalidInput))
        }
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue, !isSymlink(url) else {
            return .failure(PackReadError(failure: .invalidInput))
        }
        if let attrs = try? fm.attributesOfItem(atPath: path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > ImageTemplateCore.maxFileBytes {
            return .failure(PackReadError(failure: .fileTooLarge))
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(PackReadError(failure: .invalidInput))
        }
        guard data.count <= ImageTemplateCore.maxFileBytes else {
            return .failure(PackReadError(failure: .fileTooLarge))
        }
        switch ImageTemplateCore.decodePack(data) {
        case .success(let pack):
            return .success((data, pack))
        case .failure(let failure):
            return .failure(PackReadError(failure: failure))
        }
    }

    private static func parsePolicy(_ raw: String?) -> ImageTemplateCore.ConflictPolicy? {
        guard let raw else { return .rename }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .rename }
        return ImageTemplateCore.ConflictPolicy(rawValue: trimmed.lowercased())
    }

    // MARK: - Save / delete

    private static func intValue(_ raw: Any?) -> Int? {
        guard let raw, !(raw is NSNull) else { return nil }
        if let number = raw as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            let value = number.doubleValue
            guard value.isFinite, value == value.rounded(),
                  value >= Double(Int.min), value <= Double(Int.max) else { return nil }
            return Int(value)
        }
        if let value = raw as? Int { return value }
        if let text = raw as? String, let value = Int(text) { return value }
        return nil
    }

    private static func parseStarterLayers(_ raw: Any)
        -> Result<[ImageTemplateCore.StarterLayer], ImageTemplateCore.Failure> {
        guard let rows = raw as? [Any] else { return .failure(.invalidInput) }
        for row in rows {
            guard row is [String: Any] else { return .failure(.invalidInput) }
        }
        guard JSONSerialization.isValidJSONObject(rows),
              let data = try? JSONSerialization.data(withJSONObject: rows) else {
            return .failure(.invalidTemplate)
        }
        do {
            return .success(try JSONDecoder().decode(
                [ImageTemplateCore.StarterLayer].self, from: data))
        } catch {
            return .failure(.invalidTemplate)
        }
    }

    static func saveTemplate(_ body: [String: Any]) -> [String: Any] {
        let name: String
        if let raw = body["name"] {
            guard let value = raw as? String else { return failure("invalid-input") }
            name = value
        } else {
            return failure("invalid-name")
        }
        guard let width = intValue(body["width"]),
              let height = intValue(body["height"]) else {
            return failure("invalid-input")
        }
        var backgroundHex: String?
        if let raw = body["backgroundHex"], !(raw is NSNull) {
            guard let value = raw as? String else { return failure("invalid-input") }
            backgroundHex = value
        }
        var id: UUID?
        if let raw = body["id"], !(raw is NSNull) {
            guard let text = raw as? String, let value = UUID(uuidString: text) else {
                return failure("invalid-input")
            }
            id = value
        }
        var starterLayers: [ImageTemplateCore.StarterLayer] = []
        if let raw = body["starterLayers"], !(raw is NSNull) {
            switch parseStarterLayers(raw) {
            case .failure(let error): return failure(error)
            case .success(let value): starterLayers = value
            }
        }
        return saveTemplate(name: name, width: width, height: height,
                            backgroundHex: backgroundHex,
                            starterLayers: starterLayers, id: id)
    }

    static func saveTemplate(name: String, width: Int, height: Int,
                             backgroundHex: String? = nil,
                             starterLayers: [ImageTemplateCore.StarterLayer] = [],
                             id: UUID? = nil) -> [String: Any] {
        let now = Date()
        let templateID = id ?? ImageTemplateCore.makeID()
        var candidate = ImageTemplateCore.Template(
            id: templateID, name: name, width: width, height: height,
            backgroundHex: backgroundHex, starterLayers: starterLayers,
            createdAt: now, updatedAt: now)
        if let validationError = ImageTemplateCore.validate(candidate) {
            return failure(validationError)
        }
        candidate = ImageTemplateCore.normalize(candidate)
        if let validationError = ImageTemplateCore.validate(candidate) {
            return failure(validationError)
        }
        let store = ImageTemplateStore.shared
        if let id, let existing = store.template(id: id) {
            candidate.id = existing.id
            candidate.createdAt = existing.createdAt
            candidate.updatedAt = now
            switch store.update(candidate) {
            case .failure(let error): return failure(error)
            case .success(let saved): return savedPayload(saved)
            }
        }
        candidate.createdAt = now
        candidate.updatedAt = now
        switch store.add(candidate) {
        case .failure(let error): return failure(error)
        case .success(let saved): return savedPayload(saved)
        }
    }

    static func deleteTemplate(id: UUID) -> [String: Any] {
        let store = ImageTemplateStore.shared
        let removed = store.delete(id: id)
        return ["ok": true, "removed": removed, "count": store.templates.count]
    }

    // MARK: - Capture current document

    static func captureCurrentDocument(session: ImageEditorSession, name: String)
        -> [String: Any] {
        let document = session.document
        let width = Int(document.canvasSize.width.rounded())
        let height = Int(document.canvasSize.height.rounded())
        var layers: [ImageTemplateCore.StarterLayer] = []
        var skipped: [String] = []
        for layer in document.layers {
            if let rawSpec = layer.textSpec {
                var spec = rawSpec
                spec.pathLayerID = nil
                spec.pathGeometry = nil
                spec.inkBoxX = 0
                spec.inkBoxY = 0
                spec.inkBoxW = 0
                spec.inkBoxH = 0
                layers.append(ImageTemplateCore.StarterLayer(
                    id: layer.id, kind: .text, name: layer.name, textSpec: spec))
            } else if let spec = layer.shapeSpec {
                layers.append(ImageTemplateCore.StarterLayer(
                    id: layer.id, kind: .shape, name: layer.name, shapeSpec: spec))
            } else if layer.isAdjustment {
                let filterRaw: String? = {
                    guard let filter = layer.filter, filter != .none else { return nil }
                    return filter.rawValue
                }()
                let adjust: ImageAdjustParams? = layer.adjust
                    ?? (filterRaw == nil ? ImageAdjustParams() : nil)
                layers.append(ImageTemplateCore.StarterLayer(
                    id: layer.id, kind: .adjust, name: layer.name,
                    adjust: adjust, filterRaw: filterRaw))
            } else {
                skipped.append(layer.name)
            }
        }
        guard layers.count <= ImageTemplateCore.maxStarterLayers else {
            return failure("too-many-layers")
        }
        let now = Date()
        let template = ImageTemplateCore.Template(
            id: ImageTemplateCore.makeID(), name: name, width: width, height: height,
            backgroundHex: nil, starterLayers: layers,
            createdAt: now, updatedAt: now)
        if let validationError = ImageTemplateCore.validate(template) {
            return failure(validationError)
        }
        let normalized = ImageTemplateCore.normalize(template)
        switch ImageTemplateStore.shared.add(normalized) {
        case .failure(let error):
            return failure(error)
        case .success(let saved):
            var payload = savedPayload(saved)
            payload["starterLayers"] = saved.starterLayers.count
            payload["capturedLayers"] = saved.starterLayers.count
            payload["skippedLayers"] = skipped
            payload["skippedLayerCount"] = skipped.count
            if !skipped.isEmpty {
                payload["warning"] = String(
                    format: String(localized: "%lld layer(s) skipped"),
                    Int64(skipped.count))
            }
            return payload
        }
    }

    // MARK: - Apply template

    static func applyTemplateToNewDocument(_ template: ImageTemplateCore.Template,
                                           session: ImageEditorSession) async -> [String: Any] {
        if let validationError = ImageTemplateCore.validate(template) {
            return failure(validationError)
        }
        let normalized = ImageTemplateCore.normalize(template)
        if let validationError = ImageTemplateCore.validate(normalized) {
            return failure(validationError)
        }
        let pixels = normalized.width * normalized.height
        guard await LargeImageGuard.allowsCanvas(pixels: pixels) else {
            return cancelled()
        }
        let size = CGSize(width: CGFloat(normalized.width), height: CGFloat(normalized.height))
        guard await session.makeNewDocument(size: size, name: normalized.name,
                                            guardChecked: true) else {
            return failure("write-failed")
        }
        let document = session.document
        if let background = normalized.backgroundHex {
            if let error = ImageEditorCommands.fillActiveLayer(
                document, colorHex: background) {
                _ = document.restoreOriginal()
                var payload = failure("invalid-template")
                payload["warning"] = error
                return payload
            }
        }
        var applied = 0
        for layer in normalized.starterLayers {
            let layerID: UUID?
            switch layer.kind {
            case .text:
                guard let spec = layer.textSpec else {
                    return rollbackAppliedTemplate(document, layerCount: applied)
                }
                layerID = document.addTextLayer(spec: spec)
            case .shape:
                guard let spec = layer.shapeSpec else {
                    return rollbackAppliedTemplate(document, layerCount: applied)
                }
                layerID = document.addShapeLayer(spec: spec, name: layer.name)
            case .adjust:
                let filter = layer.filterRaw.flatMap { ImageFilterPreset(rawValue: $0) }
                layerID = document.addAdjustmentLayer(
                    adjust: layer.adjust, filter: filter, mask: nil, name: layer.name)
            }
            guard layerID != nil else {
                return rollbackAppliedTemplate(document, layerCount: applied)
            }
            applied += 1
        }
        return [
            "ok": true,
            "templateID": normalized.id.uuidString,
            "name": normalized.name,
            "width": normalized.width,
            "height": normalized.height,
            "starterLayers": applied,
            "skipped": 0,
            "layers": document.layers.count,
        ]
    }

    private static func rollbackAppliedTemplate(_ document: ImageEditorDocument,
                                                layerCount: Int) -> [String: Any] {
        _ = document.restoreOriginal()
        var payload = failure("invalid-template")
        payload["warning"] = "starter-layer-failed"
        payload["applied"] = layerCount
        return payload
    }

    // MARK: - Export

    static func exportPack(path raw: String, ids: [UUID]? = nil,
                           overwrite: Bool = false) -> [String: Any] {
        guard let path = normalizedPath(raw) else { return failure("invalid-input") }
        let store = ImageTemplateStore.shared
        var selected: [ImageTemplateCore.Template]
        if let ids {
            guard !ids.isEmpty else { return failure("no-templates") }
            let wanted = Set(ids)
            guard wanted.count == ids.count,
                  ids.allSatisfy({ id in store.templates.contains(where: { $0.id == id }) }) else {
                return failure("invalid-input")
            }
            selected = store.templates.filter { wanted.contains($0.id) }
        } else {
            selected = store.templates
        }
        guard !selected.isEmpty else { return failure("no-templates") }
        for template in selected {
            if let validationError = ImageTemplateCore.validate(template) {
                return failure(validationError)
            }
        }
        guard let data = ImageTemplateCore.encodePack(selected, exportedAt: Date()) else {
            return failure("file-too-large")
        }
        guard data.count <= ImageTemplateCore.maxFileBytes else {
            return failure("file-too-large")
        }
        let packHash = ImageTemplateCore.packHash(data)
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory),
              parentIsDirectory.boolValue else {
            return failure("invalid-input")
        }
        var isDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDirectory)
        if isSymlink(url) { return failure("invalid-input") }
        if exists {
            guard !isDirectory.boolValue else { return failure("invalid-input") }
            if !overwrite { return failure("output-exists") }
        }
        let temp = parent.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try data.write(to: temp, options: .atomic)
        } catch {
            try? fm.removeItem(at: temp)
            return failure("write-failed")
        }
        guard let verifyData = try? Data(contentsOf: temp),
              ImageTemplateCore.packHash(verifyData) == packHash,
              case .success(let verified) = ImageTemplateCore.decodePack(verifyData),
              verified.templates.count == selected.count else {
            try? fm.removeItem(at: temp)
            return failure("write-failed")
        }
        if exists {
            let backup = parent.appendingPathComponent(
                ".\(url.lastPathComponent).bak-\(UUID().uuidString)")
            do {
                try fm.moveItem(at: url, to: backup)
            } catch {
                try? fm.removeItem(at: temp)
                return failure("write-failed")
            }
            do {
                try fm.moveItem(at: temp, to: url)
                guard let finalData = try? Data(contentsOf: url),
                      ImageTemplateCore.packHash(finalData) == packHash else {
                    throw NSError(domain: "ImageTemplateService", code: 1)
                }
                try? fm.removeItem(at: backup)
            } catch {
                try? fm.removeItem(at: url)
                try? fm.moveItem(at: backup, to: url)
                try? fm.removeItem(at: temp)
                return failure("write-failed")
            }
        } else {
            do {
                try fm.moveItem(at: temp, to: url)
            } catch {
                try? fm.removeItem(at: temp)
                return failure("write-failed")
            }
            guard let finalData = try? Data(contentsOf: url),
                  ImageTemplateCore.packHash(finalData) == packHash else {
                try? fm.removeItem(at: url)
                return failure("write-failed")
            }
        }
        return [
            "ok": true,
            "path": path,
            "bytes": data.count,
            "count": selected.count,
            "packHash": packHash,
        ]
    }

    // MARK: - Import preview / apply

    static func previewImport(path raw: String, conflictPolicy rawPolicy: String? = nil)
        -> [String: Any] {
        guard let policy = parsePolicy(rawPolicy) else { return failure("invalid-input") }
        switch readPack(raw) {
        case .failure(let error):
            return failure(error.failure)
        case .success(let (data, pack)):
            let hash = ImageTemplateCore.packHash(data)
            let incoming = pack.templates.map { ImageTemplateCore.normalize($0) }
            let plan = ImageTemplateCore.conflictPlan(
                imported: incoming, existing: ImageTemplateStore.shared.templates,
                policy: policy)
            return previewPayload(packHash: hash, templates: incoming,
                                  plan: plan, policy: policy)
        }
    }

    private static func previewPayload(
        packHash: String, templates: [ImageTemplateCore.Template],
        plan: ImageTemplateCore.ConflictPlan,
        policy: ImageTemplateCore.ConflictPolicy
    ) -> [String: Any] {
        let rows: [[String: Any]] = templates.map { template in
            var row: [String: Any] = [
                "name": template.name,
                "width": template.width,
                "height": template.height,
                "starterLayerCount": template.starterLayers.count,
            ]
            if let background = template.backgroundHex {
                row["backgroundHex"] = background
            }
            return row
        }
        let items: [[String: Any]] = plan.items.map { item in
            [
                "action": item.action,
                "incomingName": item.incomingName,
                "resultName": item.resultName ?? NSNull(),
                "existingID": item.existingID?.uuidString ?? NSNull(),
                "reason": item.reason ?? NSNull(),
            ]
        }
        return [
            "ok": true,
            "packHash": packHash,
            "count": templates.count,
            "templates": rows,
            "conflictPolicy": policy.rawValue,
            "plan": [
                "items": items,
                "addCount": plan.addCount,
                "renameCount": plan.renameCount,
                "skipCount": plan.skipCount,
                "replaceCount": plan.replaceCount,
                "requiresConfirm": plan.requiresConfirm,
                "truncated": plan.truncated,
            ] as [String: Any],
        ]
    }

    static func applyImport(path raw: String, conflictPolicy rawPolicy: String? = nil,
                            confirmReplace: Bool = false,
                            expectedPackHash: String? = nil) -> [String: Any] {
        guard let policy = parsePolicy(rawPolicy) else { return failure("invalid-input") }
        switch readPack(raw) {
        case .failure(let error):
            return failure(error.failure)
        case .success(let (data, pack)):
            let packHash = ImageTemplateCore.packHash(data)
            if let expected = expectedPackHash?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !expected.isEmpty, expected.lowercased() != packHash {
                return failure("pack-changed")
            }
            let imported = pack.templates.map { ImageTemplateCore.normalize($0) }
            let store = ImageTemplateStore.shared
            let existing = store.templates
            let plan = ImageTemplateCore.conflictPlan(
                imported: imported, existing: existing, policy: policy)
            if plan.requiresConfirm && !confirmReplace {
                return failure("confirm-required")
            }
            var next = existing
            var added = 0
            var renamed = 0
            var skipped = 0
            var replaced = 0
            let now = Date()
            for (index, item) in plan.items.enumerated() where index < imported.count {
                let incoming = imported[index]
                switch item.action {
                case "add", "rename":
                    var template = incoming
                    template.id = ImageTemplateCore.makeID()
                    template.name = item.resultName ?? incoming.name
                    template.createdAt = now
                    template.updatedAt = now
                    template = ImageTemplateCore.normalize(template)
                    if let validationError = ImageTemplateCore.validate(template) {
                        return failure(validationError)
                    }
                    guard !next.contains(where: { $0.id == template.id }) else {
                        return failure("write-failed")
                    }
                    next.append(template)
                    if item.action == "add" { added += 1 } else { renamed += 1 }
                case "replace":
                    guard let existingID = item.existingID,
                          let target = next.firstIndex(where: { $0.id == existingID }) else {
                        return failure("invalid-template")
                    }
                    let old = next[target]
                    var template = incoming
                    template.id = old.id
                    template.createdAt = old.createdAt
                    template.updatedAt = now
                    template.name = item.resultName ?? incoming.name
                    template = ImageTemplateCore.normalize(template)
                    if let validationError = ImageTemplateCore.validate(template) {
                        return failure(validationError)
                    }
                    next[target] = template
                    replaced += 1
                case "skip":
                    skipped += 1
                default:
                    break
                }
            }
            switch store.applyImported(next) {
            case .failure(let error):
                return failure(error)
            case .success:
                return [
                    "ok": true,
                    "added": added,
                    "renamed": renamed,
                    "skipped": skipped,
                    "replaced": replaced,
                    "total": store.templates.count,
                    "packHash": packHash,
                ]
            }
        }
    }
}
