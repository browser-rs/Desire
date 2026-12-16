import Foundation

/// 过滤订阅清单迁移纯逻辑（v0.9.30 ①-1，Foundation-only，进 harness）：
/// schemaVersion=1 的 JSON 编解码、URL 去重规范化、导入预览分类、稳定
/// 选择校验、摘要与本机导入事务恢复计划。Store 负责持久化/编译，View 只渲染。
nonisolated enum FilterListManifestCore {
    static let schemaVersion = 1
    static let maxEntries = 100
    static let maxBytes = 256 * 1024
    static let planLifetime: TimeInterval = 600

    struct Entry: Codable, Equatable, Sendable {
        var name: String
        var url: String
        var enabled: Bool

        private enum CodingKeys: String, CodingKey { case name, url, enabled }

        init(name: String, url: String, enabled: Bool) {
            self.name = name
            self.url = url
            self.enabled = enabled
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? ""
            enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(url, forKey: .url)
            try c.encode(enabled, forKey: .enabled)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var subscriptions: [Entry]
    }

    enum Failure: Error, Equatable, Sendable {
        case tooManyBytes
        case invalidJSON
        case unsupportedVersion(Int)
        case invalidStructure
        case tooManySubscriptions(Int)

        var code: String {
            switch self {
            case .tooManyBytes: return "too-large"
            case .invalidJSON: return "invalid-json"
            case .unsupportedVersion: return "unsupported-version"
            case .invalidStructure: return "invalid-structure"
            case .tooManySubscriptions: return "too-many-subscriptions"
            }
        }

        var message: String {
            switch self {
            case .tooManyBytes:
                return "manifest is too large (max 256 KB)"
            case .invalidJSON:
                return "manifest is not valid JSON"
            case .unsupportedVersion(let version):
                return "unsupported manifest version: \(version)"
            case .invalidStructure:
                return "manifest must contain schemaVersion and a subscriptions array"
            case .tooManySubscriptions(let count):
                return "too many subscriptions (\(count), max \(FilterListManifestCore.maxEntries))"
            }
        }
    }

    /// 解析外部 JSON：结构/版本/上限错误整份拒绝；单条字段问题留给 plan 标为无效项。
    static func parse(_ data: Data) -> Result<Manifest, Failure> {
        if data.count > maxBytes { return .failure(.tooManyBytes) }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let root = object as? [String: Any] else {
            return .failure(.invalidJSON)
        }
        guard let rawVersion = root["schemaVersion"] as? Int else {
            return .failure(.invalidStructure)
        }
        guard rawVersion == schemaVersion else {
            return .failure(.unsupportedVersion(rawVersion))
        }
        guard let rawSubscriptions = root["subscriptions"] as? [Any] else {
            return .failure(.invalidStructure)
        }
        if rawSubscriptions.count > maxEntries {
            return .failure(.tooManySubscriptions(rawSubscriptions.count))
        }
        var entries: [Entry] = []
        entries.reserveCapacity(rawSubscriptions.count)
        for raw in rawSubscriptions {
            guard let row = raw as? [String: Any] else {
                entries.append(Entry(name: "", url: "", enabled: false))
                continue
            }
            let name = row["name"] as? String ?? ""
            let url = row["url"] as? String ?? ""
            let enabled = row["enabled"] as? Bool ?? false
            entries.append(Entry(name: name, url: url, enabled: enabled))
        }
        return .success(Manifest(schemaVersion: schemaVersion, subscriptions: entries))
    }

    static func encode(_ manifest: Manifest) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(manifest)
    }

    static func makeManifest(entries: [Entry]) -> Manifest {
        Manifest(schemaVersion: schemaVersion, subscriptions: entries)
    }

    /// 去重仅统一 scheme/host 小写、标准默认端口并移除 fragment；path 大小写、
    /// 尾斜线、query 顺序与编码保持原样，userinfo 沿用既有拒绝规则。
    static func normalizedURLKey(_ raw: String) -> String? {
        switch FilterListCore.validateURL(raw) {
        case .failure:
            return nil
        case .success(let url):
            return normalizedURLKey(validatedURL: url)
        }
    }

    static func normalizedURLKey(validatedURL url: URL) -> String? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        components.scheme = scheme
        components.host = host.lowercased()
        if let port = components.port,
           (scheme == "http" && port == 80) || (scheme == "https" && port == 443) {
            components.port = nil
        }
        components.fragment = nil
        return components.string
    }

    struct ExistingList: Equatable, Sendable {
        let name: String
        let normalizedURL: String
    }

    enum Classification: String, Equatable, Sendable {
        case new
        case duplicateExisting = "duplicate-existing"
        case duplicateInFile = "duplicate-in-file"
        case invalid
    }

    struct PlanEntry: Equatable, Sendable {
        let entryID: String
        let index: Int
        let name: String
        let url: String
        let resolvedName: String?
        let resolvedURL: String?
        let normalizedURL: String?
        let sourceEnabled: Bool
        let classification: Classification
        let code: String?
        let existingName: String?

        var selectable: Bool { classification == .new }
    }

    struct Plan: Equatable, Sendable {
        let entries: [PlanEntry]
        var newCount: Int { entries.filter { $0.classification == .new }.count }
        var duplicateExistingCount: Int {
            entries.filter { $0.classification == .duplicateExisting }.count
        }
        var duplicateInFileCount: Int {
            entries.filter { $0.classification == .duplicateInFile }.count
        }
        var invalidCount: Int { entries.filter { $0.classification == .invalid }.count }
        var selectableIDs: [String] { entries.filter(\.selectable).map(\.entryID) }
    }

    private static func urlFailureCode(_ failure: FilterListCore.Failure) -> String {
        switch failure {
        case .credentialsForbidden: return "credentials-forbidden"
        case .urlTooLong: return "url-too-long"
        case .invalidURL: return "invalid-url"
        default: return "invalid-url"
        }
    }

    /// 对照现有 URL 订阅生成本次导入计划。entryID 是文件内稳定索引，不采信外部 id。
    static func plan(entries: [Entry], existing: [ExistingList]) -> Plan {
        var existingByKey: [String: ExistingList] = [:]
        for item in existing where existingByKey[item.normalizedURL] == nil {
            existingByKey[item.normalizedURL] = item
        }
        var seenKeys = Set<String>()
        var out: [PlanEntry] = []
        out.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() {
            let trimmedURL = entry.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName: String?
            if case .success(let name) = FilterListCore.validateName(entry.name) {
                resolvedName = name
            } else {
                resolvedName = nil
            }
            var resolvedURL: String?
            var normalized: String?
            var urlCode: String?
            switch FilterListCore.validateURL(trimmedURL) {
            case .success(let url):
                resolvedURL = url.absoluteString
                normalized = normalizedURLKey(validatedURL: url)
                if normalized == nil { urlCode = "invalid-url" }
            case .failure(let failure):
                urlCode = urlFailureCode(failure)
            }
            let classification: Classification
            let code: String?
            let existingName: String?
            if resolvedName == nil {
                classification = .invalid
                code = "invalid-name"
                existingName = nil
            } else if resolvedURL == nil || normalized == nil {
                classification = .invalid
                code = urlCode ?? "invalid-url"
                existingName = nil
            } else if seenKeys.contains(normalized!) {
                classification = .duplicateInFile
                code = "duplicate-in-file"
                existingName = nil
            } else if let match = existingByKey[normalized!] {
                classification = .duplicateExisting
                code = "duplicate-existing"
                existingName = match.name
            } else {
                classification = .new
                code = nil
                existingName = nil
            }
            if let normalized, resolvedName != nil, resolvedURL != nil, urlCode == nil {
                seenKeys.insert(normalized)
            }
            out.append(PlanEntry(
                entryID: String(index), index: index,
                name: entry.name, url: trimmedURL,
                resolvedName: resolvedName, resolvedURL: resolvedURL,
                normalizedURL: normalized, sourceEnabled: entry.enabled,
                classification: classification, code: code, existingName: existingName))
        }
        return Plan(entries: out)
    }

    enum SelectionFailure: Error, Equatable, Sendable {
        case noSelection
        case unknownEntry(String)
        case notSelectable(String)

        var code: String {
            switch self {
            case .noSelection: return "no-selection"
            case .unknownEntry, .notSelectable: return "invalid-selection"
            }
        }

        var message: String {
            switch self {
            case .noSelection: return "no subscriptions selected"
            case .unknownEntry(let id): return "unknown manifest entry: \(id)"
            case .notSelectable(let id): return "manifest entry cannot be imported: \(id)"
            }
        }
    }

    struct SelectedEntry: Equatable, Sendable {
        let entryID: String
        let name: String
        let url: String
        let sourceEnabled: Bool
    }

    /// 不信任调用方带来的分类：只按现有计划重算的结果接受 new 条目，任何
    /// 未知/已有/重复/无效选择都整批拒绝。
    static func selectedNewEntries(plan: Plan, selectedIDs: [String])
        -> Result<[SelectedEntry], SelectionFailure> {
        guard !selectedIDs.isEmpty else { return .failure(.noSelection) }
        var selected = Set<String>()
        for id in selectedIDs {
            guard let entry = plan.entries.first(where: { $0.entryID == id }) else {
                return .failure(.unknownEntry(id))
            }
            guard entry.selectable, let name = entry.resolvedName, let url = entry.resolvedURL else {
                return .failure(.notSelectable(id))
            }
            selected.insert(id)
        }
        let ordered = plan.entries.filter { selected.contains($0.entryID) }.compactMap { entry -> SelectedEntry? in
            guard let name = entry.resolvedName, let url = entry.resolvedURL else { return nil }
            return SelectedEntry(entryID: entry.entryID, name: name, url: url,
                                 sourceEnabled: entry.sourceEnabled)
        }
        return .success(ordered)
    }

    /// 导入计划内容摘要（预览/apply 绑定；非安全用途）。
    static func digest(entries: [Entry]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func feed(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
        }
        feed("manifest-v1")
        for entry in entries {
            feed(entry.name)
            feed("\u{1F}")
            feed(entry.url)
            feed("\u{1F}")
            feed(entry.enabled ? "1" : "0")
            feed("\u{1E}")
        }
        return String(format: "%016llx", hash)
    }

    // MARK: - 导入事务（definitions/meta 两个 key 的可恢复提交）

    struct TransactionRecord: Codable, Equatable, Sendable {
        var ids: [String]
        var definitions: [FilterListCore.CustomDefinition]
        var enabled: [String: Bool]
        var backupDefinitions: [FilterListCore.CustomDefinition]? = nil
        var backupEnabled: [String: Bool]? = nil

        private enum CodingKeys: String, CodingKey {
            case ids, definitions, enabled, backupDefinitions, backupEnabled
        }

        init(ids: [String], definitions: [FilterListCore.CustomDefinition],
             enabled: [String: Bool],
             backupDefinitions: [FilterListCore.CustomDefinition]? = nil,
             backupEnabled: [String: Bool]? = nil) {
            self.ids = ids
            self.definitions = definitions
            self.enabled = enabled
            self.backupDefinitions = backupDefinitions
            self.backupEnabled = backupEnabled
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ids = try c.decodeIfPresent([String].self, forKey: .ids) ?? []
            definitions = try c.decodeIfPresent([FilterListCore.CustomDefinition].self,
                                                forKey: .definitions) ?? []
            enabled = try c.decodeIfPresent([String: Bool].self, forKey: .enabled) ?? [:]
            backupDefinitions = try c.decodeIfPresent([FilterListCore.CustomDefinition].self,
                                                      forKey: .backupDefinitions)
            backupEnabled = try c.decodeIfPresent([String: Bool].self, forKey: .backupEnabled)
        }
    }

    struct RecoveryResult: Equatable, Sendable {
        let definitions: [FilterListCore.CustomDefinition]
        let restoreEnabled: [String: Bool]
        let changed: Bool
    }

    struct ManifestPreview: Equatable, Sendable, Identifiable {
        let planID: String
        let digest: String
        let baseRevision: Int
        let createdAt: Date
        let expiresAt: Date
        let entries: [PlanEntry]
        let omittedLocalCount: Int

        var id: String { planID }
        var newCount: Int { entries.filter { $0.classification == .new }.count }
        var duplicateExistingCount: Int {
            entries.filter { $0.classification == .duplicateExisting }.count
        }
        var duplicateInFileCount: Int {
            entries.filter { $0.classification == .duplicateInFile }.count
        }
        var invalidCount: Int { entries.filter { $0.classification == .invalid }.count }
        var selectableIDs: [String] { entries.filter(\.selectable).map(\.entryID) }
    }

    struct ManifestApplyOutcome: Equatable, Sendable {
        let ok: Bool
        let applied: Int
        let enabled: Int
        let newIDs: [String]
        let enabledIDs: [String]
        let code: String?
        let error: String?

        static func success(applied: Int, enabled: Int,
                            newIDs: [String], enabledIDs: [String]) -> ManifestApplyOutcome {
            ManifestApplyOutcome(ok: true, applied: applied, enabled: enabled,
                                 newIDs: newIDs, enabledIDs: enabledIDs, code: nil, error: nil)
        }

        static func failure(code: String, error: String) -> ManifestApplyOutcome {
            ManifestApplyOutcome(ok: false, applied: 0, enabled: 0, newIDs: [], enabledIDs: [],
                                 code: code, error: error)
        }
    }

    /// 进程重启后只对事务记录的本次 ID 集合补齐缺失定义/meta，不按名字
    /// 搜删、不动其它现有条目。
    static func recover(record: TransactionRecord,
                        existingDefinitions: [FilterListCore.CustomDefinition],
                        existingMetaIDs: Set<String>) -> RecoveryResult {
        var definitions = existingDefinitions
        var restoreEnabled: [String: Bool] = [:]
        var changed = false
        var seen = Set<String>()
        for rawID in record.ids {
            let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard id == rawID, FilterListCore.isValidID(id), seen.insert(id).inserted else { continue }
            if !definitions.contains(where: { $0.id == id }),
               let def = record.definitions.first(where: { $0.id == id }),
               def.kind == .url,
               let rawURL = def.url,
               case .success = FilterListCore.validateName(def.name),
               normalizedURLKey(rawURL) != nil {
                definitions.append(def)
                changed = true
            }
            if !existingMetaIDs.contains(id) {
                restoreEnabled[id] = record.enabled[id] ?? false
                changed = true
            }
        }
        return RecoveryResult(definitions: definitions,
                              restoreEnabled: restoreEnabled, changed: changed)
    }
}
