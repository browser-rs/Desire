import Foundation

/// 运行关联 Trace（v0.9.33 W-03，Foundation-only 进 harness）。
///
/// 只读派生：按显式共享 `traceID` 分组，旧记录 `traceID == nil` 以查询对象自身为根；
/// 只沿显式边（`startedJobIDs` / `retryOf` / 产物 / 审批 / 未知恢复）连接，不按标题、
/// 时间或会话猜关联。节点上限 64；仅输出安全标题与有限 refs，不携带 prompt/context/
/// output/receipt/log 原文。
nonisolated enum RunTraceCore {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case scheduledRun
        case workflowRun
        case chain
        case job
        case approval
        case artifact
    }

    enum Status: String, Codable, CaseIterable, Sendable {
        case accepted
        case queued
        case running
        case paused
        case waitingApproval
        case waitingConfirmation
        case needsReview
        case succeeded
        case failed
        case cancelled
        case interrupted
        case missed
        case stopped
        case skipped
        case missing
    }

    enum Query: Equatable, Sendable {
        case run(UUID)
        case job(UUID)
        case chain(UUID)
        case workflowRun(UUID)

        var uuid: UUID {
            switch self {
            case .run(let id), .job(let id), .chain(let id), .workflowRun(let id):
                return id
            }
        }

        var nodeID: String {
            switch self {
            case .run(let id): return "run:\(id.uuidString)"
            case .job(let id): return "job:\(id.uuidString)"
            case .chain(let id): return "chain:\(id.uuidString)"
            case .workflowRun(let id): return "workflow:\(id.uuidString)"
            }
        }

        var parameterName: String {
            switch self {
            case .run: return "runID"
            case .job: return "jobID"
            case .chain: return "chainID"
            case .workflowRun: return "workflowRunID"
            }
        }

        var bridgeValue: String { "\(parameterName)=\(uuid.uuidString)" }

        static func parse(_ params: [String: String]) -> Result<Query, QueryError> {
            let keys = ["runID", "jobID", "chainID", "workflowRunID"]
            let present = keys.compactMap { key -> (String, String)? in
                guard let raw = params[key], !raw.isEmpty else { return nil }
                return (key, raw)
            }
            guard present.count == 1, let (key, raw) = present.first,
                  let id = UUID(uuidString: raw) else {
                return .failure(.invalidQuery)
            }
            switch key {
            case "runID": return .success(.run(id))
            case "jobID": return .success(.job(id))
            case "chainID": return .success(.chain(id))
            case "workflowRunID": return .success(.workflowRun(id))
            default: return .failure(.invalidQuery)
            }
        }
    }

    enum QueryError: String, Error, Equatable, Sendable {
        case invalidQuery = "invalid-query"
        case notFound = "not-found"
    }

    struct Record: Equatable, Sendable {
        let id: String
        let kind: Kind
        let title: String
        let status: Status
        let traceID: UUID?
        let startedAt: Date?
        let finishedAt: Date?
        /// 只保留白名单键，值按安全文本处理；防止调用方误塞 prompt/context/output。
        let refs: [String: String]

        static let allowedRefKeys: Set<String> = [
            "artifactPath", "source", "origin", "trigger",
        ]

        init(id: String, kind: Kind, title: String, status: Status,
             traceID: UUID? = nil, startedAt: Date? = nil,
             finishedAt: Date? = nil, refs: [String: String] = [:]) {
            self.id = id
            self.kind = kind
            self.title = RunTraceCore.sanitizeTitle(title)
            self.status = status
            self.traceID = traceID
            self.startedAt = startedAt
            self.finishedAt = finishedAt
            var clean: [String: String] = [:]
            for key in RunTraceCore.Record.allowedRefKeys {
                guard let value = refs[key], !value.isEmpty else { continue }
                clean[key] = RunTraceCore.sanitizeRef(value)
            }
            self.refs = clean
        }
    }

    struct Edge: Hashable, Sendable {
        let from: String
        let to: String
        let relation: String

        init(from: String, to: String, relation: String) {
            self.from = from
            self.to = to
            self.relation = relation
        }
    }

    struct Node: Equatable, Sendable {
        let id: String
        let kind: Kind
        let status: Status
        let title: String
        let traceID: UUID?
        let startedAt: Date?
        let finishedAt: Date?
        let refs: [String: String]
        let isMissing: Bool

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id,
                "kind": kind.rawValue,
                "status": status.rawValue,
                "title": title,
            ]
            if let traceID { out["traceID"] = traceID.uuidString }
            if let startedAt { out["startedAt"] = RunTraceCore.isoString(startedAt) }
            if let finishedAt { out["finishedAt"] = RunTraceCore.isoString(finishedAt) }
            if !refs.isEmpty { out["refs"] = refs }
            if isMissing { out["missing"] = true }
            return out
        }
    }

    struct Trace: Equatable, Sendable {
        let traceID: UUID
        let query: Query
        let roots: [String]
        let nodes: [Node]
        let edges: [Edge]
        let missing: [String]
        let truncated: Bool

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "traceID": traceID.uuidString,
                "query": query.bridgeValue,
                "roots": roots,
                "nodes": nodes.map(\.bridgeJSON),
                "edges": edges.map {
                    ["from": $0.from, "to": $0.to, "relation": $0.relation]
                },
                "missing": missing,
                "truncated": truncated,
            ]
        }
    }

    // MARK: - 状态映射（真值表）

    static func scheduledStatus(status: String, success: Bool?) -> Status {
        if success == true { return .succeeded }
        if success == false { return .failed }
        switch status.lowercased() {
        case "queued": return .queued
        case "missed": return .missed
        case "skipped": return .skipped
        case "success": return .succeeded
        case "failed": return .failed
        default: return .accepted
        }
    }

    static func jobStatus(state: String, interrupted: Bool?) -> Status {
        switch state.lowercased() {
        case "queued": return .queued
        case "running": return .running
        case "paused": return .paused
        case "needsapproval": return .waitingApproval
        case "needsreview": return .needsReview
        case "done": return .succeeded
        case "failed": return interrupted == true ? .interrupted : .failed
        case "cancelled": return .cancelled
        default: return .failed
        }
    }

    static func chainStatus(state: String) -> Status {
        switch state.lowercased() {
        case "running": return .running
        case "finished": return .succeeded
        default: return .stopped
        }
    }

    static func workflowStatus(ok: Bool) -> Status {
        ok ? .succeeded : .failed
    }

    static func checkpointStatus(phase: String) -> Status? {
        switch phase {
        case "needsApproval": return .waitingApproval
        case "unknown": return .waitingConfirmation
        default: return nil
        }
    }

    // MARK: - 清洗

    static func sanitizeTitle(_ raw: String, maxLength: Int = 120) -> String {
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            if CharacterSet.controlCharacters.contains(scalar)
                || CharacterSet.newlines.contains(scalar) {
                return " "
            }
            return Character(scalar)
        }
        let collapsed = String(scalars)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(max(0, maxLength - 1))) + "…"
    }

    static func sanitizeRef(_ raw: String, maxLength: Int = 300) -> String {
        let cleaned = raw.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        }
        let text = String(cleaned)
        guard text.count > maxLength else { return text }
        return String(text.prefix(max(0, maxLength - 1))) + "…"
    }

    // MARK: - 解析

    /// 查询记录缺失返回 nil（桥映射 `not-found`）。
    static func resolve(query: Query, records: [Record], edges: [Edge] = [],
                        limit: Int = 64) -> Trace? {
        var byID: [String: Record] = [:]
        for record in records where byID[record.id] == nil {
            byID[record.id] = record
        }
        let queryID = query.nodeID
        guard let queryRecord = byID[queryID] else { return nil }
        let rootTraceID = queryRecord.traceID ?? query.uuid

        // 初始组：共享 traceID 的全部记录 + 查询对象自身。
        var selected = Set<String>([queryID])
        for record in records where effectiveTraceID(record) == rootTraceID {
            selected.insert(record.id)
        }

        // 只沿显式边向外扩展（触发 → 派生；重试 → 原作业），不反向拉入无关父节点。
        var outgoing: [String: [Edge]] = [:]
        for edge in edges { outgoing[edge.from, default: []].append(edge) }
        var queue = Array(selected)
        var queueIndex = 0
        while queueIndex < queue.count {
            let current = queue[queueIndex]
            queueIndex += 1
            for edge in outgoing[current] ?? [] {
                guard let target = byID[edge.to] else { continue }
                if selected.insert(target.id).inserted {
                    queue.append(target.id)
                }
            }
        }

        var nodeMap: [String: Node] = [:]
        for id in selected {
            guard let record = byID[id] else { continue }
            nodeMap[id] = Node(id: record.id, kind: record.kind, status: record.status,
                               title: record.title, traceID: record.traceID,
                               startedAt: record.startedAt, finishedAt: record.finishedAt,
                               refs: record.refs, isMissing: false)
        }

        // 只保留从选中节点发出的显式边；目标记录缺失就生成 missing 节点。
        // 指向选中节点的上游边（例如旧 job 的父链）不反向拉入，旧记录以查询对象自身为根。
        var keptEdges = Set<Edge>()
        var missingIDs = Set<String>()
        for edge in edges where nodeMap[edge.from] != nil {
            if nodeMap[edge.to] == nil {
                missingIDs.insert(edge.to)
                nodeMap[edge.to] = missingNode(id: edge.to, rootTraceID: rootTraceID)
            }
            keptEdges.insert(edge)
        }

        let allNodes = nodeMap.values.sorted { lhs, rhs in
            let lr = kindRank(lhs.kind), rr = kindRank(rhs.kind)
            if lr != rr { return lr < rr }
            switch (lhs.startedAt, rhs.startedAt) {
            case (let l?, let r?) where l != r: return l < r
            case (nil, .some): return false
            case (.some, nil): return true
            default: return lhs.id < rhs.id
            }
        }
        let capped = Array(allNodes.prefix(max(1, limit)))
        let truncated = allNodes.count > capped.count
        let kept = Dictionary(uniqueKeysWithValues: capped.map { ($0.id, $0) })
        let edgesFinal = keptEdges
            .filter { kept[$0.from] != nil && kept[$0.to] != nil }
            .sorted { ($0.from, $0.to, $0.relation) < ($1.from, $1.to, $1.relation) }
        let missing = capped.filter(\.isMissing).map(\.id).sorted()
        let incoming = Set(edgesFinal.map(\.to))
        var roots = capped.filter { !incoming.contains($0.id) }.map(\.id)
        if roots.isEmpty, let first = capped.first { roots = [first.id] }

        return Trace(traceID: rootTraceID, query: query, roots: roots,
                     nodes: capped, edges: edgesFinal, missing: missing,
                     truncated: truncated)
    }

    // MARK: - 内部

    private static func effectiveTraceID(_ record: Record) -> UUID? {
        if let traceID = record.traceID { return traceID }
        guard let colon = record.id.firstIndex(of: ":") else { return nil }
        let suffix = record.id[record.id.index(after: colon)...]
        return UUID(uuidString: String(suffix))
    }

    private static func kindRank(_ kind: Kind) -> Int {
        switch kind {
        case .scheduledRun: return 0
        case .chain: return 1
        case .workflowRun: return 2
        case .job: return 3
        case .approval: return 4
        case .artifact: return 5
        }
    }

    private static func missingNode(id: String, rootTraceID: UUID) -> Node {
        let kind: Kind
        if id.hasPrefix("run:") { kind = .scheduledRun }
        else if id.hasPrefix("chain:") { kind = .chain }
        else if id.hasPrefix("workflow:") { kind = .workflowRun }
        else if id.hasPrefix("approval:") { kind = .approval }
        else if id.hasPrefix("artifact:") { kind = .artifact }
        else { kind = .job }
        return Node(id: id, kind: kind, status: .missing,
                    title: String(localized: "Missing reference"),
                    traceID: rootTraceID, startedAt: nil, finishedAt: nil,
                    refs: [:], isMissing: true)
    }

    private static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
