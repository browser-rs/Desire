import Foundation

/// XLSX 工作表结构纯逻辑（v0.9.48 O-19）：解析 workbook/rels 的稳定 sheet 引用，
/// 生成新增/复制/重命名/删除/重排后的 workbook/rels/content-types XML。
/// Foundation-only，进 harness。IO/zip 在 `XLSXSheetStructureService`。
nonisolated enum XLSXSheetStructureCore {
    static let maxNameLength = 31
    static let maxSheets = 255
    static let forbiddenNameCharacters = CharacterSet(charactersIn: ":\\/?*[]")

    enum Visibility: String, Codable, Equatable, Sendable {
        case visible, hidden, veryHidden
    }

    struct SheetRef: Equatable, Sendable {
        var relationshipID: String
        var sheetID: Int
        var name: String
        var partPath: String
        var ordinal: Int
        var visibility: Visibility = .visible
        /// 工作表保护（v0.9.51 O-24）：inspect/桥填充；解析层默认 false。
        var protected: Bool = false
    }

    struct WorkbookInfo: Equatable, Sendable {
        var sheets: [SheetRef]
        /// workbookProtection.lockStructure（v0.9.51 O-24）。
        var structureProtected: Bool = false
    }

    enum Failure: Error, Equatable, Sendable {
        case malformedWorkbook
        case malformedRels
        case invalidIndex
        case invalidName
        case duplicateName
        case lastSheet
        case lastVisibleSheet
        case sheetNotVisible
        case sheetNotHidden
        case formulaReference
        case unsupportedContent
        case tooManySheets
        case unsupportedFile

        var code: String {
            switch self {
            case .malformedWorkbook: return "malformed-workbook"
            case .malformedRels: return "malformed-package"
            case .invalidIndex: return "invalid-index"
            case .invalidName: return "invalid-name"
            case .duplicateName: return "duplicate-name"
            case .lastSheet: return "last-sheet"
            case .lastVisibleSheet: return "last-visible-sheet"
            case .sheetNotVisible: return "sheet-not-visible"
            case .sheetNotHidden: return "sheet-not-hidden"
            case .formulaReference: return "formula-reference"
            case .unsupportedContent: return "unsupported-content"
            case .tooManySheets: return "too-many-sheets"
            case .unsupportedFile: return "unsupported-file"
            }
        }
    }

    struct AddPlan: Equatable, Sendable {
        var workbookXML: String
        var relsXML: String
        var contentTypesXML: String
        var newSheet: SheetRef
        var workbookRels: [String: String]
    }

    struct DeletePlan: Equatable, Sendable {
        var workbookXML: String
        var relsXML: String
        var contentTypesXML: String
        var deletedPartPath: String
        var deletedRelationshipID: String
    }

    // MARK: - Parsing

    private static func attributes(_ tag: String) -> [String: String] {
        var out: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: #"([A-Za-z_:][A-Za-z0-9_.:-]*)\s*=\s*"([^"]*)""#) else {
            return out
        }
        let ns = tag as NSString
        for match in regex.matches(in: tag, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 3 {
            let key = ns.substring(with: match.range(at: 1))
            let value = xmlUnescape(ns.substring(with: match.range(at: 2)))
            out[key] = value
        }
        return out
    }

    static func xmlUnescape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func xmlEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func parseRels(_ relsXML: String) -> Result<[String: String], Failure> {
        guard let regex = try? NSRegularExpression(pattern: #"<Relationship\b[^>]*/>"#) else {
            return .failure(.malformedRels)
        }
        let ns = relsXML as NSString
        var out: [String: String] = [:]
        for match in regex.matches(in: relsXML, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            let attrs = attributes(tag)
            guard let id = attrs["Id"], let target = attrs["Target"] else { continue }
            guard let path = normalizedTarget(target) else { return .failure(.malformedRels) }
            out[id] = path
        }
        return .success(out)
    }

    static func normalizedTarget(_ raw: String) -> String? {
        var target = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        if target.hasPrefix("/") {
            target.removeFirst()
            return target.contains("..") ? nil : target
        }
        if target.contains("..") { return nil }
        return target.hasPrefix("xl/") ? target : "xl/" + target
    }

    static func parseWorkbook(workbookXML: String, relsXML: String) -> Result<WorkbookInfo, Failure> {
        let rels: [String: String]
        switch parseRels(relsXML) {
        case .success(let map): rels = map
        case .failure(let error): return .failure(error)
        }
        guard let sheetsRange = workbookXML.range(of: "<sheets>"),
              let sheetsEnd = workbookXML.range(of: "</sheets>", range: sheetsRange.upperBound..<workbookXML.endIndex),
              let regex = try? NSRegularExpression(pattern: #"<sheet\b[^>]*/>"#) else {
            return .failure(.malformedWorkbook)
        }
        let body = String(workbookXML[sheetsRange.upperBound..<sheetsEnd.lowerBound]) as NSString
        var sheets: [SheetRef] = []
        var seenNames = Set<String>()
        var seenIDs = Set<Int>()
        for match in regex.matches(in: body as String, range: NSRange(location: 0, length: body.length)) {
            let tag = body.substring(with: match.range)
            let attrs = attributes(tag)
            guard let name = attrs["name"], !name.isEmpty,
                  let sheetID = Int(attrs["sheetId"] ?? ""),
                  let relID = attrs["r:id"], let path = rels[relID] else {
                return .failure(.malformedWorkbook)
            }
            let key = name.lowercased()
            guard !seenNames.contains(key), !seenIDs.contains(sheetID) else {
                return .failure(.malformedWorkbook)
            }
            seenNames.insert(key)
            seenIDs.insert(sheetID)
            let visibility: Visibility
            switch attrs["state"] ?? "visible" {
            case "visible": visibility = .visible
            case "hidden": visibility = .hidden
            case "veryHidden": visibility = .veryHidden
            default: return .failure(.malformedWorkbook)
            }
            sheets.append(SheetRef(relationshipID: relID, sheetID: sheetID,
                                   name: name, partPath: path, ordinal: sheets.count + 1,
                                   visibility: visibility))
        }
        guard !sheets.isEmpty else { return .failure(.malformedWorkbook) }
        let structureLocked = XLSXSheetProtectionCore.parseWorkbookProtection(workbookXML: workbookXML)?.lockStructure == true
        return .success(WorkbookInfo(sheets: sheets, structureProtected: structureLocked))
    }

    /// 展示顺序（1-based）→ 实际 worksheet 部件路径；workbook/rels 不可用时回落旧约定。
    static func partPath(workbookXML: String?, relsXML: String?, ordinal: Int) -> String {
        let idx = max(1, ordinal)
        if let workbookXML, let relsXML,
           case .success(let info) = parseWorkbook(workbookXML: workbookXML, relsXML: relsXML),
           idx <= info.sheets.count {
            return info.sheets[idx - 1].partPath
        }
        return "xl/worksheets/sheet\(idx).xml"
    }

    static func validName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maxNameLength else { return nil }
        guard name.rangeOfCharacter(from: forbiddenNameCharacters) == nil else { return nil }
        guard !name.hasPrefix("'"), !name.hasSuffix("'") else { return nil }
        return name
    }

    static func uniqueName(base: String, existing: Set<String>, fallback: String = "Sheet") -> String {
        let cleaned = validName(base) ?? fallback
        let lower = Set(existing.map { $0.lowercased() })
        if !lower.contains(cleaned.lowercased()) { return cleaned }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let room = max(1, maxNameLength - suffix.count)
            let candidate = String(cleaned.prefix(room)) + suffix
            if !lower.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    static func sheetReferences(_ name: String, in text: String) -> Bool {
        let escaped = name.replacingOccurrences(of: "'", with: "''")
        let patterns = [
            "'" + NSRegularExpression.escapedPattern(for: escaped) + "'!",
            "(?<![A-Za-z0-9_])" + NSRegularExpression.escapedPattern(for: name) + "!"
        ]
        for p in patterns {
            if text.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        }
        return false
    }

    // MARK: - XML editing

    private static func sheetsBodyRange(in workbookXML: String) -> Range<String.Index>? {
        guard let start = workbookXML.range(of: "<sheets>"),
              let end = workbookXML.range(of: "</sheets>", range: start.upperBound..<workbookXML.endIndex) else {
            return nil
        }
        return start.upperBound..<end.lowerBound
    }

    private static func sheetTags(in body: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"<sheet\b[^>]*/>"#) else { return [] }
        let ns = body as NSString
        return regex.matches(in: body, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    private static func replacingSheetTags(in workbookXML: String, tags: [String]) -> String? {
        guard let range = sheetsBodyRange(in: workbookXML) else { return nil }
        return String(workbookXML[..<range.lowerBound]) + tags.joined() + String(workbookXML[range.upperBound...])
    }

    static func allFormulaText(workbookXML: String, sheetXMLs: [String]) -> String {
        var chunks = sheetXMLs
        if let start = workbookXML.range(of: "<definedNames>"),
           let end = workbookXML.range(of: "</definedNames>", range: start.upperBound..<workbookXML.endIndex) {
            chunks.append(String(workbookXML[start.lowerBound..<end.upperBound]))
        }
        return chunks.joined(separator: "\n")
    }

    static func visibleCount(_ sheets: [SheetRef]) -> Int {
        sheets.filter { $0.visibility == .visible }.count
    }

    private static func settingVisibility(inTag tag: String, to visibility: Visibility) -> String? {
        guard tag.hasSuffix("/>") else { return nil }
        var body = String(tag.dropLast(2))
        body = body.replacingOccurrences(of: #"\s+state="[^"]*""#, with: "", options: .regularExpression)
        if visibility != .visible {
            body += " state=\"\(visibility.rawValue)\""
        }
        return body + "/>"
    }

    static func hide(workbookXML: String, relsXML: String, ordinal: Int) -> Result<String, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard ordinal >= 1, ordinal <= info.sheets.count else { return .failure(.invalidIndex) }
        let target = info.sheets[ordinal - 1]
        guard target.visibility == .visible else { return .failure(.sheetNotVisible) }
        guard visibleCount(info.sheets) > 1 else { return .failure(.lastVisibleSheet) }
        guard let range = sheetsBodyRange(in: workbookXML) else { return .failure(.malformedWorkbook) }
        var tags = sheetTags(in: String(workbookXML[range]))
        guard tags.indices.contains(ordinal - 1),
              let updated = settingVisibility(inTag: tags[ordinal - 1], to: .hidden) else {
            return .failure(.malformedWorkbook)
        }
        tags[ordinal - 1] = updated
        guard let xml = replacingSheetTags(in: workbookXML, tags: tags) else { return .failure(.malformedWorkbook) }
        return .success(xml)
    }

    static func show(workbookXML: String, relsXML: String, ordinal: Int) -> Result<String, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard ordinal >= 1, ordinal <= info.sheets.count else { return .failure(.invalidIndex) }
        let target = info.sheets[ordinal - 1]
        guard target.visibility != .visible else { return .failure(.sheetNotHidden) }
        guard let range = sheetsBodyRange(in: workbookXML) else { return .failure(.malformedWorkbook) }
        var tags = sheetTags(in: String(workbookXML[range]))
        guard tags.indices.contains(ordinal - 1),
              let updated = settingVisibility(inTag: tags[ordinal - 1], to: .visible) else {
            return .failure(.malformedWorkbook)
        }
        tags[ordinal - 1] = updated
        guard let xml = replacingSheetTags(in: workbookXML, tags: tags) else { return .failure(.malformedWorkbook) }
        return .success(xml)
    }

    static func rename(workbookXML: String, relsXML: String,
                       ordinal: Int, newName raw: String,
                       allSheetXMLs: [String],
                       rewriteFormulaReferences: Bool = false) -> Result<String, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard ordinal >= 1, ordinal <= info.sheets.count else { return .failure(.invalidIndex) }
        guard let valid = validName(raw) else { return .failure(.invalidName) }
        let old = info.sheets[ordinal - 1]
        if info.sheets.contains(where: { $0.ordinal != ordinal && $0.name.lowercased() == valid.lowercased() }) {
            return .failure(.duplicateName)
        }
        if old.name != valid, !rewriteFormulaReferences,
           sheetReferences(old.name, in: allFormulaText(workbookXML: workbookXML, sheetXMLs: allSheetXMLs)) {
            return .failure(.formulaReference)
        }
        guard let range = sheetsBodyRange(in: workbookXML) else { return .failure(.malformedWorkbook) }
        var tags = sheetTags(in: String(workbookXML[range]))
        guard tags.indices.contains(ordinal - 1) else { return .failure(.invalidIndex) }
        let oldTag = tags[ordinal - 1]
        let replaced: String
        if let r = oldTag.range(of: #"name="[^"]*""#, options: .regularExpression) {
            replaced = oldTag.replacingCharacters(in: r, with: "name=\"\(xmlEscape(valid))\"")
        } else {
            return .failure(.malformedWorkbook)
        }
        tags[ordinal - 1] = replaced
        guard let updated = replacingSheetTags(in: workbookXML, tags: tags) else { return .failure(.malformedWorkbook) }
        return .success(updated)
    }

    static func reorder(workbookXML: String, relsXML: String,
                        from: Int, to: Int) -> Result<String, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard from >= 1, from <= info.sheets.count, to >= 1, to <= info.sheets.count else { return .failure(.invalidIndex) }
        guard let range = sheetsBodyRange(in: workbookXML) else { return .failure(.malformedWorkbook) }
        var tags = sheetTags(in: String(workbookXML[range]))
        guard tags.indices.contains(from - 1) else { return .failure(.invalidIndex) }
        let tag = tags.remove(at: from - 1)
        tags.insert(tag, at: to - 1)
        guard let updated = replacingSheetTags(in: workbookXML, tags: tags) else { return .failure(.malformedWorkbook) }
        return .success(updated)
    }

    private static func nextSheetID(_ sheets: [SheetRef]) -> Int {
        (sheets.map(\.sheetID).max() ?? 0) + 1
    }

    private static func nextRelID(_ relsXML: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"Id="rId(\d+)""#) else { return "rId1" }
        let ns = relsXML as NSString
        let maxN = regex.matches(in: relsXML, range: NSRange(location: 0, length: ns.length)).compactMap { match -> Int? in
            guard match.numberOfRanges >= 2 else { return nil }
            return Int(ns.substring(with: match.range(at: 1)))
        }.max() ?? 0
        return "rId\(maxN + 1)"
    }

    private static func firstFreePartPath(used: Set<String>) -> String {
        var n = 1
        while used.contains("xl/worksheets/sheet\(n).xml") { n += 1 }
        return "xl/worksheets/sheet\(n).xml"
    }

    private static func sheetTag(relationshipID: String, sheetID: Int, name: String) -> String {
        "<sheet name=\"\(xmlEscape(name))\" sheetId=\"\(sheetID)\" r:id=\"\(relationshipID)\"/>"
    }

    private static func appendingSheet(_ workbookXML: String, tag: String, afterOrdinal: Int?) -> String? {
        guard let range = sheetsBodyRange(in: workbookXML) else { return nil }
        var tags = sheetTags(in: String(workbookXML[range]))
        let pos: Int
        if let afterOrdinal, afterOrdinal >= 1, afterOrdinal <= tags.count {
            pos = afterOrdinal
        } else {
            pos = tags.count
        }
        tags.insert(tag, at: pos)
        return replacingSheetTags(in: workbookXML, tags: tags)
    }

    private static func addingRel(_ relsXML: String, id: String, target: String) -> String {
        let cleanedTarget = target.hasPrefix("xl/") ? String(target.dropFirst(3)) : target
        let tag = "<Relationship Id=\"\(id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"\(cleanedTarget)\"/>"
        guard let range = relsXML.range(of: "</Relationships>") else { return relsXML }
        return String(relsXML[..<range.lowerBound]) + tag + String(relsXML[range.lowerBound...])
    }

    private static func addingContentType(_ xml: String, partPath: String) -> String {
        let tag = "<Override PartName=\"/\(partPath)\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        guard let range = xml.range(of: "</Types>") else { return xml }
        return String(xml[..<range.lowerBound]) + tag + String(xml[range.lowerBound...])
    }

    private static func removingContentType(_ xml: String, partPath: String) -> String {
        xml.replacingOccurrences(of: "<Override PartName=\"/\(partPath)\"[^>]*/>", with: "", options: .regularExpression)
    }

    static func blankSheetXML() -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData/></worksheet>"
    }

    static func add(workbookXML: String, relsXML: String, contentTypesXML: String,
                    name raw: String?, afterOrdinal: Int?, usedPartPaths: Set<String>) -> Result<AddPlan, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard info.sheets.count < maxSheets else { return .failure(.tooManySheets) }
        let candidate: String
        if let raw {
            guard let valid = validName(raw) else { return .failure(.invalidName) }
            candidate = valid
        } else {
            candidate = uniqueName(base: "Sheet\(info.sheets.count + 1)", existing: Set(info.sheets.map(\.name)))
        }
        if info.sheets.contains(where: { $0.name.lowercased() == candidate.lowercased() }) {
            return .failure(.duplicateName)
        }
        let sheetID = nextSheetID(info.sheets)
        let relID = nextRelID(relsXML)
        let part = firstFreePartPath(used: usedPartPaths)
        let tag = sheetTag(relationshipID: relID, sheetID: sheetID, name: candidate)
        guard let newWorkbook = appendingSheet(workbookXML, tag: tag, afterOrdinal: afterOrdinal) else {
            return .failure(.malformedWorkbook)
        }
        let newRels = addingRel(relsXML, id: relID, target: part)
        let newTypes = addingContentType(contentTypesXML, partPath: part)
        let insertPos: Int
        if let afterOrdinal, afterOrdinal >= 1, afterOrdinal <= info.sheets.count {
            insertPos = afterOrdinal
        } else {
            insertPos = info.sheets.count
        }
        let newRef = SheetRef(relationshipID: relID, sheetID: sheetID, name: candidate,
                              partPath: part, ordinal: insertPos + 1)
        let map: [String: String]
        if case .success(let parsed) = parseRels(newRels) { map = parsed } else { map = [:] }
        return .success(AddPlan(workbookXML: newWorkbook, relsXML: newRels,
                                contentTypesXML: newTypes, newSheet: newRef,
                                workbookRels: map))
    }

    static func duplicate(workbookXML: String, relsXML: String, contentTypesXML: String,
                          ordinal: Int, name raw: String?, usedPartPaths: Set<String>,
                          sourceXML: String, sourceRelsXML: String?) -> Result<AddPlan, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard ordinal >= 1, ordinal <= info.sheets.count else { return .failure(.invalidIndex) }
        guard info.sheets.count < maxSheets else { return .failure(.tooManySheets) }
        if let rels = sourceRelsXML, rels.contains("<Relationship") {
            return .failure(.unsupportedContent)
        }
        let unsupported = ["<drawing", "<legacyDrawing", "<tableParts", "<controls", "<pivotTable", "<oleObjects", "<extLst"]
        if unsupported.contains(where: { sourceXML.contains($0) }) {
            return .failure(.unsupportedContent)
        }
        let source = info.sheets[ordinal - 1]
        let candidate: String
        if let raw {
            guard let valid = validName(raw) else { return .failure(.invalidName) }
            candidate = valid
        } else {
            candidate = uniqueName(base: source.name + " (2)", existing: Set(info.sheets.map(\.name)))
        }
        if info.sheets.contains(where: { $0.name.lowercased() == candidate.lowercased() }) {
            return .failure(.duplicateName)
        }
        let sheetID = nextSheetID(info.sheets)
        let relID = nextRelID(relsXML)
        let part = firstFreePartPath(used: usedPartPaths)
        let tag = sheetTag(relationshipID: relID, sheetID: sheetID, name: candidate)
        guard let newWorkbook = appendingSheet(workbookXML, tag: tag, afterOrdinal: ordinal) else {
            return .failure(.malformedWorkbook)
        }
        let newRels = addingRel(relsXML, id: relID, target: part)
        let newTypes = addingContentType(contentTypesXML, partPath: part)
        let newRef = SheetRef(relationshipID: relID, sheetID: sheetID, name: candidate,
                              partPath: part, ordinal: ordinal + 1)
        let map: [String: String]
        if case .success(let parsed) = parseRels(newRels) { map = parsed } else { map = [:] }
        return .success(AddPlan(workbookXML: newWorkbook, relsXML: newRels,
                                contentTypesXML: newTypes, newSheet: newRef,
                                workbookRels: map))
    }

    /// `rewriteReferences`（v0.9.52 O-25）：true 时不再以 `formulaReference` 预拒
    /// （引用由 `XLSXFormulaRewriteCore.rewriteDelete` 改写为 `#REF!`）；默认 false 保持旧拒绝。
    static func delete(workbookXML: String, relsXML: String, contentTypesXML: String,
                       ordinal: Int, sheetXMLs: [String],
                       rewriteReferences: Bool = false) -> Result<DeletePlan, Failure> {
        let info: WorkbookInfo
        switch parseWorkbook(workbookXML: workbookXML, relsXML: relsXML) {
        case .success(let v): info = v
        case .failure(let e): return .failure(e)
        }
        guard ordinal >= 1, ordinal <= info.sheets.count else { return .failure(.invalidIndex) }
        guard info.sheets.count > 1 else { return .failure(.lastSheet) }
        let target = info.sheets[ordinal - 1]
        if target.visibility == .visible && visibleCount(info.sheets) <= 1 {
            return .failure(.lastVisibleSheet)
        }
        if !rewriteReferences,
           sheetReferences(target.name, in: allFormulaText(workbookXML: workbookXML, sheetXMLs: sheetXMLs)) {
            return .failure(.formulaReference)
        }
        guard let range = sheetsBodyRange(in: workbookXML) else { return .failure(.malformedWorkbook) }
        var tags = sheetTags(in: String(workbookXML[range]))
        guard tags.indices.contains(ordinal - 1) else { return .failure(.invalidIndex) }
        tags.remove(at: ordinal - 1)
        guard let newWorkbook = replacingSheetTags(in: workbookXML, tags: tags) else {
            return .failure(.malformedWorkbook)
        }
        let newRels = relsXML.replacingOccurrences(
            of: "<Relationship[^>]*Id=\"\(NSRegularExpression.escapedPattern(for: target.relationshipID))\"[^>]*/>",
            with: "", options: .regularExpression)
        let newTypes = removingContentType(contentTypesXML, partPath: target.partPath)
        return .success(DeletePlan(workbookXML: newWorkbook, relsXML: newRels,
                                   contentTypesXML: newTypes,
                                   deletedPartPath: target.partPath,
                                   deletedRelationshipID: target.relationshipID))
    }
}
