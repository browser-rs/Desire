import Foundation

/// DPP Studio 失败选择器候选推荐纯逻辑核心（v0.9.44 F-15，Foundation-only）。
///
/// 输入是页面只读扫描得到的元素描述（仅白名单属性值 `data-testid`/`id`/`name`/
/// `aria-label`/`role`/`type` + 可见性 + 标签顺序），输出是唯一命中可见元素的
/// 稳定属性选择器候选（≤12 条、确定性评分排序）。不读取表单值/页面文本/HTML/
/// URL 查询/Cookie，不写 DOM，不猜 `nth-child`。
nonisolated enum DPPSelectorCandidateCore {
    static let maxCandidates = 12
    static let maxScannedElements = 2000
    static let maxAttributeValueLength = 80
    static let maxIDLength = 64
    static let maxTokenLength = 32
    static let maxTagLength = 24
    static let maxDraftSelectorLength = 256
    static let allowedAttributes: Set<String> = [
        "data-testid", "id", "name", "aria-label", "role", "type",
    ]

    struct ElementDescriptor: Equatable, Sendable {
        var tag: String
        var attrs: [String: String]
        var visible: Bool
        var valueEmpty: Bool
        var tagOrder: Int
    }

    struct Suggestion: Equatable, Sendable, Identifiable {
        var selector: String
        var score: Int
        var reasons: [String]
        var attribute: String

        var id: String { selector }

        var bridgeJSON: [String: Any] {
            [
                "selector": selector,
                "score": score,
                "reasons": reasons,
                "attribute": attribute,
            ]
        }
    }

    struct ScanPayload: Equatable, Sendable {
        var descriptors: [ElementDescriptor]
        var truncated: Bool
        var total: Int
    }

    // MARK: - Generation

    /// 从描述符生成稳定属性候选。仅保留：源元素可见、选择器在整个已扫描集合中
    /// 恰好命中 1 个元素且该元素可见；同一选择器去重；评分高→低、选择器字典序升序；
    /// 最多 12 条。`valueEmpty` 只是布尔占位，绝不参与候选也不进入输出。
    static func generate(descriptors: [ElementDescriptor]) -> [Suggestion] {
        let limited = Array(descriptors.prefix(maxScannedElements)).map(sanitize)
        var bySelector: [String: Suggestion] = [:]
        for descriptor in limited where descriptor.visible {
            for raw in rawCandidates(for: descriptor) {
                let matches = limited.filter { matches(raw.rule, $0) }
                guard matches.count == 1, matches.first?.visible == true else { continue }
                let suggestion = Suggestion(
                    selector: raw.selector, score: raw.score,
                    reasons: [
                        "stable-attribute:\(raw.attribute)",
                        "unique-visible",
                        "visible",
                    ],
                    attribute: raw.attribute)
                if let existing = bySelector[raw.selector] {
                    if raw.score > existing.score { bySelector[raw.selector] = suggestion }
                } else {
                    bySelector[raw.selector] = suggestion
                }
            }
        }
        let sorted = bySelector.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.selector < rhs.selector
        }
        return Array(sorted.prefix(maxCandidates))
    }

    private enum MatchRule {
        case attr(key: String, value: String)
        case tagAttr(tag: String, key: String, value: String)
        case tagRoleType(tag: String, role: String, type: String)
    }

    private struct RawCandidate {
        var selector: String
        var score: Int
        var attribute: String
        var rule: MatchRule
    }

    private static func rawCandidates(for descriptor: ElementDescriptor) -> [RawCandidate] {
        var out: [RawCandidate] = []
        let tag = descriptor.tag
        let safeTag = isSafeTag(tag)
        func add(_ selector: String, _ score: Int, _ attribute: String,
                 _ rule: MatchRule) {
            out.append(RawCandidate(selector: selector, score: score,
                                    attribute: attribute, rule: rule))
        }
        if let testID = descriptor.attrs["data-testid"], isSafeTestID(testID) {
            add("[data-testid=\"\(escapeCSSString(testID))\"]", 100, "data-testid",
                .attr(key: "data-testid", value: testID))
        }
        if let idValue = descriptor.attrs["id"], isStableID(idValue) {
            add("#\(idValue)", 90, "id", .attr(key: "id", value: idValue))
        }
        if safeTag, let name = descriptor.attrs["name"],
           isValidQuotedValue(name, maxLength: maxAttributeValueLength) {
            add("\(tag)[name=\"\(escapeCSSString(name))\"]", 75, "name",
                .tagAttr(tag: tag, key: "name", value: name))
        }
        if let aria = descriptor.attrs["aria-label"],
           isValidQuotedValue(aria, maxLength: maxAttributeValueLength) {
            add("[aria-label=\"\(escapeCSSString(aria))\"]", 65, "aria-label",
                .attr(key: "aria-label", value: aria))
        }
        let role = descriptor.attrs["role"].flatMap {
            isSafeToken($0, maxLength: maxTokenLength) ? $0 : nil
        }
        let type = descriptor.attrs["type"].flatMap {
            isSafeToken($0, maxLength: maxTokenLength) ? $0 : nil
        }
        let typeTagAllowed = safeTag
            && ["input", "button", "select", "textarea", "a"].contains(tag)
        if safeTag, let role, let type, typeTagAllowed {
            add("\(tag)[role=\"\(escapeCSSString(role))\"][type=\"\(escapeCSSString(type))\"]",
                50, "role+type",
                .tagRoleType(tag: tag, role: role, type: type))
        } else if safeTag, let role {
            add("\(tag)[role=\"\(escapeCSSString(role))\"]", 50, "role",
                .tagAttr(tag: tag, key: "role", value: role))
        } else if typeTagAllowed, let type {
            add("\(tag)[type=\"\(escapeCSSString(type))\"]", 50, "type",
                .tagAttr(tag: tag, key: "type", value: type))
        }
        return out
    }

    private static func matches(_ rule: MatchRule, _ descriptor: ElementDescriptor) -> Bool {
        switch rule {
        case .attr(let key, let value):
            return descriptor.attrs[key] == value
        case .tagAttr(let tag, let key, let value):
            return descriptor.tag == tag && descriptor.attrs[key] == value
        case .tagRoleType(let tag, let role, let type):
            return descriptor.tag == tag
                && descriptor.attrs["role"] == role
                && descriptor.attrs["type"] == type
        }
    }

    private static func sanitize(_ descriptor: ElementDescriptor) -> ElementDescriptor {
        let tag = descriptor.tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var attrs: [String: String] = [:]
        for key in allowedAttributes {
            if let value = descriptor.attrs[key] { attrs[key] = value }
        }
        return ElementDescriptor(
            tag: tag, attrs: attrs, visible: descriptor.visible,
            valueEmpty: descriptor.valueEmpty, tagOrder: descriptor.tagOrder)
    }

    // MARK: - Validation / escaping

    /// CSS 双引号字符串转义：仅反斜杠与双引号；控制字符在值校验阶段拒绝。
    static func escapeCSSString(_ value: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(value.count + 4)
        for character in value {
            switch character {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            default: escaped.append(character)
            }
        }
        return escaped
    }

    static func isValidQuotedValue(_ value: String, maxLength: Int) -> Bool {
        guard !value.isEmpty, value.count <= maxLength else { return false }
        guard value.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f }) else {
            return false
        }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `data-testid`：安全字符集 `[A-Za-z0-9_.:-]{1,80}`。
    static func isSafeTestID(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= maxAttributeValueLength else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return isASCIIAlnum(scalar) || v == 95 || v == 46 || v == 58 || v == 45
        }
    }

    /// 稳定 id：字母开头、`[A-Za-z0-9_-]{0,63}`；拒绝 UUID 形态、≥16 位纯十六进制
    /// 哈希与 ≥8 位连续数字（随机/动态 id 不当作稳定属性推荐）。
    static func isStableID(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= maxIDLength else { return false }
        let scalars = Array(value.unicodeScalars)
        guard let first = scalars.first, isASCIILetter(first) else { return false }
        guard scalars.allSatisfy({ isASCIIAlnum($0) || $0.value == 95 || $0.value == 45 }) else {
            return false
        }
        if value.contains("-") {
            let parts = value.split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 5, parts.map(\.count) == [8, 4, 4, 4, 12],
               parts.joined().unicodeScalars.allSatisfy({ isHexDigit($0) }) {
                return false
            }
        }
        var digitRun = 0
        for scalar in scalars {
            if scalar.value >= 48 && scalar.value <= 57 {
                digitRun += 1
                if digitRun >= 8 { return false }
            } else {
                digitRun = 0
            }
        }
        if value.count >= 16 {
            let nonSeparator = scalars.filter { $0.value != 45 && $0.value != 95 }
            if nonSeparator.count >= 16, nonSeparator.allSatisfy({ isHexDigit($0) }) {
                return false
            }
        }
        return true
    }

    static func isSafeToken(_ value: String, maxLength: Int) -> Bool {
        guard !value.isEmpty, value.count <= maxLength else { return false }
        let scalars = Array(value.unicodeScalars)
        guard let first = scalars.first, isASCIILetter(first) else { return false }
        return scalars.allSatisfy { isASCIIAlnum($0) || $0.value == 95 || $0.value == 45 }
    }

    static func isSafeTag(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= maxTagLength else { return false }
        let scalars = Array(value.unicodeScalars)
        guard let first = scalars.first else { return false }
        let v = first.value
        let lowerASCII = v >= 97 && v <= 122
        guard lowerASCII else { return false }
        return scalars.allSatisfy { scalar in
            let c = scalar.value
            return (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 45
        }
    }

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 65 && scalar.value <= 90)
            || (scalar.value >= 97 && scalar.value <= 122)
    }

    private static func isASCIIAlnum(_ scalar: Unicode.Scalar) -> Bool {
        isASCIILetter(scalar) || (scalar.value >= 48 && scalar.value <= 57)
    }

    private static func isHexDigit(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (v >= 48 && v <= 57) || (v >= 65 && v <= 70) || (v >= 97 && v <= 102)
    }

    // MARK: - Scan payload parsing

    /// 解析只读扫描脚本返回的 JSON；只保留白名单属性键，未知字段一律忽略。
    static func parseScanPayload(_ text: String) -> ScanPayload? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawElements = object["elements"] as? [[String: Any]] else {
            return nil
        }
        var descriptors: [ElementDescriptor] = []
        for (index, raw) in rawElements.prefix(maxScannedElements).enumerated() {
            let tag = ((raw["tag"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var attrs: [String: String] = [:]
            if let rawAttrs = raw["attrs"] as? [String: Any] {
                for key in allowedAttributes {
                    if let value = rawAttrs[key] as? String { attrs[key] = value }
                }
            }
            let visible = (raw["visible"] as? Bool) ?? false
            let valueEmpty = (raw["valueEmpty"] as? Bool) ?? true
            let order = (raw["tagOrder"] as? NSNumber)?.intValue ?? index
            descriptors.append(ElementDescriptor(
                tag: tag, attrs: attrs, visible: visible,
                valueEmpty: valueEmpty, tagOrder: order))
        }
        let reportedTotal = (object["total"] as? NSNumber)?.intValue ?? rawElements.count
        let truncated = ((object["truncated"] as? Bool) ?? false)
            || rawElements.count > maxScannedElements
            || reportedTotal > descriptors.count
        return ScanPayload(
            descriptors: descriptors, truncated: truncated,
            total: max(reportedTotal, rawElements.count))
    }

    // MARK: - Draft selector patch (Use button)

    /// 把候选选择器写入草稿协议 JSON 的对应 target 字段（只改内存文本，不存盘）。
    /// 支持 validation core 产出的全部 target path：contentMain/sections/signals/
    /// views(item/empty/fields)/actions(precondition/success/run/undo)。
    static func applying(selector: String, toDraftJSON text: String,
                         path: String) -> String? {
        let clean = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= maxDraftSelectorLength,
              clean.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f }) else {
            return nil
        }
        guard let data = text.data(using: .utf8),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        guard updateDraft(&root, path: path, selector: clean) else { return nil }
        guard JSONSerialization.isValidJSONObject(root),
              let out = try? JSONSerialization.data(
                withJSONObject: root,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let result = String(data: out, encoding: .utf8) else {
            return nil
        }
        return result
    }

    private static func updateDraft(_ root: inout [String: Any], path: String,
                                    selector: String) -> Bool {
        if path == "contentMain" {
            root["contentMain"] = selector
            return true
        }
        if path.hasPrefix("sections.") {
            let key = String(path.dropFirst("sections.".count))
            guard !key.isEmpty, var sections = root["sections"] as? [String: Any],
                  sections[key] is String else { return false }
            sections[key] = selector
            root["sections"] = sections
            return true
        }
        if path.hasPrefix("signals.") {
            let key = String(path.dropFirst("signals.".count))
            guard !key.isEmpty, var signals = root["signals"] as? [String: Any],
                  signals[key] is String else { return false }
            signals[key] = selector
            root["signals"] = signals
            return true
        }
        if path.hasPrefix("views.") {
            return updateViewDraft(
                &root, remainder: String(path.dropFirst("views.".count)),
                selector: selector)
        }
        if path.hasPrefix("actions.") {
            return updateActionDraft(
                &root, remainder: String(path.dropFirst("actions.".count)),
                selector: selector)
        }
        return false
    }

    private static func updateViewDraft(_ root: inout [String: Any],
                                        remainder: String, selector: String) -> Bool {
        if remainder.hasSuffix(".item") {
            let viewName = String(remainder.dropLast(".item".count))
            return updateViewStringField(
                &root, viewName: viewName, field: "item", selector: selector)
        }
        if remainder.hasSuffix(".empty") {
            let viewName = String(remainder.dropLast(".empty".count))
            return updateViewStringField(
                &root, viewName: viewName, field: "empty", selector: selector)
        }
        let marker = ".fields."
        guard let range = remainder.range(of: marker) else { return false }
        let viewName = String(remainder[..<range.lowerBound])
        var fieldPart = String(remainder[range.upperBound...])
        guard !viewName.isEmpty, !fieldPart.isEmpty,
              var views = root["views"] as? [String: Any],
              var view = views[viewName] as? [String: Any],
              var fields = view["fields"] as? [String: Any] else { return false }
        var candidateIndex: Int?
        if let hash = fieldPart.lastIndex(of: "#") {
            let suffix = String(fieldPart[fieldPart.index(after: hash)...])
            if !suffix.isEmpty, suffix.allSatisfy({ $0.isNumber }) {
                guard let oneBased = Int(suffix), oneBased >= 1 else { return false }
                candidateIndex = oneBased - 1
                fieldPart = String(fieldPart[..<hash])
            }
        }
        guard !fieldPart.isEmpty, let rawSpec = fields[fieldPart],
              let updatedSpec = updateFieldSpec(
                rawSpec, candidateIndex: candidateIndex, selector: selector) else {
            return false
        }
        fields[fieldPart] = updatedSpec
        view["fields"] = fields
        views[viewName] = view
        root["views"] = views
        return true
    }

    /// 字段声明形态两种：字符串简写（`.old@href` / 多候选逗号串）或对象
    /// `{selector, attr, type, prop}`；也兼容测试里的 `{expression}` 形态。
    private static func updateFieldSpec(_ raw: Any, candidateIndex: Int?,
                                        selector: String) -> Any? {
        if let expression = raw as? String {
            return replaceFieldExpression(
                expression, candidateIndex: candidateIndex, selector: selector)
        }
        guard var spec = raw as? [String: Any] else { return nil }
        if let expression = spec["expression"] as? String {
            guard let updated = replaceFieldExpression(
                expression, candidateIndex: candidateIndex, selector: selector) else {
                return nil
            }
            spec["expression"] = updated
            return spec
        }
        guard let currentSelector = spec["selector"] as? String, !currentSelector.isEmpty else {
            return nil
        }
        let originalAttr = (spec["attr"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let expression: String
        if let originalAttr, !originalAttr.isEmpty {
            expression = "\(currentSelector)@\(originalAttr)"
        } else {
            expression = currentSelector
        }
        guard let updated = replaceFieldExpression(
            expression, candidateIndex: candidateIndex, selector: selector) else {
            return nil
        }
        let split = splitSelectorAndAttribute(updated)
        spec["selector"] = split.selector
        if let attr = split.attr, !attr.isEmpty {
            spec["attr"] = attr
        } else {
            spec.removeValue(forKey: "attr")
        }
        return spec
    }

    private static func updateViewStringField(_ root: inout [String: Any],
                                              viewName: String, field: String,
                                              selector: String) -> Bool {
        guard !viewName.isEmpty,
              var views = root["views"] as? [String: Any],
              var view = views[viewName] as? [String: Any],
              view[field] is String else { return false }
        view[field] = selector
        views[viewName] = view
        root["views"] = views
        return true
    }

    private static func updateActionDraft(_ root: inout [String: Any],
                                          remainder: String, selector: String) -> Bool {
        if remainder.hasSuffix(".precondition") || remainder.hasSuffix(".success") {
            let isPrecondition = remainder.hasSuffix(".precondition")
            let suffix = isPrecondition ? ".precondition" : ".success"
            let actionName = String(remainder.dropLast(suffix.count))
            return updateActionStringField(
                &root, actionName: actionName,
                field: isPrecondition ? "precondition" : "success", selector: selector)
        }
        guard let open = remainder.lastIndex(of: "["),
              remainder.hasSuffix("]") else { return false }
        let indexStart = remainder.index(after: open)
        let indexEnd = remainder.index(before: remainder.endIndex)
        guard indexStart <= indexEnd else { return false }
        let indexText = String(remainder[indexStart..<indexEnd])
        guard let stepIndex = Int(indexText), stepIndex >= 1 else { return false }
        let before = String(remainder[..<open])
        let field: String
        let actionName: String
        if before.hasSuffix(".run") {
            field = "run"
            actionName = String(before.dropLast(".run".count))
        } else if before.hasSuffix(".undo") {
            field = "undo"
            actionName = String(before.dropLast(".undo".count))
        } else {
            return false
        }
        guard !actionName.isEmpty, var actions = root["actions"] as? [Any] else {
            return false
        }
        for (index, raw) in actions.enumerated() {
            guard var action = raw as? [String: Any],
                  (action["name"] as? String) == actionName,
                  let rawRun = action[field] as? String,
                  let runData = rawRun.data(using: .utf8),
                  var steps = try? JSONSerialization.jsonObject(with: runData) as? [Any],
                  steps.indices.contains(stepIndex - 1) else { continue }
            guard let updatedStep = replacingStepSelector(
                steps[stepIndex - 1], selector: selector) else { return false }
            steps[stepIndex - 1] = updatedStep
            guard JSONSerialization.isValidJSONObject(steps),
                  let data = try? JSONSerialization.data(
                    withJSONObject: steps, options: [.withoutEscapingSlashes]),
                  let text = String(data: data, encoding: .utf8) else { return false }
            action[field] = text
            actions[index] = action
            root["actions"] = actions
            return true
        }
        return false
    }

    private static func updateActionStringField(_ root: inout [String: Any],
                                                actionName: String, field: String,
                                                selector: String) -> Bool {
        guard !actionName.isEmpty, var actions = root["actions"] as? [Any] else {
            return false
        }
        for (index, raw) in actions.enumerated() {
            guard var action = raw as? [String: Any],
                  (action["name"] as? String) == actionName else { continue }
            guard action[field] is String else { return false }
            action[field] = selector
            actions[index] = action
            root["actions"] = actions
            return true
        }
        return false
    }

    private static func replacingStepSelector(_ raw: Any, selector: String) -> Any? {
        guard let dict = raw as? [String: Any], dict.count == 1,
              let entry = dict.first else { return nil }
        let op = entry.key.lowercased()
        if ["click", "hover", "waitfor"].contains(op) {
            guard entry.value is String else { return nil }
            return [entry.key: selector]
        }
        if ["fill", "select", "upload"].contains(op) {
            guard let pair = entry.value as? [String: Any], pair.count == 1,
                  let oldKey = pair.keys.first, let oldValue = pair[oldKey] else {
                return nil
            }
            return [entry.key: [selector: oldValue]]
        }
        return nil
    }

    private static func replaceFieldExpression(_ expression: String,
                                               candidateIndex: Int?,
                                               selector: String) -> String? {
        var parts = expression.split(separator: ",", omittingEmptySubsequences: false)
            .map(String.init)
        let index = candidateIndex ?? 0
        guard parts.indices.contains(index) else { return nil }
        if candidateIndex == nil, parts.count > 1 { return nil }
        let current = parts[index].trimmingCharacters(in: .whitespacesAndNewlines)
        let split = splitSelectorAndAttribute(current)
        guard !split.selector.isEmpty else { return nil }
        let updated: String
        if let attr = split.attr, !attr.isEmpty {
            updated = "\(selector)@\(attr)"
        } else {
            updated = selector
        }
        parts[index] = updated
        return parts.joined(separator: ", ")
    }

    private static func splitSelectorAndAttribute(_ expression: String)
        -> (selector: String, attr: String?) {
        if expression.hasPrefix("@") {
            let attr = String(expression.dropFirst())
            return attr.isEmpty ? ("", nil) : ("", attr)
        }
        guard let at = expression.lastIndex(of: "@"), at != expression.startIndex else {
            return (expression, nil)
        }
        let attr = String(expression[expression.index(after: at)...])
        let valid = attr.range(
            of: "^[A-Za-z_:][-A-Za-z0-9_:.]*$", options: .regularExpression) != nil
        guard valid else { return (expression, nil) }
        return (String(expression[..<at]), attr)
    }
}
