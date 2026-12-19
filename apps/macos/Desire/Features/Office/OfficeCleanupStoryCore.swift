import Foundation

/// Office 全故事区清理 / PPTX 现代线程批注纯逻辑（v0.9.44 O-17，Foundation-only）。
///
/// DOCX 故事区发现/计数/验证与 PPTX modern threaded comments 的结构校验、标记
/// 清理（`p188:cm`）都放在这里；解包/重打包/输出守卫/原子安装仍在
/// `OfficeCleanupService`。源文档永远只读，遇到未知现代结构一律 fail-closed。
nonisolated enum OfficeCleanupStoryCore {
    static let maxDocxStoryParts = 64
    static let maxStoryPartBytes = 20 * 1024 * 1024
    static let maxModernCommentParts = 200
    static let maxModernCommentPartBytes = 20 * 1024 * 1024
    static let modernNamespaceMarker = "powerpoint/2018/8/main"

    // MARK: - DOCX 故事区

    /// `word/document.xml`、`word/header*.xml`、`word/footer*.xml`、
    /// `word/footnotes.xml`、`word/endnotes.xml`。
    static func isDocxStoryPart(_ path: String) -> Bool {
        let lower = OfficeCleanupCore.normalizedPartPath(path)
        if lower == "word/document.xml" || lower == "word/footnotes.xml"
            || lower == "word/endnotes.xml" {
            return true
        }
        guard lower.hasPrefix("word/"), lower.hasSuffix(".xml") else { return false }
        let base = (lower as NSString).lastPathComponent
        return base.hasPrefix("header") || base.hasPrefix("footer")
    }

    static func sortDocxStoryParts(_ paths: [String]) -> [String] {
        paths.sorted { lhs, rhs in
            let l = OfficeCleanupCore.normalizedPartPath(lhs)
            let r = OfficeCleanupCore.normalizedPartPath(rhs)
            let lDoc = l == "word/document.xml"
            let rDoc = r == "word/document.xml"
            if lDoc != rDoc { return lDoc }
            return l < r
        }
    }

    static func docxStoryParts(presentParts: [String]) -> [String] {
        sortDocxStoryParts(presentParts.filter { isDocxStoryPart($0) })
    }

    static func docxStoryPartNames(storyXMLs: [String: String]) -> [String] {
        sortDocxStoryParts(storyXMLs.keys.filter { isDocxStoryPart($0) })
    }

    static func docxCommentEntryCount(commentsXML: String?) -> Int {
        countMatches(in: commentsXML ?? "", pattern: #"<w:comment\b"#)
    }

    static func docxCommentAnchorCount(storyXMLs: [String: String]) -> Int {
        storyXMLs.values.reduce(0) { partial, xml in
            partial + countMatches(in: xml, pattern: #"<w:commentRangeStart\b"#)
        }
    }

    static func docxRevisionCounts(storyXMLs: [String: String])
        -> (simple: Int, complex: Int) {
        var simple = 0
        var complex = 0
        for path in sortDocxStoryParts(Array(storyXMLs.keys)) {
            guard let xml = storyXMLs[path] else { continue }
            let revisions = DocxRevisionCore.parseRevisions(xml)
            simple += revisions.filter(\.isSimple).count
            complex += revisions.filter { !$0.isSimple }.count
        }
        return (simple, complex)
    }

    /// 输出回读：所有故事区 well-formed；按选项确认真干净；复杂修订计数不丢。
    static func verifyDocxStories(
        storyXMLs: [String: String], removeComments: Bool,
        revisionsMode: OfficeCleanupCore.RevisionsMode?,
        expectedComplexRevisionCount: Int
    ) -> Bool {
        var complexTotal = 0
        for path in sortDocxStoryParts(Array(storyXMLs.keys)) {
            guard let xml = storyXMLs[path], OfficeCleanupCore.isWellFormedXML(xml) else {
                return false
            }
            if removeComments && OfficeCleanupCore.hasCommentMarkers(xml) {
                return false
            }
            if revisionsMode != nil {
                let revisions = DocxRevisionCore.parseRevisions(xml)
                if revisions.contains(where: \.isSimple) { return false }
                complexTotal += revisions.filter { !$0.isSimple }.count
            }
        }
        if revisionsMode != nil && complexTotal != expectedComplexRevisionCount {
            return false
        }
        return true
    }

    // MARK: - PPTX 现代批注路径

    /// 只认 `ppt/comments/modernComment*.xml`（大小写不敏感，单层文件名）。
    static func isRecognizedModernCommentPart(_ path: String) -> Bool {
        let lower = OfficeCleanupCore.normalizedPartPath(path)
        let components = lower.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 3,
              components[0] == "ppt", components[1] == "comments" else { return false }
        let base = String(components[2])
        return base.hasPrefix("moderncomment") && base.hasSuffix(".xml")
            && base.count >= "moderncomment.xml".count
    }

    /// 可能携带 `p188:*` 标记的普通 XML（幻灯片/版式/备注/母版/演示文稿等）。
    static func isModernMarkerScanPart(_ path: String) -> Bool {
        let lower = OfficeCleanupCore.normalizedPartPath(path)
        guard lower.hasPrefix("ppt/"), lower.hasSuffix(".xml") else { return false }
        if lower.hasPrefix("ppt/comments/") || lower == "ppt/commentauthors.xml" {
            return false
        }
        return true
    }

    /// 分析 PPTX 现代结构时需要的全部文本部件（所有 `.rels`、`[Content_Types].xml`、
    /// `ppt/**/*.xml` 以及文件名带 moderncomment 的 XML/rels）。
    static func isPPTXAnalysisTextPart(_ path: String) -> Bool {
        let lower = OfficeCleanupCore.normalizedPartPath(path)
        if lower == "[content_types].xml" { return true }
        if lower.hasSuffix(".rels") { return true }
        if lower.hasPrefix("ppt/") && lower.hasSuffix(".xml") { return true }
        if lower.contains("moderncomment") && (lower.hasSuffix(".xml") || lower.hasSuffix(".rels")) {
            return true
        }
        return false
    }

    // MARK: - PPTX 现代结构分析（fail-closed）

    struct ModernAnalysis: Equatable, Sendable {
        var modernParts: [String]
        var markerParts: [String]
        var supported: Bool
        var failure: OfficeCleanupCore.Failure?
    }

    static func analyzePPTXModern(presentParts: [String], fileTexts: [String: String])
        -> ModernAnalysis {
        var byLower: [String: String] = [:]
        for (path, text) in fileTexts {
            byLower[OfficeCleanupCore.normalizedPartPath(path)] = text
        }
        let presentLower = Set(presentParts.map { OfficeCleanupCore.normalizedPartPath($0) })
        let oldModern = presentParts.filter { OfficeCleanupCore.isPPTXModernCommentPath($0) }
        let recognized = oldModern.filter { isRecognizedModernCommentPart($0) }
            .sorted { $0.lowercased() < $1.lowercased() }
        if recognized.count > maxModernCommentParts {
            return ModernAnalysis(
                modernParts: recognized, markerParts: [], supported: false,
                failure: .invalidPackage)
        }
        if oldModern.count != recognized.count {
            return ModernAnalysis(
                modernParts: oldModern.sorted(), markerParts: [], supported: false,
                failure: .modernCommentsUnsupported)
        }
        for path in presentParts {
            let lower = OfficeCleanupCore.normalizedPartPath(path)
            guard lower.contains("moderncomment") else { continue }
            if lower.hasSuffix(".xml") { continue }
            if lower.hasSuffix(".rels") && lower.hasPrefix("ppt/comments/_rels/") { continue }
            return ModernAnalysis(
                modernParts: oldModern.sorted(), markerParts: [], supported: false,
                failure: .modernCommentsUnsupported)
        }
        for path in recognized {
            let lower = OfficeCleanupCore.normalizedPartPath(path)
            guard let xml = byLower[lower], isValidModernCommentPartXML(xml) else {
                return ModernAnalysis(
                    modernParts: recognized, markerParts: [], supported: false,
                    failure: .modernCommentsUnsupported)
            }
        }
        if presentLower.contains("[content_types].xml") {
            guard let types = byLower["[content_types].xml"],
                  validateModernContentTypes(types, presentLower: presentLower) else {
                return ModernAnalysis(
                    modernParts: recognized, markerParts: [], supported: false,
                    failure: .modernCommentsUnsupported)
            }
        } else {
            return ModernAnalysis(
                modernParts: recognized, markerParts: [], supported: false,
                failure: .invalidPackage)
        }
        var markerParts: [String] = []
        for path in presentParts.sorted() where isModernMarkerScanPart(path) {
            let lower = OfficeCleanupCore.normalizedPartPath(path)
            guard let xml = byLower[lower] else {
                return ModernAnalysis(
                    modernParts: recognized, markerParts: [], supported: false,
                    failure: .invalidPackage)
            }
            switch stripModernCommentMarkers(from: xml) {
            case .success(let cleaned):
                if cleaned != xml { markerParts.append(path) }
            case .failure:
                return ModernAnalysis(
                    modernParts: recognized, markerParts: [], supported: false,
                    failure: .modernCommentsUnsupported)
            }
        }
        for path in presentParts.sorted() where OfficeCleanupCore.normalizedPartPath(path).hasSuffix(".rels") {
            let lower = OfficeCleanupCore.normalizedPartPath(path)
            if lower.hasPrefix("ppt/comments/_rels/") { continue }
            guard let xml = byLower[lower] else {
                return ModernAnalysis(
                    modernParts: recognized, markerParts: [], supported: false,
                    failure: .invalidPackage)
            }
            guard validateModernRelationships(
                xml, relsPath: path, presentLower: presentLower) else {
                return ModernAnalysis(
                    modernParts: recognized, markerParts: [], supported: false,
                    failure: .modernCommentsUnsupported)
            }
        }
        return ModernAnalysis(
            modernParts: recognized, markerParts: markerParts, supported: true,
            failure: nil)
    }

    static func isValidModernCommentPartXML(_ xml: String) -> Bool {
        guard OfficeCleanupCore.isWellFormedXML(xml) else { return false }
        let probe = RootElementProbe()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = probe
        guard parser.parse() else { return false }
        return (probe.rootName ?? "").lowercased() == "p188:cmlst"
    }

    static func validateModernContentTypes(_ xml: String, presentLower: Set<String>) -> Bool {
        guard xml.lowercased().contains("moderncomment") else { return true }
        guard OfficeCleanupCore.isWellFormedXML(xml) else { return false }
        let tags = tagsMatching(
            in: xml, pattern: #"<Override\b[^>]*?/>|<Override\b[^>]*>.*?</Override>"#)
        var sawModern = false
        for tag in tags {
            guard let partName = attributeValue("PartName", in: tag) else { continue }
            let normalized = OfficeCleanupCore.normalizedPartPath(partName)
            guard normalized.contains("moderncomment") else { continue }
            sawModern = true
            guard isRecognizedModernCommentPart(normalized),
                  presentLower.contains(normalized) else { return false }
        }
        return sawModern
    }

    static func validateModernRelationships(
        _ xml: String, relsPath: String, presentLower: Set<String>
    ) -> Bool {
        let lowerXML = xml.lowercased()
        guard lowerXML.contains("comment") || lowerXML.contains("modern") else { return true }
        guard OfficeCleanupCore.isWellFormedXML(xml) else { return false }
        let tags = tagsMatching(
            in: xml, pattern: #"<Relationship\b[^>]*?/>|<Relationship\b[^>]*>.*?</Relationship>"#)
        for tag in tags {
            let type = attributeValue("Type", in: tag) ?? ""
            let target = attributeValue("Target", in: tag) ?? ""
            let typeLower = type.lowercased()
            let targetLower = target.lowercased()
            let modernLike = typeLower.contains("modern")
                || targetLower.contains("moderncomment")
                || typeLower.contains("2018/10/relationships/comments")
                || typeLower.contains("2018/8/relationships/comments")
            if modernLike {
                guard isKnownModernPPTXCommentRelationshipType(typeLower),
                      let resolved = resolveRelationshipTarget(
                        relsPath: relsPath, target: target),
                      isRecognizedModernCommentPart(resolved),
                      presentLower.contains(resolved) else { return false }
                continue
            }
            if typeLower.contains("comment") {
                guard typeLower.contains("/comments")
                    || typeLower.contains("commentauthors") else { return false }
            }
        }
        return true
    }

    static func isKnownModernPPTXCommentRelationshipType(_ typeLower: String) -> Bool {
        typeLower.contains("microsoft.com/office/2018/")
            && typeLower.contains("/relationships/comments")
    }

    static func resolveRelationshipTarget(relsPath: String, target: String) -> String? {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("://"),
              !trimmed.lowercased().hasPrefix("mailto:") else { return nil }
        let normalizedRels = OfficeCleanupCore.normalizedPartPath(relsPath)
        let relsNS = normalizedRels as NSString
        let relsDir = relsNS.deletingLastPathComponent
        var sourceDir = relsDir
        if (sourceDir as NSString).lastPathComponent == "_rels" {
            sourceDir = (sourceDir as NSString).deletingLastPathComponent
        }
        var rawPath: String
        if trimmed.hasPrefix("/") {
            rawPath = String(trimmed.dropFirst())
        } else if sourceDir.isEmpty {
            rawPath = trimmed
        } else {
            rawPath = sourceDir + "/" + trimmed
        }
        var components: [String] = []
        for component in rawPath.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." { continue }
            if component == ".." {
                if components.popLast() == nil { return nil }
                continue
            }
            components.append(String(component))
        }
        return components.joined(separator: "/").lowercased()
    }

    // MARK: - PPTX 现代标记清理

    /// 移除普通 XML 里的 `<p188:cm .../>` / `<p188:cm>...</p188:cm>` 标记。
    /// 任何未知 `p188:*` 元素/属性、未知命名空间绑定或 `moderncomment` 文本都 fail-closed。
    static func stripModernCommentMarkers(from xml: String) -> Result<String, OfficeCleanupCore.Failure> {
        let lower = xml.lowercased()
        if lower.contains("moderncomment") {
            return .failure(.modernCommentsUnsupported)
        }
        let hasMarkerToken = lower.contains("p188:")
        let hasModernNamespace = lower.contains(modernNamespaceMarker)
        if !hasMarkerToken && !hasModernNamespace {
            return .success(xml)
        }
        if hasUnsupportedModernNamespaceBinding(xml) {
            return .failure(.modernCommentsUnsupported)
        }
        guard OfficeCleanupCore.isWellFormedXML(xml) else {
            return .failure(.modernCommentsUnsupported)
        }
        let validator = ModernMarkerValidator()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = validator
        guard parser.parse(), !validator.unsupported else {
            return .failure(.modernCommentsUnsupported)
        }
        guard validator.sawMarker else { return .success(xml) }
        var cleaned = replacingMatches(
            in: xml,
            pattern: #"<p188:cm\b(?:[^>"']|"[^"]*"|'[^']*')*/>"#,
            options: [])
        cleaned = replacingMatches(
            in: cleaned,
            pattern: #"<p188:cm\b(?:[^>"']|"[^"]*"|'[^']*')*>.*?</p188:cm>"#,
            options: [.dotMatchesLineSeparators])
        guard OfficeCleanupCore.isWellFormedXML(cleaned),
              !hasResidualModernMarkers(cleaned) else {
            return .failure(.modernCommentsUnsupported)
        }
        return .success(cleaned)
    }

    static func hasResidualModernMarkers(_ xml: String) -> Bool {
        if xml.lowercased().contains("moderncomment") { return true }
        guard xml.contains("p188:") else { return false }
        guard OfficeCleanupCore.isWellFormedXML(xml) else { return true }
        let probe = P188TagProbe()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = probe
        guard parser.parse() else { return true }
        return probe.found
    }

    private static func hasUnsupportedModernNamespaceBinding(_ xml: String) -> Bool {
        let pattern = #"xmlns(?::([A-Za-z_][A-Za-z0-9_.-]*))?\s*=\s*["']([^"']*)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return true
        }
        let ns = xml as NSString
        for match in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let prefixRange = match.range(at: 1)
            let valueRange = match.range(at: 2)
            let prefix = prefixRange.location == NSNotFound
                ? "" : ns.substring(with: prefixRange).lowercased()
            let value = valueRange.location == NSNotFound
                ? "" : ns.substring(with: valueRange).lowercased()
            let touchesModern = value.contains(modernNamespaceMarker)
                || (prefix == "p188" && value.contains("p188"))
            guard touchesModern || prefix == "p188" else { continue }
            if prefix != "p188" { return true }
            if !value.contains(modernNamespaceMarker) && !value.contains("p188") {
                return true
            }
        }
        return false
    }

    // MARK: - 工具

    private static func countMatches(in text: String, pattern: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func tagsMatching(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }

    private static func attributeValue(_ name: String, in tag: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = "\\b\(escaped)\\s*=\\s*[\"']([^\"']*)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(
                in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let range = Range(match.range(at: 1), in: tag) else { return nil }
        return String(tag[range])
    }

    private static func replacingMatches(
        in text: String, pattern: String, options: NSRegularExpression.Options
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }
}

private nonisolated final class RootElementProbe: NSObject, XMLParserDelegate {
    var rootName: String?

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        if rootName == nil { rootName = elementName }
    }
}

private nonisolated final class ModernMarkerValidator: NSObject, XMLParserDelegate {
    var unsupported = false
    var sawMarker = false
    private var markerDepth = 0
    private let modernNamespaceMarker = "powerpoint/2018/8/main"

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        if elementName == "p188:cm" {
            if markerDepth > 0 { unsupported = true }
            markerDepth += 1
            sawMarker = true
        } else if elementName.hasPrefix("p188:") {
            unsupported = true
        }
        for (name, value) in attributeDict {
            if name.hasPrefix("p188:") {
                unsupported = true
            } else if name == "xmlns:p188" {
                let lower = value.lowercased()
                if !lower.contains("p188") && !lower.contains(modernNamespaceMarker) {
                    unsupported = true
                }
            } else if name == "xmlns" || name.hasPrefix("xmlns:") {
                if value.lowercased().contains(modernNamespaceMarker) {
                    unsupported = true
                }
            }
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "p188:cm" {
            markerDepth = max(0, markerDepth - 1)
        }
    }
}

private nonisolated final class P188TagProbe: NSObject, XMLParserDelegate {
    var found = false

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        if elementName.hasPrefix("p188:") { found = true }
        for name in attributeDict.keys where name.hasPrefix("p188:") {
            found = true
        }
    }
}
