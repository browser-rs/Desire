import Foundation

/// 办公文档属性解析/脱敏纯逻辑（v0.9.41 O-14，Foundation-only）。
///
/// 只处理 docProps core/app/custom 的字段解析、XML 清理与输出路径校验；
/// 不解压重打包、不写文件、不返回自定义属性值。
nonisolated enum OfficeMetadataCore {
    static let maxMetadataPartBytes = 256 * 1024
    static let maxParsedFields = 64
    static let maxCustomProperties = 64
    static let maxPropertyValueChars = 1024
    static let maxPreviewChars = 120

    struct Field: Identifiable, Equatable, Sendable {
        var id: String { key }
        var key: String
        var label: String
        var valuePreview: String
        var present: Bool
    }

    struct CustomProperty: Equatable, Sendable {
        var name: String
        var valueLength: Int
    }

    struct Snapshot: Equatable, Sendable {
        var kind: String
        var fields: [Field]
        var customProperties: [CustomProperty]
        var hasPersonalMetadata: Bool
        var warnings: [String]
    }

    struct SanitizeOptions: Equatable, Sendable {
        var keepTitle: Bool = true
        var keepSubject: Bool = true
    }

    enum Error: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case notFound = "not-found"
        case unsupportedType = "unsupported-type"
        case encryptedOrLegacy = "encrypted-or-legacy-format"
        case invalidPackage = "invalid-package"
        case metadataTooLarge = "metadata-too-large"
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    private static let coreFields: [(key: String, tag: String)] = [
        ("creator", "creator"), ("lastModifiedBy", "lastModifiedBy"),
        ("created", "created"), ("modified", "modified"),
        ("lastPrinted", "lastPrinted"), ("revision", "revision"),
        ("keywords", "keywords"), ("category", "category"),
        ("contentStatus", "contentStatus"), ("title", "title"),
        ("subject", "subject"), ("description", "description"),
    ]
    private static let appFields: [(key: String, tag: String)] = [
        ("company", "Company"), ("manager", "Manager"),
        ("hyperlinkBase", "HyperlinkBase"), ("template", "Template"),
    ]
    /// 脱敏时从 core.xml 清除的字段（title/subject 由 options 控制）。
    static let coreCleanLocalNames = [
        "creator", "lastModifiedBy", "created", "modified", "lastPrinted",
        "revision", "keywords", "category", "contentStatus", "description",
    ]
    static let appCleanLocalNames = ["Company", "Manager", "HyperlinkBase", "Template"]
    static let personalFieldKeys: Set<String> = [
        "creator", "lastModifiedBy", "created", "modified", "lastPrinted",
        "revision", "keywords", "category", "contentStatus", "description",
        "company", "manager", "hyperlinkBase", "template",
    ]

    static func validateOutput(source: URL, output: URL, overwrite: Bool) -> Result<URL, Error> {
        let sourceURL = source.standardizedFileURL
        let outputURL = output.standardizedFileURL
        let ext = sourceURL.pathExtension.lowercased()
        guard ["docx", "pptx", "xlsx"].contains(ext) else { return .failure(.unsupportedType) }
        guard outputURL.pathExtension.lowercased() == ext else { return .failure(.invalidOutput) }
        if outputURL.path == sourceURL.path { return .failure(.invalidOutput) }
        let bak = sourceURL.path + ".bak"
        if outputURL.path == bak || outputURL.pathExtension.lowercased() == "bak"
            || outputURL.lastPathComponent.hasSuffix(".bak") {
            return .failure(.invalidOutput)
        }
        let historyDir = sourceURL.deletingLastPathComponent()
            .appendingPathComponent(".\(sourceURL.lastPathComponent).history", isDirectory: true)
            .standardizedFileURL.path
        let prefix = historyDir.hasSuffix("/") ? historyDir : historyDir + "/"
        if outputURL.path.hasPrefix(prefix) || outputURL.path == historyDir {
            return .failure(.invalidOutput)
        }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: outputURL.deletingLastPathComponent().path, isDirectory: &isDir),
              isDir.boolValue else {
            return .failure(.invalidOutput)
        }
        if fm.fileExists(atPath: outputURL.path) {
            guard let values = try? outputURL.resourceValues(forKeys: [
                .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]),
                values.isSymbolicLink != true, values.isDirectory != true,
                values.isRegularFile == true else {
                return .failure(.invalidOutput)
            }
            if !overwrite { return .failure(.outputExists) }
        }
        return .success(outputURL)
    }

    private static func decodeEntities(_ raw: String) -> String {
        var text = raw
        let map = [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
                   ("&quot;", "\""), ("&apos;", "'")]
        for (entity, value) in map {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        return text
    }

    private static func strippedTags(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    private static func elementFirst(_ xml: String, localName: String) -> String? {
        let name = NSRegularExpression.escapedPattern(for: localName)
        let pattern = #"<(?:(?:[A-Za-z_][\w.-]*):)?"# + name
            + #"(?:\s[^>]*)?>(.*?)</(?:(?:[A-Za-z_][\w.-]*):)?"# + name + #"\s*>"#
            + #"|<(?:(?:[A-Za-z_][\w.-]*):)?"# + name + #"(?:\s[^>]*)?/>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = xml as NSString
        guard let match = regex.firstMatch(in: xml, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        if match.range(at: 1).location == NSNotFound { return "" }
        let raw = ns.substring(with: match.range(at: 1))
        return decodeEntities(strippedTags(raw)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func preview(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxPreviewChars else { return trimmed }
        return String(trimmed.prefix(maxPreviewChars - 1)) + "…"
    }

    private static func isWellFormedXML(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        return parser.parse()
    }

    private static func parseFields(_ xml: String, specs: [(key: String, tag: String)],
                                    malformedCode: String,
                                    warnings: inout [String]) -> [Field] {
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || !trimmed.hasPrefix("<") || !trimmed.contains(">")
            || !isWellFormedXML(trimmed) {
            warnings.append(malformedCode)
        }
        return specs.map { spec in
            let value = elementFirst(xml, localName: spec.tag)
            return Field(key: spec.key, label: spec.key,
                         valuePreview: preview(value ?? ""), present: value != nil)
        }
    }

    static func parseCore(_ xml: String, kind: String) -> (fields: [Field], warnings: [String]) {
        var warnings: [String] = []
        let fields = parseFields(xml, specs: coreFields, malformedCode: "malformed-core",
                                 warnings: &warnings)
        return (fields, warnings)
    }

    static func parseApp(_ xml: String) -> (fields: [Field], warnings: [String]) {
        var warnings: [String] = []
        let fields = parseFields(xml, specs: appFields, malformedCode: "malformed-app",
                                 warnings: &warnings)
        return (fields, warnings)
    }

    static func parseCustom(_ xml: String) -> (properties: [CustomProperty], warnings: [String]) {
        var warnings: [String] = []
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || !trimmed.hasPrefix("<") || !trimmed.contains(">") {
            return ([], ["malformed-custom"])
        }
        let pattern = #"<(?:(?:[A-Za-z_][\w.-]*):)?property\b([^>]*)>(.*?)</(?:(?:[A-Za-z_][\w.-]*):)?property\s*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return ([], warnings)
        }
        let ns = xml as NSString
        var properties: [CustomProperty] = []
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let attrs = ns.substring(with: match.range(at: 1))
            guard let nameRange = attrs.range(of: #"name\s*=\s*"([^"]*)""#, options: .regularExpression) else {
                continue
            }
            let attrText = String(attrs[nameRange])
            let name = attrText
                .replacingOccurrences(of: #"^name\s*=\s*""#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #""$"#, with: "", options: .regularExpression)
            let cleanName = decodeEntities(name).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }
            let rawValue = ns.substring(with: match.range(at: 2))
            let value = decodeEntities(strippedTags(rawValue))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if properties.count >= maxCustomProperties {
                if !warnings.contains("custom-truncated") { warnings.append("custom-truncated") }
                break
            }
            guard value.count <= maxPropertyValueChars * 16 else {
                if !warnings.contains("custom-value-truncated") { warnings.append("custom-value-truncated") }
                continue
            }
            properties.append(CustomProperty(
                name: String(cleanName.prefix(maxPreviewChars)),
                valueLength: value.count))
        }
        if matches.isEmpty && !trimmed.contains("<") {
            warnings.append("malformed-custom")
        }
        return (properties, warnings)
    }

    static func stripElements(_ xml: String, tags: [String]) -> String {
        var result = xml
        for tag in tags {
            let name = NSRegularExpression.escapedPattern(for: tag)
            let pattern = #"<(?:(?:[A-Za-z_][\w.-]*):)?"# + name + #"(?:\s[^>]*)?/>"#
                + #"|<(?:(?:[A-Za-z_][\w.-]*):)?"# + name + #"(?:\s[^>]*)?>.*?</(?:(?:[A-Za-z_][\w.-]*):)?"# + name + #"\s*>"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
                continue
            }
            let ns = result as NSString
            result = regex.stringByReplacingMatches(
                in: result, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        return result
    }

    static func sanitizeCoreXML(_ xml: String, kind: String, options: SanitizeOptions) -> String {
        var tags = coreCleanLocalNames
        if !options.keepTitle { tags.append("title") }
        if !options.keepSubject { tags.append("subject") }
        return stripElements(xml, tags: tags)
    }

    static func sanitizeAppXML(_ xml: String) -> String {
        stripElements(xml, tags: appCleanLocalNames)
    }

    static func hasPersonalMetadata(fields: [Field], customProperties: [CustomProperty]) -> Bool {
        if !customProperties.isEmpty { return true }
        return fields.contains { personalFieldKeys.contains($0.key) && $0.present }
    }
}
