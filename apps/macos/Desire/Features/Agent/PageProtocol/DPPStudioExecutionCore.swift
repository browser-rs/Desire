import Foundation

/// DPP Studio 受控本地执行（v0.9.36 F-07，Foundation-only 进 harness）。
///
/// 第二阶段只允许 `effects=local`、非 danger 的 `fill/select/click` 静态步骤；
/// 一次性票据绑定 action/planHash/host/pageURL，120 秒过期、单次消费；
/// outbound/persist/danger/unknown 与 navigate/open/mcp/upload/pressKey/submit click
/// 一律阻断。回执永远不含 fill/select 的值。
nonisolated enum DPPStudioExecutionCore {
    enum Op: String, Codable, Equatable {
        case fill, select, click
    }

    enum TargetState: String, Equatable {
        case visible, hidden, ambiguous, missing, disabled, invalid

        init(displayState: String) {
            switch displayState.lowercased() {
            case "visible": self = .visible
            case "hidden": self = .hidden
            case "ambiguous": self = .ambiguous
            case "missing": self = .missing
            case "disabled": self = .disabled
            default: self = .invalid
            }
        }
    }

    struct Step: Equatable {
        var index: Int
        var op: Op
        var selector: String
        /// fill/select 的静态值；只内存使用，绝不进入 bridgeJSON/回执。
        var value: String?

        var bridgeJSON: [String: Any] {
            [
                "index": index, "op": op.rawValue, "selector": selector,
                "valueHidden": op != .click,
            ]
        }

        var digestLine: String {
            "\(index)|\(op.rawValue)|\(selector)|\(op == .click ? "" : "hidden")"
        }
    }

    struct Plan: Equatable {
        var actionName: String
        var effectsClass: String
        var host: String
        var pageURL: String
        var steps: [Step]
        var blockers: [String]
        var warnings: [String]
        var planHash: String

        var canApprove: Bool { blockers.isEmpty && !steps.isEmpty }

        var bridgeJSON: [String: Any] {
            [
                "actionName": actionName,
                "effectsClass": effectsClass,
                "host": host,
                "pageURL": pageURL,
                "steps": steps.map(\.bridgeJSON),
                "blockers": blockers,
                "warnings": warnings,
                "planHash": planHash,
                "canApprove": canApprove,
                "requiresApproval": true,
            ]
        }
    }

    struct Ticket: Equatable {
        var id: UUID
        var actionName: String
        var host: String
        var pageURL: String
        var planHash: String
        var issuedAt: Date
        var expiresAt: Date
        var consumed: Bool

        var bridgeJSON: [String: Any] {
            [
                "id": id.uuidString, "actionName": actionName,
                "host": host, "pageURL": pageURL, "planHash": planHash,
                "issuedAt": issuedAt.timeIntervalSince1970,
                "expiresAt": expiresAt.timeIntervalSince1970,
                "consumed": consumed, "oneTime": true,
            ]
        }
    }

    struct StepResult: Equatable {
        var index: Int
        var op: String
        var selector: String
        var status: String
        var code: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "index": index, "op": op, "selector": selector, "status": status,
            ]
            if let code { out["code"] = code }
            return out
        }
    }

    struct Receipt: Equatable {
        var actionName: String
        var host: String
        var pageURL: String
        var planHash: String
        var ticketID: UUID?
        var startedAt: Date
        var finishedAt: Date
        var steps: [StepResult]
        var postcondition: String
        var code: String?
        var ok: Bool

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok, "actionName": actionName, "host": host,
                "pageURL": pageURL, "planHash": planHash,
                "startedAt": startedAt.timeIntervalSince1970,
                "finishedAt": finishedAt.timeIntervalSince1970,
                "steps": steps.map(\.bridgeJSON),
                "postcondition": postcondition,
                "platformVerified": false,
            ]
            if let ticketID { out["ticketID"] = ticketID.uuidString }
            if let code { out["code"] = code; out["error"] = "Error: \(code)" }
            return out
        }
    }

    static let ticketTTL: TimeInterval = 120
    static let maxSteps = 20

    static func classify(effects: String?, danger: Bool) -> String {
        if danger { return "danger" }
        switch (effects ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "local": return "local"
        case "outbound": return "outbound"
        case "persist": return "persist"
        case "danger": return "danger"
        default: return "unknown"
        }
    }

    static func hostMatches(_ pageHost: String, adapterHosts: [String]) -> Bool {
        let host = pageHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty else { return false }
        let cleaned = adapterHosts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        if cleaned.isEmpty { return true }
        return cleaned.contains { pattern in
            if pattern.hasPrefix("*.") {
                let suffix = String(pattern.dropFirst(1))
                return host.hasSuffix(suffix) && host.count > suffix.count
            }
            return host == pattern || host.hasSuffix("." + pattern)
        }
    }

    static func isRiskyClickSelector(_ selector: String) -> Bool {
        let lower = selector.lowercased()
        let compact = lower.replacingOccurrences(of: " ", with: "")
        if compact.contains("submit") || lower.contains("type=submit")
            || lower.contains("type='submit'") || lower.contains("type=\"submit\"")
            || lower.contains(":submit") || lower.contains("formsubmit") {
            return true
        }
        return false
    }

    private static func trimUnsafe(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("{"), !value.contains("}") else { return nil }
        return value
    }

    static func parseSteps(run: String?) -> (steps: [Step], blockers: [String], warnings: [String]) {
        guard let run, !run.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = run.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [Any],
              !rows.isEmpty else {
            return ([], ["action-run-invalid"], [])
        }
        var steps: [Step] = []
        var blockers: [String] = []
        let warnings: [String] = []
        if rows.count > maxSteps { blockers.append("step-limit-exceeded") }
        for (offset, row) in rows.enumerated() {
            guard let dict = row as? [String: Any], dict.count == 1, let entry = dict.first else {
                blockers.append("action-run-invalid")
                continue
            }
            let opRaw = entry.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let payload = entry.value
            switch opRaw {
            case "fill", "select":
                var rawValue: Any?
                if let pair = payload as? [String: Any], pair.count == 1, let field = pair.first {
                    rawValue = field.value
                }
                let stringValue: String?
                if let text = rawValue as? String { stringValue = text }
                else if let number = rawValue as? NSNumber { stringValue = String(describing: number) }
                else { stringValue = nil }
                guard let pair = payload as? [String: Any], pair.count == 1, let field = pair.first,
                      let selector = trimUnsafe(field.key),
                      let value = stringValue.flatMap(trimUnsafe) else {
                    blockers.append("step-invalid")
                    continue
                }
                steps.append(Step(index: offset + 1, op: opRaw == "fill" ? .fill : .select,
                                  selector: selector, value: value))
            case "click":
                guard let selector = trimUnsafe(payload as? String ?? "") else {
                    blockers.append("step-invalid")
                    continue
                }
                if isRiskyClickSelector(selector) {
                    blockers.append("step-risk-floor")
                }
                steps.append(Step(index: offset + 1, op: .click, selector: selector, value: nil))
            case "navigate", "open", "mcp", "upload", "presskey":
                blockers.append("step-risk-floor")
            default:
                blockers.append("step-not-allowed")
            }
        }
        if blockers.isEmpty {
            let fillSelectors = steps.filter { $0.op != .click }.map(\.selector)
            if Set(fillSelectors).count != fillSelectors.count {
                blockers.append("step-invalid")
            }
        }
        return (steps, Array(Set(blockers)).sorted(), Array(Set(warnings)).sorted())
    }

    static func plan(actionName: String, effects: String?, danger: Bool, run: String?,
                     host: String, pageURL: String, adapterHosts: [String] = [],
                     pageState: String = "ready",
                     targetStates: [String: TargetState]? = nil) -> Plan {
        var blockers: [String] = []
        let effectsClass = classify(effects: effects, danger: danger)
        let parsed = parseSteps(run: run)
        blockers.append(contentsOf: parsed.blockers)
        switch effectsClass {
        case "local": break
        case "unknown": blockers.append("effect-unknown")
        default: blockers.append("effect-requires-approval")
        }
        if !hostMatches(host, adapterHosts: adapterHosts) {
            blockers.append("host-mismatch")
        }
        switch pageState.lowercased() {
        case "loading": blockers.append("page-loading")
        case "unsupported": blockers.append("page-unsupported")
        default: break
        }
        if effectsClass == "local" {
            for step in parsed.steps {
                guard let states = targetStates else {
                    blockers.append(step.op == .click ? "target-missing" : "target-missing")
                    continue
                }
                switch states[step.selector] ?? .missing {
                case .visible: break
                case .hidden: blockers.append("target-hidden")
                case .ambiguous: blockers.append("target-ambiguous")
                case .missing, .invalid: blockers.append("target-missing")
                case .disabled: blockers.append("target-disabled")
                }
            }
        }
        // Page state errors keep highest priority for deterministic callers.
        var unique: [String] = []
        for code in Array(Set(blockers)).sorted() {
            if code == "page-unsupported" { unique.insert(code, at: 0) }
            else if code == "page-loading" { unique.insert(code, at: min(unique.count, unique.first == "page-unsupported" ? 1 : 0)) }
            else { unique.append(code) }
        }
        let hash = planHash(actionName: actionName, effects: effects, danger: danger,
                            run: run, host: host, pageURL: pageURL)
        return Plan(actionName: actionName, effectsClass: effectsClass,
                    host: host, pageURL: pageURL, steps: parsed.steps,
                    blockers: unique, warnings: parsed.warnings, planHash: hash)
    }

    static func planHash(actionName: String, effects: String?, danger: Bool,
                         run: String?, host: String, pageURL: String) -> String {
        let parts = [actionName, effects ?? "", danger ? "1" : "0", run ?? "",
                     host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                     pageURL.trimmingCharacters(in: .whitespacesAndNewlines)]
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in parts.joined(separator: "\u{1F}").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }

    static func issueTicket(plan: Plan, actionName: String, host: String, pageURL: String,
                            now: Date = Date()) -> Ticket? {
        guard plan.canApprove, plan.actionName == actionName,
              plan.host.lowercased() == host.lowercased(),
              plan.pageURL == pageURL else { return nil }
        return Ticket(id: UUID(), actionName: actionName, host: host,
                      pageURL: pageURL, planHash: plan.planHash,
                      issuedAt: now, expiresAt: now.addingTimeInterval(ticketTTL),
                      consumed: false)
    }

    static func validateTicket(_ ticket: Ticket?, actionName: String, host: String,
                               pageURL: String, currentPlanHash: String,
                               now: Date = Date()) -> String? {
        guard let ticket else { return "ticket-missing" }
        if ticket.consumed { return "ticket-consumed" }
        if now > ticket.expiresAt { return "ticket-expired" }
        if ticket.actionName != actionName { return "ticket-mismatch" }
        if ticket.host.lowercased() != host.lowercased() { return "ticket-mismatch" }
        if ticket.pageURL != pageURL { return "page-changed" }
        if ticket.planHash != currentPlanHash { return "plan-stale" }
        return nil
    }

    static func executionAllowed(_ plan: Plan, ticket: Ticket?, currentHost: String,
                                 currentURL: String, now: Date = Date()) -> String? {
        if plan.blockers.contains("page-unsupported") { return "page-unsupported" }
        if plan.blockers.contains("page-loading") { return "page-loading" }
        if plan.blockers.contains("effect-requires-approval") { return "effect-requires-approval" }
        if plan.blockers.contains("effect-unknown") { return "effect-unknown" }
        if plan.blockers.contains("host-mismatch") { return "host-mismatch" }
        if let ticketError = validateTicket(ticket, actionName: plan.actionName,
                                            host: plan.host, pageURL: plan.pageURL,
                                            currentPlanHash: plan.planHash, now: now) {
            return ticketError
        }
        if currentHost.lowercased() != plan.host.lowercased() { return "page-changed" }
        if currentURL != plan.pageURL { return "page-changed" }
        if let first = plan.blockers.first { return first }
        return nil
    }
}
