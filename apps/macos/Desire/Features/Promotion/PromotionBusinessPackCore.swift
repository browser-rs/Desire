import CryptoKit
import Foundation

/// 运营业务台账本地迁移包纯逻辑（v0.9.45 P-17，Foundation-only 进 harness）。
///
/// pack 文件 schema `promotion-business-pack/1`，只包含 `PromotionStore` 九类
/// 业务台账（目标/帖子/账号/经验/互动/战役/提及来源/实验/竞品来源）的白名单
/// 字段镜像；绝不包含删除墓碑、设备会话/容器绑定、身份历史、节奏、修订、模板、
/// 发布尝试、竞品历史、报告或任何密钥/Cookie 字段。
nonisolated enum PromotionBusinessPackCore {
    static let schema = "promotion-business-pack/1"
    static let version = 1
    static let maxFileBytes = 16 * 1024 * 1024
    static let maxTotalRecords = 20_000
    static let maxDepth = 16
    static let maxStringBytes = 500_000
    static let maxPlans = 8
    static let planTTLSeconds: TimeInterval = 600

    enum Collection: String, CaseIterable, Codable, Hashable, Sendable {
        case goals
        case posts
        case accounts
        case lessons
        case interactions
        case campaigns
        case mentionSources
        case experiments
        case competitorSources
    }

    static func limit(for collection: Collection) -> Int {
        switch collection {
        case .goals: 2_000
        case .posts: 5_000
        case .accounts: 1_000
        case .lessons: 2_000
        case .interactions: 5_000
        case .campaigns: 2_000
        case .mentionSources: 2_000
        case .experiments: 2_000
        case .competitorSources: 2_000
        }
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case notFound = "not-found"
        case invalidJSON = "invalid-json"
        case unsupportedSchema = "unsupported-schema"
        case packTooLarge = "pack-too-large"
        case tooManyRecords = "too-many-records"
        case forbiddenField = "forbidden-field"
        case corruptPack = "corrupt-pack"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
        case invalidPlan = "invalid-plan"
        /// 计划 TTL（10 分钟）到期（规划稿状态机 §1.4）。
        case planExpired = "plan-expired"
        case stalePlan = "stale-plan"
        case packChanged = "pack-changed"
        case confirmRequired = "confirm-required"
        case applyFailed = "apply-failed"
    }

    // MARK: - JSON / payload models

    enum JSONValue: Codable, Equatable, Sendable {
        case null
        case bool(Bool)
        case int(Int64)
        case number(Double)
        case string(String)
        case array([JSONValue])
        case object([String: JSONValue])

        private struct DynamicKey: CodingKey {
            var stringValue: String
            var intValue: Int?

            init?(_ string: String) {
                stringValue = string
                intValue = nil
            }

            init?(stringValue: String) {
                self.stringValue = stringValue
                intValue = nil
            }

            init?(intValue: Int) {
                self.stringValue = String(intValue)
                self.intValue = intValue
            }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .null
                return
            }
            if let value = try? container.decode(Bool.self) {
                self = .bool(value)
                return
            }
            if let value = try? container.decode(Int64.self) {
                self = .int(value)
                return
            }
            if let value = try? container.decode(Double.self) {
                self = .number(value)
                return
            }
            if let value = try? container.decode(String.self) {
                self = .string(value)
                return
            }
            if let value = try? container.decode([JSONValue].self) {
                self = .array(value)
                return
            }
            if let value = try? container.decode([String: JSONValue].self) {
                self = .object(value)
                return
            }
            throw Failure.invalidJSON
        }

        func encode(to encoder: Encoder) throws {
            switch self {
            case .null:
                var container = encoder.singleValueContainer()
                try container.encodeNil()
            case .bool(let value):
                var container = encoder.singleValueContainer()
                try container.encode(value)
            case .int(let value):
                var container = encoder.singleValueContainer()
                try container.encode(value)
            case .number(let value):
                var container = encoder.singleValueContainer()
                try container.encode(value)
            case .string(let value):
                var container = encoder.singleValueContainer()
                try container.encode(value)
            case .array(let values):
                var container = encoder.unkeyedContainer()
                for value in values { try container.encode(value) }
            case .object(let values):
                var container = encoder.container(keyedBy: DynamicKey.self)
                for key in values.keys.sorted() {
                    guard let codingKey = DynamicKey(key), let value = values[key] else { continue }
                    try container.encode(value, forKey: codingKey)
                }
            }
        }
    }

    typealias Record = [String: JSONValue]

    struct Payload: Codable, Equatable, Sendable {
        var goals: [Record]
        var posts: [Record]
        var accounts: [Record]
        var lessons: [Record]
        var interactions: [Record]
        var campaigns: [Record]
        var mentionSources: [Record]
        var experiments: [Record]
        var competitorSources: [Record]

        init(goals: [Record] = [], posts: [Record] = [], accounts: [Record] = [],
             lessons: [Record] = [], interactions: [Record] = [],
             campaigns: [Record] = [], mentionSources: [Record] = [],
             experiments: [Record] = [], competitorSources: [Record] = []) {
            self.goals = goals
            self.posts = posts
            self.accounts = accounts
            self.lessons = lessons
            self.interactions = interactions
            self.campaigns = campaigns
            self.mentionSources = mentionSources
            self.experiments = experiments
            self.competitorSources = competitorSources
        }

        subscript(collection: Collection) -> [Record] {
            get {
                switch collection {
                case .goals: goals
                case .posts: posts
                case .accounts: accounts
                case .lessons: lessons
                case .interactions: interactions
                case .campaigns: campaigns
                case .mentionSources: mentionSources
                case .experiments: experiments
                case .competitorSources: competitorSources
                }
            }
            set {
                switch collection {
                case .goals: goals = newValue
                case .posts: posts = newValue
                case .accounts: accounts = newValue
                case .lessons: lessons = newValue
                case .interactions: interactions = newValue
                case .campaigns: campaigns = newValue
                case .mentionSources: mentionSources = newValue
                case .experiments: experiments = newValue
                case .competitorSources: competitorSources = newValue
                }
            }
        }

        var counts: [Collection: Int] {
            Dictionary(uniqueKeysWithValues: Collection.allCases.map { ($0, self[$0].count) })
        }

        var countsJSON: [String: Int] {
            Dictionary(uniqueKeysWithValues: Collection.allCases.map {
                ($0.rawValue, self[$0].count)
            })
        }

        var totalCount: Int {
            Collection.allCases.reduce(0) { $0 + self[$1].count }
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var version: Int
        var exportedAt: String
        var appVersion: String
        var counts: [String: Int]
        var payload: Payload
        var sha256: String?

        init(schema: String = PromotionBusinessPackCore.schema,
             version: Int = PromotionBusinessPackCore.version,
             exportedAt: String, appVersion: String, counts: [String: Int],
             payload: Payload, sha256: String? = nil) {
            self.schema = schema
            self.version = version
            self.exportedAt = exportedAt
            self.appVersion = appVersion
            self.counts = counts
            self.payload = payload
            self.sha256 = sha256
        }
    }

    struct Validation: Equatable, Sendable {
        var pack: Pack
        var counts: [String: Int]
        var totalRecords: Int
        var existingCounts: [String: Int]
    }

    struct ExistingLedger: Equatable, Sendable {
        var idsByCollection: [Collection: Set<UUID>]
        var fingerprint: String

        init(idsByCollection: [Collection: Set<UUID>] = [:]) {
            self.idsByCollection = idsByCollection
            self.fingerprint = PromotionBusinessPackCore.existingFingerprint(idsByCollection)
        }

        static let empty = ExistingLedger()
    }

    struct PreviewSummary: Equatable, Sendable {
        var pack: Pack
        var packSHA256: String
        var newCounts: [String: Int]
        var existingCounts: [String: Int]
        var conflictCounts: [String: Int]
        var danglingReferenceCount: Int
        var warnings: [String]
        var totalNew: Int
        var totalExisting: Int
        var totalConflicts: Int
    }

    struct NewRecords: Equatable, Sendable {
        var payload: Payload
        var addedCounts: [String: Int]
        var skippedCounts: [String: Int]
        var totalAdded: Int
        var totalSkipped: Int
    }

    struct MergeOutcome: Equatable, Sendable {
        var payload: Payload
        var added: Payload
        var addedCounts: [String: Int]
        var skippedCounts: [String: Int]
        var totalAdded: Int
        var totalSkipped: Int
    }

    // MARK: - Whitelists

    private static let topLevelKeys: Set<String> = [
        "schema", "version", "exportedAt", "appVersion", "counts", "payload", "sha256",
    ]

    private static let payloadKeys: Set<String> = Set(Collection.allCases.map(\.rawValue))

    private static let recordKeys: [Collection: Set<String>] = [
        .goals: [
            "id", "title", "objective", "domain", "platforms", "targetPosts",
            "dueDate", "isActive", "createdAt", "updatedAt",
        ],
        .posts: [
            "id", "goalID", "campaignID", "variantLabel", "platform", "title", "body",
            "status", "url", "publishedAt", "plannedFor", "metrics", "metricHistory",
            "evidenceRefs", "createdAt", "updatedAt",
        ],
        .accounts: [
            "id", "domain", "platform", "handle", "url", "note", "isActive",
            "createdAt", "updatedAt", "snapshots",
        ],
        .lessons: ["id", "text", "domain", "platform", "source", "createdAt"],
        .interactions: [
            "id", "kind", "platform", "accountHandle", "postTitle", "postURL", "author",
            "text", "url", "status", "reply", "createdAt", "updatedAt", "repliedAt",
            "accountID", "threadURL", "parentURL", "platformObjectID", "parentObjectID",
            "authorHandle", "sourceLabel", "observedAt", "evidenceKind", "replyEvidence",
        ],
        .campaigns: [
            "id", "title", "objective", "goalID", "version", "productURL", "platforms",
            "status", "startsAt", "assets", "runbook", "brief", "createdAt", "updatedAt",
        ],
        .mentionSources: [
            "id", "name", "platform", "searchURL", "isEnabled", "createdAt", "query",
            "accountID",
        ],
        .experiments: [
            "id", "title", "hypothesis", "campaignID", "metric", "variants",
            "plannedSamples", "startedAt", "endedAt", "decision", "notes",
            "createdAt", "updatedAt",
        ],
        .competitorSources: [
            "id", "name", "url", "note", "isEnabled", "lastCheckedAt", "lastChangeAt",
            "lastSnapshot", "lastChangeSummary", "createdAt", "updatedAt",
        ],
    ]

    private static let metricsKeys: Set<String> = [
        "views", "likes", "comments", "collectedAt", "provenance",
    ]
    private static let provenanceKeys: Set<String> = [
        "sourceKind", "sourceLabel", "observedAt", "windowStart", "windowEnd", "note",
    ]
    private static let metricSnapshotKeys: Set<String> = [
        "at", "views", "likes", "comments", "provenance",
    ]
    private static let accountSnapshotKeys: Set<String> = [
        "at", "followers", "views", "likes",
    ]
    private static let runbookStepKeys: Set<String> = [
        "id", "offsetDays", "title", "kind", "platform", "capability", "isDone",
        "doneAt", "note",
    ]
    private static let replyEvidenceKeys: Set<String> = [
        "kind", "at", "accountID", "selector", "uniqueTarget", "source",
    ]

    private static let forbiddenFragments: [String] = [
        "secretref", "secrethint", "previoussecret", "containerid", "identityselector",
        "expectedidentity", "pendingdeletions", "session", "password", "authorization",
        "cookie", "token", "secret", "credential", "keychain", "apikey", "bearer",
        "csrf", "privatekey",
    ]

    static func isForbiddenKey(_ raw: String) -> Bool {
        let normalized = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        guard !normalized.isEmpty else { return false }
        return forbiddenFragments.contains { normalized.contains($0) }
    }

    // MARK: - Hashing / canonical

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalJSON(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let flag): return flag ? "true" : "false"
        case .int(let number): return String(number)
        case .number(let number):
            guard number.isFinite else { return "null" }
            if number == number.rounded(), abs(number) < 9_007_199_254_740_992 {
                return String(Int64(number))
            }
            return String(number)
        case .string(let text):
            return escapedJSONString(text)
        case .array(let items):
            return "[" + items.map(canonicalJSON).joined(separator: ",") + "]"
        case .object(let object):
            let keys = object.keys.sorted()
            return "{" + keys.map { key in
                escapedJSONString(key) + ":" + canonicalJSON(object[key] ?? .null)
            }.joined(separator: ",") + "}"
        }
    }

    private static func escapedJSONString(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        if let data = try? encoder.encode(text), let out = String(data: data, encoding: .utf8) {
            return out
        }
        return "\"\""
    }

    static func existingFingerprint(_ idsByCollection: [Collection: Set<UUID>]) -> String {
        var entries: [String] = []
        for collection in Collection.allCases {
            for id in idsByCollection[collection] ?? [] {
                entries.append("\(collection.rawValue):\(id.uuidString)")
            }
        }
        entries.sort()
        return sha256Hex(Data(entries.joined(separator: "\n").utf8))
    }

    static func planHash(packSHA256: String, existingFingerprint: String,
                         counts: [String: Int]) -> String {
        let countsValue = JSONValue.object(Dictionary(uniqueKeysWithValues:
            Collection.allCases.map { collection in
                (collection.rawValue, .int(Int64(counts[collection.rawValue] ?? 0)))
            }))
        let object = JSONValue.object([
            "packSHA256": .string(packSHA256),
            "existingFingerprint": .string(existingFingerprint),
            "counts": countsValue,
            "version": .int(Int64(version)),
        ])
        return sha256Hex(Data(canonicalJSON(object).utf8))
    }

    static func iso8601String(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    // MARK: - Encode / make

    static func makePack(payload: Payload, appVersion: String,
                         exportedAt: Date = Date(), sha256: String? = nil) -> Pack {
        Pack(schema: schema, version: version,
             exportedAt: iso8601String(exportedAt), appVersion: appVersion,
             counts: payload.countsJSON, payload: payload, sha256: sha256)
    }

    static func encode(_ pack: Pack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(pack)
    }

    static func encode(_ payload: Payload, appVersion: String = "",
                       exportedAt: Date = Date()) -> Data? {
        encode(makePack(payload: payload, appVersion: appVersion, exportedAt: exportedAt))
    }

    // MARK: - Parse / validate

    static func parse(_ data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxFileBytes else { return .failure(.packTooLarge) }
        let value: JSONValue
        do {
            value = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            return .failure(.invalidJSON)
        }
        guard case .object(let root) = value else { return .failure(.invalidJSON) }
        if let failure = scan(value, depth: 1) { return .failure(failure) }

        guard let schemaValue = root["schema"],
              case .string(let declaredSchema) = schemaValue,
              declaredSchema == schema else {
            return .failure(.unsupportedSchema)
        }
        guard let versionValue = root["version"],
              case .int(let declaredVersion) = versionValue,
              declaredVersion == Int64(version) else {
            return .failure(.unsupportedSchema)
        }
        for key in root.keys where !topLevelKeys.contains(key) {
            return .failure(.unsupportedSchema)
        }
        guard let exportedAtValue = root["exportedAt"],
              case .string(let exportedAt) = exportedAtValue,
              !exportedAt.isEmpty,
              let appVersionValue = root["appVersion"],
              case .string(let appVersion) = appVersionValue,
              let countsValue = root["counts"],
              case .object(let countsObject) = countsValue,
              let payloadValue = root["payload"],
              case .object(let payloadObject) = payloadValue else {
            return .failure(.invalidJSON)
        }
        var optionalSHA256: String?
        if let rawSHA = root["sha256"], rawSHA != .null {
            guard case .string(let text) = rawSHA else { return .failure(.invalidJSON) }
            optionalSHA256 = text
        }

        var declaredCounts: [Collection: Int] = [:]
        for (key, rawValue) in countsObject {
            guard let collection = Collection(rawValue: key) else {
                return .failure(.unsupportedSchema)
            }
            guard case .int(let count) = rawValue, count >= 0, count <= Int64(Int.max) else {
                return .failure(.invalidJSON)
            }
            declaredCounts[collection] = Int(count)
        }
        for collection in Collection.allCases where declaredCounts[collection] == nil {
            return .failure(.invalidJSON)
        }

        for key in payloadObject.keys where !payloadKeys.contains(key) {
            return .failure(.unsupportedSchema)
        }
        for collection in Collection.allCases where payloadObject[collection.rawValue] == nil {
            return .failure(.invalidJSON)
        }

        var recordsByCollection: [Collection: [Record]] = [:]
        var total = 0
        for collection in Collection.allCases {
            guard case .array(let items)? = payloadObject[collection.rawValue] else {
                return .failure(.invalidJSON)
            }
            guard items.count <= limit(for: collection) else {
                return .failure(.tooManyRecords)
            }
            total += items.count
            guard total <= maxTotalRecords else { return .failure(.tooManyRecords) }
            guard declaredCounts[collection] == items.count else {
                return .failure(.corruptPack)
            }
            let allowed = recordKeys[collection] ?? []
            var seen = Set<UUID>()
            var records: [Record] = []
            records.reserveCapacity(items.count)
            for item in items {
                guard case .object(let record) = item else { return .failure(.corruptPack) }
                for key in record.keys where !allowed.contains(key) {
                    return .failure(.forbiddenField)
                }
                guard let idValue = record["id"],
                      case .string(let idString) = idValue,
                      let id = UUID(uuidString: idString) else {
                    return .failure(.corruptPack)
                }
                guard seen.insert(id).inserted else { return .failure(.corruptPack) }
                if let failure = validateNested(record: record, collection: collection) {
                    return .failure(failure)
                }
                records.append(record)
            }
            recordsByCollection[collection] = records
        }

        let payload = Payload(
            goals: recordsByCollection[.goals] ?? [],
            posts: recordsByCollection[.posts] ?? [],
            accounts: recordsByCollection[.accounts] ?? [],
            lessons: recordsByCollection[.lessons] ?? [],
            interactions: recordsByCollection[.interactions] ?? [],
            campaigns: recordsByCollection[.campaigns] ?? [],
            mentionSources: recordsByCollection[.mentionSources] ?? [],
            experiments: recordsByCollection[.experiments] ?? [],
            competitorSources: recordsByCollection[.competitorSources] ?? [])
        let counts = Dictionary(uniqueKeysWithValues: Collection.allCases.map {
            ($0.rawValue, declaredCounts[$0] ?? 0)
        })
        let pack = Pack(schema: schema, version: version, exportedAt: exportedAt,
                        appVersion: appVersion, counts: counts, payload: payload,
                        sha256: optionalSHA256)
        return .success(pack)
    }

    static func validate(packData: Data,
                         existingCounts: [Collection: Int] = [:]) -> Result<Validation, Failure> {
        switch parse(packData) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let pack):
            var existing: [String: Int] = [:]
            for collection in Collection.allCases {
                existing[collection.rawValue] = max(0, existingCounts[collection] ?? 0)
            }
            return .success(Validation(
                pack: pack, counts: pack.payload.countsJSON,
                totalRecords: pack.payload.totalCount, existingCounts: existing))
        }
    }

    private static func scan(_ value: JSONValue, depth: Int) -> Failure? {
        guard depth <= maxDepth else { return .packTooLarge }
        switch value {
        case .string(let text):
            return text.utf8.count > maxStringBytes ? .packTooLarge : nil
        case .array(let items):
            for item in items {
                if let failure = scan(item, depth: depth + 1) { return failure }
            }
            return nil
        case .object(let object):
            for key in object.keys {
                if key.utf8.count > maxStringBytes { return .packTooLarge }
                if isForbiddenKey(key) { return .forbiddenField }
                if let failure = scan(object[key] ?? .null, depth: depth + 1) {
                    return failure
                }
            }
            return nil
        default:
            return nil
        }
    }

    private static func validateNested(record: Record, collection: Collection) -> Failure? {
        switch collection {
        case .posts:
            if let metrics = record["metrics"],
               let failure = validateObject(metrics, allowed: metricsKeys,
                                            nestedProvenance: true) {
                return failure
            }
            if let history = record["metricHistory"],
               let failure = validateObjectArray(history, allowed: metricSnapshotKeys,
                                                 nestedProvenance: true) {
                return failure
            }
            if let refs = record["evidenceRefs"], refs != .null {
                guard case .array(let items) = refs,
                      items.allSatisfy({ item in
                          if case .string = item { return true }
                          return false
                      }) else { return .corruptPack }
            }
        case .accounts:
            if let snapshots = record["snapshots"],
               let failure = validateObjectArray(snapshots, allowed: accountSnapshotKeys) {
                return failure
            }
        case .campaigns:
            if let runbook = record["runbook"],
               let failure = validateObjectArray(runbook, allowed: runbookStepKeys) {
                return failure
            }
        case .interactions:
            if let evidence = record["replyEvidence"],
               let failure = validateObject(evidence, allowed: replyEvidenceKeys) {
                return failure
            }
        default:
            break
        }
        return nil
    }

    private static func validateObject(_ value: JSONValue, allowed: Set<String>,
                                       nestedProvenance: Bool = false) -> Failure? {
        if value == .null { return nil }
        guard case .object(let object) = value else { return .corruptPack }
        for key in object.keys where !allowed.contains(key) {
            return .forbiddenField
        }
        if nestedProvenance, let provenance = object["provenance"],
           let failure = validateObject(provenance, allowed: provenanceKeys) {
            return failure
        }
        return nil
    }

    private static func validateObjectArray(_ value: JSONValue, allowed: Set<String>,
                                            nestedProvenance: Bool = false) -> Failure? {
        if value == .null { return nil }
        guard case .array(let items) = value else { return .corruptPack }
        for item in items {
            guard case .object(let object) = item else { return .corruptPack }
            for key in object.keys where !allowed.contains(key) {
                return .forbiddenField
            }
            if nestedProvenance, let provenance = object["provenance"],
               let failure = validateObject(provenance, allowed: provenanceKeys) {
                return failure
            }
        }
        return nil
    }

    // MARK: - Ledger / preview / merge

    private static func recordID(_ record: Record) -> UUID? {
        guard let value = record["id"], case .string(let text) = value else { return nil }
        return UUID(uuidString: text)
    }

    static func ids(in payload: Payload) -> [Collection: Set<UUID>] {
        var result: [Collection: Set<UUID>] = [:]
        for collection in Collection.allCases {
            result[collection] = Set(payload[collection].compactMap { recordID($0) })
        }
        return result
    }

    static func existingLedger(from payload: Payload) -> ExistingLedger {
        ExistingLedger(idsByCollection: ids(in: payload))
    }

    static func preview(packData: Data,
                        existingLedger: ExistingLedger) -> Result<PreviewSummary, Failure> {
        switch parse(packData) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let pack):
            let packSHA = sha256Hex(packData)
            let packIDs = ids(in: pack.payload)
            var known = existingLedger.idsByCollection
            for collection in Collection.allCases {
                known[collection, default: []].formUnion(packIDs[collection] ?? [])
            }
            var newCounts: [String: Int] = [:]
            var existingCounts: [String: Int] = [:]
            var conflictCounts: [String: Int] = [:]
            var totalNew = 0
            var totalExisting = 0
            var totalConflicts = 0
            for collection in Collection.allCases {
                let existingSet = existingLedger.idsByCollection[collection] ?? []
                var newCount = 0
                var conflictCount = 0
                for record in pack.payload[collection] {
                    guard let id = recordID(record) else {
                        return .failure(.corruptPack)
                    }
                    if existingSet.contains(id) {
                        conflictCount += 1
                    } else {
                        newCount += 1
                    }
                }
                let existingCount = existingSet.count
                newCounts[collection.rawValue] = newCount
                existingCounts[collection.rawValue] = existingCount
                conflictCounts[collection.rawValue] = conflictCount
                totalNew += newCount
                totalExisting += existingCount
                totalConflicts += conflictCount
            }
            let dangling = danglingReferenceCount(payload: pack.payload, knownIDs: known)
            var warnings: [String] = []
            if dangling > 0 { warnings.append("dangling-references") }
            warnings.append("local-assets-not-included")
            warnings.append("accounts-import-unbound")
            return .success(PreviewSummary(
                pack: pack, packSHA256: packSHA,
                newCounts: newCounts, existingCounts: existingCounts,
                conflictCounts: conflictCounts,
                danglingReferenceCount: dangling, warnings: warnings,
                totalNew: totalNew, totalExisting: totalExisting,
                totalConflicts: totalConflicts))
        }
    }

    private static func danglingReferenceCount(payload: Payload,
                                               knownIDs: [Collection: Set<UUID>]) -> Int {
        var count = 0
        func check(_ record: Record, _ key: String, _ target: Collection) {
            guard let raw = record[key], raw != .null else { return }
            guard case .string(let text) = raw, let id = UUID(uuidString: text) else { return }
            if !(knownIDs[target]?.contains(id) ?? false) { count += 1 }
        }
        for post in payload.posts {
            check(post, "goalID", .goals)
            check(post, "campaignID", .campaigns)
        }
        for campaign in payload.campaigns { check(campaign, "goalID", .goals) }
        for experiment in payload.experiments { check(experiment, "campaignID", .campaigns) }
        for source in payload.mentionSources { check(source, "accountID", .accounts) }
        for interaction in payload.interactions {
            check(interaction, "accountID", .accounts)
            if case .object(let evidence)? = interaction["replyEvidence"] {
                if let raw = evidence["accountID"], raw != .null,
                   case .string(let text) = raw, let id = UUID(uuidString: text),
                   !(knownIDs[.accounts]?.contains(id) ?? false) {
                    count += 1
                }
            }
        }
        return count
    }

    static func newRecords(in payload: Payload,
                           existingIDs: [Collection: Set<UUID>]) -> Result<NewRecords, Failure> {
        var addedPayload = Payload()
        var addedCounts: [String: Int] = [:]
        var skippedCounts: [String: Int] = [:]
        var totalAdded = 0
        var totalSkipped = 0
        for collection in Collection.allCases {
            var payloadSeen = Set<UUID>()
            var payloadIDs: [UUID] = []
            for record in payload[collection] {
                guard let id = recordID(record) else { return .failure(.corruptPack) }
                guard payloadSeen.insert(id).inserted else { return .failure(.corruptPack) }
                payloadIDs.append(id)
            }
            let existingSet = existingIDs[collection] ?? []
            var added: [Record] = []
            var skipped = 0
            for (record, id) in zip(payload[collection], payloadIDs) {
                if existingSet.contains(id) {
                    skipped += 1
                } else {
                    added.append(record)
                }
            }
            addedPayload[collection] = added
            addedCounts[collection.rawValue] = added.count
            skippedCounts[collection.rawValue] = skipped
            totalAdded += added.count
            totalSkipped += skipped
        }
        return .success(NewRecords(
            payload: addedPayload, addedCounts: addedCounts,
            skippedCounts: skippedCounts, totalAdded: totalAdded,
            totalSkipped: totalSkipped))
    }

    static func mergeAddOnly(payload: Payload,
                             into existing: Payload) -> Result<MergeOutcome, Failure> {
        switch newRecords(in: payload, existingIDs: ids(in: existing)) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let added):
            var merged = existing
            for collection in Collection.allCases {
                merged[collection] = existing[collection] + added.payload[collection]
            }
            return .success(MergeOutcome(
                payload: merged, added: added.payload,
                addedCounts: added.addedCounts, skippedCounts: added.skippedCounts,
                totalAdded: added.totalAdded, totalSkipped: added.totalSkipped))
        }
    }
}
