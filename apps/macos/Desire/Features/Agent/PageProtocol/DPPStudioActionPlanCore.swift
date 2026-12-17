import Foundation

/// DPP Studio 动作计划与本地试跑纯规则（v0.9.35 F-05，Foundation-only 进 harness）。
/// 只允许 effects=local 且全部步骤为静态 fill 的声明动作在 Studio 本地试填；
/// outbound/persist/danger/unknown 一律只给计划并显示需审批，绝不执行。
nonisolated enum DPPStudioActionPlanCore {
    enum EffectsClass: String, Codable, CaseIterable {
        case local, outbound, persist, danger, unknown

        var requiresApproval: Bool { self != .local }
    }

    enum TargetStatus: String, Codable {
        case visible
        case hidden
        case ambiguous
        case missing
        case invalid

        init(displayState: String) {
            switch displayState.lowercased() {
            case "visible": self = .visible
            case "hidden": self = .hidden
            case "ambiguous": self = .ambiguous
            case "missing": self = .missing
            default: self = .invalid
            }
        }
    }

    struct ActionInput: Equatable {
        var name: String
        var effects: String?
        var danger: Bool
        var run: String?

        init(name: String, effects: String? = nil, danger: Bool = false, run: String? = nil) {
            self.name = name
            self.effects = effects
            self.danger = danger
            self.run = run
        }
    }

    struct StepInfo: Equatable {
        var index: Int
        var action: String
        var selector: String
        var allowedInStudio: Bool
    }

    struct Plan: Equatable {
        var actionName: String
        var effectsClass: EffectsClass
        var steps: [StepInfo]
        var requiresApproval: Bool
        var canTrialInStudio: Bool
        var blockers: [String]
        var warnings: [String]
        var planHash: String

        var bridgeJSON: [String: Any] {
            [
                "actionName": actionName,
                "effectsClass": effectsClass.rawValue,
                "effects": effectsClass.rawValue,
                "requiresApproval": requiresApproval,
                "canTrialInStudio": canTrialInStudio,
                "steps": steps.map { step -> [String: Any] in
                    [
                        "index": step.index,
                        "action": step.action,
                        "selector": step.selector,
                        "allowedInStudio": step.allowedInStudio,
                    ]
                },
                "blockers": blockers,
                "warnings": warnings,
                "planHash": planHash,
            ]
        }
    }

    struct Receipt: Equatable {
        var planHash: String
        var actionName: String
        var host: String
        var pageURL: String
        var startedAt: Date
        var finishedAt: Date
        var filledSelectors: [String]
        var blockedCode: String?
        var ok: Bool

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "planHash": planHash,
                "actionName": actionName,
                "host": host,
                "pageURL": pageURL,
                "startedAt": startedAt.timeIntervalSince1970,
                "finishedAt": finishedAt.timeIntervalSince1970,
                "filledSelectors": filledSelectors,
            ]
            if let blockedCode { out["blockedCode"] = blockedCode }
            return out
        }
    }

    static let allowedSteps: Set<String> = ["fill"]

    static func classify(effects: String?, danger: Bool) -> EffectsClass {
        if danger { return .danger }
        switch (effects ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "local": return .local
        case "outbound": return .outbound
        case "persist": return .persist
        case "danger": return .danger
        default: return .unknown
        }
    }

    static func hostMatches(_ pageHost: String, adapterHosts: [String]) -> Bool {
        let host = pageHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty else { return false }
        let cleaned = adapterHosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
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

    private static func parseRun(_ raw: String?) -> (steps: [StepInfo], blockers: [String]) {
        guard let raw else {
            return ([], ["action-run-invalid"])
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let rows = object as? [Any], !rows.isEmpty else {
            return ([], ["action-run-invalid"])
        }
        var steps: [StepInfo] = []
        var blockers: [String] = []
        var seenSelectors = Set<String>()
        for (index, row) in rows.enumerated() {
            guard let dict = row as? [String: Any], dict.count == 1, let entry = dict.first else {
                blockers.append("action-run-invalid")
                continue
            }
            let action = entry.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let payload = entry.value
            if action == "fill" {
                guard let pair = payload as? [String: Any], pair.count == 1, let field = pair.first else {
                    blockers.append("action-run-invalid")
                    continue
                }
                let selector = field.key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !selector.isEmpty, !selector.contains("{"), !selector.contains("}") else {
                    blockers.append("action-run-invalid")
                    continue
                }
                let rawValue = field.value
                let value: String?
                if let text = rawValue as? String { value = text }
                else if rawValue is NSNumber { value = String(describing: rawValue) }
                else { value = nil }
                guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !value.contains("{"), !value.contains("}") else {
                    blockers.append("action-run-invalid")
                    continue
                }
                guard seenSelectors.insert(selector).inserted else {
                    blockers.append("action-run-invalid")
                    continue
                }
                steps.append(StepInfo(index: index + 1, action: action, selector: selector,
                                      allowedInStudio: true))
            } else {
                let selector = (payload as? String) ?? String(describing: payload).prefix(120).description
                let clean = selector.trimmingCharacters(in: .whitespacesAndNewlines)
                steps.append(StepInfo(index: index + 1, action: action,
                                      selector: String(clean.prefix(160)),
                                      allowedInStudio: false))
                blockers.append("step-not-allowed-in-studio")
            }
        }
        return (steps, Array(Set(blockers)).sorted())
    }

    static func plan(action: ActionInput?, host: String, pageURL: String,
                     adapterHosts: [String] = [], pageState: String = "ready",
                     targetStates: [String: TargetStatus]? = nil) -> Plan {
        let name = action?.name ?? ""
        let effectsClass = classify(effects: action?.effects, danger: action?.danger ?? false)
        let requiresApproval = action == nil ? true : effectsClass.requiresApproval
        guard let action else {
            return Plan(actionName: name, effectsClass: .unknown, steps: [],
                        requiresApproval: true, canTrialInStudio: false,
                        blockers: ["action-not-found"], warnings: [],
                        planHash: planHash(actionName: name, host: host, pageURL: pageURL,
                                           effects: nil, danger: false, run: nil))
        }
        let parsed = parseRun(action.run)
        var blockers = parsed.blockers
        let warnings: [String] = []
        if effectsClass == .unknown {
            blockers.append("effect-unknown")
        }
        if effectsClass.requiresApproval {
            blockers.append("effect-requires-approval")
        }
        if !hostMatches(host, adapterHosts: adapterHosts) {
            blockers.append("host-mismatch")
        }
        switch pageState.lowercased() {
        case "loading": blockers.append("page-loading")
        case "unsupported": blockers.append("page-unsupported")
        default: break
        }
        if effectsClass == .local {
            for step in parsed.steps where step.action == "fill" {
                if let targetStates {
                    switch targetStates[step.selector] ?? .missing {
                    case .visible: break
                    case .hidden: blockers.append("target-hidden")
                    case .ambiguous: blockers.append("target-ambiguous")
                    case .missing, .invalid: blockers.append("target-missing")
                    }
                } else {
                    blockers.append("target-missing")
                }
            }
        }
        let uniqueBlockers = Array(Set(blockers)).sorted()
        let allStepsFill = !parsed.steps.isEmpty
            && parsed.steps.allSatisfy { $0.allowedInStudio && $0.action == "fill" }
        let canTrial = effectsClass == .local && !requiresApproval
            && allStepsFill && uniqueBlockers.isEmpty
        let hash = planHash(actionName: action.name, host: host, pageURL: pageURL,
                            effects: action.effects, danger: action.danger, run: action.run)
        return Plan(actionName: action.name, effectsClass: effectsClass, steps: parsed.steps,
                    requiresApproval: requiresApproval, canTrialInStudio: canTrial,
                    blockers: uniqueBlockers, warnings: warnings, planHash: hash)
    }

    /// 仅返回完整静态 fill 步骤的 selector/value（用于本地试跑；不含其他动作）。
    static func fillPairs(action: ActionInput) -> [(selector: String, value: String)]? {
        let parsed = parseRun(action.run)
        guard parsed.blockers.isEmpty, !parsed.steps.isEmpty,
              parsed.steps.allSatisfy({ $0.action == "fill" && $0.allowedInStudio }) else {
            return nil
        }
        guard let raw = action.run, let data = raw.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [Any] else {
            return nil
        }
        var out: [(String, String)] = []
        for row in rows {
            guard let dict = row as? [String: Any], dict.count == 1,
                  let entry = dict.first, entry.key.lowercased() == "fill",
                  let pair = entry.value as? [String: Any], pair.count == 1,
                  let field = pair.first else { return nil }
            let selector = field.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value: String
            if let text = field.value as? String { value = text }
            else if field.value is NSNumber { value = String(describing: field.value) }
            else { return nil }
            guard !selector.isEmpty, !selector.contains("{"), !selector.contains("}"),
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !value.contains("{"), !value.contains("}") else { return nil }
            out.append((selector, value))
        }
        return out
    }

    static func planHash(actionName: String, host: String, pageURL: String,
                         effects: String?, danger: Bool, run: String?) -> String {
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
}
