import CryptoKit
import Foundation

/// MCP 工具清单基线与变更审查纯逻辑（v0.9.40 A-11，Foundation-only 进 harness）。
///
/// 只存工具名、schema/描述摘要与注解派生风险；不存描述/schema 原文或任何密钥。
nonisolated enum MCPToolInventoryCore {
    static let schemaVersion = 1
    static let maxTools = 256
    static let maxNameLength = 128

    struct Input: Equatable, Sendable {
        var name: String
        var description: String
        var schemaJSON: String
        var readOnlyHint: Bool?
        var destructiveHint: Bool?

        init(name: String, description: String, schemaJSON: String,
             readOnlyHint: Bool? = nil, destructiveHint: Bool? = nil) {
            self.name = name
            self.description = description
            self.schemaJSON = schemaJSON
            self.readOnlyHint = readOnlyHint
            self.destructiveHint = destructiveHint
        }
    }

    struct ToolRecord: Codable, Equatable, Sendable {
        var name: String
        var schemaDigest: String
        var descriptionDigest: String
        var readOnlyHint: Bool?
        var destructiveHint: Bool?
        var annotationRisk: String
    }

    struct Snapshot: Codable, Equatable, Sendable {
        var capturedAt: Date
        var tools: [ToolRecord]
        var truncated: Bool
    }

    struct Change: Codable, Equatable, Sendable {
        var tool: String
        var kinds: [String]
        var fromRisk: String?
        var toRisk: String?
        var riskDirection: String?
    }

    struct Counts: Codable, Equatable, Sendable {
        var added: Int = 0
        var removed: Int = 0
        var schemaChanged: Int = 0
        var descriptionChanged: Int = 0
        var riskChanged: Int = 0
        var riskIncreased: Int = 0
    }

    struct Diff: Equatable, Sendable {
        var baselinePresent: Bool
        var changes: [Change]
        var counts: Counts
        var truncated: Bool
    }

    struct Record: Codable, Equatable, Sendable {
        var serverID: UUID
        var serverName: String
        var baseline: Snapshot?
        var latest: Snapshot?
        var baselineCapturedAt: Date?
        var latestCapturedAt: Date?
    }

    struct File: Codable, Equatable, Sendable {
        var version: Int
        var records: [Record]
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func descriptionDigest(_ raw: String) -> String {
        sha256Hex(Data(raw.utf8))
    }

    /// 规范化 schema JSON（解析后按 key 排序重编码）后做 SHA-256；非法 JSON 回退 trim 原文。
    static func canonicalJSONDigest(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           let canonical = try? JSONSerialization.data(
            withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed]) {
            return sha256Hex(canonical)
        }
        return sha256Hex(Data(trimmed.utf8))
    }

    static func riskName(_ risk: ToolRisk) -> String {
        switch risk {
        case .readonly: return "readonly"
        case .sideEffect: return "sideEffect"
        case .dangerous: return "dangerous"
        }
    }

    static func riskRank(_ name: String) -> Int {
        switch name {
        case "readonly": return 1
        case "sideEffect": return 2
        case "dangerous": return 3
        default: return 2
        }
    }

    static func annotationRisk(readOnlyHint: Bool?, destructiveHint: Bool?) -> String {
        riskName(MCPToolRisk.classify(
            readOnlyHint: readOnlyHint, destructiveHint: destructiveHint,
            requireApproval: false))
    }

    static func makeSnapshot(inputs: [Input], capturedAt: Date = Date()) -> Snapshot {
        var byName: [String: Input] = [:]
        var truncated = false
        for input in inputs {
            let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if name.count > maxNameLength {
                truncated = true
                continue
            }
            if byName[name] == nil { byName[name] = input }
        }
        let sortedNames = byName.keys.sorted()
        if sortedNames.count > maxTools {
            truncated = true
        }
        let chosen = sortedNames.prefix(maxTools)
        let records: [ToolRecord] = chosen.compactMap { name in
            guard let input = byName[name] else { return nil }
            return ToolRecord(
                name: name,
                schemaDigest: canonicalJSONDigest(input.schemaJSON),
                descriptionDigest: descriptionDigest(input.description),
                readOnlyHint: input.readOnlyHint,
                destructiveHint: input.destructiveHint,
                annotationRisk: annotationRisk(
                    readOnlyHint: input.readOnlyHint,
                    destructiveHint: input.destructiveHint))
        }
        return Snapshot(capturedAt: capturedAt,
                        tools: records.sorted { $0.name < $1.name },
                        truncated: truncated)
    }

    static func diff(baseline: Snapshot?, latest: Snapshot) -> Diff {
        guard let baseline else {
            return Diff(baselinePresent: false, changes: [], counts: Counts(),
                        truncated: latest.truncated)
        }
        let old = Dictionary(uniqueKeysWithValues: baseline.tools.map { ($0.name, $0) })
        let new = Dictionary(uniqueKeysWithValues: latest.tools.map { ($0.name, $0) })
        let names = Set(old.keys).union(new.keys).sorted()
        var changes: [Change] = []
        var counts = Counts()
        for name in names {
            switch (old[name], new[name]) {
            case (nil, let current?):
                changes.append(Change(tool: name, kinds: ["added"],
                                      fromRisk: nil, toRisk: current.annotationRisk,
                                      riskDirection: nil))
                counts.added += 1
            case (let previous?, nil):
                changes.append(Change(tool: name, kinds: ["removed"],
                                      fromRisk: previous.annotationRisk, toRisk: nil,
                                      riskDirection: nil))
                counts.removed += 1
            case (let previous?, let current?):
                var kinds: [String] = []
                if previous.schemaDigest != current.schemaDigest {
                    kinds.append("schema-changed")
                    counts.schemaChanged += 1
                }
                if previous.descriptionDigest != current.descriptionDigest {
                    kinds.append("description-changed")
                    counts.descriptionChanged += 1
                }
                let rankBefore = riskRank(previous.annotationRisk)
                let rankAfter = riskRank(current.annotationRisk)
                let hintsChanged = previous.readOnlyHint != current.readOnlyHint
                    || previous.destructiveHint != current.destructiveHint
                if rankBefore != rankAfter || hintsChanged {
                    kinds.append("risk-changed")
                    counts.riskChanged += 1
                    let direction: String
                    if rankAfter > rankBefore {
                        direction = "increased"
                        counts.riskIncreased += 1
                    } else if rankAfter < rankBefore {
                        direction = "decreased"
                    } else {
                        direction = "changed"
                    }
                    changes.append(Change(
                        tool: name, kinds: kinds,
                        fromRisk: previous.annotationRisk,
                        toRisk: current.annotationRisk,
                        riskDirection: direction))
                } else if !kinds.isEmpty {
                    changes.append(Change(
                        tool: name, kinds: kinds,
                        fromRisk: previous.annotationRisk,
                        toRisk: current.annotationRisk,
                        riskDirection: nil))
                }
            default:
                break
            }
        }
        return Diff(baselinePresent: true, changes: changes, counts: counts,
                    truncated: baseline.truncated || latest.truncated)
    }
}
