import Foundation

/// XLSX 工作表改名跨表公式安全重写纯逻辑（v0.9.50 O-23，Foundation-only）。
/// 支持 worksheet <f>/<formula>/<formula1>/<formula2>、workbook <definedName>、
/// tables <calculatedColumnFormula>/<totalsRowFormula>；字符串字面量/外部工作簿不动；
/// 其他公式载体（图表/透视/外部链接等）含旧表引用即 fail-closed。
nonisolated enum XLSXFormulaRewriteCore {
    static let maxTotalXMLBytes = 128 * 1024 * 1024
    static let maxFormulaReferences = 500_000

    enum Failure: Error, Equatable, Sendable {
        case formulaUnsupported(String)
        case formulaSyntax(String)
        case formulaRewriteLimit

        var code: String {
            switch self {
            case .formulaUnsupported: return "formula-unsupported"
            case .formulaSyntax: return "formula-syntax"
            case .formulaRewriteLimit: return "formula-rewrite-limit"
            }
        }

        var detail: String {
            switch self {
            case .formulaUnsupported(let detail): return detail
            case .formulaSyntax(let detail): return detail
            case .formulaRewriteLimit: return "workbook formula data exceeds safe rewrite limits"
            }
        }
    }

    struct Stats: Equatable, Sendable {
        var formulaElements: Int = 0
        var definedNames: Int = 0
        var tableFormulas: Int = 0
        var conditionalFormulas: Int = 0
        var validationFormulas: Int = 0
        var rewrittenReferences: Int = 0
        var changedParts: Int = 0
    }

    struct Plan: Equatable, Sendable {
        var workbookXML: String
        var rewrittenParts: [String: String]
        var stats: Stats
    }

    private static let worksheetTags = ["f", "formula", "formula1", "formula2"]
    private static let tableTags = ["calculatedColumnFormula", "totalsRowFormula"]
    private static let unsupportedFormulaTags: Set<String> = [
        "f", "c:f", "formula", "formula1", "formula2", "definedName",
        "calculatedColumnFormula", "totalsRowFormula",
    ]

    // MARK: - XML entity helpers

    static func decodeXMLText(_ raw: String) throws -> String {
        guard raw.contains("&") else { return raw }
        var out = ""
        var i = raw.startIndex
        while i < raw.endIndex {
            let ch = raw[i]
            if ch != "&" {
                out.append(ch)
                i = raw.index(after: i)
                continue
            }
            guard let semi = raw[i...].firstIndex(of: ";") else {
                throw Failure.formulaSyntax("unterminated XML entity")
            }
            let body = String(raw[raw.index(after: i)..<semi])
            switch body {
            case "amp": out.append("&")
            case "lt": out.append("<")
            case "gt": out.append(">")
            case "quot": out.append("\"")
            case "apos": out.append("'")
            default:
                let scalarValue: UInt32?
                if body.hasPrefix("#x") || body.hasPrefix("#X") {
                    scalarValue = UInt32(body.dropFirst(2), radix: 16)
                } else if body.hasPrefix("#") {
                    scalarValue = UInt32(body.dropFirst(), radix: 10)
                } else {
                    scalarValue = nil
                }
                guard let scalarValue, let scalar = UnicodeScalar(scalarValue) else {
                    throw Failure.formulaSyntax("unknown XML entity &\(body);")
                }
                out.unicodeScalars.append(scalar)
            }
            i = raw.index(after: semi)
        }
        return out
    }

    static func encodeXMLText(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: - Formula tokenizer / rewriter

    private static func quotedName(_ name: String) -> String {
        "'" + name.replacingOccurrences(of: "'", with: "''") + "'"
    }

    private static func isIdentChar(_ c: Character) -> Bool {
        if c.isLetter || c.isNumber || c == "_" || c == "." { return true }
        return c.unicodeScalars.contains { $0.value >= 0x80 }
    }

    /// 解析从 quoteIndex 开始的单引号表单名。返回内容与 closing quote 后一位索引。
    private static func parseQuoted(from chars: [Character], at start: Int)
        throws -> (name: String, next: Int)? {
        guard start < chars.count, chars[start] == "'" else { return nil }
        var i = start + 1
        var name = ""
        while i < chars.count {
            let c = chars[i]
            if c == "'" {
                if i + 1 < chars.count, chars[i + 1] == "'" {
                    name.append("'")
                    i += 2
                    continue
                }
                return (name, i + 1)
            }
            name.append(c)
            i += 1
        }
        throw Failure.formulaSyntax("unterminated quoted sheet name")
    }

    private static func parseUnquoted(from chars: [Character], at start: Int)
        -> (name: String, next: Int)? {
        var i = start
        var name = ""
        while i < chars.count, isIdentChar(chars[i]) {
            name.append(chars[i])
            i += 1
        }
        guard !name.isEmpty else { return nil }
        return (name, i)
    }

    private static func parseIdentifier(from chars: [Character], at start: Int)
        throws -> (name: String, next: Int)? {
        if start >= chars.count { return nil }
        if chars[start] == "'" { return try parseQuoted(from: chars, at: start) }
        return parseUnquoted(from: chars, at: start)
    }

    private static func isExternal(_ name: String) -> Bool {
        name.contains("[") || name.contains("]") || name.contains("\\")
    }

    private static func equalsSheet(_ raw: String, _ old: String) -> Bool {
        raw.lowercased() == old.lowercased()
    }

    /// 重写单个公式表达式；同时统计引用出现次数（通过 inout）。
    static func rewriteFormula(_ raw: String, oldName: String, newName: String,
                               rewrittenCount: inout Int) throws -> String {
        let chars = Array(raw)
        var out = ""
        var i = 0
        let target = quotedName(newName)
        while i < chars.count {
            let c = chars[i]
            // Double-quoted string literal: copy verbatim, skip doubled quote escape.
            if c == "\"" {
                var j = i + 1
                var closed = false
                while j < chars.count {
                    if chars[j] == "\"" {
                        if j + 1 < chars.count, chars[j + 1] == "\"" {
                            j += 2
                            continue
                        }
                        closed = true
                        j += 1
                        break
                    }
                    j += 1
                }
                guard closed else { throw Failure.formulaSyntax("unterminated formula string") }
                out.append(contentsOf: chars[i..<j])
                i = j
                continue
            }
            // Quoted identifier (single sheet or 3D start).
            if c == "'" {
                guard let first = try parseQuoted(from: chars, at: i) else {
                    out.append(c); i += 1; continue
                }
                if first.next < chars.count, chars[first.next] == "!" {
                    let end = first.next + 1
                    if first.name.contains(":") {
                        let parts = first.name.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                        if parts.count == 2 {
                            let a = String(parts[0]), b = String(parts[1])
                            let ext = isExternal(a) || isExternal(b)
                            let matchA = equalsSheet(a, oldName), matchB = equalsSheet(b, oldName)
                            if !ext && (matchA || matchB) {
                                out += quotedName((matchA ? newName : a) + ":" + (matchB ? newName : b)) + "!"
                                rewrittenCount += (matchA ? 1 : 0) + (matchB ? 1 : 0)
                                i = end
                                continue
                            }
                        }
                    }
                    if isExternal(first.name) || !equalsSheet(first.name, oldName) {
                        out.append(contentsOf: chars[i..<end])
                    } else {
                        out += target + "!"
                        rewrittenCount += 1
                    }
                    i = end
                    continue
                }
                if first.next < chars.count, chars[first.next] == ":" {
                    if let second = try parseIdentifier(from: chars, at: first.next + 1),
                       second.next < chars.count, chars[second.next] == "!" {
                        let end = second.next + 1
                        let ext = isExternal(first.name) || isExternal(second.name)
                        let matchFirst = equalsSheet(first.name, oldName)
                        let matchSecond = equalsSheet(second.name, oldName)
                        if !ext && (matchFirst || matchSecond) {
                            let a = matchFirst ? newName : first.name
                            let b = matchSecond ? newName : second.name
                            out += quotedName(a + ":" + b) + "!"
                            rewrittenCount += matchFirst ? 1 : 0
                            rewrittenCount += matchSecond ? 1 : 0
                        } else {
                            out.append(contentsOf: chars[i..<end])
                        }
                        i = end
                        continue
                    }
                }
                out.append(contentsOf: chars[i..<first.next])
                i = first.next
                continue
            }
            // Unquoted identifier / 3D range.
            if isIdentChar(c) {
                guard let first = parseUnquoted(from: chars, at: i) else {
                    out.append(c); i += 1; continue
                }
                if first.next < chars.count, chars[first.next] == "!" {
                    let end = first.next + 1
                    let precededByExternal = i > 0 && chars[i - 1] == "]"
                    if !precededByExternal, !isExternal(first.name), equalsSheet(first.name, oldName) {
                        out += target + "!"
                        rewrittenCount += 1
                    } else {
                        out.append(contentsOf: chars[i..<end])
                    }
                    i = end
                    continue
                }
                if first.next < chars.count, chars[first.next] == ":" {
                    if let second = try parseIdentifier(from: chars, at: first.next + 1),
                       second.next < chars.count, chars[second.next] == "!" {
                        let end = second.next + 1
                        let ext = isExternal(first.name) || isExternal(second.name)
                        let matchFirst = equalsSheet(first.name, oldName)
                        let matchSecond = equalsSheet(second.name, oldName)
                        if !ext && (matchFirst || matchSecond) {
                            let a = matchFirst ? newName : first.name
                            let b = matchSecond ? newName : second.name
                            out += quotedName(a + ":" + b) + "!"
                            rewrittenCount += matchFirst ? 1 : 0
                            rewrittenCount += matchSecond ? 1 : 0
                        } else {
                            out.append(contentsOf: chars[i..<end])
                        }
                        i = end
                        continue
                    }
                }
                out.append(contentsOf: chars[i..<first.next])
                i = first.next
                continue
            }
            out.append(c)
            i += 1
            if rewrittenCount > maxFormulaReferences {
                throw Failure.formulaRewriteLimit
            }
        }
        return out
    }

    // MARK: - Delete worksheet: references become #REF! (v0.9.52 O-25)

    /// Rewrite a single formula expression, replacing references to the deleted
    /// sheet with `#REF!` (single cells, ranges and 3D ranges that include the
    /// deleted sheet). String literals and external workbook references stay
    /// untouched. `rewrittenCount` counts replaced references.
    static func rewriteDeleteFormula(_ raw: String, deletedName: String,
                                     rewrittenCount: inout Int) throws -> String {
        let chars = Array(raw)
        var out = ""
        var i = 0
        let deleted = deletedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !deleted.isEmpty else { return raw }

        func consumeCellRef(from start: Int) -> Int {
            var j = start
            // First cell token: letters/digits/$/.
            var sawCell = false
            while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "$" {
                sawCell = true
                j += 1
            }
            guard sawCell else { return start }
            // Optional range `:cell` (possibly with $ and letters/digits).
            if j < chars.count, chars[j] == ":" {
                var k = j + 1
                var sawSecond = false
                while k < chars.count, chars[k].isLetter || chars[k].isNumber || chars[k] == "$" {
                    sawSecond = true
                    k += 1
                }
                if sawSecond { return k }
                // `A1:` followed by something else — keep only the first cell? Excel would
                // treat as invalid; treat as not-a-range and consume only the first cell.
                return j
            }
            return j
        }

        func refReplacement(explicitEnd: Int) -> (String, Int) {
            // Replace the sheet reference and any directly-following cell/range.
            let after = consumeCellRef(from: explicitEnd)
            return ("#REF!", after)
        }

        while i < chars.count {
            let c = chars[i]
            // Double-quoted string literal: copy verbatim.
            if c == "\"" {
                var j = i + 1
                var closed = false
                while j < chars.count {
                    if chars[j] == "\"" {
                        if j + 1 < chars.count, chars[j + 1] == "\"" { j += 2; continue }
                        closed = true
                        j += 1
                        break
                    }
                    j += 1
                }
                guard closed else { throw Failure.formulaSyntax("unterminated formula string") }
                out.append(contentsOf: chars[i..<j])
                i = j
                continue
            }
            // Quoted sheet identifier.
            if c == "'" {
                if let first = try parseQuoted(from: chars, at: i) {
                    if first.next < chars.count, chars[first.next] == "!" {
                        let end = first.next + 1
                        let ext = isExternal(first.name)
                        var hit = false
                        if first.name.contains(":") {
                            let parts = first.name.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                            if parts.count == 2 {
                                let a = String(parts[0]), b = String(parts[1])
                                hit = !isExternal(a) && !isExternal(b)
                                    && (equalsSheet(a, deleted) || equalsSheet(b, deleted))
                            }
                        } else if !ext {
                            hit = equalsSheet(first.name, deleted)
                        }
                        if hit {
                            let (repl, nextIndex) = refReplacement(explicitEnd: end)
                            out += repl
                            rewrittenCount += 1
                            i = nextIndex
                            continue
                        }
                        out.append(contentsOf: chars[i..<end])
                        i = end
                        continue
                    }
                    if first.next < chars.count, chars[first.next] == ":" {
                        if let second = try parseIdentifier(from: chars, at: first.next + 1),
                           second.next < chars.count, chars[second.next] == "!" {
                            let end = second.next + 1
                            let ext = isExternal(first.name) || isExternal(second.name)
                            let hit = !ext && (equalsSheet(first.name, deleted) || equalsSheet(second.name, deleted))
                            if hit {
                                let (repl, nextIndex) = refReplacement(explicitEnd: end)
                                out += repl
                                rewrittenCount += 1
                                i = nextIndex
                                continue
                            }
                            out.append(contentsOf: chars[i..<end])
                            i = end
                            continue
                        }
                    }
                    out.append(contentsOf: chars[i..<first.next])
                    i = first.next
                    continue
                }
                out.append(c)
                i += 1
                continue
            }
            // Unquoted identifier or 3D start.
            if isIdentChar(c) {
                guard let first = parseUnquoted(from: chars, at: i) else {
                    out.append(c); i += 1; continue
                }
                if first.next < chars.count, chars[first.next] == "!" {
                    let end = first.next + 1
                    let precededByExternal = i > 0 && chars[i - 1] == "]"
                    let hit = !precededByExternal && !isExternal(first.name)
                        && equalsSheet(first.name, deleted)
                    if hit {
                        let (repl, nextIndex) = refReplacement(explicitEnd: end)
                        out += repl
                        rewrittenCount += 1
                        i = nextIndex
                        continue
                    }
                    out.append(contentsOf: chars[i..<end])
                    i = end
                    continue
                }
                if first.next < chars.count, chars[first.next] == ":" {
                    if let second = try parseIdentifier(from: chars, at: first.next + 1),
                       second.next < chars.count, chars[second.next] == "!" {
                        let end = second.next + 1
                        let ext = isExternal(first.name) || isExternal(second.name)
                        let hit = !ext && (equalsSheet(first.name, deleted) || equalsSheet(second.name, deleted))
                        if hit {
                            let (repl, nextIndex) = refReplacement(explicitEnd: end)
                            out += repl
                            rewrittenCount += 1
                            i = nextIndex
                            continue
                        }
                        out.append(contentsOf: chars[i..<end])
                        i = end
                        continue
                    }
                }
                out.append(contentsOf: chars[i..<first.next])
                i = first.next
                continue
            }
            out.append(c)
            i += 1
            if rewrittenCount > maxFormulaReferences {
                throw Failure.formulaRewriteLimit
            }
        }
        return out
    }

    static func containsDeleteReference(_ formula: String, deletedName: String) -> Bool {
        var count = 0
        let rewritten = (try? rewriteDeleteFormula(formula, deletedName: deletedName,
                                                    rewrittenCount: &count)) ?? formula
        return count > 0 || rewritten != formula
    }

    static func containsReference(_ formula: String, oldName: String) -> Bool {
        var count = 0
        let rewritten = (try? rewriteFormula(formula, oldName: oldName, newName: "__probe__",
                                              rewrittenCount: &count)) ?? formula
        return count > 0 || rewritten != formula
    }

    // MARK: - XML element text rewriting

    private static func tagEnd(_ chars: [Character], from start: Int) -> Int? {
        var i = start
        var quote: Character? = nil
        while i < chars.count {
            let c = chars[i]
            if let q = quote {
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == ">" {
                return i
            }
            i += 1
        }
        return nil
    }

    private static func rewriteElements(_ xml: String, tags: Set<String>,
                                        transform: (String, String) throws -> (String, Bool))
        throws -> (String, Int, Int) {
        let chars = Array(xml)
        var out = ""
        var i = 0
        var elements = 0
        var changed = 0
        while i < chars.count {
            guard chars[i] == "<" else {
                out.append(chars[i]); i += 1; continue
            }
            // Comment / CDATA: CDATA inside formula-bearing XML is rejected fail-closed.
            if i + 1 < chars.count, chars[i + 1] == "!" {
                if i + 9 <= chars.count, String(chars[i..<(i + 9)]) == "<![CDATA[" {
                    throw Failure.formulaUnsupported("CDATA section")
                }
                if i + 4 <= chars.count, String(chars[i..<(i + 4)]) == "<!--" {
                    var j = i + 4
                    while j + 3 <= chars.count, String(chars[j..<(j + 3)]) != "-->" { j += 1 }
                    let end = min(chars.count, j + 3)
                    out.append(contentsOf: chars[i..<end])
                    i = end
                    continue
                }
                if let gt = tagEnd(chars, from: i) {
                    out.append(contentsOf: chars[i...gt]); i = gt + 1; continue
                }
            }
            guard i + 1 < chars.count, chars[i + 1] != "/" else {
                out.append(chars[i]); i += 1; continue
            }
            var nameEnd = i + 1
            while nameEnd < chars.count, chars[nameEnd] != ">", chars[nameEnd] != "/", chars[nameEnd] != " ",
                  chars[nameEnd] != "\t", chars[nameEnd] != "\n" {
                nameEnd += 1
            }
            let tag = String(chars[(i + 1)..<nameEnd])
            guard tags.contains(tag), let gt = tagEnd(chars, from: nameEnd) else {
                if let gt = tagEnd(chars, from: i + 1) {
                    out.append(contentsOf: chars[i...gt]); i = gt + 1
                } else {
                    out.append(contentsOf: chars[i...]); i = chars.count
                }
                continue
            }
            let openEnd = chars[gt - 1] == "/"
            if openEnd {
                out.append(contentsOf: chars[i...gt]); i = gt + 1; continue
            }
            let closeSeq = Array("</\(tag)>")
            var j = gt + 1
            var found: Int? = nil
            while j + closeSeq.count <= chars.count {
                var ok = true
                for k in 0..<closeSeq.count where chars[j + k] != closeSeq[k] { ok = false; break }
                if ok { found = j; break }
                j += 1
            }
            guard let close = found else {
                throw Failure.formulaSyntax("unterminated <\(tag)>")
            }
            let rawInner = String(chars[(gt + 1)..<close])
            if rawInner.contains("<") {
                throw Failure.formulaUnsupported("nested markup inside <\(tag)>")
            }
            let decoded = try decodeXMLText(rawInner)
            let (rewritten, didChange) = try transform(decoded, tag)
            elements += 1
            if didChange { changed += 1 }
            out.append(contentsOf: chars[i...gt])
            out.append(encodeXMLText(rewritten))
            out.append(contentsOf: chars[close..<(close + closeSeq.count)])
            i = close + closeSeq.count
        }
        return (out, elements, changed)
    }

    // MARK: - Unsupported parts scan

    private static func scanUnsupportedPart(_ xml: String, part: String, oldName: String) throws {
        // Pivot caches / charts reference sheet names via attributes like sheet="Sheet1".
        if let regex = try? NSRegularExpression(pattern: #"\bsheet(?:Name)?\s*=\s*"([^"]*)""#) {
            let ns = xml as NSString
            for m in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                let value = ns.substring(with: m.range(at: 1))
                if let decoded = try? decodeXMLText(value), equalsSheet(decoded, oldName) {
                    throw Failure.formulaUnsupported("\(part): sheet attribute references \(oldName)")
                }
            }
        }
        // Detect known formula-bearing elements in unsupported parts.
        let chars = Array(xml)
        var i = 0
        while i < chars.count {
            guard chars[i] == "<", i + 1 < chars.count, chars[i + 1] != "/", chars[i + 1] != "!" else {
                i += 1; continue
            }
            var ne = i + 1
            while ne < chars.count, chars[ne] != ">", chars[ne] != "/", chars[ne] != " ", chars[ne] != "\n", chars[ne] != "\t" {
                ne += 1
            }
            let tag = String(chars[(i + 1)..<ne])
            guard unsupportedFormulaTags.contains(tag), let gt = tagEnd(chars, from: ne) else {
                i += 1; continue
            }
            if chars[gt - 1] == "/" { i = gt + 1; continue }
            let closeSeq = Array("</\(tag)>")
            var j = gt + 1
            var found: Int? = nil
            while j + closeSeq.count <= chars.count {
                var ok = true
                for k in 0..<closeSeq.count where chars[j + k] != closeSeq[k] { ok = false; break }
                if ok { found = j; break }
                j += 1
            }
            guard let close = found else { i = gt + 1; continue }
            let raw = String(chars[(gt + 1)..<close])
            if let decoded = try? decodeXMLText(raw), containsReference(decoded, oldName: oldName) {
                throw Failure.formulaUnsupported("\(part): <\(tag)> references \(oldName)")
            }
            i = close + closeSeq.count
        }
    }

    // MARK: - Public entry

    static func rewriteRename(workbookXML: String, sheetParts: [String: String],
                              tableParts: [String: String], otherParts: [String: String],
                              oldName: String, newName: String) throws -> Plan {
        var totalBytes = workbookXML.utf8.count
        for value in sheetParts.values { totalBytes += value.utf8.count }
        for value in tableParts.values { totalBytes += value.utf8.count }
        for value in otherParts.values { totalBytes += value.utf8.count }
        guard totalBytes <= maxTotalXMLBytes else { throw Failure.formulaRewriteLimit }

        var stats = Stats()
        var rewrittenParts: [String: String] = [:]
        var totalRefs = 0

        // Workbook definedName formulas.
        let workbookTransform: (String, String) throws -> (String, Bool) = { text, _ in
            var count = 0
            let next = try rewriteFormula(text, oldName: oldName, newName: newName, rewrittenCount: &count)
            stats.rewrittenReferences += count
            totalRefs += count
            stats.definedNames += 1
            return (next, count > 0)
        }
        let (wbNext, wbElements, wbChanged) = try rewriteElements(
            workbookXML, tags: ["definedName"], transform: workbookTransform)
        stats.definedNames = wbElements
        // wbElements counts elements; definedNames stats should count elements, not rewrite calls.
        if wbChanged > 0 { rewrittenParts["xl/workbook.xml"] = wbNext }

        // Worksheet and table parts.
        for (part, xml) in sheetParts.sorted(by: { $0.key < $1.key }) {
            let transform: (String, String) throws -> (String, Bool) = { text, tag in
                var count = 0
                let next = try rewriteFormula(text, oldName: oldName, newName: newName, rewrittenCount: &count)
                stats.rewrittenReferences += count
                totalRefs += count
                if tag == "formula1" || tag == "formula2" { stats.validationFormulas += 1 }
                else if tag == "formula" { stats.conditionalFormulas += 1 }
                return (next, count > 0)
            }
            let (next, elements, changed) = try rewriteElements(xml, tags: Set(worksheetTags), transform: transform)
            stats.formulaElements += elements
            if changed > 0 { rewrittenParts[part] = next }
            if totalRefs > maxFormulaReferences { throw Failure.formulaRewriteLimit }
        }
        for (part, xml) in tableParts.sorted(by: { $0.key < $1.key }) {
            let transform: (String, String) throws -> (String, Bool) = { text, _ in
                var count = 0
                let next = try rewriteFormula(text, oldName: oldName, newName: newName, rewrittenCount: &count)
                stats.rewrittenReferences += count
                totalRefs += count
                stats.tableFormulas += 1
                return (next, count > 0)
            }
            let (next, _, changed) = try rewriteElements(xml, tags: Set(tableTags), transform: transform)
            if changed > 0 { rewrittenParts[part] = next }
            if totalRefs > maxFormulaReferences { throw Failure.formulaRewriteLimit }
        }
        for (part, xml) in otherParts.sorted(by: { $0.key < $1.key }) {
            try scanUnsupportedPart(xml, part: part, oldName: oldName)
        }
        stats.changedParts = rewrittenParts.count
        return Plan(workbookXML: rewrittenParts["xl/workbook.xml"] ?? workbookXML,
                    rewrittenParts: rewrittenParts, stats: stats)
    }

    // MARK: - Delete worksheet rewrite (v0.9.52 O-25)

    struct DeletePreview: Equatable, Sendable {
        var referencingParts: [String]
        var referenceCount: Int
        var unsupported: String?
        var truncated: Bool
    }

    /// Delete a worksheet's formulas: rewrite all references to `deletedName`
    /// into `#REF!` across workbook definedName, worksheets, tables, CF/DV.
    /// Unsupported carriers (charts/pivots/...) that reference the sheet throw
    /// `formulaUnsupported` (fail-closed, zero writes).
    static func rewriteDelete(workbookXML: String, sheetParts: [String: String],
                              tableParts: [String: String], otherParts: [String: String],
                              deletedName: String) throws -> Plan {
        var totalBytes = workbookXML.utf8.count
        for value in sheetParts.values { totalBytes += value.utf8.count }
        for value in tableParts.values { totalBytes += value.utf8.count }
        for value in otherParts.values { totalBytes += value.utf8.count }
        guard totalBytes <= maxTotalXMLBytes else { throw Failure.formulaRewriteLimit }

        var stats = Stats()
        var rewrittenParts: [String: String] = [:]
        var totalRefs = 0

        let workbookTransform: (String, String) throws -> (String, Bool) = { text, _ in
            var count = 0
            let next = try rewriteDeleteFormula(text, deletedName: deletedName, rewrittenCount: &count)
            stats.rewrittenReferences += count
            totalRefs += count
            return (next, count > 0)
        }
        let (wbNext, wbElements, wbChanged) = try rewriteElements(
            workbookXML, tags: ["definedName"], transform: workbookTransform)
        stats.definedNames = wbElements
        if wbChanged > 0 { rewrittenParts["xl/workbook.xml"] = wbNext }

        for (part, xml) in sheetParts.sorted(by: { $0.key < $1.key }) {
            let transform: (String, String) throws -> (String, Bool) = { text, tag in
                var count = 0
                let next = try rewriteDeleteFormula(text, deletedName: deletedName, rewrittenCount: &count)
                stats.rewrittenReferences += count
                totalRefs += count
                if tag == "formula1" || tag == "formula2" { stats.validationFormulas += 1 }
                else if tag == "formula" { stats.conditionalFormulas += 1 }
                return (next, count > 0)
            }
            let (next, elements, changed) = try rewriteElements(xml, tags: Set(worksheetTags), transform: transform)
            stats.formulaElements += elements
            if changed > 0 { rewrittenParts[part] = next }
            if totalRefs > maxFormulaReferences { throw Failure.formulaRewriteLimit }
        }
        for (part, xml) in tableParts.sorted(by: { $0.key < $1.key }) {
            let transform: (String, String) throws -> (String, Bool) = { text, _ in
                var count = 0
                let next = try rewriteDeleteFormula(text, deletedName: deletedName, rewrittenCount: &count)
                stats.rewrittenReferences += count
                totalRefs += count
                stats.tableFormulas += 1
                return (next, count > 0)
            }
            let (next, _, changed) = try rewriteElements(xml, tags: Set(tableTags), transform: transform)
            if changed > 0 { rewrittenParts[part] = next }
            if totalRefs > maxFormulaReferences { throw Failure.formulaRewriteLimit }
        }
        for (part, xml) in otherParts.sorted(by: { $0.key < $1.key }) {
            try scanUnsupportedPart(xml, part: part, oldName: deletedName)
        }
        stats.changedParts = rewrittenParts.count
        return Plan(workbookXML: rewrittenParts["xl/workbook.xml"] ?? workbookXML,
                    rewrittenParts: rewrittenParts, stats: stats)
    }

    /// Read-only preview of what `rewriteDelete` would touch.
    static func previewDelete(workbookXML: String, sheetParts: [String: String],
                              tableParts: [String: String], otherParts: [String: String],
                              deletedName: String) -> DeletePreview {
        do {
            let plan = try rewriteDelete(workbookXML: workbookXML, sheetParts: sheetParts,
                                          tableParts: tableParts, otherParts: otherParts,
                                          deletedName: deletedName)
            return DeletePreview(referencingParts: plan.rewrittenParts.keys.sorted(),
                                 referenceCount: plan.stats.rewrittenReferences,
                                 unsupported: nil, truncated: false)
        } catch let failure as Failure {
            return DeletePreview(referencingParts: [], referenceCount: 0,
                                 unsupported: failure.detail, truncated: false)
        } catch {
            return DeletePreview(referencingParts: [], referenceCount: 0,
                                 unsupported: String(describing: error), truncated: false)
        }
    }
}
