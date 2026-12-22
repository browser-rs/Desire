import CryptoKit
import Foundation

/// 高风险写操作变更预览与一次性审批票据纯逻辑（v0.9.50 A-21，Foundation-only）。
nonisolated enum ActionPlanPreviewCore {
    static let schema = "desire-action-plan/1"
    static let enforcedTools: Set<String> = [
        "scheduleWorkflow", "scheduleTask", "saveSkill", "remember",
    ]
    static let maxChanges = 24
    static let maxText = 240
    static let ticketTTL: TimeInterval = 120

    enum Failure: Error, Equatable, Sendable {
        case invalidArguments(String)
        case targetMissing(String)
        case planStale
        case ticketMissing
        case ticketConsumed
        case ticketExpired
        case toolMismatch
        case planLimit

        var code: String {
            switch self {
            case .invalidArguments: return "action-plan-invalid"
            case .targetMissing: return "action-plan-invalid"
            case .planStale: return "plan-stale"
            case .ticketMissing: return "ticket-missing"
            case .ticketConsumed: return "ticket-consumed"
            case .ticketExpired: return "ticket-expired"
            case .toolMismatch: return "tool-mismatch"
            case .planLimit: return "preview-limit"
            }
        }

        var message: String {
            switch self {
            case .invalidArguments(let detail): return detail.isEmpty ? "invalid arguments" : detail
            case .targetMissing(let detail): return detail.isEmpty ? "target missing" : detail
            case .planStale: return "state changed after preview"
            case .ticketMissing: return "approval ticket missing"
            case .ticketConsumed: return "approval ticket already used"
            case .ticketExpired: return "approval ticket expired"
            case .toolMismatch: return "approval ticket is for another tool call"
            case .planLimit: return "preview exceeds safe limits"
            }
        }
    }

    struct Change: Codable, Equatable, Sendable {
        var field: String
        var before: String?
        var after: String?
        var kind: String
        var sensitive: Bool = false
    }

    struct Preview: Codable, Equatable, Sendable {
        var schema: String = ActionPlanPreviewCore.schema
        var toolName: String
        var action: String
        var target: String
        var summary: String
        var changes: [Change]
        var warnings: [String]
        var basis: [String]
        var planHash: String
        var createdAt: Date

        private enum CodingKeys: String, CodingKey {
            case schema, toolName, action, target, summary, changes, warnings, basis, planHash, createdAt
        }

        init(schema: String = ActionPlanPreviewCore.schema, toolName: String, action: String,
             target: String, summary: String, changes: [Change], warnings: [String],
             basis: [String], planHash: String, createdAt: Date) {
            self.schema = schema
            self.toolName = toolName
            self.action = action
            self.target = target
            self.summary = summary
            self.changes = changes
            self.warnings = warnings
            self.basis = basis
            self.planHash = planHash
            self.createdAt = createdAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = (try? c.decodeIfPresent(String.self, forKey: .schema)) ?? ActionPlanPreviewCore.schema
            toolName = (try? c.decodeIfPresent(String.self, forKey: .toolName)) ?? ""
            action = (try? c.decodeIfPresent(String.self, forKey: .action)) ?? ""
            target = (try? c.decodeIfPresent(String.self, forKey: .target)) ?? ""
            summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
            changes = (try? c.decodeIfPresent([Change].self, forKey: .changes)) ?? []
            warnings = (try? c.decodeIfPresent([String].self, forKey: .warnings)) ?? []
            basis = (try? c.decodeIfPresent([String].self, forKey: .basis)) ?? []
            planHash = (try? c.decodeIfPresent(String.self, forKey: .planHash)) ?? ""
            createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        }
    }

    struct Snapshot: Codable, Equatable, Sendable {
        var preview: Preview
        var shownAt: Date

        private enum CodingKeys: String, CodingKey { case preview, shownAt }

        init(preview: Preview, shownAt: Date = Date()) {
            self.preview = preview
            self.shownAt = shownAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            preview = (try? c.decodeIfPresent(Preview.self, forKey: .preview)) ?? Preview(
                toolName: "", action: "", target: "", summary: "", changes: [],
                warnings: [], basis: [], planHash: "", createdAt: Date())
            shownAt = (try? c.decodeIfPresent(Date.self, forKey: .shownAt)) ?? Date()
        }
    }

    struct Ticket: Equatable, Sendable {
        var id: UUID
        var toolCallID: String
        var planHash: String
        var issuedAt: Date
        var expiresAt: Date
        var consumed: Bool
    }

    static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalJSON(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(object),
              let canonical = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: canonical, encoding: .utf8) else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    static func planHash(toolName: String, argumentsJSON: String, currentFingerprint: String) -> String {
        sha256Hex("\(schema)\n\(toolName)\n\(canonicalJSON(argumentsJSON))\n\(currentFingerprint)")
    }

    static func isSensitiveText(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        let patterns = [
            "password", "passwd", "token", "secret", "api_key", "api-key", "apikey",
            "authorization", "bearer ", "cookie", "credit card", "信用卡", "卡号", "密码", "密钥",
        ]
        return patterns.contains { lower.contains($0) }
    }

    static func redact(_ raw: String, maxLength: Int = 120) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isSensitiveText(trimmed) {
            return "•••• (hidden, \(trimmed.count) chars, sha \(sha256Hex(trimmed).prefix(8)))"
        }
        var text = trimmed
        if let regex = try? NSRegularExpression(
            pattern: #"(?i)(password|passwd|token|secret|api[_-]?key|authorization|bearer)\s*[:=]\s*[^\s,;]+"#) {
            let ns = text as NSString
            text = regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length),
                                                  withTemplate: "$1: ••••")
        }
        text = text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        if text.count > maxLength {
            text = String(text.prefix(maxLength)) + "…"
        }
        return text
    }

    static func preview(toolName: String, action: String, target: String, summary: String,
                        changes: [Change], warnings: [String], basis: [String],
                        argumentsJSON: String, currentFingerprint: String,
                        now: Date = Date()) -> Preview {
        let limited = Array(changes.prefix(maxChanges)).map { item -> Change in
            var copy = item
            if let b = copy.before { copy.before = String(b.prefix(maxText)) }
            if let a = copy.after { copy.after = String(a.prefix(maxText)) }
            return copy
        }
        let hash = planHash(toolName: toolName, argumentsJSON: argumentsJSON,
                            currentFingerprint: currentFingerprint)
        return Preview(toolName: toolName, action: action, target: String(target.prefix(120)),
                       summary: String(summary.prefix(120)), changes: limited,
                       warnings: Array(warnings.prefix(5)), basis: Array(basis.prefix(6)),
                       planHash: hash, createdAt: now)
    }

    static func issueTicket(toolCallID: String, planHash: String, now: Date = Date()) -> Ticket {
        Ticket(id: UUID(), toolCallID: toolCallID, planHash: planHash,
               issuedAt: now, expiresAt: now.addingTimeInterval(ticketTTL), consumed: false)
    }

    static func validateTicket(_ ticket: Ticket?, toolCallID: String, planHash: String,
                               now: Date = Date()) -> Failure? {
        guard let ticket else { return .ticketMissing }
        if ticket.consumed { return .ticketConsumed }
        if now > ticket.expiresAt { return .ticketExpired }
        if ticket.toolCallID != toolCallID { return .toolMismatch }
        if ticket.planHash != planHash { return .planStale }
        return nil
    }

    static func consumeTicket(_ ticket: inout Ticket, toolCallID: String, planHash: String,
                              now: Date = Date()) -> Failure? {
        if let failure = validateTicket(ticket, toolCallID: toolCallID, planHash: planHash, now: now) {
            return failure
        }
        ticket.consumed = true
        return nil
    }
}
