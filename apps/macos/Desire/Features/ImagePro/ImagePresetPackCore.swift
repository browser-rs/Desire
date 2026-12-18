import CryptoKit
import Foundation

/// ImagePro 四类预设统一迁移包纯逻辑（v0.9.40 I-11，Foundation-only 进 harness）。
///
/// 只导出/校验预设字段值；不含图片、图层、路径、文本内容或密钥。
nonisolated enum ImagePresetPackCore {
    static let schemaName = "desire-image-presets/1"
    static let maxFileBytes = 1_000_000
    static let maxNameLength = 80
    static let maxAdjust = 100
    static let maxExport = 100
    static let maxText = 100
    static let maxBrush = 50
    static let maxTotal = 300
    static let maxCurvePoints = 16
    static let maxGradientStops = 8
    static let maxHSLBands = 8

    enum Section: String, Codable, CaseIterable, Sendable {
        case adjust, export, text, brush
    }

    enum ConflictPolicy: String, Codable, CaseIterable, Sendable {
        case rename, skip, replace
    }

    enum PackError: String, Error, Equatable, Sendable {
        case invalidPack = "invalid-pack"
        case unsupportedSchema = "unsupported-schema"
        case fileTooLarge = "file-too-large"
        case tooManyItems = "too-many-items"
    }

    private struct NormalizeFailure: Error {
        let reason: String
    }

    struct AdjustEntry: Codable, Equatable, Sendable {
        var name: String
        var params: ImageAdjustParams
        var filterRaw: String?
    }

    struct ExportEntry: Codable, Equatable, Sendable {
        var name: String
        var format: String = "png"
        var quality: Double = 0.92
        var scale: Double = 1
        var profile: String = "preserve"
        var bitDepth: Int = 0
        var dpi: Double = 0
        var outputSharpen: Double = 0
    }

    struct TextEntry: Codable, Equatable, Sendable {
        var name: String
        var fontName: String?
        var weight: String = "semibold"
        var fontSize: Double = 32
        var colorHex: String = "#FFFFFF"
        var alignment: String = "left"
        var lineSpacing: Double = 1.2
        var strokeWidth: Double = 0
        var strokeColorHex: String = "#000000"
        var shadow: Bool = false
        var backgroundHex: String?
        var maxWidth: Double = 0
        var tracking: Double = 0
        var vertical: Bool = false

        init(name: String) {
            self.name = name
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            fontName = try c.decodeIfPresent(String.self, forKey: .fontName)
            weight = try c.decodeIfPresent(String.self, forKey: .weight) ?? "semibold"
            fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 32
            colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#FFFFFF"
            alignment = try c.decodeIfPresent(String.self, forKey: .alignment) ?? "left"
            lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 1.2
            strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 0
            strokeColorHex = try c.decodeIfPresent(String.self, forKey: .strokeColorHex) ?? "#000000"
            shadow = try c.decodeIfPresent(Bool.self, forKey: .shadow) ?? false
            backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex)
            maxWidth = try c.decodeIfPresent(Double.self, forKey: .maxWidth) ?? 0
            tracking = try c.decodeIfPresent(Double.self, forKey: .tracking) ?? 0
            vertical = try c.decodeIfPresent(Bool.self, forKey: .vertical) ?? false
        }
    }

    struct BrushEntry: Codable, Equatable, Sendable {
        var name: String
        var settings: ImageBrushSettings
    }

    struct Sections: Codable, Equatable, Sendable {
        var adjust: [AdjustEntry]
        var export: [ExportEntry]
        var text: [TextEntry]
        var brush: [BrushEntry]

        init(adjust: [AdjustEntry] = [], export: [ExportEntry] = [],
             text: [TextEntry] = [], brush: [BrushEntry] = []) {
            self.adjust = adjust
            self.export = export
            self.text = text
            self.brush = brush
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            adjust = try c.decodeIfPresent([AdjustEntry].self, forKey: .adjust) ?? []
            export = try c.decodeIfPresent([ExportEntry].self, forKey: .export) ?? []
            text = try c.decodeIfPresent([TextEntry].self, forKey: .text) ?? []
            brush = try c.decodeIfPresent([BrushEntry].self, forKey: .brush) ?? []
        }

        var totalCount: Int {
            adjust.count + export.count + text.count + brush.count
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: String
        var appVersion: String?
        var presets: Sections
    }

    struct ExistingName: Equatable, Sendable {
        var id: UUID
        var name: String
    }

    struct Existing: Equatable, Sendable {
        var adjust: [ExistingName] = []
        var export: [ExistingName] = []
        var text: [ExistingName] = []
        var brush: [ExistingName] = []
    }

    struct ItemIssue: Equatable, Sendable {
        var section: Section
        var index: Int
        var name: String
        var reason: String
    }

    struct Conflict: Equatable, Sendable {
        var section: Section
        var name: String
        var existingName: String
        var action: String
        var finalName: String?
    }

    enum Payload: Equatable, Sendable {
        case adjust(AdjustEntry)
        case export(ExportEntry)
        case text(TextEntry)
        case brush(BrushEntry)
    }

    struct PlannedItem: Equatable, Sendable {
        var section: Section
        var sourceIndex: Int
        var name: String
        var finalName: String
        var action: String
        var existingID: UUID?
        var normalized: Bool
        var payload: Payload?
    }

    struct Counts: Equatable, Sendable {
        var valid: Int = 0
        var added: Int = 0
        var replaced: Int = 0
        var skipped: Int = 0
        var invalid: Int = 0
        var conflict: Int = 0
        var normalized: Int = 0
    }

    struct Plan: Equatable, Sendable {
        var items: [PlannedItem]
        var issues: [ItemIssue]
        var conflicts: [Conflict]
        var counts: Counts
    }

    // MARK: - Codec

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func encodePack(_ sections: Sections, exportedAt: Date = Date(),
                           appVersion: String? = nil) -> Data? {
        let formatter = ISO8601DateFormatter()
        let pack = Pack(schema: schemaName, exportedAt: formatter.string(from: exportedAt),
                        appVersion: appVersion, presets: sections)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(pack)
    }

    static func decodePack(_ data: Data) -> Result<Pack, PackError> {
        guard data.count <= maxFileBytes else { return .failure(.fileTooLarge) }
        guard let pack = try? JSONDecoder().decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard pack.schema == schemaName else { return .failure(.unsupportedSchema) }
        let sections = pack.presets
        guard sections.adjust.count <= maxAdjust,
              sections.export.count <= maxExport,
              sections.text.count <= maxText,
              sections.brush.count <= maxBrush,
              sections.totalCount <= maxTotal else {
            return .failure(.tooManyItems)
        }
        return .success(pack)
    }

    // MARK: - Validation

    private static func validName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxNameLength else { return nil }
        return trimmed
    }

    private static func nameIssueReason(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "empty-name" }
        if trimmed.count > maxNameLength { return "name-too-long" }
        return nil
    }

    static func isHexColor(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("#") else { return false }
        let digits = text.dropFirst()
        guard [3, 6, 8].contains(digits.count) else { return false }
        return digits.allSatisfy { $0.isHexDigit }
    }

    private static func normalizeAdjust(_ entry: AdjustEntry, name: String)
        -> Result<(AdjustEntry, Bool), NormalizeFailure> {
        var params = entry.params
        params = ImageAdjustParams.clamped(params)
        if params.curvePoints.count > maxCurvePoints || params.curveRed.count > maxCurvePoints
            || params.curveGreen.count > maxCurvePoints || params.curveBlue.count > maxCurvePoints
            || params.gradientMapStops.count > maxGradientStops
            || params.hslBands.count > maxHSLBands {
            return .failure(NormalizeFailure(reason: "invalid-value"))
        }
        for stop in params.gradientMapStops where !isHexColor(stop.colorHex) {
            return .failure(NormalizeFailure(reason: "invalid-color"))
        }
        let filter = entry.filterRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
        var filterRaw: String?
        if let filter, !filter.isEmpty {
            guard let preset = ImageFilterPreset(rawValue: filter.lowercased()) else {
                return .failure(NormalizeFailure(reason: "invalid-filter"))
            }
            filterRaw = preset.rawValue
        }
        let normalized = AdjustEntry(name: name, params: params, filterRaw: filterRaw)
        let changed = normalized != entry || name != entry.name
        return .success((normalized, changed))
    }

    private static func normalizeExport(_ entry: ExportEntry, name: String)
        -> Result<(ExportEntry, Bool), NormalizeFailure> {
        let formats: Set<String> = ["png", "jpg", "webp", "heic", "tiff", "psd", "ora"]
        let profiles: Set<String> = ["preserve", "srgb", "p3", "adobe"]
        let format = entry.format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let profile = entry.profile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard formats.contains(format), profiles.contains(profile),
              [0, 8, 16].contains(entry.bitDepth) else {
            return .failure(NormalizeFailure(reason: "invalid-value"))
        }
        var out = entry
        out.name = name
        out.format = format
        out.profile = profile
        out.quality = entry.quality.clamped(0.3, 1)
        out.scale = entry.scale.clamped(0.1, 3)
        out.dpi = entry.dpi.clamped(0, 1200)
        out.outputSharpen = entry.outputSharpen.clamped(0, 1)
        let changed = out != entry || name != entry.name
        return .success((out, changed))
    }

    private static func normalizeText(_ entry: TextEntry, name: String)
        -> Result<(TextEntry, Bool), NormalizeFailure> {
        var out = entry
        out.name = name
        if let font = entry.fontName, font.count > 200 { return .failure(NormalizeFailure(reason: "invalid-value")) }
        let weight = entry.weight.trimmingCharacters(in: .whitespacesAndNewlines)
        let alignment = entry.alignment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !weight.isEmpty, weight.count <= 32,
              !alignment.isEmpty, alignment.count <= 32 else {
            return .failure(NormalizeFailure(reason: "invalid-value"))
        }
        out.weight = weight
        out.alignment = alignment
        guard isHexColor(entry.colorHex), isHexColor(entry.strokeColorHex) else {
            return .failure(NormalizeFailure(reason: "invalid-color"))
        }
        if let background = entry.backgroundHex, !background.isEmpty,
           !isHexColor(background) {
            return .failure(NormalizeFailure(reason: "invalid-color"))
        }
        out.fontSize = entry.fontSize.clamped(4, 400)
        out.lineSpacing = entry.lineSpacing.clamped(0.5, 4)
        out.strokeWidth = entry.strokeWidth.clamped(0, 50)
        out.maxWidth = entry.maxWidth.clamped(0, 10_000)
        out.tracking = entry.tracking.clamped(-20, 200)
        let changed = out != entry || name != entry.name
        return .success((out, changed))
    }

    private static func normalizeBrush(_ entry: BrushEntry, name: String)
        -> Result<(BrushEntry, Bool), NormalizeFailure> {
        let trimmed = ImageBrushPresetCore.normalizedName(name)
        guard !trimmed.isEmpty else { return .failure(NormalizeFailure(reason: "empty-name")) }
        guard trimmed.count <= maxNameLength else { return .failure(NormalizeFailure(reason: "name-too-long")) }
        guard !ImageBrushPresetCore.isReservedName(trimmed) else {
            return .failure(NormalizeFailure(reason: "reserved-name"))
        }
        let out = BrushEntry(name: trimmed, settings: entry.settings.clamped)
        let changed = out != entry || trimmed != entry.name
        return .success((out, changed))
    }

    // MARK: - Plan

    static func plan(imported: Sections, existing: Existing, policy: ConflictPolicy) -> Plan {
        let sectionOrder: [Section] = [.adjust, .export, .text, .brush]
        var items: [PlannedItem] = []
        var issues: [ItemIssue] = []
        var conflicts: [Conflict] = []
        var counts = Counts()
        let existingNames: [Section: [String: ExistingName]] = [
            .adjust: dictionary(existing.adjust),
            .export: dictionary(existing.export),
            .text: dictionary(existing.text),
            .brush: dictionary(existing.brush),
        ]
        let maxBySection: [Section: Int] = [
            .adjust: maxAdjust, .export: maxExport, .text: maxText, .brush: maxBrush,
        ]
        let existingCounts: [Section: Int] = [
            .adjust: existing.adjust.count, .export: existing.export.count,
            .text: existing.text.count, .brush: existing.brush.count,
        ]
        let existingTotal = existing.adjust.count + existing.export.count
            + existing.text.count + existing.brush.count
        var totalAdds = 0
        var occupiedNames: [Section: Set<String>] = [
            .adjust: Set(existing.adjust.map { $0.name.lowercased() }),
            .export: Set(existing.export.map { $0.name.lowercased() }),
            .text: Set(existing.text.map { $0.name.lowercased() }),
            .brush: Set(existing.brush.map { $0.name.lowercased() }),
        ]
        var seenInput: [Section: Set<String>] = [.adjust: [], .export: [], .text: [], .brush: []]

        func recordIssue(_ section: Section, _ index: Int, _ name: String, _ reason: String) {
            counts.invalid += 1
            issues.append(ItemIssue(section: section, index: index, name: name, reason: reason))
        }

        for section in sectionOrder {
            switch section {
            case .adjust:
                for (index, raw) in imported.adjust.enumerated() {
                    let display = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let reason = nameIssueReason(raw.name) {
                        recordIssue(section, index, display, reason); continue
                    }
                    guard let name = validName(raw.name) else { continue }
                    guard seenInput[section]!.insert(name.lowercased()).inserted else {
                        recordIssue(section, index, name, "duplicate-name"); continue
                    }
                    let normalizedResult = normalizeAdjust(raw, name: name)
                    guard case .success(let (normalized, changed)) = normalizedResult else {
                        if case .failure(let failure) = normalizedResult {
                            recordIssue(section, index, name, failure.reason)
                        }
                        continue
                    }
                    if let item = place(section: section, index: index, name: name,
                                        payload: .adjust(normalized), normalizedChanged: changed,
                                        policy: policy, existing: existingNames[section] ?? [:],
                                        occupied: &occupiedNames[section]!,
                                        existingCount: existingCounts[section] ?? 0,
                                        maxCount: maxBySection[section] ?? 0,
                                        existingTotal: existingTotal, totalAdds: &totalAdds,
                                        items: &items, conflicts: &conflicts, counts: &counts,
                                        issues: &issues) {
                        items.append(item)
                    }
                }
            case .export:
                for (index, raw) in imported.export.enumerated() {
                    let display = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let reason = nameIssueReason(raw.name) {
                        recordIssue(section, index, display, reason); continue
                    }
                    guard let name = validName(raw.name) else { continue }
                    guard seenInput[section]!.insert(name.lowercased()).inserted else {
                        recordIssue(section, index, name, "duplicate-name"); continue
                    }
                    let normalizedResult = normalizeExport(raw, name: name)
                    guard case .success(let (normalized, changed)) = normalizedResult else {
                        if case .failure(let failure) = normalizedResult {
                            recordIssue(section, index, name, failure.reason)
                        }
                        continue
                    }
                    if let item = place(section: section, index: index, name: name,
                                        payload: .export(normalized), normalizedChanged: changed,
                                        policy: policy, existing: existingNames[section] ?? [:],
                                        occupied: &occupiedNames[section]!,
                                        existingCount: existingCounts[section] ?? 0,
                                        maxCount: maxBySection[section] ?? 0,
                                        existingTotal: existingTotal, totalAdds: &totalAdds,
                                        items: &items, conflicts: &conflicts, counts: &counts,
                                        issues: &issues) {
                        items.append(item)
                    }
                }
            case .text:
                for (index, raw) in imported.text.enumerated() {
                    let display = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let reason = nameIssueReason(raw.name) {
                        recordIssue(section, index, display, reason); continue
                    }
                    guard let name = validName(raw.name) else { continue }
                    guard seenInput[section]!.insert(name.lowercased()).inserted else {
                        recordIssue(section, index, name, "duplicate-name"); continue
                    }
                    let normalizedResult = normalizeText(raw, name: name)
                    guard case .success(let (normalized, changed)) = normalizedResult else {
                        if case .failure(let failure) = normalizedResult {
                            recordIssue(section, index, name, failure.reason)
                        }
                        continue
                    }
                    if let item = place(section: section, index: index, name: name,
                                        payload: .text(normalized), normalizedChanged: changed,
                                        policy: policy, existing: existingNames[section] ?? [:],
                                        occupied: &occupiedNames[section]!,
                                        existingCount: existingCounts[section] ?? 0,
                                        maxCount: maxBySection[section] ?? 0,
                                        existingTotal: existingTotal, totalAdds: &totalAdds,
                                        items: &items, conflicts: &conflicts, counts: &counts,
                                        issues: &issues) {
                        items.append(item)
                    }
                }
            case .brush:
                for (index, raw) in imported.brush.enumerated() {
                    let display = ImageBrushPresetCore.normalizedName(raw.name)
                    guard !display.isEmpty else {
                        recordIssue(section, index, display, "empty-name"); continue
                    }
                    guard seenInput[section]!.insert(display.lowercased()).inserted else {
                        recordIssue(section, index, display, "duplicate-name"); continue
                    }
                    let normalizedResult = normalizeBrush(raw, name: display)
                    guard case .success(let (normalized, changed)) = normalizedResult else {
                        if case .failure(let failure) = normalizedResult {
                            recordIssue(section, index, display, failure.reason)
                        }
                        continue
                    }
                    if let item = place(section: section, index: index, name: normalized.name,
                                        payload: .brush(normalized), normalizedChanged: changed,
                                        policy: policy, existing: existingNames[section] ?? [:],
                                        occupied: &occupiedNames[section]!,
                                        existingCount: existingCounts[section] ?? 0,
                                        maxCount: maxBySection[section] ?? 0,
                                        existingTotal: existingTotal, totalAdds: &totalAdds,
                                        items: &items, conflicts: &conflicts, counts: &counts,
                                        issues: &issues) {
                        items.append(item)
                    }
                }
            }
        }
        counts.valid = items.count
        return Plan(items: items, issues: issues, conflicts: conflicts, counts: counts)
    }

    private static func dictionary(_ names: [ExistingName]) -> [String: ExistingName] {
        var out: [String: ExistingName] = [:]
        for entry in names where out[entry.name.lowercased()] == nil {
            out[entry.name.lowercased()] = entry
        }
        return out
    }

    private static func uniqueName(base: String, occupied: Set<String>,
                                   section: Section) -> String {
        for suffixIndex in 1...1000 {
            let suffix = suffixIndex == 1 ? " (Imported)" : " (Imported \(suffixIndex))"
            let available = max(1, maxNameLength - suffix.count)
            let prefix = String(base.prefix(available))
            let candidate = prefix + suffix
            if occupied.contains(candidate.lowercased()) { continue }
            if section == .brush && ImageBrushPresetCore.isReservedName(candidate) { continue }
            return candidate
        }
        return base
    }

    private static func place(
        section: Section, index: Int, name: String, payload: Payload,
        normalizedChanged: Bool, policy: ConflictPolicy,
        existing: [String: ExistingName], occupied: inout Set<String>,
        existingCount: Int, maxCount: Int, existingTotal: Int,
        totalAdds: inout Int, items: inout [PlannedItem],
        conflicts: inout [Conflict], counts: inout Counts,
        issues: inout [ItemIssue]
    ) -> PlannedItem? {
        let key = name.lowercased()
        let existingMatch = existing[key]
        var action = "add"
        var finalName = name
        var existingID: UUID?
        if let existingMatch {
            counts.conflict += 1
            switch policy {
            case .skip:
                action = "skip"
                finalName = existingMatch.name
                existingID = existingMatch.id
                counts.skipped += 1
            case .replace:
                action = "replace"
                finalName = name
                existingID = existingMatch.id
                counts.replaced += 1
            case .rename:
                finalName = uniqueName(base: name, occupied: occupied, section: section)
                action = "add"
            }
        }
        if action == "add" {
            if existingCount + totalAdds >= maxCount || existingTotal + totalAdds >= maxTotal {
                counts.invalid += 1
                issues.append(ItemIssue(section: section, index: index, name: name,
                                        reason: "limit-reached"))
                return nil
            }
            totalAdds += 1
            counts.added += 1
            occupied.insert(finalName.lowercased())
        }
        if existingMatch != nil {
            let conflictAction = policy == .rename ? "rename" : action
            conflicts.append(Conflict(
                section: section, name: name,
                existingName: existingMatch?.name ?? name,
                action: conflictAction, finalName: finalName))
        }
        if normalizedChanged { counts.normalized += 1 }
        var payloadValue: Payload?
        if action == "skip" {
            payloadValue = nil
        } else {
            // Rename/replace requires the final name reflected in normalized payload.
            payloadValue = renamePayload(payload, to: finalName)
        }
        return PlannedItem(
            section: section, sourceIndex: index, name: name, finalName: finalName,
            action: action, existingID: existingID,
            normalized: normalizedChanged, payload: payloadValue)
    }

    private static func renamePayload(_ payload: Payload, to name: String) -> Payload {
        switch payload {
        case .adjust(var entry):
            entry.name = name
            return .adjust(entry)
        case .export(var entry):
            entry.name = name
            return .export(entry)
        case .text(var entry):
            entry.name = name
            return .text(entry)
        case .brush(var entry):
            entry.name = name
            return .brush(entry)
        }
    }
}
