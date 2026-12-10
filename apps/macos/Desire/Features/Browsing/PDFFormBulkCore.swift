import Foundation

/// PDF AcroForm 批量填值纯逻辑（v0.9.12 ⑦-2，Foundation-only）。
/// 不做 PDFKit 写入、不签名、不 flatten；只把外部 JSON/CSV 变成可预检的
/// assignment 列表。字段名精确匹配，未知/只读/类型不符进入 errors。
nonisolated enum PDFFormBulkCore {
    struct Field: Equatable, Sendable {
        var name: String
        var kind: String          // text/checkbox/radio/choice/signature/button
        var options: [String] = []
        var readOnly: Bool = false
        var states: [String] = [] // radio/checkbox 的可选状态名
    }

    struct Assignment: Equatable, Sendable {
        var name: String
        var kind: String
        var value: String
        var checked: Bool?
    }

    struct Plan: Equatable, Sendable {
        var assignments: [Assignment] = []
        var skipped: [String] = []
        var errors: [String] = []
        var isValid: Bool { errors.isEmpty }

        var summary: String {
            "\(assignments.count) field(s) ready" +
                (skipped.isEmpty ? "" : ", \(skipped.count) skipped") +
                (errors.isEmpty ? "" : ", \(errors.count) error(s)")
        }
    }

    enum ParseError: Error, Equatable, LocalizedError {
        case invalidJSON
        case invalidCSV(String)
        var errorDescription: String? {
            switch self {
            case .invalidJSON: return "Values JSON must be an object of field: value."
            case .invalidCSV(let reason): return "CSV error: \(reason)"
            }
        }
    }

    // MARK: - 输入

    static func parseJSON(_ raw: String) throws -> [String: String] {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.invalidJSON
        }
        let source = (object["values"] as? [String: Any]) ?? object
        var out: [String: String] = [:]
        for (key, value) in source {
            if let nested = value as? [String: Any] {
                _ = nested
                throw ParseError.invalidJSON
            }
            if value is NSNull { out[key] = ""; continue }
            if let text = value as? String { out[key] = text; continue }
            // Bool 在 Foundation 里也桥接 NSNumber，必须先判 Bool，否则 true 变成 "1"。
            if let flag = value as? Bool { out[key] = flag ? "true" : "false"; continue }
            if let number = value as? NSNumber { out[key] = number.stringValue; continue }
            throw ParseError.invalidJSON
        }
        return out
    }

    /// 简易 RFC4180 CSV（field,value；可选 header；支持引号/逗号/换行）。
    static func parseCSV(_ raw: String) throws -> [String: String] {
        let rows = try csvRows(raw)
        guard !rows.isEmpty else { return [:] }
        var start = 0
        if let first = rows.first,
           first.count >= 2,
           ["field", "name"].contains(first[0].trimmingCharacters(in: .whitespaces).lowercased()) {
            start = 1
        }
        var out: [String: String] = [:]
        for row in rows.dropFirst(start) {
            guard row.count >= 2 else {
                throw ParseError.invalidCSV("row needs field and value: \(row.joined(separator: ","))")
            }
            let name = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw ParseError.invalidCSV("empty field name") }
            out[name] = row[1]
        }
        return out
    }

    static func exportCSV(_ values: [String: String]) -> String {
        var lines = ["field,value"]
        for key in values.keys.sorted() {
            lines.append(csvField(key) + "," + csvField(values[key] ?? ""))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func exportJSON(_ values: [String: String]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: ["values": values],
                                                options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: - 预检

    static func plan(values: [String: String], fields: [Field]) -> Plan {
        var plan = Plan()
        let byName = Dictionary(grouping: fields, by: \.name)
        for name in values.keys.sorted() {
            guard let matches = byName[name], !matches.isEmpty else {
                plan.errors.append("Unknown field: \(name)")
                continue
            }
            let value = values[name] ?? ""
            let editable = matches.filter { !$0.readOnly && !["signature", "button"].contains($0.kind) }
            if editable.isEmpty {
                plan.skipped.append("\(name): read-only")
                continue
            }
            guard let field = editable.first else { continue }
            switch field.kind {
            case "text":
                plan.assignments.append(Assignment(name: name, kind: field.kind,
                                                   value: value, checked: nil))
            case "choice":
                guard field.options.isEmpty || field.options.contains(value) else {
                    plan.errors.append("\(name): value must be one of \(field.options.joined(separator: ", "))")
                    continue
                }
                plan.assignments.append(Assignment(name: name, kind: field.kind,
                                                   value: value, checked: nil))
            case "checkbox":
                plan.assignments.append(Assignment(name: name, kind: field.kind,
                                                   value: value, checked: boolValue(value)))
            case "radio":
                let states = field.states.isEmpty ? editable.flatMap(\.states) : field.states
                guard states.isEmpty || states.contains(value) || boolValue(value) != nil else {
                    plan.errors.append("\(name): radio value must be one of \(states.joined(separator: ", "))")
                    continue
                }
                plan.assignments.append(Assignment(name: name, kind: field.kind,
                                                   value: value, checked: nil))
            default:
                plan.skipped.append("\(name): \(field.kind) is read-only")
            }
        }
        return plan
    }

    static func boolValue(_ raw: String) -> Bool? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "on", "true", "1", "yes", "checked": return true
        case "off", "false", "0", "no", "unchecked", "": return false
        default: return nil
        }
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func csvRows(_ raw: String) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var index = raw.startIndex
        while index < raw.endIndex {
            let ch = raw[index]
            if quoted {
                if ch == "\"" {
                    let next = raw.index(after: index)
                    if next < raw.endIndex, raw[next] == "\"" {
                        field.append("\"")
                        index = raw.index(after: next)
                        continue
                    }
                    quoted = false
                } else {
                    field.append(ch)
                }
            } else {
                switch ch {
                case "\"": quoted = true
                case ",":
                    row.append(field); field = ""
                case "\n":
                    row.append(field); field = ""
                    if !row.allSatisfy({ $0.isEmpty }) { rows.append(row) }
                    row = []
                case "\r": break
                default: field.append(ch)
                }
            }
            index = raw.index(after: index)
        }
        if quoted { throw ParseError.invalidCSV("unterminated quote") }
        row.append(field)
        if !row.allSatisfy({ $0.isEmpty }) { rows.append(row) }
        return rows
    }
}
