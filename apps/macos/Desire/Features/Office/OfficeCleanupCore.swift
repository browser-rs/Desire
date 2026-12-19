import Foundation

/// Office 批注/修订/宏清理副本纯逻辑（v0.9.42 O-15，Foundation-only）。
///
/// 只做 XML 变换、部件/关系/Content_Types 规则与选项校验；解包/重打包/
/// 输出守卫/回读校验在 `OfficeCleanupService`。源文档永远只读。
nonisolated enum OfficeCleanupCore {
    enum RevisionsMode: String, Codable, Sendable {
        case accept
        case reject
    }

    struct Options: Equatable, Sendable {
        var removeComments: Bool = false
        var revisionsMode: RevisionsMode? = nil
        var removeMacros: Bool = false
        /// v0.9.44 O-17：仅 PPTX 且与 `removeComments` 一起显式开启现代线程批注清理。
        var removeModernComments: Bool = false
    }

    struct Preview: Equatable, Sendable {
        var kind: String
        var commentCount: Int
        var modernCommentCount: Int
        var revisionCount: Int
        var complexRevisionCount: Int
        var macroParts: [String]
        var hasSignatures: Bool
        var capabilities: [String: Bool]
        var warnings: [String]
        /// DOCX 已覆盖的全部故事区部件（含 document.xml）。
        var storyParts: [String] = []
        /// PPTX 检测到的现代线程批注部件名。
        var modernCommentParts: [String] = []

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "kind": kind,
                "commentCount": commentCount,
                "modernCommentCount": modernCommentCount,
                "revisionCount": revisionCount,
                "complexRevisionCount": complexRevisionCount,
                "macroParts": macroParts,
                "hasSignatures": hasSignatures,
                "capabilities": capabilities,
                "warnings": warnings,
                "storyParts": storyParts,
                "modernCommentParts": modernCommentParts,
            ]
        }
    }

    struct RemovedCounts: Codable, Equatable, Sendable {
        var comments: Int
        var revisionsAccepted: Int
        var revisionsRejected: Int
        var revisionsSkipped: Int
        var macros: Int
        var modernComments: Int? = nil
        var storyPartsCleaned: Int? = nil

        var bridgeJSON: [String: Any] {
            [
                "comments": comments,
                "revisionsAccepted": revisionsAccepted,
                "revisionsRejected": revisionsRejected,
                "revisionsSkipped": revisionsSkipped,
                "macros": macros,
                "modernComments": modernComments ?? 0,
                "storyPartsCleaned": storyPartsCleaned ?? 0,
            ]
        }
    }

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case notFound = "not-found"
        case unsupportedType = "unsupported-type"
        case encryptedOrLegacy = "encrypted-or-legacy-format"
        case invalidPackage = "invalid-package"
        case modernCommentsUnsupported = "unsupported-modern-comments"
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    static let maxFiles = 5000
    static let maxTotalBytes: Int64 = 100 * 1024 * 1024

    private static let docxCommentPartNames: Set<String> = [
        "word/comments.xml", "word/commentsextended.xml",
        "word/commentsids.xml", "word/people.xml",
    ]
    private static let pptxCommentPartPrefixes = ["ppt/comments/"]
    private static let pptxAuthorsPartName = "ppt/commentauthors.xml"

    static func macroPartWhitelist(kind: String) -> [String] {
        switch kind.lowercased() {
        case "docx": return ["word/vbaProject.bin", "word/vbaData.xml"]
        case "pptx": return ["ppt/vbaProject.bin", "ppt/vbaData.xml"]
        case "xlsx": return ["xl/vbaProject.bin"]
        default: return []
        }
    }

    static func normalizedPartPath(_ path: String) -> String {
        var lower = path.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while lower.hasPrefix("/") { lower.removeFirst() }
        return lower
    }

    static func macroParts(kind: String, presentParts: [String]) -> [String] {
        let whitelist = Set(macroPartWhitelist(kind: kind).map { $0.lowercased() })
        return presentParts.filter { whitelist.contains(normalizedPartPath($0)) }.sorted()
    }

    static func hasSignatures(partPaths: [String]) -> Bool {
        partPaths.contains { path in
            let lower = normalizedPartPath(path)
            return lower.hasPrefix("_xmlsignatures/") || lower.contains("/_xmlsignatures/")
        }
    }

    static func isDocxCommentPart(_ path: String) -> Bool {
        docxCommentPartNames.contains(normalizedPartPath(path))
    }

    static func isPPTXModernCommentPath(_ path: String) -> Bool {
        let lower = normalizedPartPath(path)
        return lower.contains("moderncomment") && lower.hasSuffix(".xml")
    }

    static func isPPTXCommentAuthorsPart(_ path: String) -> Bool {
        normalizedPartPath(path) == pptxAuthorsPartName
    }

    static func isPPTXLegacyCommentPart(_ path: String) -> Bool {
        let lower = normalizedPartPath(path)
        return pptxCommentPartPrefixes.contains(where: { lower.hasPrefix($0) })
            && lower.hasSuffix(".xml") && !isPPTXModernCommentPath(path)
    }

    static func partRelsPath(for part: String) -> String {
        let ns = part as NSString
        let dir = ns.deletingLastPathComponent
        let base = ns.lastPathComponent
        return dir.isEmpty ? "_rels/\(base).rels" : "\(dir)/_rels/\(base).rels"
    }

    static func isDocxCommentRelsPart(_ path: String) -> Bool {
        let lower = normalizedPartPath(path)
        for part in docxCommentPartNames {
            if lower == partRelsPath(for: part).lowercased() { return true }
        }
        return false
    }

    static func isPPTXCommentRelsPart(_ path: String) -> Bool {
        let lower = normalizedPartPath(path)
        if lower == partRelsPath(for: "ppt/commentAuthors.xml").lowercased() { return true }
        return lower.hasPrefix("ppt/comments/_rels/")
    }

    static func isWellFormedXML(_ xml: String) -> Bool {
        guard let data = xml.data(using: .utf8) else { return false }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        return parser.parse()
    }

    // MARK: - 选项 / 输出

    static func validateOptions(_ options: Options, kind: String, preview: Preview) -> Failure? {
        let normalizedKind = kind.lowercased()
        guard ["docx", "pptx", "xlsx"].contains(normalizedKind) else {
            return .unsupportedType
        }
        if options.removeModernComments {
            guard normalizedKind == "pptx", options.removeComments else {
                return .invalidInput
            }
        }
        guard options.removeComments || options.revisionsMode != nil || options.removeMacros else {
            return .invalidInput
        }
        switch normalizedKind {
        case "docx":
            return nil
        case "pptx":
            if options.revisionsMode != nil { return .invalidInput }
            if options.removeComments && preview.modernCommentCount > 0
                && !options.removeModernComments {
                return .modernCommentsUnsupported
            }
            if options.removeComments && options.removeModernComments
                && !(preview.capabilities["removeModernComments"] ?? true) {
                return .modernCommentsUnsupported
            }
            return nil
        case "xlsx":
            if options.removeComments || options.revisionsMode != nil { return .invalidInput }
            return nil
        default:
            return .unsupportedType
        }
    }

    static func validateOutput(source: URL, output: URL, overwrite: Bool) -> Result<URL, Failure> {
        switch OfficeMetadataCore.validateOutput(source: source, output: output, overwrite: overwrite) {
        case .success(let url): return .success(url)
        case .failure(let error):
            switch error {
            case .unsupportedType: return .failure(.unsupportedType)
            case .invalidOutput: return .failure(.invalidOutput)
            case .outputExists: return .failure(.outputExists)
            default: return .failure(.invalidInput)
            }
        }
    }

    // MARK: - DOCX 批注 / 修订

    static func docxCommentCounts(documentXML: String, commentsXML: String?) -> (total: Int, anchors: Int) {
        let total = matchCount(in: commentsXML ?? "", pattern: #"<w:comment\b"#)
        let anchors = matchCount(in: documentXML, pattern: #"<w:commentRangeStart\b"#)
        return (total, anchors)
    }

    static func removeAllDocxCommentMarkup(documentXML: String) -> String {
        var xml = documentXML
        // 只含 commentReference（以及可选 rPr）的空 run 整个删掉。
        xml = replacingMatches(
            in: xml,
            pattern: #"<w:r\b[^>]*>\s*(?:<w:rPr\b[^>]*>.*?</w:rPr>\s*)?(?:<w:commentReference\b[^>]*(?:/>|>.*?</w:commentReference>)\s*)+</w:r>"#,
            options: [.dotMatchesLineSeparators])
        for tag in ["commentRangeStart", "commentRangeEnd"] {
            let paired = #"<w:\#(tag)\b[^>]*(?:/>|>.*?</w:\#(tag)>)"#
            xml = replacingMatches(in: xml, pattern: paired,
                                   options: [.dotMatchesLineSeparators])
        }
        xml = replacingMatches(
            in: xml,
            pattern: #"<w:commentReference\b[^>]*(?:/>|>.*?</w:commentReference>)"#,
            options: [.dotMatchesLineSeparators])
        return xml
    }

    static func applyRevisions(documentXML: String,
                               mode: RevisionsMode) -> DocxRevisionCore.ApplyResult {
        switch mode {
        case .accept: return DocxRevisionCore.accept(documentXML)
        case .reject: return DocxRevisionCore.reject(documentXML)
        }
    }

    static func hasCommentMarkers(_ documentXML: String) -> Bool {
        DocxRevisionCore.containsCommentMarkers(documentXML)
            || documentXML.contains("<w:commentRangeEnd")
    }

    // MARK: - PPTX 现代批注识别

    static func isModernPPTXContent(_ xml: String) -> Bool {
        xml.contains("p188:cm") || xml.lowercased().contains("moderncomment")
    }

    // MARK: - 预检

    static func previewXML(kind: String, documentXML: String?, commentsXML: String?,
                           commentsExtendedXML: String?, commentsIdsXML: String?,
                           peopleXML: String?, pptxCommentFiles: [String: String],
                           macroParts: [String], hasSignatures: Bool,
                           pptxModernCount: Int = 0,
                           docxStoryXMLs: [String: String] = [:],
                           pptxModernParts: [String] = [],
                           pptxModernStructureSupported: Bool = true) -> Preview {
        let normalizedKind = kind.lowercased()
        var commentCount = 0
        var modernCount = max(0, pptxModernCount)
        var revisionCount = 0
        var complexRevisionCount = 0
        var warnings: [String] = []
        var storyParts: [String] = []
        var modernCommentParts: [String] = []
        var capabilities: [String: Bool] = [
            "removeComments": false, "removeRevisions": false, "removeMacros": false,
            "removeModernComments": false,
        ]
        let macroList = Array(Set(macroParts.filter { !$0.isEmpty })).sorted()
        switch normalizedKind {
        case "docx":
            var stories = docxStoryXMLs
            if stories.isEmpty, let documentXML {
                stories["word/document.xml"] = documentXML
            }
            let entries = OfficeCleanupStoryCore.docxCommentEntryCount(commentsXML: commentsXML)
            let anchors = OfficeCleanupStoryCore.docxCommentAnchorCount(storyXMLs: stories)
            commentCount = entries > 0 ? entries : anchors
            let revisions = OfficeCleanupStoryCore.docxRevisionCounts(storyXMLs: stories)
            revisionCount = revisions.simple
            complexRevisionCount = revisions.complex
            storyParts = OfficeCleanupStoryCore.docxStoryPartNames(storyXMLs: stories)
            if complexRevisionCount > 0 { warnings.append("complex-revisions-present") }
            capabilities = [
                "removeComments": true, "removeRevisions": true, "removeMacros": true,
                "removeModernComments": false,
            ]
        case "pptx":
            var legacy = 0
            for (path, xml) in pptxCommentFiles.sorted(by: { $0.key < $1.key }) {
                let lower = normalizedPartPath(path)
                let pathModern = isPPTXModernCommentPath(path)
                let contentModern = isModernPPTXContent(xml)
                if pathModern || contentModern {
                    if !lower.hasSuffix(".rels") && lower != "[content_types].xml" {
                        let markers = matchCount(in: xml, pattern: #"<p188:cm\b"#)
                        modernCount += max(1, markers)
                    }
                }
                if pptxCommentPartPrefixes.contains(where: { lower.hasPrefix($0) })
                    && lower.hasSuffix(".xml") && !pathModern && !contentModern {
                    legacy += matchCount(in: xml, pattern: #"<p:cm\b"#)
                }
            }
            if let documentXML, isModernPPTXContent(documentXML) {
                let markers = matchCount(in: documentXML, pattern: #"<p188:cm\b"#)
                modernCount += max(1, markers)
            }
            if !pptxModernStructureSupported {
                if modernCount == 0 { modernCount = 1 }
                warnings.append("modern-comments-unsupported-structure")
            }
            if modernCount > 0 { warnings.append("modern-comments-present") }
            commentCount = legacy
            modernCommentParts = Array(Set(pptxModernParts)).sorted()
            capabilities = [
                "removeComments": true, "removeRevisions": false, "removeMacros": true,
                "removeModernComments": pptxModernStructureSupported,
            ]
        case "xlsx":
            capabilities = [
                "removeComments": false, "removeRevisions": false, "removeMacros": true,
                "removeModernComments": false,
            ]
        default:
            break
        }
        return Preview(
            kind: normalizedKind, commentCount: commentCount,
            modernCommentCount: modernCount, revisionCount: revisionCount,
            complexRevisionCount: complexRevisionCount, macroParts: macroList,
            hasSignatures: hasSignatures, capabilities: capabilities, warnings: warnings,
            storyParts: storyParts, modernCommentParts: modernCommentParts)
    }

    // MARK: - 关系 / Content_Types 清理

    static func removeDocxCommentRelationships(_ xml: String) -> String {
        removeRelationships(xml) { type, target in
            isDocxCommentRelationship(type: type, target: target)
        }
    }

    static func removePPTXCommentRelationships(_ xml: String) -> String {
        removeRelationships(xml) { type, target in
            isPPTXCommentRelationship(type: type, target: target)
        }
    }

    static func removeMacroRelationships(_ xml: String) -> String {
        removeRelationships(xml) { type, target in
            let typeLower = type.lowercased()
            let targetLower = target.lowercased()
            return typeLower.contains("vbaproject") || typeLower.contains("vbadata")
                || targetLower.contains("vbaproject") || targetLower.contains("vbadata")
        }
    }

    static func removeDocxCommentContentTypes(_ xml: String) -> String {
        removeOverrides(xml, exactNames: docxCommentPartNames, prefixes: [])
    }

    static func removePPTXCommentContentTypes(_ xml: String) -> String {
        removeOverrides(xml, exactNames: [pptxAuthorsPartName],
                        prefixes: pptxCommentPartPrefixes)
    }

    static func removeMacroContentTypes(_ xml: String, kind: String) -> String {
        let names = Set(macroPartWhitelist(kind: kind).map { normalizedPartPath($0) })
        return removeOverrides(xml, exactNames: names, prefixes: [])
    }

    static func isDocxCommentRelationship(type: String, target: String) -> Bool {
        let typeLower = type.lowercased()
        let targetLower = target.lowercased()
        if typeLower.contains("/comments") || typeLower.contains("commentsextended")
            || typeLower.contains("commentsids") || typeLower.contains("/people") {
            return true
        }
        return targetLower.contains("comments.xml") || targetLower.contains("commentsextended.xml")
            || targetLower.contains("commentsids.xml") || targetLower.hasSuffix("people.xml")
            || targetLower.contains("/people.xml")
    }

    static func isPPTXCommentRelationship(type: String, target: String) -> Bool {
        let typeLower = type.lowercased()
        let targetLower = target.lowercased()
        if typeLower.contains("/comments") || typeLower.contains("commentauthors")
            || typeLower.contains("moderncomment") {
            return true
        }
        return targetLower.contains("comments/") || targetLower.contains("commentauthors.xml")
            || targetLower.contains("moderncomment")
    }

    static func removeRelationships(_ xml: String,
                                    matching predicate: (String, String) -> Bool) -> String {
        let pattern = #"<Relationship\b[^>]*?/>|<Relationship\b[^>]*>.*?</Relationship>"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return xml
        }
        let original = xml as NSString
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: original.length))
        guard !matches.isEmpty else { return xml }
        let output = NSMutableString(string: xml)
        for match in matches.reversed() {
            let tag = original.substring(with: match.range)
            let type = attributeValue("Type", in: tag) ?? ""
            let target = attributeValue("Target", in: tag) ?? ""
            if predicate(type, target) {
                output.replaceCharacters(in: match.range, with: "")
            }
        }
        return output as String
    }

    static func removeOverrides(_ xml: String, exactNames: Set<String>,
                                prefixes: [String]) -> String {
        let pattern = #"<Override\b[^>]*?/>|<Override\b[^>]*>.*?</Override>"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return xml
        }
        let original = xml as NSString
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: original.length))
        guard !matches.isEmpty else { return xml }
        let output = NSMutableString(string: xml)
        for match in matches.reversed() {
            let tag = original.substring(with: match.range)
            guard let partName = attributeValue("PartName", in: tag) else { continue }
            let normalized = normalizedPartPath(partName)
            if exactNames.contains(normalized)
                || prefixes.contains(where: { normalized.hasPrefix($0.lowercased()) }) {
                output.replaceCharacters(in: match.range, with: "")
            }
        }
        return output as String
    }

    // MARK: - 正则工具

    private static func attributeValue(_ name: String, in tag: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = "\\b\(escaped)\\s*=\\s*[\"']([^\"']*)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(
                in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let range = Range(match.range(at: 1), in: tag) else { return nil }
        return String(tag[range])
    }

    private static func matchCount(in text: String, pattern: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func replacingMatches(in text: String, pattern: String,
                                         options: NSRegularExpression.Options) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }
}
