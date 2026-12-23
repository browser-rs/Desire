import Foundation

/// XLSX 工作表/工作簿保护解析纯逻辑（v0.9.51 O-24，Foundation-only 进 harness）。
/// 只识别保护是否存在与启用状态；不校验、不解析、不修改密码哈希。
nonisolated enum XLSXSheetProtectionCore {
    struct SheetProtection: Codable, Equatable, Sendable {
        var isEnabled: Bool
        var objects: Bool?
        var scenarios: Bool?
        var hasPassword: Bool
        var rawAttributeNames: [String]
    }

    struct WorkbookProtection: Codable, Equatable, Sendable {
        var lockStructure: Bool
        var lockWindows: Bool?
        var lockRevision: Bool?
        var hasPassword: Bool
        var rawAttributeNames: [String]
    }

    private static let passwordKeys: Set<String> = [
        "password", "hashvalue", "saltvalue", "spincount", "algorithmname",
        "hashalgorithm", "hashvalue", "spin", "salt", "hash",
    ]

    private static let sheetTag = try! NSRegularExpression(
        pattern: "<sheetProtection\\b([^>]*)>", options: [.caseInsensitive])
    private static let workbookTag = try! NSRegularExpression(
        pattern: "<workbookProtection\\b([^>]*)>", options: [.caseInsensitive])
    private static let attributePattern = try! NSRegularExpression(
        pattern: "([A-Za-z_][A-Za-z0-9_.:-]*)\\s*=\\s*(\"([^\"]*)\"|'([^']*)')")

    private static func xmlUnescape(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: "&lt;", with: "<")
        s = s.replacingOccurrences(of: "&gt;", with: ">")
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: "&apos;", with: "'")
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        return s
    }

    private static func attributes(in tagBody: String) -> [String: String] {
        let body = tagBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = NSRange(body.startIndex..<body.endIndex, in: body)
        var out: [String: String] = [:]
        for match in attributePattern.matches(in: body, options: [], range: full) {
            guard let nameRange = Range(match.range(at: 1), in: body) else { continue }
            let name = String(body[nameRange])
            let value: String
            if match.range(at: 3).location != NSNotFound, let r = Range(match.range(at: 3), in: body) {
                value = String(body[r])
            } else if match.range(at: 4).location != NSNotFound, let r = Range(match.range(at: 4), in: body) {
                value = String(body[r])
            } else {
                value = ""
            }
            out[name.lowercased()] = xmlUnescape(value)
        }
        return out
    }

    private static func boolean(_ raw: String?) -> Bool? {
        guard let raw else { return nil }
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if v == "1" || v == "true" { return true }
        if v == "0" || v == "false" { return false }
        return nil
    }

    private static func hasPassword(_ attrs: [String: String]) -> Bool {
        attrs.keys.contains { key in
            passwordKeys.contains(key) || key.contains("password") || key.contains("hash") || key.contains("salt")
        }
    }

    private static func firstTagBody(in xml: String, regex: NSRegularExpression) -> String? {
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        guard let match = regex.firstMatch(in: xml, options: [], range: range),
              let r = Range(match.range(at: 1), in: xml) else { return nil }
        return String(xml[r])
    }

    static func parseSheetProtection(sheetXML: String) -> SheetProtection? {
        guard let body = firstTagBody(in: sheetXML, regex: sheetTag) else { return nil }
        let attrs = attributes(in: body)
        let enabled = boolean(attrs["sheet"]) ?? false
        return SheetProtection(isEnabled: enabled,
                               objects: boolean(attrs["objects"]),
                               scenarios: boolean(attrs["scenarios"]),
                               hasPassword: hasPassword(attrs),
                               rawAttributeNames: attrs.keys.sorted())
    }

    static func isSheetProtected(sheetXML: String) -> Bool {
        parseSheetProtection(sheetXML: sheetXML)?.isEnabled == true
    }

    static func parseWorkbookProtection(workbookXML: String) -> WorkbookProtection? {
        guard let body = firstTagBody(in: workbookXML, regex: workbookTag) else { return nil }
        let attrs = attributes(in: body)
        return WorkbookProtection(lockStructure: boolean(attrs["lockstructure"]) ?? false,
                                  lockWindows: boolean(attrs["lockwindows"]),
                                  lockRevision: boolean(attrs["lockrevision"]),
                                  hasPassword: hasPassword(attrs),
                                  rawAttributeNames: attrs.keys.sorted())
    }

    static func isWorkbookStructureLocked(workbookXML: String) -> Bool {
        parseWorkbookProtection(workbookXML: workbookXML)?.lockStructure == true
    }

    static func sheetPayload(_ protection: SheetProtection?) -> [String: Any]? {
        guard let p = protection else { return nil }
        var out: [String: Any] = [
            "present": true,
            "enabled": p.isEnabled,
            "hasPassword": p.hasPassword,
            "attributeNames": p.rawAttributeNames,
        ]
        if let objects = p.objects { out["objects"] = objects }
        if let scenarios = p.scenarios { out["scenarios"] = scenarios }
        return out
    }

    static func workbookPayload(_ protection: WorkbookProtection?) -> [String: Any]? {
        guard let p = protection else { return nil }
        var out: [String: Any] = [
            "present": true,
            "lockStructure": p.lockStructure,
            "hasPassword": p.hasPassword,
            "attributeNames": p.rawAttributeNames,
        ]
        if let lockWindows = p.lockWindows { out["lockWindows"] = lockWindows }
        if let lockRevision = p.lockRevision { out["lockRevision"] = lockRevision }
        return out
    }
}
