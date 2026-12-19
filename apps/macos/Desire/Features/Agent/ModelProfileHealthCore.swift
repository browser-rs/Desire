import CryptoKit
import Foundation

/// 模型服务档案健康纯逻辑（v0.9.42 A-13，Foundation-only）。
///
/// 非密钥配置指纹 + 分类/延迟/上限；**不保存 API key、header 值、响应正文或
/// endpoint 明文**；只读诊断，不切换 active/fallback/bypass。
nonisolated enum ModelProfileHealthCore {
    static let schemaVersion = 1
    static let maxProfiles = 64
    static let maxCheckProfiles = 32
    static let maxFileBytes = 128 * 1024
    static let defaultTimeout: TimeInterval = 8
    static let timeoutRange: ClosedRange<TimeInterval> = 1...30
    static let maxConcurrent = 3

    enum Category: String, Codable, Equatable, Sendable {
        case ok
        case unchecked
        case missingKey = "missing-key"
        case invalidConfig = "invalid-config"
        case unauthorized
        case notFound = "not-found"
        case rateLimited = "rate-limited"
        case serverError = "server-error"
        case httpError = "http-error"
        case timeout
        case networkError = "network-error"
        case invalidResponse = "invalid-response"
        case unknown
    }

    enum ProbeFailureKind: String, Equatable, Sendable {
        case timeout
        case network
        case invalidResponse = "invalid-response"
        case invalidEndpoint = "invalid-endpoint"
    }

    struct ProfileSnapshot: Codable, Equatable, Sendable {
        var profileID: UUID
        var fingerprint: String
        var hasKey: Bool
        var category: Category
        var httpStatus: Int?
        var latencyMs: Int?
        var checkedAt: Date
    }

    struct File: Codable, Equatable, Sendable {
        var version: Int
        var profiles: [ProfileSnapshot]
    }

    struct ConfigIssue: Equatable, Sendable {
        var code: String
        var profileID: UUID
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func fingerprint(profile: AIProviderProfile, hasKey: Bool) -> String {
        let headerNames = profile.headers.keys
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .sorted()
            .joined(separator: ",")
        let parts: [String] = [
            "v1",
            profile.apiFormat?.rawValue ?? "openai",
            profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            profile.model.trimmingCharacters(in: .whitespacesAndNewlines),
            headerNames,
            profile.keychainAccount,
            hasKey ? "1" : "0",
        ]
        let feed = parts.map { "\($0.utf8.count):\($0)" }.joined()
        return sha256Hex(Data(feed.utf8))
    }

    static func configIssues(profile: AIProviderProfile, hasKey: Bool,
                             allProfiles: [AIProviderProfile] = []) -> [ConfigIssue] {
        var issues: [ConfigIssue] = []
        let endpoint = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let validEndpoint: Bool = {
            guard let comps = URLComponents(string: endpoint),
                  let scheme = comps.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  let host = comps.host, !host.isEmpty else { return false }
            return true
        }()
        if !validEndpoint {
            issues.append(.init(code: "invalid-endpoint", profileID: profile.id))
        }
        if profile.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(code: "missing-model", profileID: profile.id))
        }
        if !hasKey {
            issues.append(.init(code: "missing-key", profileID: profile.id))
        }
        let isAnthropic = (profile.apiFormat?.rawValue ?? "openai") == "anthropic"
        let forbidden: Set<String> = isAnthropic
            ? ["authorization", "content-type", "x-api-key", "anthropic-version"]
            : ["authorization", "content-type"]
        for raw in profile.headers.keys {
            let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if forbidden.contains(lower) {
                issues.append(.init(code: "reserved-header", profileID: profile.id))
                break
            }
        }
        let duplicate = allProfiles.contains { other in
            other.id != profile.id && other.endpoint == profile.endpoint && other.model == profile.model
        }
        if duplicate {
            issues.append(.init(code: "duplicate-endpoint", profileID: profile.id))
        }
        return issues
    }

    static func classify(httpStatus: Int?) -> Category {
        guard let status = httpStatus else { return .unknown }
        switch status {
        case 200: return .ok
        case 401, 403: return .unauthorized
        case 404: return .notFound
        case 429: return .rateLimited
        case 500...599: return .serverError
        default: return .httpError
        }
    }

    static func classify(failure: ProbeFailureKind?) -> Category {
        switch failure {
        case .timeout: return .timeout
        case .network: return .networkError
        case .invalidResponse: return .invalidResponse
        case .invalidEndpoint: return .invalidConfig
        case nil: return .unknown
        }
    }

    static func prune(_ snapshots: [ProfileSnapshot], existingIDs: Set<UUID>? = nil) -> [ProfileSnapshot] {
        var byID: [UUID: ProfileSnapshot] = [:]
        for snapshot in snapshots {
            if let existingIDs, !existingIDs.contains(snapshot.profileID) { continue }
            if let existing = byID[snapshot.profileID],
               existing.checkedAt >= snapshot.checkedAt {
                continue
            }
            byID[snapshot.profileID] = snapshot
        }
        let sorted = byID.values.sorted { a, b in
            if a.checkedAt != b.checkedAt { return a.checkedAt > b.checkedAt }
            return a.profileID.uuidString < b.profileID.uuidString
        }
        return Array(sorted.prefix(maxProfiles))
    }

    static func summary(_ snapshots: [ProfileSnapshot]) -> [String: Int] {
        var out: [String: Int] = [:]
        for snapshot in snapshots {
            out[snapshot.category.rawValue, default: 0] += 1
        }
        return out
    }

    static func encode(_ file: File) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(file)
    }

    static func decode(_ data: Data) -> File? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(File.self, from: data)
    }

    static func bridgeJSON(snapshot: ProfileSnapshot, profile: AIProviderProfile,
                           hasKey: Bool, activeID: UUID?, fallbackID: UUID?,
                           bypassID: UUID?, now: Date = Date()) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let currentFingerprint = fingerprint(profile: profile, hasKey: hasKey)
        let stale = snapshot.fingerprint != currentFingerprint
        var out: [String: Any] = [
            "profileID": profile.id.uuidString,
            "name": profile.name,
            "host": URL(string: profile.endpoint)?.host ?? profile.endpoint,
            "model": profile.model,
            "format": profile.apiFormat?.rawValue ?? "openai",
            "hasKey": hasKey,
            "active": activeID == profile.id,
            "fallback": fallbackID == profile.id,
            "bypass": bypassID == profile.id,
            "fingerprint": snapshot.fingerprint,
            "category": snapshot.category.rawValue,
            "stale": stale,
            "checkedAt": snapshot.checkedAt.timeIntervalSince1970,
            "checkedAtISO": iso.string(from: snapshot.checkedAt),
        ]
        if let status = snapshot.httpStatus { out["httpStatus"] = status }
        if let latency = snapshot.latencyMs { out["latencyMs"] = latency }
        return out
    }
}
