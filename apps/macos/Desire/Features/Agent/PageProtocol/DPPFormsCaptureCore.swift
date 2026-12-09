import Foundation

/// DPP Studio 表单采集的纯逻辑（v0.9.6 件 ⑩，Foundation-only）。
///
/// JS 只负责把可见表单控件读成 `Captured`（建议 selector/名称/类型/敏感），这里
/// 做：敏感/禁用排除、key 归一化与去重、字段对象生成（checkbox/radio → checked，
/// select → value，文本走实时值默认）。不把敏感字段写进可分享的适配器。
nonisolated enum DPPFormsCaptureCore {
    struct Captured: Equatable, Decodable {
        var selector: String
        var name: String
        var label: String
        var kind: String
        var sensitive: Bool
        var disabled: Bool
    }

    struct Row: Identifiable, Equatable {
        var id: String { selector }
        var include: Bool
        var key: String
        var selector: String
        var kind: String
        var label: String
        var excludedReason: String?
    }

    /// 字段对象（DPP FieldSpec 的可编码形态）：selector + 可选 prop/type。
    struct FieldEntry: Equatable, Encodable {
        var selector: String
        var prop: String?
        var type: String?
    }

    static func parse(_ json: String) -> [Captured] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["fields"] as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let selector = row["selector"] as? String, !selector.isEmpty else { return nil }
            return Captured(
                selector: selector,
                name: row["name"] as? String ?? "",
                label: row["label"] as? String ?? "",
                kind: row["kind"] as? String ?? "text",
                sensitive: row["sensitive"] as? Bool ?? false,
                disabled: row["disabled"] as? Bool ?? false)
        }
    }

    /// 生成 UI 行：敏感与禁用默认不勾选（保留在列表里说明原因）；
    /// 选择器重复只留第一条；key 冲突加 `_2`、`_3` 后缀。
    static func rows(from captured: [Captured]) -> [Row] {
        var seenSelectors = Set<String>()
        var usedKeys = Set<String>()
        var rows: [Row] = []
        for (index, field) in captured.enumerated() {
            guard seenSelectors.insert(field.selector).inserted else { continue }
            let reason: String? = field.sensitive ? "sensitive"
                : (field.disabled ? "read-only" : nil)
            var key = slug(field.name.isEmpty ? field.label : field.name,
                           fallback: "field\(index + 1)")
            if usedKeys.contains(key) {
                var suffix = 2
                while usedKeys.contains("\(key)_\(suffix)") { suffix += 1 }
                key = "\(key)_\(suffix)"
            }
            usedKeys.insert(key)
            rows.append(Row(include: reason == nil, key: key, selector: field.selector,
                            kind: field.kind, label: field.label,
                            excludedReason: reason))
        }
        return rows
    }

    static func fieldEntries(from rows: [Row]) -> [String: FieldEntry] {
        var out: [String: FieldEntry] = [:]
        for row in rows where row.include && !row.key.isEmpty {
            switch row.kind {
            case "checkbox", "radio":
                out[row.key] = FieldEntry(selector: row.selector, prop: "checked", type: "bool")
            case "select":
                out[row.key] = FieldEntry(selector: row.selector, prop: "value")
            default:
                out[row.key] = FieldEntry(selector: row.selector, prop: nil, type: nil)
            }
        }
        return out
    }

    /// 字段 key：小写、非字母数字折叠为下划线、去掉首尾下划线；空则用 fallback。
    static func slug(_ raw: String, fallback: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                 locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        var lastWasUnderscore = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasUnderscore = false
            } else if !lastWasUnderscore {
                out.append("_")
                lastWasUnderscore = true
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed.isEmpty ? fallback : String(trimmed.prefix(40))
    }
}
