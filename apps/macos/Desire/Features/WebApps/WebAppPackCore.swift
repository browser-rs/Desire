import CryptoKit
import Foundation

/// Web Apps 配置迁移包纯逻辑（v0.9.51 B-24，Foundation-only 进 harness）。
/// 只搬运应用配置与 manifest 安全快照；永不包含 Cookie、站点存储、历史、
/// 密码、启动器路径、窗口位置或图标文件。
nonisolated enum WebAppPackCore {
    static let schema = "desire-webapps-pack/1"
    static let fileExtension = "desirewebapps"
    static let maxApps = 500
    static let maxBytes = 1_000_000
    static let maxNameChars = 80
    static let maxURLLength = 2048

    enum Failure: Error, Equatable, Sendable {
        case invalidSchema
        case unsupportedVersion
        case packTooLarge
        case tooManyApps
        case emptyPack
        case checksumMismatch
        case duplicateInPack
        case invalidURL
        case urlCredentials
        case invalidName
        case readFailed
        case pathInvalid
        case writeFailed
        case fileExists
        case confirmRequired
        case planNotFound
        case stalePlan
        case invalidResolution
        case nothingToApply
        case undoUnavailable
        case applyFailed

        var code: String {
            switch self {
            case .invalidSchema: return "invalid-schema"
            case .unsupportedVersion: return "unsupported-version"
            case .packTooLarge: return "pack-too-large"
            case .tooManyApps: return "too-many-apps"
            case .emptyPack: return "empty-pack"
            case .checksumMismatch: return "checksum-mismatch"
            case .duplicateInPack: return "duplicate-in-pack"
            case .invalidURL: return "invalid-url"
            case .urlCredentials: return "url-credentials"
            case .invalidName: return "invalid-name"
            case .readFailed: return "read-failed"
            case .pathInvalid: return "path-invalid"
            case .writeFailed: return "write-failed"
            case .fileExists: return "file-exists"
            case .confirmRequired: return "confirm-required"
            case .planNotFound: return "plan-not-found"
            case .stalePlan: return "stale-plan"
            case .invalidResolution: return "invalid-resolution"
            case .nothingToApply: return "nothing-to-apply"
            case .undoUnavailable: return "undo-unavailable"
            case .applyFailed: return "apply-failed"
            }
        }
    }

    struct ManifestSnapshot: Codable, Equatable, Sendable {
        var name: String? = nil
        var scope: String? = nil
        var display: String? = nil
        var sourceURL: String? = nil
        var themeColor: String? = nil
        var backgroundColor: String? = nil
    }

    struct Entry: Codable, Equatable, Sendable {
        var name: String
        var startURL: String
        var shareSession: Bool
        var manualOrder: Int? = nil
        var manifest: ManifestSnapshot? = nil

        init(name: String, startURL: String, shareSession: Bool,
             manualOrder: Int? = nil, manifest: ManifestSnapshot? = nil) {
            self.name = name
            self.startURL = startURL
            self.shareSession = shareSession
            self.manualOrder = manualOrder
            self.manifest = manifest
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String = WebAppPackCore.schema
        var createdAt: Date
        var appVersion: String
        var appCount: Int
        var apps: [Entry]
        var checksum: String
    }

    struct ExistingApp: Equatable, Sendable {
        var id: UUID
        var name: String
        var startURL: String
        var shareSession: Bool
        var manifest: ManifestSnapshot?
        var manualOrder: Int?

        init(id: UUID, name: String, startURL: String, shareSession: Bool,
             manifest: ManifestSnapshot? = nil, manualOrder: Int? = nil) {
            self.id = id
            self.name = name
            self.startURL = startURL
            self.shareSession = shareSession
            self.manifest = manifest
            self.manualOrder = manualOrder
        }
    }

    enum PlanStatus: String, Codable, Equatable, Sendable {
        case new, unchanged, conflict, invalid
    }

    struct PlanEntry: Equatable, Sendable {
        var index: Int
        var name: String
        var startURL: String
        var status: PlanStatus
        var code: String? = nil
        var existingAppID: UUID? = nil
        var existingName: String? = nil
        var differences: [String] = []
    }

    struct PlanCounts: Equatable, Sendable {
        var new = 0
        var unchanged = 0
        var conflict = 0
        var invalid = 0
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var packHash: String
        var storeFingerprint: String
        var createdAt: Date
        var entries: [PlanEntry]
        var counts: PlanCounts
        var orderWillChange: Bool
        var warnings: [String]
    }

    struct Update: Equatable, Sendable {
        var index: Int
        var action: String // add | replace
        var entry: Entry
        var existingID: UUID?
    }

    enum Resolution: String, Equatable, Sendable {
        case skip, replace
    }

    // MARK: - Hashing / canonical encoding

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalData<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(value)
    }

    static func checksum(for apps: [Entry]) -> String? {
        guard let data = canonicalData(apps) else { return nil }
        return sha256Hex(data)
    }

    // MARK: - URL / name / manifest validation

    static func cleanName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validName(_ raw: String) -> String? {
        let name = cleanName(raw)
        guard !name.isEmpty, name.count <= maxNameChars else { return nil }
        return name
    }

    /// Returns a normalized comparison URL string, or nil when invalid.
    static func normalizedURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxURLLength,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        components.host = host
        components.fragment = nil
        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        if components.path.isEmpty { components.path = "/" }
        return components.string
    }

    static func isDefaultPort(_ components: URLComponents) -> Bool {
        let scheme = components.scheme?.lowercased() ?? ""
        let port = components.port
        return (scheme == "http" && port == 80) || (scheme == "https" && port == 443)
    }

    static func validateEntry(_ entry: Entry) -> Failure? {
        guard let name = validName(entry.name), name == cleanName(entry.name) else {
            return .invalidName
        }
        let trimmed = entry.startURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == entry.startURL else { return .invalidURL }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return .invalidURL
        }
        if components.user != nil || components.password != nil { return .urlCredentials }
        guard normalizedURL(trimmed) != nil else { return .invalidURL }
        return nil
    }

    static func validHexColor(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("#") else { return false }
        let hex = s.dropFirst()
        guard hex.count == 6 || hex.count == 8 else { return false }
        return hex.allSatisfy { $0.isHexDigit }
    }

    static func isSameOrigin(_ a: String, _ b: String) -> Bool {
        guard let ca = URLComponents(string: a), let cb = URLComponents(string: b),
              let sa = ca.scheme?.lowercased(), let sb = cb.scheme?.lowercased(),
              let ha = ca.host?.lowercased(), let hb = cb.host?.lowercased() else { return false }
        let pa = (sa == "http" && ca.port == 80) || (sa == "https" && ca.port == 443) ? nil : ca.port
        let pb = (sb == "http" && cb.port == 80) || (sb == "https" && cb.port == 443) ? nil : cb.port
        return sa == sb && ha == hb && pa == pb
    }

    static func sanitizeManifest(_ raw: ManifestSnapshot?, startURL: String) -> (ManifestSnapshot?, [String]) {
        guard let raw else { return (nil, []) }
        var changed = false
        var out = ManifestSnapshot()
        if let name = raw.name.map(cleanName), !name.isEmpty, name.count <= maxNameChars {
            out.name = name
        } else if raw.name != nil { changed = true }
        if let scope = raw.scope?.trimmingCharacters(in: .whitespacesAndNewlines),
           normalizedURL(scope) != nil, isSameOrigin(scope, startURL) {
            out.scope = scope
        } else if raw.scope != nil { changed = true }
        if let display = raw.display?.trimmingCharacters(in: .whitespacesAndNewlines),
           !display.isEmpty, display.count <= 40 {
            out.display = display
        } else if raw.display != nil { changed = true }
        if let source = raw.sourceURL,
           var components = URLComponents(string: source.trimmingCharacters(in: .whitespacesAndNewlines)),
           let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
           components.host?.isEmpty == false {
            components.scheme = scheme
            components.query = nil
            components.fragment = nil
            if let s = components.string, s.count <= maxURLLength {
                out.sourceURL = s
                if s != source { changed = true }
            } else { changed = true }
        } else if raw.sourceURL != nil { changed = true }
        if let color = raw.themeColor, validHexColor(color) {
            out.themeColor = color
        } else if raw.themeColor != nil { changed = true }
        if let color = raw.backgroundColor, validHexColor(color) {
            out.backgroundColor = color
        } else if raw.backgroundColor != nil { changed = true }
        let isEmpty = out.name == nil && out.scope == nil && out.display == nil
            && out.sourceURL == nil && out.themeColor == nil && out.backgroundColor == nil
        if changed { return (isEmpty ? nil : out, ["manifest-sanitized"]) }
        return (isEmpty ? nil : out, [])
    }

    // MARK: - Pack make / encode / decode

    static func makePack(apps rawApps: [Entry], appVersion: String, now: Date = Date()) -> Result<Pack, Failure> {
        guard !rawApps.isEmpty else { return .failure(.emptyPack) }
        guard rawApps.count <= maxApps else { return .failure(.tooManyApps) }
        var entries: [Entry] = []
        var seen = Set<String>()
        for raw in rawApps {
            guard let name = validName(raw.name) else { return .failure(.invalidName) }
            guard validateEntry(raw) == nil, let norm = normalizedURL(raw.startURL) else {
                if let comps = URLComponents(string: raw.startURL.trimmingCharacters(in: .whitespacesAndNewlines)),
                   comps.user != nil || comps.password != nil {
                    return .failure(.urlCredentials)
                }
                return .failure(.invalidURL)
            }
            guard seen.insert(norm).inserted else { return .failure(.duplicateInPack) }
            let sanitized = sanitizeManifest(raw.manifest, startURL: raw.startURL).0
            entries.append(Entry(name: name, startURL: raw.startURL, shareSession: raw.shareSession,
                                 manualOrder: raw.manualOrder, manifest: sanitized))
        }
        guard let sum = checksum(for: entries) else { return .failure(.writeFailed) }
        let pack = Pack(createdAt: now, appVersion: appVersion, appCount: entries.count,
                        apps: entries, checksum: sum)
        guard let data = encode(pack), data.count <= maxBytes else { return .failure(.packTooLarge) }
        return .success(pack)
    }

    static func encode(_ pack: Pack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(pack)
    }

    static func decode(data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxBytes else { return .failure(.packTooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let pack = try? decoder.decode(Pack.self, from: data) else {
            return .failure(.invalidSchema)
        }
        guard pack.schema == schema else {
            if pack.schema.hasPrefix("desire-webapps-pack/") { return .failure(.unsupportedVersion) }
            return .failure(.invalidSchema)
        }
        guard pack.appVersion.count <= 64 else { return .failure(.invalidSchema) }
        guard pack.appCount == pack.apps.count else { return .failure(.invalidSchema) }
        guard !pack.apps.isEmpty else { return .failure(.emptyPack) }
        guard pack.apps.count <= maxApps else { return .failure(.tooManyApps) }
        guard let expected = checksum(for: pack.apps), expected == pack.checksum else {
            return .failure(.checksumMismatch)
        }
        var seen = Set<String>()
        for entry in pack.apps {
            if let norm = normalizedURL(entry.startURL) {
                guard seen.insert(norm).inserted else { return .failure(.duplicateInPack) }
            }
        }
        return .success(pack)
    }

    // MARK: - Plan

    static func storeFingerprint(_ existing: [ExistingApp]) -> String {
        let parts = existing
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { app in
                let norm = normalizedURL(app.startURL) ?? app.startURL
                return "\(app.id.uuidString)|\(norm)|\(app.name)|\(app.shareSession)|\(app.manualOrder.map(String.init) ?? "-")"
            }
            .joined(separator: "\n")
        return sha256Hex(Data(parts.utf8))
    }

    static func makePlan(pack: Pack, packHash: String, existing: [ExistingApp],
                         now: Date = Date()) -> Plan {
        var entries: [PlanEntry] = []
        var counts = PlanCounts()
        var warnings: [String] = []
        var existingByURL: [String: ExistingApp] = [:]
        for app in existing {
            if let norm = normalizedURL(app.startURL), existingByURL[norm] == nil {
                existingByURL[norm] = app
            }
        }
        for (index, entry) in pack.apps.enumerated() {
            if let failure = validateEntry(entry) {
                entries.append(PlanEntry(index: index, name: entry.name, startURL: entry.startURL,
                                         status: .invalid, code: failure.code))
                counts.invalid += 1
                continue
            }
            let sanitized = sanitizeManifest(entry.manifest, startURL: entry.startURL)
            if !sanitized.1.isEmpty { warnings.append(contentsOf: sanitized.1) }
            guard let norm = normalizedURL(entry.startURL), let match = existingByURL[norm] else {
                entries.append(PlanEntry(index: index, name: entry.name, startURL: entry.startURL,
                                         status: .new))
                counts.new += 1
                continue
            }
            var differences: [String] = []
            if match.name != entry.name { differences.append("name") }
            if match.shareSession != entry.shareSession { differences.append("shareSession") }
            if match.manifest != sanitized.0 { differences.append("manifest") }
            if differences.isEmpty {
                entries.append(PlanEntry(index: index, name: entry.name, startURL: entry.startURL,
                                         status: .unchanged, existingAppID: match.id,
                                         existingName: match.name))
                counts.unchanged += 1
            } else {
                entries.append(PlanEntry(index: index, name: entry.name, startURL: entry.startURL,
                                         status: .conflict, existingAppID: match.id,
                                         existingName: match.name, differences: differences))
                counts.conflict += 1
            }
        }
        let packMatchedExisting = entries.compactMap(\.existingAppID)
        let currentMatched = existing.map(\.id).filter { packMatchedExisting.contains($0) }
        let hasOrder = pack.apps.contains(where: { $0.manualOrder != nil })
            || existing.contains(where: { $0.manualOrder != nil })
        let orderWillChange = hasOrder && packMatchedExisting != currentMatched
        let uniqueWarnings = Array(Set(warnings)).sorted()
        return Plan(planID: UUID(), packHash: packHash, storeFingerprint: storeFingerprint(existing),
                    createdAt: now, entries: entries, counts: counts,
                    orderWillChange: orderWillChange, warnings: uniqueWarnings)
    }

    static func parseResolutions(_ raw: [Int: String], plan: Plan) -> Result<[Int: Resolution], Failure> {
        var out: [Int: Resolution] = [:]
        for (index, action) in raw {
            guard plan.entries.contains(where: { $0.index == index }),
                  let resolution = Resolution(rawValue: action) else {
                return .failure(.invalidResolution)
            }
            out[index] = resolution
        }
        return .success(out)
    }

    static func updates(plan: Plan, pack: Pack,
                        resolutions: [Int: Resolution]) -> Result<[Update], Failure> {
        guard plan.entries.count == pack.apps.count else { return .failure(.stalePlan) }
        var updates: [Update] = []
        for entry in plan.entries {
            guard pack.apps.indices.contains(entry.index) else { return .failure(.stalePlan) }
            let source = pack.apps[entry.index]
            switch entry.status {
            case .new:
                updates.append(Update(index: entry.index, action: "add", entry: source, existingID: nil))
            case .conflict:
                let action = resolutions[entry.index] ?? .skip
                if action == .replace, let existingID = entry.existingAppID {
                    updates.append(Update(index: entry.index, action: "replace", entry: source,
                                          existingID: existingID))
                }
            case .unchanged, .invalid:
                continue
            }
        }
        guard !updates.isEmpty else { return .failure(.nothingToApply) }
        return .success(updates)
    }
}
