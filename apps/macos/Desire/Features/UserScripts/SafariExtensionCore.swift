import Foundation

/// Safari `.safariextension` 旧包的 Info.plist 解析（v0.9.16 ①-1，Foundation-only）。
///
/// 只做“能装、能跑内容脚本/popup”的最小映射；**不执行** `safari.*` 私有 API。
/// 旧包没有 manifest.json，安装器先看 manifest，缺失时才走这里。
nonisolated enum SafariExtensionCore {
    struct ContentScript: Equatable, Sendable {
        enum RunAt: String, Equatable, Sendable {
            case documentStart = "document_start"
            case documentEnd = "document_end"
        }

        var path: String
        var matches: [String]
        var excludeMatches: [String]
        var runAt: RunAt
    }

    struct Package: Equatable, Sendable {
        var name: String
        var identifier: String
        var version: String
        var description: String
        var author: String
        var website: String?
        var scripts: [ContentScript]
        var styles: [String]
        var popupPath: String?
        var iconPath: String?
    }

    static func parse(infoPlist data: Data) -> Package? {
        guard let object = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil),
              let root = object as? [String: Any] else { return nil }
        let name = (root["CFBundleName"] as? String)
            ?? (root["CFBundleDisplayName"] as? String) ?? ""
        let identifier = (root["CFBundleIdentifier"] as? String) ?? ""
        guard !name.isEmpty || !identifier.isEmpty else { return nil }

        var scripts: [ContentScript] = []
        var styles: [String] = []
        if let content = root["Content"] as? [String: Any] {
            scripts += parseScripts(content["Scripts"])
            styles += parseStyles(content["Styles"])
        }
        // 老式顶层 Start/End 脚本（Safari 5 之前的写法，仍偶见）。
        if let start = normalizePath(root["Start"] as? String) {
            scripts.append(ContentScript(path: start, matches: ["*"],
                                         excludeMatches: [],
                                         runAt: .documentStart))
        }
        if let end = normalizePath(root["End"] as? String) {
            scripts.append(ContentScript(path: end, matches: ["*"],
                                         excludeMatches: [],
                                         runAt: .documentEnd))
        }

        var popupPath: String?
        var iconPath: String?
        if let toolbar = root["Toolbar"] as? [String: Any],
           let items = toolbar["Items"] as? [[String: Any]],
           let first = items.first {
            if let popover = normalizePath(first["Popover"] as? String),
               popover.lowercased().hasSuffix(".html") {
                popupPath = popover
            }
            iconPath = normalizePath(first["Image"] as? String)
        }
        if popupPath == nil,
           let popover = normalizePath(root["Popover"] as? String),
           popover.lowercased().hasSuffix(".html") {
            popupPath = popover
        }

        guard !scripts.isEmpty || !styles.isEmpty || popupPath != nil else {
            return nil
        }
        let version = (root["CFBundleShortVersionString"] as? String)
            ?? (root["CFBundleVersion"] as? String) ?? "1.0"
        return Package(
            name: name.isEmpty ? identifier : name,
            identifier: identifier,
            version: version,
            description: (root["Description"] as? String) ?? "",
            author: (root["Author"] as? String) ?? "",
            website: root["Website"] as? String,
            scripts: scripts,
            styles: styles,
            popupPath: popupPath,
            iconPath: iconPath)
    }

    private static func parseScripts(_ raw: Any?) -> [ContentScript] {
        guard let list = raw as? [Any] else { return [] }
        return list.compactMap { item in
            if let path = normalizePath(item as? String) {
                return ContentScript(path: path, matches: ["*"],
                                     excludeMatches: [], runAt: .documentEnd)
            }
            guard let dict = item as? [String: Any],
                  let path = normalizePath(dict["Path"] as? String) else { return nil }
            let whitelist = (dict["Whitelist"] as? [String] ?? [])
                .filter { !$0.isEmpty }
            let blacklist = (dict["Blacklist"] as? [String] ?? [])
                .filter { !$0.isEmpty }
            let runAt = ContentScript.RunAt(
                rawValue: (dict["RunAt"] as? String) ?? "") ?? .documentEnd
            return ContentScript(
                path: path,
                matches: whitelist.isEmpty ? ["*"] : whitelist,
                excludeMatches: blacklist,
                runAt: runAt)
        }
    }

    private static func parseStyles(_ raw: Any?) -> [String] {
        guard let list = raw as? [Any] else { return [] }
        return list.compactMap { item in
            if let path = normalizePath(item as? String) { return path }
            return normalizePath((item as? [String: Any])?["Path"] as? String)
        }
    }

    private static func normalizePath(_ raw: String?) -> String? {
        ExtensionManifestCore.normalizePath(raw)
    }
}
