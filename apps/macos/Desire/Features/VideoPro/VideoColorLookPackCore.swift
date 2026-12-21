import CryptoKit
import Foundation

/// 工程自定义调色 Look 跨工程迁移包纯逻辑（v0.9.48 V-20，Foundation-only 进 harness）。
nonisolated enum VideoColorLookPackCore {
    static let schema = "desire-video-color-look/1"
    static let maxLooks = 50
    static let maxLutBytes = 4_000_000
    static let maxTotalLutBytes = 24_000_000
    static let maxNameChars = 40

    struct LutRef: Codable, Equatable, Sendable {
        var sha256: String
        var fileName: String
        var bytes: Int
    }

    struct PackLook: Codable, Equatable, Sendable {
        var name: String
        var grade: TimelineCore.ColorGrade
        var lutSHA256: String? = nil
        var lutFileName: String? = nil
        var lutBytes: Int? = nil

        private enum CodingKeys: String, CodingKey {
            case name, grade, lutSHA256, lutFileName, lutBytes
        }

        init(name: String, grade: TimelineCore.ColorGrade,
             lutSHA256: String? = nil, lutFileName: String? = nil, lutBytes: Int? = nil) {
            self.name = name
            self.grade = grade
            self.lutSHA256 = lutSHA256
            self.lutFileName = lutFileName
            self.lutBytes = lutBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            grade = try c.decode(TimelineCore.ColorGrade.self, forKey: .grade)
            lutSHA256 = try c.decodeIfPresent(String.self, forKey: .lutSHA256)
            lutFileName = try c.decodeIfPresent(String.self, forKey: .lutFileName)
            lutBytes = try c.decodeIfPresent(Int.self, forKey: .lutBytes)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var createdAt: Date
        var lookCount: Int
        var looksSHA256: String
        var luts: [LutRef]
        var packHash: String
    }

    enum ConflictPolicy: String, CaseIterable, Sendable {
        case rename, skip, replace
    }

    struct PlanItem: Equatable, Sendable {
        var incomingIndex: Int
        var name: String
        var finalName: String
        var action: String // add | rename | skip | replace
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidName
        case duplicateName
        case lookLimit
        case invalidGrade
        case lutMissing
        case lutInvalid
        case lutTooLarge
        case packTooLarge
        case invalidPackage
        case packChanged
        case confirmRequired
        case conflictCount

        var code: String {
            switch self {
            case .invalidName: return "invalid-name"
            case .duplicateName: return "duplicate-name"
            case .lookLimit: return "look-limit"
            case .invalidGrade: return "look-invalid-grade"
            case .lutMissing: return "lut-missing"
            case .lutInvalid: return "lut-invalid"
            case .lutTooLarge: return "lut-too-large"
            case .packTooLarge: return "pack-too-large"
            case .invalidPackage: return "invalid-package"
            case .packChanged: return "pack-changed"
            case .confirmRequired: return "confirm-required"
            case .conflictCount: return "look-limit"
            }
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func validName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maxNameChars else { return nil }
        return name
    }

    static func uniqueName(_ base: String, existing: Set<String>) -> String {
        let lower = Set(existing.map { $0.lowercased() })
        let clean = validName(base) ?? "Look"
        if !lower.contains(clean.lowercased()) { return clean }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let room = max(1, maxNameChars - suffix.count)
            let candidate = String(clean.prefix(room)) + suffix
            if !lower.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    static func packHash(looksSHA256: String, luts: [LutRef]) -> String {
        let l = luts.sorted { $0.sha256 < $1.sha256 }
            .map { "\($0.sha256)|\($0.bytes)|\($0.fileName)" }.joined(separator: "\n")
        return sha256Hex(Data("\(schema)\n\(looksSHA256)\n\(l)".utf8))
    }

    static func encode<T: Encodable>(_ value: T) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try? enc.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(type, from: data)
    }

    static func filteredGrade(_ grade: TimelineCore.ColorGrade) -> TimelineCore.ColorGrade {
        var copy = grade.clamped()
        copy.lutPath = ""
        return copy
    }

    static func makePlan(incoming: [String], existing: [String],
                         policy: ConflictPolicy) -> Result<[PlanItem], Failure> {
        guard incoming.count <= maxLooks else { return .failure(.lookLimit) }
        var used = Set(existing.map { $0.lowercased() })
        var items: [PlanItem] = []
        var added = 0
        for (index, raw) in incoming.enumerated() {
            guard let name = validName(raw) else { return .failure(.invalidName) }
            let key = name.lowercased()
            if used.contains(key) {
                switch policy {
                case .skip:
                    items.append(PlanItem(incomingIndex: index, name: name, finalName: name, action: "skip"))
                case .replace:
                    items.append(PlanItem(incomingIndex: index, name: name, finalName: name, action: "replace"))
                case .rename:
                    let final = uniqueName(name, existing: Set(used))
                    used.insert(final.lowercased())
                    added += 1
                    items.append(PlanItem(incomingIndex: index, name: name, finalName: final, action: "rename"))
                }
            } else {
                used.insert(key)
                added += 1
                items.append(PlanItem(incomingIndex: index, name: name, finalName: name, action: "add"))
            }
        }
        guard existing.count + added <= maxLooks else { return .failure(.lookLimit) }
        return .success(items)
    }
}
