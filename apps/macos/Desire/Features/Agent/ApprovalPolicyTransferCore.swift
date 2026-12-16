import Foundation

/// 站点工具策略迁移纯逻辑（v0.9.30 ②-1，Foundation-only，进 harness）：
/// schemaVersion=1 的规则清单编解码、严格 host 校验、未知工具识别、逐条
/// 新增/冲突/不变分类、显式 allow 选择校验、应用变更、备份记录与恢复差异计划。
/// 只处理 host 非空的 allow/deny 站点规则；全局模式与上层守卫不在此层。
nonisolated enum ApprovalPolicyTransferCore {
    static let schemaVersion = 1
    static let maxRules = 500
    static let maxBytes = 512 * 1024
    static let planLifetime: TimeInterval = 600

    struct Rule: Codable, Equatable, Sendable {
        var toolName: String
        var host: String
        var decision: String

        private enum CodingKeys: String, CodingKey { case toolName, host, decision }

        init(toolName: String, host: String, decision: String) {
            self.toolName = toolName
            self.host = host
            self.decision = decision
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            toolName = (try? c.decodeIfPresent(String.self, forKey: .toolName)) ?? ""
            host = (try? c.decodeIfPresent(String.self, forKey: .host)) ?? ""
            decision = (try? c.decodeIfPresent(String.self, forKey: .decision)) ?? ""
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(toolName, forKey: .toolName)
            try c.encode(host, forKey: .host)
            try c.encode(decision, forKey: .decision)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var rules: [Rule]
    }

    enum Failure: Error, Equatable, Sendable {
        case tooManyBytes
        case invalidJSON
        case unsupportedVersion(Int)
        case invalidStructure
        case tooManyRules(Int)
        case backupUnavailable
        case backupCorrupt

        var code: String {
            switch self {
            case .tooManyBytes: return "too-large"
            case .invalidJSON: return "invalid-json"
            case .unsupportedVersion: return "unsupported-version"
            case .invalidStructure: return "invalid-structure"
            case .tooManyRules: return "too-many-rules"
            case .backupUnavailable: return "no-backup"
            case .backupCorrupt: return "backup-invalid"
            }
        }

        var message: String {
            switch self {
            case .tooManyBytes: return "rules file is too large (max 512 KB)"
            case .invalidJSON: return "rules file is not valid JSON"
            case .unsupportedVersion(let version): return "unsupported rules version: \(version)"
            case .invalidStructure: return "rules file must contain schemaVersion and a rules array"
            case .tooManyRules(let count): return "too many rules (\(count), max \(ApprovalPolicyTransferCore.maxRules))"
            case .backupUnavailable: return "no saved transfer backup to restore"
            case .backupCorrupt: return "saved transfer backup is unreadable or unsupported"
            }
        }
    }

    /// 严格 host 校验：只接受裸主机名/合法 IPv4，不接受 scheme/path/port/
    /// userinfo/通配符、空白、空串或只含点的值；先校验再归一（不能归一成 nil
    /// 后把站点规则升级为全局）。返回小写、去掉尾点的规范化 host。
    static func normalizedTransferHost(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 253 else { return nil }
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains(Character($0)) }) else { return nil }
        var host = trimmed.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, host.count <= 253 else { return nil }
        if host.contains("..") || host.hasPrefix(".") { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard !labels.isEmpty else { return nil }
        if labels.allSatisfy({ $0.allSatisfy { $0.isNumber } }), labels.count == 4 {
            for label in labels {
                guard !label.isEmpty, label.count <= 3, let value = Int(label),
                      value >= 0, value <= 255 else { return nil }
            }
            return host
        }
        for label in labels {
            guard !label.isEmpty, label.count <= 63,
                  label.first != "-", label.last != "-" else { return nil }
            guard label.allSatisfy({ ch in
                ("a"..."z").contains(ch) || ("0"..."9").contains(ch) || ch == "-"
            }) else { return nil }
        }
        return host
    }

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
        guard let rawRules = root["rules"] as? [Any] else {
            return .failure(.invalidStructure)
        }
        if rawRules.count > maxRules {
            return .failure(.tooManyRules(rawRules.count))
        }
        var rules: [Rule] = []
        rules.reserveCapacity(rawRules.count)
        for raw in rawRules {
            guard let row = raw as? [String: Any] else {
                rules.append(Rule(toolName: "", host: "", decision: ""))
                continue
            }
            rules.append(Rule(toolName: row["toolName"] as? String ?? "",
                              host: row["host"] as? String ?? "",
                              decision: row["decision"] as? String ?? ""))
        }
        return .success(Manifest(schemaVersion: schemaVersion, rules: rules))
    }

    static func encode(_ manifest: Manifest) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(manifest)
    }

    static func digest(rules: [Rule]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func feed(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
        }
        feed("approval-policy-v1")
        for rule in rules {
            feed(rule.toolName)
            feed("\u{1F}")
            feed(rule.host)
            feed("\u{1F}")
            feed(rule.decision)
            feed("\u{1E}")
        }
        return String(format: "%016llx", hash)
    }

    enum RuleDecision: String, Equatable, Sendable {
        case allow
        case deny

        init(_ decision: ApprovalPolicy.Decision) {
            self = decision == .allow ? .allow : .deny
        }
    }

    /// 导出只含 host 非空、host 可规范化、decision 为 allow/deny 的站点规则；
    /// 不含 id/createdAt/suspendedDecision，不导出全局规则，顺序稳定。
    static func exportManifest(from rules: [ApprovalPolicy]) -> Manifest {
        var exported: [Rule] = []
        for rule in rules {
            guard let rawHost = rule.host, let host = normalizedTransferHost(rawHost) else { continue }
            exported.append(Rule(toolName: rule.toolName, host: host,
                                 decision: RuleDecision(rule.decision).rawValue))
        }
        exported.sort { $0.host != $1.host ? $0.host < $1.host : $0.toolName < $1.toolName }
        return Manifest(schemaVersion: schemaVersion, rules: exported)
    }

    static func siteRules(from rules: [ApprovalPolicy]) -> [Rule] {
        exportManifest(from: rules).rules
    }

    enum Classification: String, Equatable, Sendable {
        case new
        case conflict
        case unchanged
        case unknownTool = "unknown-tool"
        case invalidHost = "invalid-host"
        case invalidDecision = "invalid-decision"
        case duplicateRule = "duplicate-rule"
        case restore
        case restoreConflict = "restore-conflict"
    }

    struct PlanEntry: Equatable, Sendable {
        let entryID: String
        let index: Int
        let toolName: String
        let host: String
        let classification: Classification
        let selectable: Bool
        let defaultSelected: Bool
        let currentDecision: RuleDecision?
        let incomingDecision: RuleDecision?
        let resultDecision: RuleDecision?
        let relaxesAllow: Bool
        let code: String?

        var isAllowResult: Bool { resultDecision == .allow }
    }

    struct OffsetPlan: Equatable, Sendable {
        let kind: Kind
        let entries: [PlanEntry]
        let digest: String
    }

    enum Kind: String, Equatable, Sendable {
        case transfer
        case restore
    }

    struct Preview: Equatable, Sendable, Identifiable {
        let planID: String
        let digest: String
        let baseRevision: Int
        let createdAt: Date
        let expiresAt: Date
        let kind: Kind
        let entries: [PlanEntry]

        var id: String { planID }
        var newCount: Int { entries.filter { $0.classification == .new }.count }
        var conflictCount: Int { entries.filter { $0.classification == .conflict }.count }
        var unchangedCount: Int { entries.filter { $0.classification == .unchanged }.count }
        var unknownToolCount: Int { entries.filter { $0.classification == .unknownTool }.count }
        var invalidHostCount: Int { entries.filter { $0.classification == .invalidHost }.count }
        var invalidOtherCount: Int {
            entries.filter { $0.classification == .invalidDecision || $0.classification == .duplicateRule }.count
        }
        var restoreCount: Int { entries.filter { $0.classification == .restore }.count }
        var restoreConflictCount: Int {
            entries.filter { $0.classification == .restoreConflict }.count
        }
        var selectableCount: Int { entries.filter(\.selectable).count }
        var defaultSelectedIDs: [String] { entries.filter(\.defaultSelected).map(\.entryID) }
    }

    private static func existingSiteMap(_ rules: [ApprovalPolicy]) -> [String: RuleDecision] {
        var map: [String: RuleDecision] = [:]
        for rule in rules {
            guard let rawHost = rule.host, let host = normalizedTransferHost(rawHost) else { continue }
            map[rule.toolName + "|" + host] = RuleDecision(rule.decision)
        }
        return map
    }

    static func transferPlan(manifest: Manifest, existing: [ApprovalPolicy],
                             knownTools: Set<String>) -> OffsetPlan {
        let currentMap = existingSiteMap(existing)
        var seen = Set<String>()
        var entries: [PlanEntry] = []
        entries.reserveCapacity(manifest.rules.count)
        for (index, rule) in manifest.rules.enumerated() {
            let tool = rule.toolName.trimmingCharacters(in: .whitespacesAndNewlines)
            let host = normalizedTransferHost(rule.host)
            let rawDecision = rule.decision.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let decision = RuleDecision(rawValue: rawDecision)
            let entryID = String(index)
            let classification: Classification
            let code: String?
            let selectable: Bool
            let defaultSelected: Bool
            let current: RuleDecision?
            let result: RuleDecision?
            let relaxes: Bool
            let trimmedHost = rule.host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if tool.isEmpty || !knownTools.contains(tool) {
                classification = .unknownTool
                code = "unknown-tool"
                selectable = false
                defaultSelected = false
                current = nil
                result = nil
                relaxes = false
            } else if host == nil {
                classification = .invalidHost
                code = "invalid-host"
                selectable = false
                defaultSelected = false
                current = nil
                result = nil
                relaxes = false
            } else if decision == nil {
                classification = .invalidDecision
                code = "invalid-decision"
                selectable = false
                defaultSelected = false
                current = nil
                result = nil
                relaxes = false
            } else {
                let key = tool + "|" + host!
                if seen.contains(key) {
                    classification = .duplicateRule
                    code = "duplicate-rule"
                    selectable = false
                    defaultSelected = false
                    current = currentMap[key]
                    result = nil
                    relaxes = false
                } else {
                    seen.insert(key)
                    let existingDecision = currentMap[key]
                    current = existingDecision
                    if existingDecision == nil {
                        classification = .new
                        code = nil
                        selectable = true
                        defaultSelected = decision == .deny
                        result = decision
                        relaxes = decision == .allow
                    } else if existingDecision == decision {
                        classification = .unchanged
                        code = nil
                        selectable = false
                        defaultSelected = false
                        result = nil
                        relaxes = false
                    } else {
                        classification = .conflict
                        code = nil
                        selectable = true
                        defaultSelected = false
                        result = decision
                        relaxes = decision == .allow
                    }
                }
            }
            entries.append(PlanEntry(
                entryID: entryID, index: index,
                toolName: tool, host: host ?? trimmedHost,
                classification: classification, selectable: selectable,
                defaultSelected: defaultSelected,
                currentDecision: current, incomingDecision: decision,
                resultDecision: result, relaxesAllow: relaxes, code: code))
        }
        return OffsetPlan(kind: .transfer, entries: entries,
                          digest: digest(rules: manifest.rules))
    }

    /// 恢复差异计划：只考虑备份 before/after 出现过的 key；之后新建的规则
    /// 不在 key 集合内，永不被删除。仅当当前值仍等于迁移结果（after）时默认
    /// 恢复；迁移后被改过的 key 归为 restore-conflict，需用户显式选择。
    static func restorePlan(before: [Rule], after: [Rule],
                            current: [ApprovalPolicy],
                            knownTools: Set<String>) -> OffsetPlan {
        let currentMap = existingSiteMap(current)
        var beforeMap: [String: RuleDecision] = [:]
        var afterMap: [String: RuleDecision] = [:]
        var keys: [String] = []
        var seenKeys = Set<String>()
        func ingest(_ rules: [Rule], into map: inout [String: RuleDecision]) {
            for rule in rules {
                let tool = rule.toolName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let host = normalizedTransferHost(rule.host),
                      let decision = RuleDecision(rawValue: rule.decision.trimmingCharacters(
                        in: .whitespacesAndNewlines).lowercased()) else { continue }
                let key = tool + "|" + host
                map[key] = decision
                if seenKeys.insert(key).inserted { keys.append(key) }
            }
        }
        ingest(before, into: &beforeMap)
        ingest(after, into: &afterMap)
        keys.sort { lhs, rhs in
            let l = lhs.split(separator: "|", maxSplits: 1).map(String.init)
            let r = rhs.split(separator: "|", maxSplits: 1).map(String.init)
            let lh = l.count > 1 ? l[1] : lhs
            let rh = r.count > 1 ? r[1] : rhs
            return lh != rh ? lh < rh : lhs < rhs
        }
        var entries: [PlanEntry] = []
        for (index, key) in keys.enumerated() {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            let tool = parts.first ?? key
            let host = parts.count > 1 ? parts[1] : ""
            let beforeDecision = beforeMap[key]
            let afterDecision = afterMap[key]
            let currentDecision = currentMap[key]
            let known = !tool.isEmpty && knownTools.contains(tool)
            let classification: Classification
            let selectable: Bool
            let defaultSelected: Bool
            let result: RuleDecision?
            let code: String?
            if !known {
                classification = .unknownTool
                code = "unknown-tool"
                selectable = false
                defaultSelected = false
                result = nil
            } else if currentDecision == afterDecision {
                if beforeDecision == afterDecision {
                    classification = .unchanged
                    code = nil
                    selectable = false
                    defaultSelected = false
                    result = nil
                } else {
                    classification = .restore
                    code = nil
                    selectable = true
                    defaultSelected = true
                    result = beforeDecision
                }
            } else if currentDecision == beforeDecision {
                classification = .unchanged
                code = "already-restored"
                selectable = false
                defaultSelected = false
                result = nil
            } else {
                classification = .restoreConflict
                code = "changed-since-migration"
                selectable = true
                defaultSelected = false
                result = beforeDecision
            }
            let relaxes = result == .allow && currentDecision != .allow
            entries.append(PlanEntry(
                entryID: String(index), index: index,
                toolName: tool, host: host,
                classification: classification, selectable: selectable,
                defaultSelected: defaultSelected,
                currentDecision: currentDecision, incomingDecision: beforeDecision,
                resultDecision: result, relaxesAllow: relaxes, code: code))
        }
        var combined: [Rule] = []
        combined.reserveCapacity(before.count + after.count + 1)
        combined.append(contentsOf: before)
        combined.append(Rule(toolName: "__backup__", host: "", decision: "boundary"))
        combined.append(contentsOf: after)
        return OffsetPlan(kind: .restore, entries: entries, digest: digest(rules: combined))
    }

    enum SelectionFailure: Error, Equatable, Sendable {
        case noSelection
        case unknownEntry(String)
        case notSelectable(String)
        case allowNotConfirmed(String)
        case invalidAllowSelection(String)

        var code: String {
            switch self {
            case .noSelection: return "no-selection"
            case .unknownEntry, .notSelectable, .invalidAllowSelection: return "invalid-selection"
            case .allowNotConfirmed: return "allow-not-confirmed"
            }
        }

        var message: String {
            switch self {
            case .noSelection: return "no rules selected"
            case .unknownEntry(let id): return "unknown plan entry: \(id)"
            case .notSelectable(let id): return "plan entry cannot be applied: \(id)"
            case .allowNotConfirmed(let id): return "allow entry must be explicitly selected: \(id)"
            case .invalidAllowSelection(let id): return "invalid explicit allow selection: \(id)"
            }
        }
    }

    /// 只接受可应用条目；任何 allow 结果的条目必须同时出现在 selectedAllowIDs。
    static func selectedChanges(plan: OffsetPlan, selectedEntryIDs: [String],
                                selectedAllowEntryIDs: [String])
        -> Result<[PlanEntry], SelectionFailure> {
        guard !selectedEntryIDs.isEmpty else { return .failure(.noSelection) }
        var selected = Set<String>()
        for id in selectedEntryIDs {
            guard let entry = plan.entries.first(where: { $0.entryID == id }) else {
                return .failure(.unknownEntry(id))
            }
            guard entry.selectable else { return .failure(.notSelectable(id)) }
            selected.insert(id)
        }
        let allowSet = Set(selectedAllowEntryIDs)
        for id in selected {
            guard let entry = plan.entries.first(where: { $0.entryID == id }) else { continue }
            if entry.isAllowResult, !allowSet.contains(id) {
                return .failure(.allowNotConfirmed(id))
            }
        }
        for id in allowSet {
            guard let entry = plan.entries.first(where: { $0.entryID == id }),
                  selected.contains(id), entry.selectable, entry.isAllowResult else {
                return .failure(.invalidAllowSelection(id))
            }
        }
        let ordered = plan.entries.filter { selected.contains($0.entryID) }
        return .success(ordered)
    }

    struct AppliedChange: Equatable, Sendable {
        let toolName: String
        let host: String
        let resultDecision: RuleDecision?
    }

    struct ApplyOutcome: Equatable, Sendable {
        let ok: Bool
        let applied: Int
        let changes: [AppliedChange]
        let code: String?
        let error: String?

        static func success(changes: [AppliedChange]) -> ApplyOutcome {
            ApplyOutcome(ok: true, applied: changes.count, changes: changes, code: nil, error: nil)
        }

        static func failure(code: String, error: String) -> ApplyOutcome {
            ApplyOutcome(ok: false, applied: 0, changes: [], code: code, error: error)
        }
    }

    /// 应用已选变更；只更新/删除对应 host 规则，全局规则与上层守卫不动。
    static func applying(changes: [PlanEntry], to rules: [ApprovalPolicy]) -> [ApprovalPolicy] {
        var next = rules
        for change in changes {
            let mode: ToolGateCore.Mode
            switch change.resultDecision {
            case .allow: mode = .allow
            case .deny: mode = .deny
            case nil: mode = .ask
            }
            next = ToolGateCore.settingSiteMode(next, toolName: change.toolName,
                                                 host: change.host, mode: mode)
        }
        return next
    }

    // MARK: - 本机备份记录

    struct BackupRecord: Codable, Equatable, Sendable {
        var schemaVersion: Int = 1
        var createdAt: Date
        var before: [Rule]
        var after: [Rule]

        private enum CodingKeys: String, CodingKey {
            case schemaVersion, createdAt, before, after
        }

        init(createdAt: Date, before: [Rule], after: [Rule]) {
            self.createdAt = createdAt
            self.before = before
            self.after = after
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
            createdAt = try c.decode(Date.self, forKey: .createdAt)
            before = try c.decodeIfPresent([Rule].self, forKey: .before) ?? []
            after = try c.decodeIfPresent([Rule].self, forKey: .after) ?? []
        }
    }
}
