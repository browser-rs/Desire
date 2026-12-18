import Foundation

/// ImagePro 统一预设迁移包：读写四个预设 Store、文件校验、预览与应用（I-11）。
/// 不改当前文档/图层/导出选项，不读网络/Keychain；所有写入口全量校验后才赋值。
@MainActor
enum ImagePresetPackService {
    private static let fm = FileManager.default

    // MARK: - Errors

    static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input":
            return String(localized: "The path or input is invalid.")
        case "no-presets":
            return String(localized: "No presets selected for export.")
        case "too-many-items":
            return String(localized: "The preset count exceeds the pack limit.")
        case "output-exists":
            return String(localized: "The output file already exists.")
        case "write-failed":
            return String(localized: "Could not write the preset pack.")
        case "invalid-pack":
            return String(localized: "The file is not a valid preset pack.")
        case "unsupported-schema":
            return String(localized: "The preset pack schema is not supported.")
        case "file-too-large":
            return String(localized: "The preset pack is larger than 1 MB.")
        case "confirm-required":
            return String(localized: "Replacing existing presets requires confirmation.")
        case "pack-changed":
            return String(localized: "The preset pack changed after preview.")
        default:
            return String(localized: "The preset operation failed.")
        }
    }

    // MARK: - Current stores

    static func currentCounts() -> [String: Int] {
        let adjust = ImageAdjustPresetStore.shared.presets.count
        let export = ImageExportPresetStore.shared.presets.count
        let text = ImageTextPresetStore.shared.presets.count
        let brush = ImageBrushPresetStore.shared.presets.count
        return [
            "adjust": adjust, "export": export, "text": text, "brush": brush,
            "total": adjust + export + text + brush,
        ]
    }

    private static func existing() -> ImagePresetPackCore.Existing {
        ImagePresetPackCore.Existing(
            adjust: ImageAdjustPresetStore.shared.presets.map {
                .init(id: $0.id, name: $0.name)
            },
            export: ImageExportPresetStore.shared.presets.map {
                .init(id: $0.id, name: $0.name)
            },
            text: ImageTextPresetStore.shared.presets.map {
                .init(id: $0.id, name: $0.name)
            },
            brush: ImageBrushPresetStore.shared.presets.map {
                .init(id: $0.id, name: $0.name)
            })
    }

    private static func storeSections() -> ImagePresetPackCore.Sections {
        let adjust = ImageAdjustPresetStore.shared.presets.map {
            ImagePresetPackCore.AdjustEntry(
                name: $0.name, params: $0.params, filterRaw: $0.filterRaw)
        }
        let export = ImageExportPresetStore.shared.presets.map {
            ImagePresetPackCore.ExportEntry(
                name: $0.name, format: $0.format, quality: $0.quality, scale: $0.scale,
                profile: $0.profile, bitDepth: $0.bitDepth, dpi: $0.dpi,
                outputSharpen: $0.outputSharpen)
        }
        let text: [ImagePresetPackCore.TextEntry] = ImageTextPresetStore.shared.presets.map {
            var entry = ImagePresetPackCore.TextEntry(name: $0.name)
            entry.fontName = $0.fontName
            entry.weight = $0.weight
            entry.fontSize = $0.fontSize
            entry.colorHex = $0.colorHex
            entry.alignment = $0.alignment
            entry.lineSpacing = $0.lineSpacing
            entry.strokeWidth = $0.strokeWidth
            entry.strokeColorHex = $0.strokeColorHex
            entry.shadow = $0.shadow
            entry.backgroundHex = $0.backgroundHex
            entry.maxWidth = $0.maxWidth
            entry.tracking = $0.tracking
            entry.vertical = $0.vertical
            return entry
        }
        let brush = ImageBrushPresetStore.shared.presets.map {
            ImagePresetPackCore.BrushEntry(name: $0.name, settings: $0.settings)
        }
        return ImagePresetPackCore.Sections(
            adjust: adjust, export: export, text: text, brush: brush)
    }

    // MARK: - Path helpers

    private static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0"), !trimmed.hasSuffix("/") else {
            return nil
        }
        return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL.path
    }

    private static func isSymlink(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        return values?.isSymbolicLink ?? false
    }

    private struct PackReadError: Error {
        let code: String
    }

    private static func readPack(path raw: String)
        -> Result<(Data, ImagePresetPackCore.Pack), PackReadError> {
        guard let path = normalizedPath(raw) else {
            return .failure(PackReadError(code: "invalid-input"))
        }
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue, !isSymlink(url) else {
            return .failure(PackReadError(code: "invalid-input"))
        }
        if let attrs = try? fm.attributesOfItem(atPath: path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > ImagePresetPackCore.maxFileBytes {
            return .failure(PackReadError(code: "file-too-large"))
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(PackReadError(code: "invalid-input"))
        }
        guard data.count <= ImagePresetPackCore.maxFileBytes else {
            return .failure(PackReadError(code: "file-too-large"))
        }
        switch ImagePresetPackCore.decodePack(data) {
        case .success(let pack):
            return .success((data, pack))
        case .failure(let error):
            return .failure(PackReadError(code: error.rawValue))
        }
    }

    // MARK: - Export

    static func export(path raw: String, sections rawSections: [String]? = nil,
                       overwrite: Bool = false) -> [String: Any] {
        guard let path = normalizedPath(raw) else { return failure("invalid-input") }
        let allowed: Set<String> = Set(ImagePresetPackCore.Section.allCases.map(\.rawValue))
        var selected = Set(ImagePresetPackCore.Section.allCases)
        if let rawSections {
            var picked = Set<ImagePresetPackCore.Section>()
            for raw in rawSections {
                let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard allowed.contains(name),
                      let section = ImagePresetPackCore.Section(rawValue: name) else {
                    return failure("invalid-input")
                }
                picked.insert(section)
            }
            selected = picked
        }
        let all = storeSections()
        var out = ImagePresetPackCore.Sections()
        if selected.contains(.adjust) { out.adjust = all.adjust }
        if selected.contains(.export) { out.export = all.export }
        if selected.contains(.text) { out.text = all.text }
        if selected.contains(.brush) { out.brush = all.brush }
        guard out.totalCount > 0 else { return failure("no-presets") }
        guard out.adjust.count <= ImagePresetPackCore.maxAdjust,
              out.export.count <= ImagePresetPackCore.maxExport,
              out.text.count <= ImagePresetPackCore.maxText,
              out.brush.count <= ImagePresetPackCore.maxBrush,
              out.totalCount <= ImagePresetPackCore.maxTotal else {
            return failure("too-many-items")
        }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory),
              parentIsDirectory.boolValue else {
            return failure("invalid-input")
        }
        var targetIsDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &targetIsDirectory)
        if exists {
            guard !targetIsDirectory.boolValue, !isSymlink(url) else {
                return failure("invalid-input")
            }
            if !overwrite { return failure("output-exists") }
        }
        let appVersion = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard let data = ImagePresetPackCore.encodePack(
            out, appVersion: appVersion) else {
            return failure("write-failed")
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return failure("write-failed")
        }
        return [
            "ok": true,
            "path": path,
            "bytes": data.count,
            "packHash": ImagePresetPackCore.sha256Hex(data),
            "counts": [
                "adjust": out.adjust.count, "export": out.export.count,
                "text": out.text.count, "brush": out.brush.count,
                "total": out.totalCount,
            ],
        ]
    }

    // MARK: - Preview

    static func preview(path raw: String, conflictPolicy rawPolicy: String? = nil)
        -> [String: Any] {
        guard let policy = parsePolicy(rawPolicy) else { return failure("invalid-input") }
        switch readPack(path: raw) {
        case .failure(let error):
            return failure(error.code)
        case .success(let (data, pack)):
            let packHash = ImagePresetPackCore.sha256Hex(data)
            let plan = ImagePresetPackCore.plan(
                imported: pack.presets, existing: existing(), policy: policy)
            return previewPayload(
                plan: plan, pack: pack.presets, packHash: packHash, policy: policy)
        }
    }

    private static func parsePolicy(_ raw: String?) -> ImagePresetPackCore.ConflictPolicy? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .rename
        }
        return ImagePresetPackCore.ConflictPolicy(
            rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private static func previewPayload(
        plan: ImagePresetPackCore.Plan, pack: ImagePresetPackCore.Sections,
        packHash: String, policy: ImagePresetPackCore.ConflictPolicy
    ) -> [String: Any] {
        var valid: [String: Int] = [:]
        var perSection: [String: [String: Int]] = [:]
        for section in ImagePresetPackCore.Section.allCases {
            let items = plan.items.filter { $0.section == section }
            valid[section.rawValue] = items.count
            perSection[section.rawValue] = [
                "valid": items.count,
                "added": items.filter { $0.action == "add" }.count,
                "replaced": items.filter { $0.action == "replace" }.count,
                "skipped": items.filter { $0.action == "skip" }.count,
                "invalid": plan.issues.filter { $0.section == section }.count,
            ]
        }
        var present: [String] = []
        if !pack.adjust.isEmpty { present.append("adjust") }
        if !pack.export.isEmpty { present.append("export") }
        if !pack.text.isEmpty { present.append("text") }
        if !pack.brush.isEmpty { present.append("brush") }
        return [
            "ok": true,
            "packHash": packHash,
            "conflictPolicy": policy.rawValue,
            "counts": [
                "valid": plan.counts.valid,
                "added": plan.counts.added,
                "replaced": plan.counts.replaced,
                "skipped": plan.counts.skipped,
                "invalid": plan.counts.invalid,
                "conflict": plan.counts.conflict,
                "normalized": plan.counts.normalized,
                "total": pack.totalCount,
            ],
            "valid": valid,
            "bySection": perSection,
            "invalid": plan.issues.map {
                ["section": $0.section.rawValue, "index": $0.index,
                 "name": $0.name, "reason": $0.reason]
            },
            "conflicts": plan.conflicts.map {
                ["section": $0.section.rawValue, "name": $0.name,
                 "existingName": $0.existingName, "action": $0.action,
                 "finalName": $0.finalName ?? ""]
            },
            "normalizedCount": plan.counts.normalized,
            "existingBefore": currentCounts(),
            "sectionsPresent": present,
        ]
    }

    // MARK: - Apply

    static func apply(path raw: String, conflictPolicy rawPolicy: String? = nil,
                      confirm: Bool = false, expectedSHA256: String? = nil)
        -> [String: Any] {
        guard let policy = parsePolicy(rawPolicy) else { return failure("invalid-input") }
        if policy == .replace && !confirm { return failure("confirm-required") }
        switch readPack(path: raw) {
        case .failure(let error):
            return failure(error.code)
        case .success(let (data, pack)):
            let packHash = ImagePresetPackCore.sha256Hex(data)
            if let expected = expectedSHA256?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !expected.isEmpty, expected.lowercased() != packHash {
                return failure("pack-changed")
            }
            let plan = ImagePresetPackCore.plan(
                imported: pack.presets, existing: existing(), policy: policy)
            let applied = applyPlan(plan)
            let invalid: [[String: Any]] = plan.issues.map {
                ["section": $0.section.rawValue, "index": $0.index,
                 "name": $0.name, "reason": $0.reason]
            }
            return [
                "ok": true,
                "packHash": packHash,
                "conflictPolicy": policy.rawValue,
                "applied": applied,
                "invalid": invalid,
                "normalizedCount": plan.counts.normalized,
                "counts": currentCounts(),
            ]
        }
    }

    private static func applyPlan(_ plan: ImagePresetPackCore.Plan) -> [String: Any] {
        var nextAdjust = ImageAdjustPresetStore.shared.presets
        var nextExport = ImageExportPresetStore.shared.presets
        var nextText = ImageTextPresetStore.shared.presets
        var nextBrush = ImageBrushPresetStore.shared.presets
        var addedAdjust: [ImageAdjustPreset] = []
        var addedExport: [ImageExportPreset] = []
        var addedText: [ImageTextPreset] = []
        var addedBrush: [ImageBrushPreset] = []

        for item in plan.items {
            switch (item.section, item.payload) {
            case (.adjust, .adjust(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let index = nextAdjust.firstIndex(where: { $0.id == id }) {
                    var preset = nextAdjust[index]
                    preset.name = item.finalName
                    preset.params = entry.params
                    preset.filterRaw = entry.filterRaw
                    nextAdjust[index] = preset
                } else if item.action == "add" {
                    addedAdjust.append(ImageAdjustPreset(
                        name: item.finalName, params: entry.params,
                        filterRaw: entry.filterRaw))
                }
            case (.export, .export(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let index = nextExport.firstIndex(where: { $0.id == id }) {
                    var preset = nextExport[index]
                    preset.name = item.finalName
                    preset.format = entry.format
                    preset.quality = entry.quality
                    preset.scale = entry.scale
                    preset.profile = entry.profile
                    preset.bitDepth = entry.bitDepth
                    preset.dpi = entry.dpi
                    preset.outputSharpen = entry.outputSharpen
                    nextExport[index] = preset
                } else if item.action == "add" {
                    addedExport.append(ImageExportPreset(
                        name: item.finalName, format: entry.format,
                        quality: entry.quality, scale: entry.scale,
                        profile: entry.profile, bitDepth: entry.bitDepth,
                        dpi: entry.dpi, outputSharpen: entry.outputSharpen))
                }
            case (.text, .text(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let index = nextText.firstIndex(where: { $0.id == id }) {
                    var preset = nextText[index]
                    preset.name = item.finalName
                    applyText(entry, to: &preset)
                    nextText[index] = preset
                } else if item.action == "add" {
                    var preset = ImageTextPreset(name: item.finalName)
                    applyText(entry, to: &preset)
                    addedText.append(preset)
                }
            case (.brush, .brush(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let index = nextBrush.firstIndex(where: { $0.id == id }) {
                    var preset = nextBrush[index]
                    preset.name = item.finalName
                    preset.settings = entry.settings
                    nextBrush[index] = preset
                } else if item.action == "add" {
                    addedBrush.append(ImageBrushPreset(
                        name: item.finalName, settings: entry.settings))
                }
            default:
                continue
            }
        }
        nextAdjust = addedAdjust + nextAdjust
        nextExport = addedExport + nextExport
        nextText = addedText + nextText
        nextBrush = addedBrush + nextBrush
        if nextAdjust != ImageAdjustPresetStore.shared.presets {
            ImageAdjustPresetStore.shared.presets = nextAdjust
        }
        if nextExport != ImageExportPresetStore.shared.presets {
            ImageExportPresetStore.shared.presets = nextExport
        }
        if nextText != ImageTextPresetStore.shared.presets {
            ImageTextPresetStore.shared.applyImported(nextText)
        }
        if nextBrush != ImageBrushPresetStore.shared.presets {
            ImageBrushPresetStore.shared.applyImported(nextBrush)
        }
        var applied: [String: Any] = [:]
        for section in ImagePresetPackCore.Section.allCases {
            let items = plan.items.filter { $0.section == section }
            applied[section.rawValue] = [
                "added": items.filter { $0.action == "add" }.count,
                "replaced": items.filter { $0.action == "replace" }.count,
                "skipped": items.filter { $0.action == "skip" }.count,
            ]
        }
        return applied
    }

    private static func applyText(_ entry: ImagePresetPackCore.TextEntry,
                                  to preset: inout ImageTextPreset) {
        preset.fontName = entry.fontName
        preset.weight = entry.weight
        preset.fontSize = entry.fontSize
        preset.colorHex = entry.colorHex
        preset.alignment = entry.alignment
        preset.lineSpacing = entry.lineSpacing
        preset.strokeWidth = entry.strokeWidth
        preset.strokeColorHex = entry.strokeColorHex
        preset.shadow = entry.shadow
        preset.backgroundHex = entry.backgroundHex
        preset.maxWidth = entry.maxWidth
        preset.tracking = entry.tracking
        preset.vertical = entry.vertical
    }
}
