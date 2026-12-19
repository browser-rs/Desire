import CryptoKit
import Foundation

/// ImagePro 自定义模板纯逻辑（v0.9.43 I-14，Foundation-only 进 harness）。
///
/// 模板只含画布尺寸、可选背景色与可再编辑起始层规格（文字/形状/调整），
/// 绝不包含位图、文件路径、外链或渲染结果；模板包 schema = `desire-image-templates/1`。
nonisolated enum ImageTemplateCore {
    static let schema = "desire-image-templates/1"
    static let maxFileBytes = 1_000_000
    static let maxTemplates = 50
    static let maxNameLength = 80
    static let maxStarterLayers = 12
    static let maxSide = 32768
    static let maxPixels = 250_000_000
    static let maxTextLength = 4_000
    static let maxShapePoints = 512
    static let maxCurvePoints = 16
    static let maxGradientStops = 8
    static let maxHSLBands = 8

    enum LayerKind: String, Codable, CaseIterable, Sendable {
        case text, shape, adjust
    }

    enum ConflictPolicy: String, Codable, CaseIterable, Sendable {
        case rename, skip, replace
    }

    struct StarterLayer: Codable, Equatable, Sendable, Identifiable {
        var id: UUID = UUID()
        var kind: LayerKind
        var name: String?
        var textSpec: ImageTextSpec?
        var shapeSpec: ImageShapeSpec?
        var adjust: ImageAdjustParams?
        var filterRaw: String?

        init(id: UUID = UUID(), kind: LayerKind, name: String? = nil,
             textSpec: ImageTextSpec? = nil, shapeSpec: ImageShapeSpec? = nil,
             adjust: ImageAdjustParams? = nil, filterRaw: String? = nil) {
            self.id = id
            self.kind = kind
            self.name = name
            self.textSpec = textSpec
            self.shapeSpec = shapeSpec
            self.adjust = adjust
            self.filterRaw = filterRaw
        }

        /// 宽松解码：缺省 id/可选字段不阻断旧包或手写包。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            kind = try c.decode(LayerKind.self, forKey: .kind)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            textSpec = try c.decodeIfPresent(ImageTextSpec.self, forKey: .textSpec)
            shapeSpec = try c.decodeIfPresent(ImageShapeSpec.self, forKey: .shapeSpec)
            adjust = try c.decodeIfPresent(ImageAdjustParams.self, forKey: .adjust)
            filterRaw = try c.decodeIfPresent(String.self, forKey: .filterRaw)
        }
    }

    struct Template: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var name: String
        var width: Int
        var height: Int
        var backgroundHex: String?
        var starterLayers: [StarterLayer]
        var createdAt: Date
        var updatedAt: Date

        init(id: UUID = UUID(), name: String, width: Int, height: Int,
             backgroundHex: String? = nil, starterLayers: [StarterLayer] = [],
             createdAt: Date = Date(), updatedAt: Date = Date()) {
            self.id = id
            self.name = name
            self.width = width
            self.height = height
            self.backgroundHex = backgroundHex
            self.starterLayers = starterLayers
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        /// 宽松解码：缺省 id/日期/层数组取安全默认；语义校验在 validate/decodePack。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
            height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
            backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex)
            starterLayers = try c.decodeIfPresent([StarterLayer].self, forKey: .starterLayers) ?? []
            let now = Date()
            let created = ImageTemplateCore.flexibleDate(from: c, forKey: .createdAt) ?? now
            createdAt = created
            updatedAt = ImageTemplateCore.flexibleDate(from: c, forKey: .updatedAt) ?? created
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var templates: [Template]

        init(schema: String = ImageTemplateCore.schema, exportedAt: Date = Date(),
             templates: [Template]) {
            self.schema = schema
            self.exportedAt = exportedAt
            self.templates = templates
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decode(String.self, forKey: .schema)
            exportedAt = ImageTemplateCore.flexibleDate(from: c, forKey: .exportedAt)
                ?? Date(timeIntervalSince1970: 0)
            templates = try c.decodeIfPresent([Template].self, forKey: .templates) ?? []
        }
    }

    struct ConflictPlan: Equatable, Sendable {
        struct Item: Equatable, Sendable {
            var action: String               // add | rename | skip | replace
            var incomingName: String
            var resultName: String?
            var existingID: UUID?
            var reason: String?              // duplicate-name / max-templates
        }
        var items: [Item]
        var addCount: Int
        var renameCount: Int
        var skipCount: Int
        var replaceCount: Int
        var requiresConfirm: Bool
        var truncated: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidTemplate = "invalid-template"
        case invalidName = "invalid-name"
        case canvasTooLarge = "canvas-too-large"
        case tooManyTemplates = "too-many-templates"
        case tooManyLayers = "too-many-layers"
        case unsupportedSchema = "unsupported-schema"
        case fileTooLarge = "file-too-large"
        case invalidPack = "invalid-pack"
        case noTemplates = "no-templates"
        case outputExists = "output-exists"
        case confirmRequired = "confirm-required"
        case packChanged = "pack-changed"
        case writeFailed = "write-failed"
    }

    // MARK: - Names / hex

    /// 包时间戳兼容 ISO-8601 字符串、Unix 秒与 JSONEncoder 默认的参考日期秒数。
    private static func flexibleDate<K: CodingKey>(
        from container: KeyedDecodingContainer<K>, forKey key: K
    ) -> Date? {
        if let text = ((try? container.decodeIfPresent(String.self, forKey: key)) ?? nil) {
            let iso = ISO8601DateFormatter()
            if let date = iso.date(from: text) { return date }
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = iso.date(from: text) { return date }
            return nil
        }
        if let value = ((try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil) {
            if abs(value) > 1_000_000_000 {
                return Date(timeIntervalSince1970: value)
            }
            return Date(timeIntervalSinceReferenceDate: value)
        }
        return nil
    }

    static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func hasControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// 模板名校验：去首尾空白后 1–80 字符，且不含控制字符。
    static func validateName(_ raw: String) -> Failure? {
        let name = normalizedName(raw)
        guard !name.isEmpty, name.count <= maxNameLength else { return .invalidName }
        guard !hasControlCharacters(name) else { return .invalidName }
        return nil
    }

    /// 规范化背景色为 `#RRGGBB`（大写）；非该格式返回 nil。
    static func normalizeHex(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("#") else { return nil }
        let digits = text.dropFirst()
        guard digits.count == 6, digits.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + digits.uppercased()
    }

    private static func isValidColorHex(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("#") else { return false }
        let digits = text.dropFirst()
        guard [3, 6, 8].contains(digits.count) else { return false }
        return digits.allSatisfy { $0.isHexDigit }
    }

    private static func normalizedColorHex(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("#") else { return text.uppercased() }
        return "#" + text.dropFirst().uppercased()
    }

    private static func badTextSpec(_ spec: ImageTextSpec) -> Bool {
        let text = normalizedName(spec.text)
        guard !text.isEmpty, text.count <= maxTextLength else { return true }
        guard isValidColorHex(spec.colorHex), isValidColorHex(spec.strokeColorHex) else {
            return true
        }
        if let background = spec.backgroundHex,
           !normalizedName(background).isEmpty,
           !isValidColorHex(background) {
            return true
        }
        if let rawFont = spec.fontName {
            let font = normalizedName(rawFont)
            guard font.count <= 200,
                  !font.contains("/"), !font.contains("\\"),
                  !font.contains("\0") else { return true }
        }
        let weight = normalizedName(spec.weight)
        let alignment = normalizedName(spec.alignment)
        guard !weight.isEmpty, weight.count <= 32,
              !alignment.isEmpty, alignment.count <= 32 else { return true }
        let numbers: [Double] = [
            spec.anchorX, spec.anchorY, spec.fontSize, spec.lineSpacing,
            spec.strokeWidth, spec.maxWidth, spec.tracking,
            spec.pathStartAngle, spec.pathOffset, spec.pathRadiusPadding,
            spec.inkBoxX, spec.inkBoxY, spec.inkBoxW, spec.inkBoxH,
        ]
        guard numbers.allSatisfy({ $0.isFinite }) else { return true }
        if let geometry = spec.pathGeometry {
            let geoNumbers: [Double] = [
                geometry.x, geometry.y, geometry.width, geometry.height,
                geometry.cornerRadius,
            ]
            guard geoNumbers.allSatisfy({ $0.isFinite }) else { return true }
        }
        return false
    }

    private static func badShapeSpec(_ spec: ImageShapeSpec) -> Bool {
        let kind = normalizedName(spec.kind).lowercased()
        let allowed: Set<String> = ["rectangle", "ellipse", "line", "arrow", "path"]
        guard allowed.contains(kind) else { return true }
        let numbers: [Double] = [
            spec.fromX, spec.fromY, spec.toX, spec.toY,
            spec.lineWidth, spec.cornerRadius,
        ]
        guard numbers.allSatisfy({ $0.isFinite }) else { return true }
        guard spec.lineWidth >= 0, spec.lineWidth <= 1_000,
              spec.cornerRadius >= 0, spec.cornerRadius <= Double(maxSide) else {
            return true
        }
        let stroke = normalizedName(spec.strokeHex)
        guard isValidColorHex(stroke) else { return true }
        if let fill = spec.fillHex, !normalizedName(fill).isEmpty,
           !isValidColorHex(fill) {
            return true
        }
        if let contours = spec.pathContours {
            if kind == "path" && contours.isEmpty { return true }
            var total = 0
            for contour in contours {
                guard contour.count >= 3, contour.count <= maxShapePoints else { return true }
                total += contour.count
                guard total <= maxShapePoints else { return true }
                for point in contour {
                    guard point.x.isFinite, point.y.isFinite,
                          point.x >= 0, point.x <= 1,
                          point.y >= 0, point.y <= 1 else { return true }
                }
            }
        } else if kind == "path" {
            return true
        }
        return false
    }

    private static func finiteAdjust(_ params: ImageAdjustParams) -> Bool {
        let numbers: [Double] = [
            params.brightness, params.contrast, params.saturation, params.sharpen,
            params.exposure, params.temperature, params.tint, params.highlights,
            params.shadows, params.vibrance, params.clarity, params.denoise,
            params.vignette, params.vignetteFeather, params.blackPoint,
            params.whitePoint, params.gamma, params.redBalance, params.greenBalance,
            params.blueBalance, params.levelsOutBlack, params.levelsOutWhite,
            params.splitShadowHue, params.splitShadowAmount,
            params.splitHighlightHue, params.splitHighlightAmount,
            params.splitBalance, params.sharpenRadius,
        ]
        guard numbers.allSatisfy({ $0.isFinite }) else { return false }
        guard params.curvePoints.count <= maxCurvePoints,
              params.curveRed.count <= maxCurvePoints,
              params.curveGreen.count <= maxCurvePoints,
              params.curveBlue.count <= maxCurvePoints,
              params.gradientMapStops.count <= maxGradientStops,
              params.hslBands.count <= maxHSLBands else { return false }
        for point in params.curvePoints + params.curveRed
            + params.curveGreen + params.curveBlue {
            guard point.x.isFinite, point.y.isFinite else { return false }
        }
        for stop in params.gradientMapStops {
            guard stop.position.isFinite, isValidColorHex(stop.colorHex) else { return false }
        }
        for band in params.hslBands {
            guard band.hue.isFinite, band.saturation.isFinite, band.luminance.isFinite else {
                return false
            }
        }
        return true
    }

    // MARK: - Validation

    static func validateStarterLayer(_ layer: StarterLayer) -> Failure? {
        if let name = layer.name, hasControlCharacters(name) { return .invalidTemplate }
        switch layer.kind {
        case .text:
            guard layer.shapeSpec == nil, layer.adjust == nil, layer.filterRaw == nil,
                  let spec = layer.textSpec, !badTextSpec(spec) else {
                return .invalidTemplate
            }
            return nil
        case .shape:
            guard layer.textSpec == nil, layer.adjust == nil, layer.filterRaw == nil,
                  let spec = layer.shapeSpec, !badShapeSpec(spec) else {
                return .invalidTemplate
            }
            return nil
        case .adjust:
            guard layer.textSpec == nil, layer.shapeSpec == nil else {
                return .invalidTemplate
            }
            if let rawFilter = layer.filterRaw {
                let filter = normalizedName(rawFilter).lowercased()
                guard !filter.isEmpty, ImageFilterPreset(rawValue: filter) != nil else {
                    return .invalidTemplate
                }
            }
            guard layer.adjust != nil || layer.filterRaw != nil else {
                return .invalidTemplate
            }
            if let adjust = layer.adjust, !finiteAdjust(adjust) {
                return .invalidTemplate
            }
            return nil
        }
    }

    static func validate(_ template: Template) -> Failure? {
        if let failure = validateName(template.name) { return failure }
        guard template.width >= 1, template.height >= 1,
              template.width <= maxSide, template.height <= maxSide else {
            return .canvasTooLarge
        }
        let pixels = Int64(template.width) * Int64(template.height)
        guard pixels <= Int64(maxPixels) else { return .canvasTooLarge }
        if let background = template.backgroundHex,
           normalizeHex(background) == nil {
            return .invalidTemplate
        }
        guard template.starterLayers.count <= maxStarterLayers else {
            return .tooManyLayers
        }
        for layer in template.starterLayers {
            if let failure = validateStarterLayer(layer) { return failure }
        }
        return nil
    }

    // MARK: - Normalization

    private static func normalizeStarterLayer(_ layer: StarterLayer) -> StarterLayer {
        var out = layer
        if let rawName = out.name {
            let name = normalizedName(rawName)
            out.name = name.isEmpty ? nil : name
        }
        switch out.kind {
        case .text:
            out.shapeSpec = nil
            out.adjust = nil
            out.filterRaw = nil
            if var spec = out.textSpec {
                if let rawFont = spec.fontName {
                    let font = normalizedName(rawFont)
                    spec.fontName = font.isEmpty ? nil : font
                }
                spec.weight = normalizedName(spec.weight)
                spec.alignment = normalizedName(spec.alignment)
                spec.colorHex = normalizedColorHex(spec.colorHex)
                spec.strokeColorHex = normalizedColorHex(spec.strokeColorHex)
                if let rawBackground = spec.backgroundHex {
                    if normalizedName(rawBackground).isEmpty {
                        spec.backgroundHex = nil
                    } else {
                        spec.backgroundHex = normalizedColorHex(rawBackground)
                    }
                }
                spec.fontSize = spec.fontSize.clamped(4, 400)
                spec.lineSpacing = spec.lineSpacing.clamped(0.5, 4)
                spec.strokeWidth = spec.strokeWidth.clamped(0, 50)
                spec.maxWidth = spec.maxWidth.clamped(0, 10_000)
                spec.tracking = spec.tracking.clamped(-20, 200)
                // 模板不携带图层引用或渲染缓存几何。
                spec.pathLayerID = nil
                spec.pathGeometry = nil
                spec.inkBoxX = 0
                spec.inkBoxY = 0
                spec.inkBoxW = 0
                spec.inkBoxH = 0
                out.textSpec = spec
            }
        case .shape:
            out.textSpec = nil
            out.adjust = nil
            out.filterRaw = nil
            if var spec = out.shapeSpec {
                spec.kind = normalizedName(spec.kind).lowercased()
                spec.strokeHex = normalizedColorHex(spec.strokeHex)
                if let rawFill = spec.fillHex {
                    spec.fillHex = normalizedName(rawFill).isEmpty
                        ? nil : normalizedColorHex(rawFill)
                }
                spec.lineWidth = spec.lineWidth.clamped(0, 1_000)
                spec.cornerRadius = spec.cornerRadius.clamped(0, Double(maxSide))
                if spec.kind != "path" { spec.pathContours = nil }
                out.shapeSpec = spec
            }
        case .adjust:
            out.textSpec = nil
            out.shapeSpec = nil
            if let adjust = out.adjust {
                out.adjust = ImageAdjustParams.clamped(adjust)
            }
            if let rawFilter = out.filterRaw {
                let filter = normalizedName(rawFilter).lowercased()
                out.filterRaw = ImageFilterPreset(rawValue: filter)?.rawValue ?? filter
            }
        }
        return out
    }

    static func normalize(_ template: Template) -> Template {
        var out = template
        out.name = normalizedName(out.name)
        if let background = out.backgroundHex {
            out.backgroundHex = normalizeHex(background)
        }
        out.starterLayers = out.starterLayers.map(normalizeStarterLayer)
        return out
    }

    // MARK: - Pack codec

    static func packHash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func wholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    private static func packEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func packDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func encodePack(_ templates: [Template], exportedAt: Date) -> Data? {
        guard !templates.isEmpty, templates.count <= maxTemplates else { return nil }
        var normalized: [Template] = []
        var seen = Set<String>()
        for template in templates {
            guard validate(template) == nil else { return nil }
            var item = normalize(template)
            let key = item.name.lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { return nil }
            item.createdAt = wholeSecond(item.createdAt)
            item.updatedAt = wholeSecond(item.updatedAt)
            normalized.append(item)
        }
        let pack = Pack(schema: schema, exportedAt: wholeSecond(exportedAt),
                        templates: normalized)
        guard let data = try? packEncoder().encode(pack),
              data.count <= maxFileBytes else { return nil }
        guard case .success(let decoded) = decodePack(data),
              decoded == pack else { return nil }
        return data
    }

    static func decodePack(_ data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxFileBytes else { return .failure(.fileTooLarge) }
        guard let pack = try? packDecoder().decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard pack.schema == schema else { return .failure(.unsupportedSchema) }
        guard !pack.templates.isEmpty else { return .failure(.invalidPack) }
        guard pack.templates.count <= maxTemplates else { return .failure(.tooManyTemplates) }
        var seen = Set<String>()
        for template in pack.templates {
            guard validate(template) == nil else { return .failure(.invalidTemplate) }
            let key = normalizedName(template.name).lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else {
                return .failure(.invalidPack)
            }
        }
        return .success(pack)
    }

    // MARK: - Conflict plan

    private static func uniqueRenameName(base: String, used: Set<String>) -> String {
        let trimmed = normalizedName(base)
        for index in 2...9_999 {
            let suffix = " (\(index))"
            let room = max(1, maxNameLength - suffix.count)
            var stem = String(trimmed.prefix(room))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if stem.isEmpty {
                stem = String("Template".prefix(room))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let candidate = stem + suffix
            if !used.contains(candidate.lowercased()) { return candidate }
        }
        return String(trimmed.prefix(maxNameLength))
    }

    static func conflictPlan(imported: [Template], existing: [Template],
                             policy: ConflictPolicy) -> ConflictPlan {
        var existingByName: [String: Template] = [:]
        for template in existing {
            let key = normalizedName(template.name).lowercased()
            if existingByName[key] == nil { existingByName[key] = template }
        }
        var used = Set(existing.map { normalizedName($0.name).lowercased() })
        var projected = existing.count
        var items: [ConflictPlan.Item] = []
        var addCount = 0
        var renameCount = 0
        var skipCount = 0
        var replaceCount = 0
        var truncated = false

        for incoming in imported {
            let incomingName = normalizedName(incoming.name)
            let key = incomingName.lowercased()
            let match = existingByName[key]
            var action = "add"
            var resultName: String? = incomingName
            var existingID: UUID?
            var reason: String?

            switch policy {
            case .rename:
                if match != nil || used.contains(key) {
                    action = "rename"
                    resultName = uniqueRenameName(base: incomingName, used: used)
                    existingID = match?.id
                    reason = "duplicate-name"
                }
            case .skip:
                if match != nil || used.contains(key) {
                    action = "skip"
                    resultName = nil
                    existingID = match?.id
                    reason = "duplicate-name"
                }
            case .replace:
                if let match {
                    action = "replace"
                    resultName = incomingName
                    existingID = match.id
                    reason = "duplicate-name"
                } else if used.contains(key) {
                    action = "skip"
                    resultName = nil
                    reason = "duplicate-name"
                }
            }

            if (action == "add" || action == "rename") && projected >= maxTemplates {
                action = "skip"
                resultName = nil
                existingID = match?.id
                reason = "max-templates"
                truncated = true
            } else if action == "add" || action == "rename" {
                projected += 1
            }

            switch action {
            case "add":
                addCount += 1
                used.insert(key)
            case "rename":
                renameCount += 1
                if let resultName { used.insert(resultName.lowercased()) }
            case "skip":
                skipCount += 1
            case "replace":
                replaceCount += 1
                if let resultName { used.insert(resultName.lowercased()) }
            default:
                break
            }
            items.append(ConflictPlan.Item(
                action: action, incomingName: incomingName,
                resultName: resultName, existingID: existingID, reason: reason))
        }
        return ConflictPlan(
            items: items, addCount: addCount, renameCount: renameCount,
            skipCount: skipCount, replaceCount: replaceCount,
            requiresConfirm: replaceCount > 0, truncated: truncated)
    }

    static func makeID(now: UUID = UUID()) -> UUID {
        now
    }
}
