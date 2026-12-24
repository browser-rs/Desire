import Foundation

/// ImagePro 批量修图预设纯逻辑（v0.9.53 I-24，Foundation-only 进 harness）。
///
/// 命名预设 = 名称 + `ImageBatchEditManifestCore.Operation` + recursive；
/// 保存时调用方把 adjust 预设参数内联进 `adjustJSON`（跨机自包含）。
/// 上限 50、同名（不区分大小写）覆盖并保留 id/createdAt。
nonisolated enum ImageBatchEditPresetCore {
    static let maxPresets = 50
    static let maxNameChars = 60
    static let maxPresetNameChars = 120
    static let maxFilterRawChars = 200
    static let maxAdjustJSONChars = 16_384

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidName = "invalid-name"
        case presetLimit = "preset-limit"
        case invalidFormat = "invalid-format"
        case invalidQuality = "invalid-quality"
        case invalidLongEdge = "invalid-long-edge"
        case invalidCutoutFormat = "invalid-cutout-format"
        case invalidPresetName = "invalid-preset-name"
        case invalidFilter = "invalid-filter"
        case invalidAdjust = "invalid-adjust"
        case presetNotFound = "preset-not-found"
        case duplicateName = "duplicate-name"
        case writeFailed = "write-failed"

        var code: String { rawValue }

        var message: String {
            switch self {
            case .invalidInput: return String(localized: "The batch preset input is invalid.")
            case .invalidName: return String(localized: "Enter a batch preset name (up to 60 characters).")
            case .presetLimit: return String(localized: "The batch preset limit (50) has been reached.")
            case .invalidFormat: return String(localized: "Batch format must be jpeg, png or heic.")
            case .invalidQuality: return String(localized: "Quality must be between 0 and 1.")
            case .invalidLongEdge: return String(localized: "Long edge must be between 16 and 20000 pixels.")
            case .invalidCutoutFormat: return String(localized: "Batch cutout requires the PNG format.")
            case .invalidPresetName: return String(localized: "The adjust preset name is too long.")
            case .invalidFilter: return String(localized: "The filter value is too long.")
            case .invalidAdjust: return String(localized: "The inline adjust parameters are too large.")
            case .presetNotFound: return String(localized: "That batch preset no longer exists.")
            case .duplicateName: return String(localized: "The pack contains duplicate batch preset names.")
            case .writeFailed: return String(localized: "Could not save the batch preset.")
            }
        }
    }

    struct BatchPreset: Codable, Equatable, Sendable, Identifiable {
        var id: UUID = UUID()
        var name: String
        var operation: ImageBatchEditManifestCore.Operation
        var recursive: Bool = false
        var createdAt: Date = Date()

        private enum CodingKeys: String, CodingKey {
            case id, name, operation, recursive, createdAt
        }

        init(id: UUID = UUID(), name: String, operation: ImageBatchEditManifestCore.Operation,
             recursive: Bool = false, createdAt: Date = Date()) {
            self.id = id
            self.name = name
            self.operation = operation
            self.recursive = recursive
            self.createdAt = createdAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            operation = (try? c.decode(ImageBatchEditManifestCore.Operation.self, forKey: .operation))
                ?? ImageBatchEditManifestCore.Operation(format: "jpeg", quality: 0.9)
            recursive = (try? c.decodeIfPresent(Bool.self, forKey: .recursive)) ?? false
            createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        }
    }

    /// pack 条目（字段白名单，与 BatchPreset 互转）。
    struct BatchEntry: Codable, Equatable, Sendable {
        var name: String
        var format: String
        var quality: Double
        var longEdge: Int? = nil
        var presetName: String? = nil
        var filterRaw: String? = nil
        var cutout: Bool = false
        var adjustJSON: String? = nil
        var recursive: Bool = false

        private enum CodingKeys: String, CodingKey {
            case name, format, quality, longEdge, presetName, filterRaw, cutout, adjustJSON, recursive
        }

        init(name: String, format: String, quality: Double, longEdge: Int? = nil,
             presetName: String? = nil, filterRaw: String? = nil, cutout: Bool = false,
             adjustJSON: String? = nil, recursive: Bool = false) {
            self.name = name
            self.format = format
            self.quality = quality
            self.longEdge = longEdge
            self.presetName = presetName
            self.filterRaw = filterRaw
            self.cutout = cutout
            self.adjustJSON = adjustJSON
            self.recursive = recursive
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            format = (try? c.decodeIfPresent(String.self, forKey: .format)) ?? "jpeg"
            quality = (try? c.decodeIfPresent(Double.self, forKey: .quality)) ?? 0.9
            longEdge = try? c.decodeIfPresent(Int.self, forKey: .longEdge)
            presetName = try? c.decodeIfPresent(String.self, forKey: .presetName)
            filterRaw = try? c.decodeIfPresent(String.self, forKey: .filterRaw)
            cutout = (try? c.decodeIfPresent(Bool.self, forKey: .cutout)) ?? false
            adjustJSON = try? c.decodeIfPresent(String.self, forKey: .adjustJSON)
            recursive = (try? c.decodeIfPresent(Bool.self, forKey: .recursive)) ?? false
        }
    }

    struct PlanItem: Equatable, Sendable {
        var index: Int
        var name: String
        var finalName: String
        var action: String // add | rename | skip | replace
        var existingID: UUID? = nil
        var reason: String? = nil
    }

    // MARK: - Conversion

    static func entry(from preset: BatchPreset) -> BatchEntry {
        let op = preset.operation
        return BatchEntry(name: preset.name, format: op.format, quality: op.quality,
                          longEdge: op.longEdge, presetName: op.presetName,
                          filterRaw: op.filterRaw, cutout: op.cutout,
                          adjustJSON: op.adjustJSON, recursive: preset.recursive)
    }

    static func preset(from entry: BatchEntry, id: UUID = UUID(),
                       createdAt: Date = Date()) -> BatchPreset {
        let op = ImageBatchEditManifestCore.Operation(
            format: entry.format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            quality: entry.quality, longEdge: entry.longEdge,
            presetName: entry.presetName, filterRaw: entry.filterRaw,
            cutout: entry.cutout, adjustJSON: entry.adjustJSON)
        return BatchPreset(id: id, name: entry.name.trimmingCharacters(in: .whitespacesAndNewlines),
                           operation: op, recursive: entry.recursive, createdAt: createdAt)
    }

    // MARK: - Validation

    static func validateOperation(_ op: ImageBatchEditManifestCore.Operation) -> Failure? {
        if let code = ImageBatchEditManifestCore.overrideValidationCode(op) {
            switch code {
            case "invalid-format": return .invalidFormat
            case "invalid-quality": return .invalidQuality
            case "invalid-long-edge": return .invalidLongEdge
            case "invalid-cutout-format": return .invalidCutoutFormat
            default: return .invalidInput
            }
        }
        if let raw = op.presetName, raw.count > maxPresetNameChars { return .invalidPresetName }
        if let raw = op.filterRaw, raw.count > maxFilterRawChars { return .invalidFilter }
        if let raw = op.adjustJSON {
            if raw.count > maxAdjustJSONChars { return .invalidAdjust }
            if let data = raw.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
               !(object is [String: Any]) {
                return .invalidAdjust
            }
        }
        return nil
    }

    static func validateEntry(_ entry: BatchEntry) -> Failure? {
        let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name.count > maxNameChars { return .invalidName }
        let op = ImageBatchEditManifestCore.Operation(
            format: entry.format, quality: entry.quality, longEdge: entry.longEdge,
            presetName: entry.presetName, filterRaw: entry.filterRaw,
            cutout: entry.cutout, adjustJSON: entry.adjustJSON)
        if let failure = validateOperation(op) { return failure }
        return nil
    }

    static func validateEntryList(_ entries: [BatchEntry]) -> Failure? {
        guard entries.count <= maxPresets else { return .presetLimit }
        var names = Set<String>()
        for entry in entries {
            if let failure = validateEntry(entry) { return failure }
            let key = entry.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard names.insert(key).inserted else { return .duplicateName }
        }
        return nil
    }

    // MARK: - Store transforms

    static func upsert(_ presets: inout [BatchPreset], name rawName: String,
                       operation: ImageBatchEditManifestCore.Operation, recursive: Bool,
                       now: Date = Date()) -> Result<BatchPreset, Failure> {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maxNameChars else { return .failure(.invalidName) }
        if let failure = validateOperation(operation) { return .failure(failure) }
        var clean = ImageBatchEditManifestCore.sanitizedOperation(operation)
        clean.format = clean.format.lowercased()
        let key = name.lowercased()
        if let idx = presets.firstIndex(where: { $0.name.lowercased() == key }) {
            var updated = presets[idx]
            // 同名（不分大小写）覆盖保留既有 id/createdAt 与名称大小写，只更新参数。
            updated.operation = clean
            updated.recursive = recursive
            presets[idx] = updated
            return .success(updated)
        }
        guard presets.count < maxPresets else { return .failure(.presetLimit) }
        let preset = BatchPreset(name: name, operation: clean, recursive: recursive, createdAt: now)
        presets.insert(preset, at: 0)
        return .success(preset)
    }

    static func delete(_ presets: inout [BatchPreset], id: UUID) -> Result<Int, Failure> {
        guard presets.contains(where: { $0.id == id }) else { return .failure(.presetNotFound) }
        presets.removeAll { $0.id == id }
        return .success(presets.count)
    }

    static func preset(named name: String, in presets: [BatchPreset]) -> BatchPreset? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return presets.first { $0.name.lowercased() == key }
    }

    // MARK: - Pack plan

    static func makePlan(incoming: [BatchEntry], existingNames: [String],
                         policy: String) -> Result<[PlanItem], Failure> {
        if let failure = validateEntryList(incoming) { return .failure(failure) }
        var taken = Set(existingNames.map { $0.lowercased() })
        var items: [PlanItem] = []
        for (index, entry) in incoming.enumerated() {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            if taken.contains(key) {
                switch policy {
                case "skip":
                    items.append(PlanItem(index: index, name: name, finalName: name,
                                          action: "skip", reason: "exists"))
                case "replace":
                    items.append(PlanItem(index: index, name: name, finalName: name,
                                          action: "replace"))
                default:
                    var n = 2
                    var candidate = "\(name) (Imported)"
                    while taken.contains(candidate.lowercased()) {
                        n += 1
                        candidate = "\(name) (Imported \(n))"
                    }
                    taken.insert(candidate.lowercased())
                    items.append(PlanItem(index: index, name: name, finalName: candidate,
                                          action: "rename", reason: "exists"))
                }
            } else {
                taken.insert(key)
                items.append(PlanItem(index: index, name: name, finalName: name, action: "add"))
            }
        }
        return .success(items)
    }
}
