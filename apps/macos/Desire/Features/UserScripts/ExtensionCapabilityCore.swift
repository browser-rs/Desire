import Foundation

/// 扩展能力契约（v0.9.36 B-06，Foundation-only 进 harness）。
///
/// 单一矩阵描述“声明权限 → 是否支持 / 是否运行时强制 / 是否按站点范围”，
/// 安装前预览、已装详情和 background RPC 闸门共用。旧安装包（permissions == nil）
/// 保持 legacy 允许，但 assessment 明确标 `legacyMode`；新包未声明敏感命名空间
/// 默认拒绝；可选权限不自动授予。
nonisolated enum ExtensionCapabilityCore {
    enum Risk: String, Comparable, Sendable {
        case low, medium, high

        static func < (lhs: Risk, rhs: Risk) -> Bool {
            switch (lhs, rhs) {
            case (.low, .medium), (.low, .high), (.medium, .high): return true
            default: return false
            }
        }
    }

    struct Capability: Equatable, Sendable {
        var permission: String
        var supported: Bool
        var runtimeEnforced: Bool
        var hostScoped: Bool
        var requiresDeclaration: Bool
        var risk: Risk
        var note: String

        var bridgeJSON: [String: Any] {
            [
                "permission": permission, "supported": supported,
                "runtimeEnforced": runtimeEnforced, "hostScoped": hostScoped,
                "requiresDeclaration": requiresDeclaration,
                "risk": risk.rawValue, "note": note,
            ]
        }
    }

    struct Assessment: Equatable, Sendable {
        var declared: [String]
        var hosts: [String]
        var optional: [String]
        var rows: [Capability]
        var unsupported: [String]
        var optionalUngranted: [String]
        var runtimeEnforced: [String]
        var legacyMode: Bool
        var warnings: [String]

        var bridgeJSON: [String: Any] {
            [
                "declared": declared, "hosts": hosts, "optional": optional,
                "rows": rows.map(\.bridgeJSON),
                "unsupported": unsupported,
                "optionalUngranted": optionalUngranted,
                "runtimeEnforced": runtimeEnforced,
                "legacyMode": legacyMode,
                "warnings": warnings,
            ]
        }
    }

    enum GateResult: Equatable, Sendable {
        case allow
        case deny(code: String, message: String)

        var allowed: Bool {
            if case .allow = self { return true }
            return false
        }

        var code: String? {
            if case .deny(let code, _) = self { return code }
            return nil
        }

        var message: String? {
            if case .deny(_, let message) = self { return message }
            return nil
        }
    }

    static let matrix: [Capability] = [
        Capability(permission: "storage", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .low, note: ""),
        Capability(permission: "tabs", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .medium, note: ""),
        Capability(permission: "activeTab", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .low,
                   note: "Windowed tab access for the active tab"),
        Capability(permission: "scripting", supported: true, runtimeEnforced: true,
                   hostScoped: true, requiresDeclaration: true, risk: .high, note: ""),
        Capability(permission: "cookies", supported: true, runtimeEnforced: true,
                   hostScoped: true, requiresDeclaration: true, risk: .high, note: ""),
        Capability(permission: "downloads", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .medium, note: ""),
        Capability(permission: "webRequest", supported: true, runtimeEnforced: true,
                   hostScoped: true, requiresDeclaration: true, risk: .medium, note: ""),
        Capability(permission: "webRequestBlocking", supported: false, runtimeEnforced: false,
                   hostScoped: true, requiresDeclaration: true, risk: .high,
                   note: "Blocking webRequest is not implemented by Desire"),
        Capability(permission: "declarativeNetRequest", supported: true, runtimeEnforced: true,
                   hostScoped: true, requiresDeclaration: true, risk: .medium, note: ""),
        Capability(permission: "notifications", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .low, note: ""),
        Capability(permission: "contextMenus", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .low, note: ""),
        Capability(permission: "alarms", supported: true, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .low, note: ""),
        Capability(permission: "windows", supported: true, runtimeEnforced: false,
                   hostScoped: false, requiresDeclaration: false, risk: .low,
                   note: "No declaration required"),
        Capability(permission: "i18n", supported: true, runtimeEnforced: false,
                   hostScoped: false, requiresDeclaration: false, risk: .low, note: ""),
        Capability(permission: "unlimitedStorage", supported: true, runtimeEnforced: false,
                   hostScoped: false, requiresDeclaration: false, risk: .low, note: ""),
        Capability(permission: "history", supported: false, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .high,
                   note: "Not implemented by Desire"),
        Capability(permission: "bookmarks", supported: false, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .medium,
                   note: "Not implemented by Desire"),
        Capability(permission: "nativeMessaging", supported: false, runtimeEnforced: true,
                   hostScoped: false, requiresDeclaration: true, risk: .high,
                   note: "Host bridge is not shipped"),
    ]

    static let supportedPermissionIDs: Set<String> =
        Set(matrix.filter(\.supported).map(\.permission))

    static func capability(for permission: String) -> Capability {
        let raw = permission.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = normalize(permission)
        if let row = matrix.first(where: { normalize($0.permission) == id }) { return row }
        return Capability(permission: raw.isEmpty ? id : raw, supported: false,
                          runtimeEnforced: false, hostScoped: false,
                          requiresDeclaration: true, risk: .medium,
                          note: "Unknown permission")
    }

    private static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in values {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            out.append(id)
        }
        return out
    }

    static func assess(declared: [String]?, hosts: [String],
                       optional: [String]) -> Assessment {
        let legacy = declared == nil
        let declaredList = unique(declared ?? [])
        let optionalList = unique(optional)
        let hostList = unique(hosts)
        let declaredSet = Set(declaredList.map(normalize))
        let optionalNotDeclared = optionalList.filter { !declaredSet.contains(normalize($0)) }
        var rows: [Capability] = []
        var seen = Set<String>()
        for id in declaredList {
            guard seen.insert(normalize(id)).inserted else { continue }
            rows.append(capability(for: id))
        }
        for id in optionalList {
            guard seen.insert(normalize(id)).inserted else { continue }
            rows.append(capability(for: id))
        }
        rows.sort {
            if $0.risk != $1.risk { return $0.risk > $1.risk }
            return $0.permission < $1.permission
        }
        let unsupported = rows.filter { !$0.supported }.map(\.permission).sorted()
        var warnings: [String] = []
        if legacy { warnings.append("legacyMode") }
        if hostList.contains(where: isAllSites) { warnings.append("allSitesHostAccess") }
        if !unsupported.isEmpty { warnings.append("unsupportedPermissions") }
        if !optionalNotDeclared.isEmpty { warnings.append("optionalPermissionsNotGranted") }
        let enforced = rows.filter { $0.supported && $0.runtimeEnforced }
            .map(\.permission).sorted()
        return Assessment(
            declared: declaredList, hosts: hostList, optional: optionalList, rows: rows,
            unsupported: unsupported, optionalUngranted: optionalNotDeclared,
            runtimeEnforced: enforced, legacyMode: legacy, warnings: warnings)
    }

    static func isAllSites(_ pattern: String) -> Bool {
        let trimmed = normalize(pattern)
        return trimmed == "<all_urls>" || trimmed == "*://*/*"
            || trimmed == "*://*/" || trimmed == "http*://*/*"
            || trimmed == "https://*/*" || trimmed == "http://*/*"
    }

    static func hostPatternMatches(_ pattern: String, url: URL) -> Bool {
        let raw = normalize(pattern)
        let host = url.host?.lowercased() ?? ""
        let urlScheme = url.scheme?.lowercased() ?? ""
        if isAllSites(raw) { return ["http", "https", "file"].contains(urlScheme) }
        var text = raw
        if let schemeEnd = text.range(of: "://") {
            let scheme = String(text[..<schemeEnd.lowerBound])
            if scheme == "http*" {
                if urlScheme != "http" && urlScheme != "https" { return false }
            } else if scheme != "*" && scheme != urlScheme {
                return false
            }
            text = String(text[schemeEnd.upperBound...])
        }
        let target = text.split(separator: "/").first.map(String.init) ?? text
        if target.isEmpty || target == "*" { return !host.isEmpty }
        if target.hasPrefix("*.") {
            let suffix = String(target.dropFirst(1))
            return host.hasSuffix(suffix) && host.count > suffix.count
        }
        return host == target || host.hasSuffix("." + target)
    }

    private static func requiredPermissions(for namespace: String) -> [String]? {
        switch normalize(namespace) {
        case "runtime", "i18n", "action", "port", "events": return []
        case "storage": return ["storage"]
        case "tabs": return ["tabs", "activeTab"]
        case "scripting": return ["scripting"]
        case "cookies": return ["cookies"]
        case "downloads": return ["downloads"]
        case "webrequest": return ["webRequest", "webRequestBlocking"]
        case "webrequestblocking": return ["webRequestBlocking"]
        case "declarativenetrequest": return ["declarativeNetRequest"]
        case "notifications": return ["notifications"]
        case "contextmenus": return ["contextMenus"]
        case "alarms": return ["alarms"]
        case "windows": return []
        case "history": return ["history"]
        case "bookmarks": return ["bookmarks"]
        case "native": return ["nativeMessaging"]
        default: return []
        }
    }

    static func gate(declared: [String]?, hosts: [String]? = nil,
                     optional: [String]? = nil, namespace: String,
                     function: String = "", args: [Any] = []) -> GateResult {
        guard let declared else { return .allow }   // legacy packages keep compatibility
        let ns = normalize(namespace)
        let required = requiredPermissions(for: ns) ?? []
        let declaredIds = Set(unique(declared).map(normalize))
        let optionalIds = Set(unique(optional ?? []).map(normalize))
        let hostList = hosts ?? []
        if !required.isEmpty {
            guard let matched = required.first(where: { declaredIds.contains(normalize($0)) }) else {
                if required.contains(where: { optionalIds.contains(normalize($0)) }) {
                    return .deny(code: "permission-optional-not-granted",
                                 message: "Extension optional permission '\(required[0])' is not granted for \(ns)")
                }
                return .deny(code: "permission-not-declared",
                             message: "Extension did not declare the \(ns) permission")
            }
            let capability = capability(for: matched)
            guard capability.supported else {
                return .deny(code: "permission-unsupported",
                             message: "Extension permission '\(matched)' is not supported by Desire")
            }
            if capability.hostScoped {
                guard !hostList.isEmpty else {
                    return .deny(code: "permission-host-scope-denied",
                                 message: "Extension host permissions are required for \(ns)")
                }
                if let first = args.first as? [String: Any] {
                    var urlString: String?
                    if let url = first["url"] as? String { urlString = url }
                    else if let target = first["target"] as? [String: Any],
                            let url = target["url"] as? String { urlString = url }
                    if let urlString, let url = URL(string: urlString), !urlString.isEmpty {
                        guard hostList.contains(where: { hostPatternMatches($0, url: url) }) else {
                            return .deny(code: "permission-host-scope-denied",
                                         message: "URL is outside the extension's host permissions")
                        }
                    }
                }
            }
        }
        return .allow
    }
}
