import Foundation

/// 表单填写先预览、再应用、可撤销（v0.9.5 件 3-1）的纯逻辑。
///
/// 页面侧由 `UserScripts/form-fill-edit.js` 采集/写入 DOM；这里放可以在 harness
/// 断言的规则：字段白名单、敏感字段拒绝、截断、建议值匹配、变更计划与指纹。
/// **JS 侧照抄同一套判据**，改一处要同步另一处（与 SelectionEditCore 同约）。
nonisolated enum FormFillPreviewCore {
    /// 预览/批量上限（计划约定）：最多 40 个字段，每个值最多 500 字。
    static let maxFields = 40
    static let maxValueLength = 500

    enum FieldKind: String, Equatable {
        case text
        case textarea
        case select
        case checkbox
        case radio
        /// JS 侧标记的敏感字段（password/payment/OTP…）：只展示、核心拒绝写入。
        case sensitive

        /// 只有这五类可以写回；`.sensitive` 永远不进变更计划。
        var isWritable: Bool { self != .sensitive }
    }

    struct Option: Equatable {
        var value: String
        var label: String

        init(value: String, label: String) {
            self.value = value
            self.label = label
        }

        init?(dictionary: [String: Any]) {
            guard let value = dictionary["value"] as? String else { return nil }
            self.value = value
            self.label = dictionary["label"] as? String ?? value
        }
    }

    /// JS `__desireFormCapture()` 的一项。`kind == nil`（file/submit/…）在解析时丢弃。
    struct CaptureField: Equatable, Identifiable {
        var id: String
        var kind: FieldKind
        var label: String
        var name: String
        var value: String
        /// 单选的 DOM 选项值（`<input value="m">`）；`value` 对单选是 checked 的
        /// "true"/"false"，跨步骤匹配选项时要用这个。
        var optionValue: String
        var checked: Bool
        var options: [Option]
        var sensitive: Bool
        var disabled: Bool
        var fingerprint: String

        init?(dictionary: [String: Any]) {
            guard let id = dictionary["id"] as? String, !id.isEmpty,
                  let rawKind = dictionary["kind"] as? String,
                  let kind = FieldKind(rawValue: rawKind) else { return nil }
            self.id = id
            self.kind = kind
            self.label = dictionary["label"] as? String ?? ""
            self.name = dictionary["name"] as? String ?? ""
            self.value = dictionary["value"] as? String ?? ""
            self.optionValue = dictionary["optionValue"] as? String ?? ""
            self.checked = dictionary["checked"] as? Bool ?? false
            self.options = (dictionary["options"] as? [[String: Any]] ?? [])
                .compactMap(Option.init(dictionary:))
            self.sensitive = dictionary["sensitive"] as? Bool ?? false
            self.disabled = dictionary["disabled"] as? Bool ?? false
            self.fingerprint = dictionary["fingerprint"] as? String ?? ""
        }
    }

    /// Agent 建议值：`hint` 可写 `#id` / `input[name="x"]` / name / label（大小写不敏感）。
    struct Suggestion: Equatable {
        var hint: String
        var value: String
        var checked: Bool?

        init(hint: String, value: String, checked: Bool? = nil) {
            self.hint = hint
            self.value = value
            self.checked = checked
        }
    }

    enum Issue: String, Equatable {
        case sensitive
        case disabled
        case unsupported
        case missing
        case tooLong
        case fingerprintChanged
        case pageChanged
        case rolledBack
    }

    /// 建议值来自哪里：工具/桥显式给的（`.suggestion`）还是上一步的记忆
    /// （`.memory`，审查窗标记 “from previous step”）。
    enum RowSource: String, Equatable {
        case none
        case suggestion
        case memory
    }

    struct Row: Equatable, Identifiable {
        var field: CaptureField
        var suggestedValue: String
        var suggestedChecked: Bool?
        var enabled: Bool
        var issue: Issue?
        var source: RowSource = .none

        var id: String { field.id }
    }

    struct Draft: Equatable, Identifiable {
        var id: UUID
        var tabID: UUID
        var pageURL: String
        var rows: [Row]
        var fingerprint: String
    }

    /// 面板/桥对一行的最终决定（未提及的行沿用 draft 的建议值）。
    struct Edit: Equatable {
        var id: String
        var enabled: Bool
        var value: String
        var checked: Bool?

        init(id: String, enabled: Bool, value: String, checked: Bool? = nil) {
            self.id = id
            self.enabled = enabled
            self.value = value
            self.checked = checked
        }
    }

    struct Change: Equatable {
        var id: String
        var kind: FieldKind
        var value: String
        var checked: Bool?
        var fingerprint: String
    }

    struct Reject: Equatable {
        var id: String
        var issue: Issue
    }

    struct ApplyPlan: Equatable {
        var changes: [Change]
        var rejected: [Reject]

        var isEmpty: Bool { changes.isEmpty }
    }

    /// 解析 `__desireFormCapture()` 的 JSON；格式不对返回 nil。
    static func captureFields(fromJSON raw: String) -> [CaptureField]? {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = object["fields"] as? [[String: Any]] else { return nil }
        return list.compactMap(CaptureField.init(dictionary:))
    }

    /// 把建议值套到采集结果上：敏感/禁用灰显，命中的行默认勾选。
    /// 超过 `maxFields` 的字段不进入预览（不静默截断值：建议值超长记 `.tooLong`）。
    static func rows(from fields: [CaptureField],
                     suggestions: [Suggestion]) -> [Row] {
        var rows: [Row] = []
        for field in fields.prefix(maxFields) {
            var row = Row(field: field, suggestedValue: "", suggestedChecked: nil,
                          enabled: false, issue: nil)
            if field.sensitive || field.kind == .sensitive {
                row.issue = .sensitive
                rows.append(row)
                continue
            }
            if field.disabled {
                row.issue = .disabled
                rows.append(row)
                continue
            }
            guard let suggestion = match(field, in: suggestions) else {
                rows.append(row)
                continue
            }
            if field.kind == .checkbox || field.kind == .radio {
                row.suggestedChecked = suggestion.checked
                    ?? parseBool(suggestion.value) ?? true
            } else {
                row.suggestedValue = String(suggestion.value.prefix(maxValueLength))
            }
            row.enabled = true
            row.source = .suggestion
            rows.append(row)
        }
        return rows
    }

    /// 生成草稿：指纹由行指纹 + 页面 URL 决定（apply 必须带回来）。
    static func draft(id: UUID = UUID(), tabID: UUID, pageURL: String,
                      rows: [Row]) -> Draft {
        var hasher = FNV1a()
        hasher.combine(pageURL)
        for row in rows {
            hasher.combine(row.field.id)
            hasher.combine(row.field.fingerprint)
        }
        return Draft(id: id, tabID: tabID, pageURL: pageURL, rows: rows,
                     fingerprint: String(hasher.value, radix: 16))
    }

    /// 把逐行决定变成可执行的变更；敏感/禁用/失配/超长一律拒绝并保留原因。
    static func applyPlan(draft: Draft, edits: [Edit]) -> ApplyPlan {
        let byID = Dictionary(edits.map { ($0.id, $0) },
                              uniquingKeysWith: { _, latest in latest })
        var plan = ApplyPlan(changes: [], rejected: [])
        for row in draft.rows {
            let edit = byID[row.field.id]
            let enabled = edit?.enabled ?? row.enabled
            guard enabled else { continue }
            if let issue = row.issue {
                plan.rejected.append(Reject(id: row.field.id, issue: issue))
                continue
            }
            switch row.field.kind {
            case .checkbox, .radio:
                let checked = edit?.checked ?? row.suggestedChecked ?? false
                guard checked != row.field.checked else { continue }
                plan.changes.append(Change(id: row.field.id, kind: row.field.kind,
                                           value: "", checked: checked,
                                           fingerprint: row.field.fingerprint))
            case .text, .textarea, .select:
                let value = edit?.value ?? row.suggestedValue
                guard value.count <= maxValueLength else {
                    plan.rejected.append(Reject(id: row.field.id, issue: .tooLong))
                    continue
                }
                guard value != row.field.value else { continue }
                plan.changes.append(Change(id: row.field.id, kind: row.field.kind,
                                           value: value, checked: nil,
                                           fingerprint: row.field.fingerprint))
            case .sensitive:
                plan.rejected.append(Reject(id: row.field.id, issue: .sensitive))
            }
        }
        return plan
    }

    /// 桥/面板提交的指纹必须与本草稿一致（页面或字段集合变了就整体拒绝）。
    static func fingerprintMatches(_ submitted: String, draft: Draft) -> Bool {
        submitted == draft.fingerprint
    }

    // MARK: - 建议值匹配

    private static func match(_ field: CaptureField,
                              in suggestions: [Suggestion]) -> Suggestion? {
        for suggestion in suggestions {
            let hint = normalizedHint(suggestion.hint)
            guard !hint.isEmpty else { continue }
            let candidates = [field.id, field.name, field.label].map { $0.lowercased() }
            if candidates.contains(hint) { return suggestion }
        }
        return nil
    }

    /// `#name` → name；`input[name="email"]` / `[name=email]` → email；其余原样。
    static func normalizedHint(_ raw: String) -> String {
        var hint = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if hint.hasPrefix("#") { hint.removeFirst() }
        if let range = hint.range(of: "name=") {
            var rest = String(hint[range.upperBound...])
            rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: "\"'[] "))
            if let end = rest.firstIndex(where: { $0 == "\"" || $0 == "'" || $0 == "]" }) {
                rest = String(rest[..<end])
            }
            return rest
        }
        return hint
    }

    private static func parseBool(_ raw: String) -> Bool? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "on", "checked": return true
        case "false", "0", "no", "off", "unchecked", "": return false
        default: return nil
        }
    }

    /// 稳定 64 位 FNV-1a（不需要 CryptoKit；只用于草稿指纹，不是安全哈希）。
    struct FNV1a {
        private(set) var value: UInt64 = 0xcbf29ce484222325

        mutating func combine(_ string: String) {
            for byte in string.utf8 {
                value ^= UInt64(byte)
                value = value &* 0x100000001b3
            }
            value ^= 0xff
            value = value &* 0x100000001b3
        }
    }
}
