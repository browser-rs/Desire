import Foundation

/// DPP Studio 只读校验与目标预览的纯逻辑核心（v0.9.34 F-04，Foundation-only）。
/// 不读存储、不访问网络、不执行任何页面动作；校验规则复用既有
/// `DPPAdapterAuthoring`/`DPPOpsContract`/`PageActionPreviewCore` 的语义。
nonisolated enum DPPStudioValidationCore {
    enum Severity: String, Codable, CaseIterable, Sendable {
        case error, warning, info
    }

    struct Diagnostic: Codable, Equatable, Sendable {
        var severity: Severity
        var code: String
        var path: String
        var message: String

        var bridgeJSON: [String: Any] {
            ["severity": severity.rawValue, "code": code, "path": path, "message": message]
        }
    }

    struct ActionPlan: Codable, Equatable, Sendable {
        struct Step: Codable, Equatable, Sendable {
            var index: Int
            var action: String
            var target: String
            var value: String?
            var note: String?
        }

        var name: String
        var effects: String?
        var danger: Bool
        var steps: [Step]

        var bridgeJSON: [String: Any] {
            [
                "name": name,
                "effects": effects ?? NSNull(),
                "danger": danger,
                "steps": steps.map { step -> [String: Any] in
                    var item: [String: Any] = [
                        "index": step.index, "action": step.action, "target": step.target,
                    ]
                    if let value = step.value { item["value"] = value }
                    if let note = step.note { item["note"] = note }
                    return item
                },
            ]
        }
    }

    /// Action 参数契约预检结果（v0.9.46 F-18）：只在 validate 显式带 preflightAction
    /// 时产出，旧调用/旧测试的响应键不变。
    struct ActionPreflight: Equatable, Sendable {
        var action: String
        var valid: Bool
        var code: String?
        var message: String?
        var missing: [String]
        var invalid: [String]
        var normalizedArgCount: Int

        var bridgeJSON: [String: Any] {
            var json: [String: Any] = [
                "action": action,
                "valid": valid,
                "missing": missing,
                "invalid": invalid,
                "normalizedArgCount": normalizedArgCount,
            ]
            if let code { json["code"] = code }
            if let message { json["message"] = message }
            return json
        }
    }

    struct Report: Equatable, Sendable {
        var diagnostics: [Diagnostic] = []
        var actionPlans: [ActionPlan] = []
        var actionPreflight: ActionPreflight? = nil

        var errorsCount: Int { diagnostics.filter { $0.severity == .error }.count }
        var warningsCount: Int { diagnostics.filter { $0.severity == .warning }.count }
        var valid: Bool { errorsCount == 0 }

        var bridgeJSON: [String: Any] {
            var json: [String: Any] = [
                "valid": valid,
                "errors": errorsCount,
                "warnings": warningsCount,
                "diagnostics": diagnostics.map(\.bridgeJSON),
                "actionPlans": actionPlans.map(\.bridgeJSON),
            ]
            if let actionPreflight {
                json["actionPreflight"] = actionPreflight.bridgeJSON
            }
            return json
        }
    }

    // MARK: - 校验

    /// 纯校验：所有输入都是已读出的协议/表单/下载规则结果。
    /// `rawJSONError` 非 nil 表示协议文本解不开（仍可返回一条可定位诊断）。
    static func validate(protocol proto: DesireProtocol?,
                         rawJSONError: String? = nil,
                         name: String,
                         hosts: [String],
                         pathPrefixes: [String],
                         downloadErrors: [String] = [],
                         downloadWarnings: [String] = [],
                         includeDecodeWarnings: Bool = true,
                         preflightAction: String? = nil,
                         preflightArgs: [String: Any]? = nil) -> Report {
        var report = Report()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            report.diagnostics.append(Diagnostic(
                severity: .error, code: "adapter-name-empty", path: "adapter.name",
                message: String(localized: "Adapter name is required.")))
        } else if trimmedName.contains("/") {
            report.diagnostics.append(Diagnostic(
                severity: .error, code: "adapter-name-invalid", path: "adapter.name",
                message: String(localized: "Adapter name cannot contain /.")))
        }
        if hosts.filter({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }).isEmpty {
            report.diagnostics.append(Diagnostic(
                severity: .error, code: "adapter-host-invalid", path: "adapter.hosts",
                message: String(localized: "At least one host is required.")))
        }
        for (index, prefix) in pathPrefixes.enumerated()
        where !prefix.hasPrefix("/") {
            report.diagnostics.append(Diagnostic(
                severity: .error, code: "path-prefix-invalid",
                path: "adapter.pathPrefixes[\(index)]",
                message: String(localized: "Path prefix must start with /: \(prefix)")))
        }
        for (index, error) in downloadErrors.enumerated() {
            report.diagnostics.append(Diagnostic(
                severity: .error, code: "download-rule-invalid",
                path: "adapter.download.errors[\(index)]", message: error))
        }
        for (index, warning) in downloadWarnings.enumerated() {
            report.diagnostics.append(Diagnostic(
                severity: .warning, code: "download-rule-warning",
                path: "adapter.download.warnings[\(index)]", message: warning))
        }

        guard let proto else {
            let message = rawJSONError ?? String(localized: "Protocol JSON is invalid.")
            report.diagnostics.append(Diagnostic(
                severity: .error, code: "protocol-unreadable", path: "protocol",
                message: message))
            report.diagnostics = canonical(report.diagnostics)
            if let preflightAction {
                report.actionPreflight = ActionPreflight(
                    action: preflightAction, valid: false, code: "no-protocol",
                    message: "No readable protocol", missing: [], invalid: [],
                    normalizedArgCount: 0)
            }
            return report
        }

        if includeDecodeWarnings {
            for (index, warning) in proto.warnings.enumerated() {
                guard !warning.hasPrefix("adapter:") else { continue }
                report.diagnostics.append(Diagnostic(
                    severity: .warning, code: "decode-warning",
                    path: "protocol.warnings[\(index)]", message: warning))
            }
        }

        // 通用视图/字段/信号检查（非 ops 也覆盖；ops 的同类错误由这里统一产出）。
        if proto.views.isEmpty {
            report.diagnostics.append(Diagnostic(
                severity: .warning, code: "no-views", path: "views",
                message: String(localized: "No views are declared.")))
        }
        for name in proto.views.keys.sorted() {
            guard let view = proto.views[name] else { continue }
            if view.item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.diagnostics.append(Diagnostic(
                    severity: .error, code: "view-item-empty", path: "views.\(name).item",
                    message: String(localized: "View item selector is empty.")))
            }
            if view.fields.isEmpty {
                report.diagnostics.append(Diagnostic(
                    severity: .error, code: "view-fields-empty", path: "views.\(name).fields",
                    message: String(localized: "View fields are empty.")))
            }
            for field in view.fields.keys.sorted() {
                guard let spec = view.fields[field] else { continue }
                let selector = selectorPart(of: spec.expression)
                if selector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // `@attr` 这种只取属性的表达式是合法的（相对 item），不算空选择器。
                    if !spec.expression.hasPrefix("@") {
                        report.diagnostics.append(Diagnostic(
                            severity: .error, code: "field-selector-empty",
                            path: "views.\(name).fields.\(field)",
                            message: String(localized: "Field selector is empty.")))
                    }
                }
            }
        }
        for name in proto.signals.keys.sorted() {
            if let selector = proto.signals[name] {
                if selector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    report.diagnostics.append(Diagnostic(
                        severity: .error, code: "signal-selector-empty",
                        path: "signals.\(name)",
                        message: String(localized: "Signal selector is empty.")))
                } else if isPlaceholder(selector) {
                    report.diagnostics.append(Diagnostic(
                        severity: .warning, code: "signal-placeholder",
                        path: "signals.\(name)",
                        message: String(localized: "Signal selector still uses a placeholder.")))
                }
            }
        }
        var seenActions = Set<String>()
        for action in proto.actions {
            let actionName = action.name
            if actionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.diagnostics.append(Diagnostic(
                    severity: .error, code: "action-name-empty", path: "actions",
                    message: String(localized: "Action name is empty.")))
            } else if !seenActions.insert(actionName).inserted {
                report.diagnostics.append(Diagnostic(
                    severity: .error, code: "action-name-duplicate",
                    path: "actions.\(actionName)",
                    message: String(localized: "Duplicate action name '\(actionName)'.")))
            }
            if let raw = action.run {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    report.diagnostics.append(Diagnostic(
                        severity: .error, code: "action-run-empty",
                        path: "actions.\(actionName).run",
                        message: String(localized: "Action run steps are empty.")))
                } else if let data = trimmed.data(using: .utf8),
                          let object = try? JSONSerialization.jsonObject(
                            with: data, options: [.fragmentsAllowed]) {
                    if let steps = object as? [Any] {
                        let rows = PageActionPreviewCore.preview(steps: steps)
                        if steps.isEmpty {
                            report.diagnostics.append(Diagnostic(
                                severity: .error, code: "action-run-empty",
                                path: "actions.\(actionName).run",
                                message: String(localized: "Action run steps are empty.")))
                        }
                        for row in rows where row.note == "Unknown step"
                            || row.note == "Malformed step" {
                            report.diagnostics.append(Diagnostic(
                                severity: .error, code: "step-plan-invalid",
                                path: "actions.\(actionName).run[\(row.index)]",
                                message: String(localized: "Malformed or unknown step: \(row.action)")))
                        }
                        report.actionPlans.append(ActionPlan(
                            name: actionName, effects: action.effects,
                            danger: action.danger == true,
                            steps: rows.map {
                                ActionPlan.Step(index: $0.index, action: $0.action,
                                                target: $0.target, value: $0.value,
                                                note: $0.note)
                            }))
                    } else {
                        report.diagnostics.append(Diagnostic(
                            severity: .error, code: "action-run-not-array",
                            path: "actions.\(actionName).run",
                            message: String(localized: "Action run must be a JSON array of steps.")))
                    }
                } else {
                    report.diagnostics.append(Diagnostic(
                        severity: .error, code: "action-run-not-array",
                        path: "actions.\(actionName).run",
                        message: String(localized: "Action run is not valid JSON.")))
                }
            }
            if let precondition = action.precondition,
               precondition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.diagnostics.append(Diagnostic(
                    severity: .error, code: "action-precondition-empty",
                    path: "actions.\(actionName).precondition",
                    message: String(localized: "Action precondition selector is empty.")))
            } else if let precondition = action.precondition, isPlaceholder(precondition) {
                report.diagnostics.append(Diagnostic(
                    severity: .warning, code: "action-precondition-placeholder",
                    path: "actions.\(actionName).precondition",
                    message: String(localized: "Action precondition still uses a placeholder.")))
            }
        }

        // ops/1 既有契约：映射到稳定 code/path；重复的通用错误不重复产出。
        let ops = DPPOpsContract.report(for: proto)
        for message in ops.errors {
            guard let mapped = mapOpsError(message) else { continue }
            report.diagnostics.append(mapped)
        }
        for message in ops.warnings {
            if let mapped = mapOpsWarning(message) {
                report.diagnostics.append(mapped)
            }
        }

        report.diagnostics = canonical(report.diagnostics)
        report.actionPlans.sort { $0.name < $1.name }
        if let preflightAction {
            let match = proto.actions.first(where: { $0.name == preflightAction })
            switch DPPActionArgumentCore.validate(
                action: match, actionName: preflightAction,
                args: preflightArgs ?? [:],
                availableActions: proto.actions.map(\.name)) {
            case .success(let normalized):
                report.actionPreflight = ActionPreflight(
                    action: preflightAction, valid: true, code: nil, message: nil,
                    missing: [], invalid: [],
                    normalizedArgCount: normalized.count)
            case .failure(let issue):
                report.actionPreflight = ActionPreflight(
                    action: preflightAction, valid: false,
                    code: issue.code.rawValue, message: issue.message,
                    missing: issue.missing, invalid: issue.invalid,
                    normalizedArgCount: 0)
            }
        }
        return report
    }

    private static func selectorPart(of expression: String) -> String {
        expression.split(separator: ",", omittingEmptySubsequences: false).first
            .map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func isPlaceholder(_ selector: String) -> Bool {
        let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.contains("REPLACE_ME") || trimmed.range(of: "placeholder", options: .caseInsensitive) != nil
    }

    private static func canonical(_ diagnostics: [Diagnostic]) -> [Diagnostic] {
        let rank: [Severity: Int] = [.error: 0, .warning: 1, .info: 2]
        var seen = Set<String>()
        var unique: [Diagnostic] = []
        for diagnostic in diagnostics {
            let key = "\(diagnostic.path)|\(diagnostic.code)"
            if seen.insert(key).inserted { unique.append(diagnostic) }
        }
        return unique.sorted { lhs, rhs in
            let lr = rank[lhs.severity] ?? 9
            let rr = rank[rhs.severity] ?? 9
            if lr != rr { return lr < rr }
            if lhs.path != rhs.path { return lhs.path < rhs.path }
            if lhs.code != rhs.code { return lhs.code < rhs.code }
            return lhs.message < rhs.message
        }
    }

    private static func mapOpsError(_ message: String) -> Diagnostic? {
        // 通用检查已覆盖的几类，跳过避免同一问题冲突 code。
        if message.hasSuffix(".item is empty") || message.hasSuffix(".fields is empty") { return nil }
        if message.hasPrefix("duplicate action name") { return nil }
        if message.contains(".run is missing or not a non-empty JSON step array") {
            let name = message.split(separator: ".").first.map(String.init) ?? "action"
            return Diagnostic(severity: .error, code: "ops-action-run-invalid",
                              path: "actions.\(name).run", message: message)
        }
        if message.hasPrefix("opsCompose must use effects=local") {
            return Diagnostic(severity: .error, code: "ops-compose-effect",
                              path: "actions.opsCompose.effects", message: message)
        }
        if message.hasPrefix("opsCompose must not be marked danger") {
            return Diagnostic(severity: .error, code: "ops-compose-danger",
                              path: "actions.opsCompose.danger", message: message)
        }
        if message.hasPrefix("opsPublish must use effects=") {
            return Diagnostic(severity: .error, code: "ops-publish-effect",
                              path: "actions.opsPublish.effects", message: message)
        }
        if message.hasPrefix("opsReply must use effects=") {
            return Diagnostic(severity: .error, code: "ops-reply-effect",
                              path: "actions.opsReply.effects", message: message)
        }
        if message.hasPrefix("signal ") && message.contains("empty"),
           let name = message.split(separator: " ").dropFirst().first {
            return Diagnostic(severity: .error, code: "signal-selector-empty",
                              path: "signals.\(name)", message: message)
        }
        if message.hasPrefix("name ") || message.hasPrefix("host") || message.hasPrefix("pathPrefix") {
            return nil
        }
        return Diagnostic(severity: .error, code: "ops-contract-error",
                          path: "protocol.ops", message: message)
    }

    private static func mapOpsWarning(_ message: String) -> Diagnostic? {
        if message.hasPrefix("signal ") && message.contains("placeholder"),
           let name = message.split(separator: " ").dropFirst().first {
            return Diagnostic(severity: .warning, code: "signal-placeholder",
                              path: "signals.\(name)", message: message)
        }
        if message.hasPrefix("name ") || message.hasPrefix("host") { return nil }
        if message.contains("placeholder selector") {
            let parts = message.split(separator: " ")
            let target = parts.first.map(String.init) ?? "protocol"
            return Diagnostic(severity: .warning, code: "ops-placeholder",
                              path: target == "profile" ? "protocol" : "protocol.\(target)",
                              message: message)
        }
        return Diagnostic(severity: .warning, code: "ops-contract-warning",
                          path: "protocol.ops", message: message)
    }

    // MARK: - 目标选择器提取

    enum TargetRole: String, Codable, CaseIterable, Sendable {
        case viewItem = "view-item"
        case field
        case precondition
        case signal
        case actionStep = "action-step"
        case contentMain = "content-main"
        case section
        case explicit
    }

    struct SelectorRef: Equatable, Sendable {
        var path: String
        var role: TargetRole
        var selector: String
    }

    static let maxSelectors = 64
    static let maxSelectorLength = 512
    static let maxTargetRows = 256
    static let maxExplicitSelectors = 64

    /// 从协议确定性提取待预览选择器：views → fields → signals → actions
    /// （precondition/run/undo → success）。同一 path+selector 去重。
    static func selectors(in proto: DesireProtocol) -> [SelectorRef] {
        var refs: [SelectorRef] = []
        func add(_ path: String, _ role: TargetRole, _ raw: String) {
            let selector = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !selector.isEmpty else { return }
            if isPlaceholder(selector) { return }
            refs.append(SelectorRef(path: path, role: role, selector: selector))
        }
        if let main = proto.contentMain { add("contentMain", .contentMain, main) }
        for key in proto.sections.keys.sorted() {
            if let selector = proto.sections[key] { add("sections.\(key)", .section, selector) }
        }
        for name in proto.views.keys.sorted() {
            guard let view = proto.views[name] else { continue }
            add("views.\(name).item", .viewItem, view.item)
            for field in view.fields.keys.sorted() {
                guard let spec = view.fields[field] else { continue }
                let candidates = spec.expression.split(separator: ",", omittingEmptySubsequences: false)
                for (index, raw) in candidates.enumerated() {
                    let candidate = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                    let selector = DesireProtocol.ProtocolView.splitFieldExpression(candidate).selector
                    let suffix = candidates.count > 1 ? "#\(index + 1)" : ""
                    add("views.\(name).fields.\(field)\(suffix)", .field, selector)
                }
            }
            if let empty = view.empty { add("views.\(name).empty", .viewItem, empty) }
        }
        for name in proto.signals.keys.sorted() {
            if let selector = proto.signals[name] { add("signals.\(name)", .signal, selector) }
        }
        for action in proto.actions {
            if let precondition = action.precondition {
                add("actions.\(action.name).precondition", .precondition, precondition)
            }
            if let success = action.success {
                add("actions.\(action.name).success", .signal, success)
            }
            for (field, raw) in [("run", action.run), ("undo", action.undo)] {
                guard let raw, let data = raw.data(using: .utf8),
                      let steps = try? JSONSerialization.jsonObject(with: data) as? [Any] else { continue }
                for (index, item) in steps.enumerated() {
                    guard let dict = item as? [String: Any], dict.count == 1,
                          let entry = dict.first else { continue }
                    let op = entry.key.lowercased()
                    if ["fill", "select", "upload"].contains(op),
                       let pair = entry.value as? [String: Any], pair.count == 1,
                       let selector = pair.keys.first {
                        add("actions.\(action.name).\(field)[\(index + 1)]", .actionStep, selector)
                    } else if ["click", "hover", "waitfor"].contains(op),
                              let selector = entry.value as? String {
                        add("actions.\(action.name).\(field)[\(index + 1)]", .actionStep, selector)
                    }
                }
            }
        }
        var seen = Set<String>()
        return refs.filter { seen.insert("\($0.path)|\($0.selector)").inserted }
    }

    /// 显式 selectors 调试输入校验（数量/长度/控制字符/空白）。
    static func normalizeExplicitSelectors(_ raw: [String]) -> (refs: [SelectorRef], error: String?) {
        if raw.count > maxExplicitSelectors {
            return ([], String(localized: "Too many selectors (maximum \(maxExplicitSelectors))."))
        }
        var refs: [SelectorRef] = []
        for (index, value) in raw.enumerated() {
            let selector = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if selector.isEmpty {
                return ([], String(localized: "Selector \(index + 1) is empty."))
            }
            if selector.count > maxSelectorLength {
                return ([], String(localized: "Selector \(index + 1) is too long."))
            }
            if selector.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) {
                return ([], String(localized: "Selector \(index + 1) contains control characters."))
            }
            refs.append(SelectorRef(path: "selectors[\(index)]", role: .explicit,
                                    selector: selector))
        }
        return (refs, nil)
    }

    // MARK: - 目标结果真值

    enum TargetStatus: String, Codable, Sendable { case missing, found, invalid }
    enum Visibility: String, Codable, Sendable { case visible, hidden }
    enum DisplayState: String, Codable, Sendable {
        case invalid, missing, ambiguous, visible, hidden
    }

    struct Rect: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    struct TargetResult: Equatable, Sendable {
        var path: String
        var role: TargetRole
        var selector: String
        var status: TargetStatus
        var visibility: Visibility?
        var count: Int
        var visibleCount: Int
        var rect: Rect?
        var error: String?

        var displayState: DisplayState {
            if status == .invalid { return .invalid }
            if count == 0 { return .missing }
            if count > 1 { return .ambiguous }
            if visibleCount > 0 { return .visible }
            return .hidden
        }

        var bridgeJSON: [String: Any] {
            var json: [String: Any] = [
                "path": path, "role": role.rawValue, "selector": selector,
                "status": status.rawValue, "state": displayState.rawValue,
                "count": count, "visibleCount": visibleCount,
            ]
            if let visibility { json["visibility"] = visibility.rawValue }
            if let rect {
                json["rect"] = ["x": rect.x, "y": rect.y,
                                "width": rect.width, "height": rect.height]
            }
            if let error { json["error"] = error }
            return json
        }
    }

    /// 由页面查询结果（count/visibleCount/error）派生稳定目标行。
    static func targetResult(ref: SelectorRef, count: Int?, visibleCount: Int?,
                             rect: Rect?, error: String?) -> TargetResult {
        if let error, !error.isEmpty {
            return TargetResult(path: ref.path, role: ref.role, selector: ref.selector,
                                status: .invalid, visibility: nil, count: 0,
                                visibleCount: 0, rect: nil, error: error)
        }
        let total = max(0, count ?? 0)
        let visible = min(total, max(0, visibleCount ?? 0))
        return TargetResult(
            path: ref.path, role: ref.role, selector: ref.selector,
            status: total > 0 ? .found : .missing,
            visibility: total > 0 ? (visible > 0 ? .visible : .hidden) : nil,
            count: total, visibleCount: visible,
            rect: total > 0 ? rect : nil, error: nil)
    }

    /// 用于 E2E/调试的稳定预览 JSON（不含页面正文/HTML/URL 查询）。
    static func previewJSON(hostMatched: Bool, pathMatched: Bool,
                            pageState: String, protocolValid: Bool,
                            targets: [TargetResult], truncated: Bool) -> [String: Any] {
        [
            "hostMatched": hostMatched,
            "pathMatched": pathMatched,
            "pageState": pageState,
            "protocolValid": protocolValid,
            "targets": targets.prefix(maxTargetRows).map(\.bridgeJSON),
            "truncated": truncated || targets.count > maxTargetRows,
        ]
    }

    // MARK: - 指纹

    /// Studio 的“已验证”指纹：协议 canonical JSON + hosts + pathPrefixes。
    /// 任一改变都使旧 verifiedAt 失效（保存时比较）。
    static func fingerprint(protocol proto: DesireProtocol, name: String,
                            hosts: [String], pathPrefixes: [String]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let body = (try? encoder.encode(proto))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHosts = hosts.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }.joined(separator: ",")
        let cleanPaths = pathPrefixes.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: ",")
        return "\(cleanName)|\(cleanHosts)|\(cleanPaths)|\(body)"
    }

    /// 预览通过条件：协议无 error + host 匹配（path 不匹配仍可预览但标警告，
    /// 不把“同站其它路径”误判为已验证）。
    static func previewPassed(report: Report, hostMatched: Bool, pathMatched: Bool,
                              targets: [TargetResult]) -> Bool {
        guard report.valid, hostMatched, pathMatched else { return false }
        guard !targets.contains(where: { $0.displayState == .invalid || $0.displayState == .missing }) else {
            return false
        }
        // 至少有一个非 action-step 的真实目标命中（纯动作声明没有视图可核对）。
        return targets.contains { $0.role == .viewItem && $0.count > 0 }
    }
}
