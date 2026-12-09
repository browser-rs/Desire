import Foundation

/// xlsx 数字格式显示（v0.9.8 件 ⑦-1，Foundation-only）。
///
/// 只做**显示**：读 `xl/styles.xml` 的 numFmt/cellXfs 与单元格 `s=`，把缓存值
/// 按常见 Excel 格式渲染成人类可读文本（日期/百分比/货币/千分位/小数）。原始值
/// 保持不变，未知/坏格式一律回退原文；不写回样式。
nonisolated enum SpreadsheetNumberFormatCore {
    struct Styles: Equatable, Sendable {
        var customFormats: [Int: String] = [:]
        /// cellXfs 顺序 → numFmtId（单元格 `s=` 就是这个下标）。
        var cellFormats: [Int] = []
    }

    // MARK: - styles.xml

    static func parseStyles(xml: Data) -> Styles {
        let delegate = StylesDelegate()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        parser.parse()
        return delegate.styles
    }

    /// workbookPr date1904="1"（Mac Excel 旧文件）。
    static func parseDate1904(xml: Data) -> Bool {
        guard let text = String(data: xml, encoding: .utf8) else { return false }
        return text.range(of: #"date1904\s*=\s*['\"](?:1|true)['\"]"#,
                          options: .regularExpression) != nil
    }

    static func formatCode(id: Int, styles: Styles) -> String? {
        if let custom = styles.customFormats[id] { return custom }
        return builtinFormat(id)
    }

    /// 常见内置 numFmtId。未知/通用返回 nil（显示原文）。
    static func builtinFormat(_ id: Int) -> String? {
        switch id {
        case 0: return nil
        case 1: return "0"
        case 2: return "0.00"
        case 3: return "#,##0"
        case 4: return "#,##0.00"
        case 5, 6: return "$#,##0"
        case 7, 8: return "$#,##0.00"
        case 9: return "0%"
        case 10: return "0.00%"
        case 11: return "0.00E+00"
        case 12: return "# ?/?"
        case 13: return "# ??/??"
        case 14: return "yyyy-mm-dd"
        case 15: return "d-mmm-yy"
        case 16: return "d-mmm"
        case 17: return "mmm-yy"
        case 18: return "h:mm AM/PM"
        case 19: return "h:mm:ss AM/PM"
        case 20: return "h:mm"
        case 21: return "h:mm:ss"
        case 22: return "yyyy-mm-dd h:mm"
        case 37: return "#,##0;(#,##0)"
        case 38: return "#,##0;[Red](#,##0)"
        case 39: return "#,##0.00;(#,##0.00)"
        case 40: return "#,##0.00;[Red](#,##0.00)"
        case 41: return "#,##0"
        case 42: return "#,##0.00"
        case 43: return "#,##0"
        case 44: return "#,##0.00"
        case 45: return "mm:ss"
        case 46: return "[h]:mm:ss"
        case 47: return "mmss.0"
        case 48: return "##0.0E+0"
        case 49: return "@"
        default: return nil
        }
    }

    // MARK: - 单值

    /// 按 numFmtId 格式化。非数字/General/未知格式 → 原文。
    static func display(value: String,
                        numFmtId: Int?,
                        styles: Styles,
                        date1904: Bool = false) -> String {
        let raw = value
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let number = Double(trimmed), number.isFinite,
              let numFmtId,
              let code = formatCode(id: numFmtId, styles: styles),
              !code.isEmpty else { return raw }
        return format(number: number, code: code, date1904: date1904) ?? raw
    }

    static func displayRows(rows: [[String]],
                            formats: [[Int?]],
                            styles: Styles,
                            date1904: Bool = false) -> [[String]] {
        rows.enumerated().map { rowIndex, row in
            row.enumerated().map { colIndex, value in
                // formats 存的是单元格 `s=`（cellXfs 下标），先映射到 numFmtId；
                // 越界/缺失 = General（原文）。
                let styleIndex = formats.indices.contains(rowIndex)
                    && formats[rowIndex].indices.contains(colIndex)
                    ? formats[rowIndex][colIndex] : nil
                let numFmtId = styleIndex.flatMap { index in
                    styles.cellFormats.indices.contains(index)
                        ? styles.cellFormats[index] : nil
                }
                return display(value: value, numFmtId: numFmtId,
                               styles: styles, date1904: date1904)
            }
        }
    }

    /// 格式核心（不含原文回退）。公开给 harness 直接测 token。
    static func format(number: Double, code raw: String, date1904: Bool = false) -> String? {
        let (section, negative, isText) = activeSection(raw, value: number)
        guard !isText else { return nil }
        let sanitized = sanitize(section)
        if isDateFormat(section) {
            guard number >= 0, number < 2_958_466 else { return nil }
            let body = formatDate(serial: number, code: sanitized, date1904: date1904)
            return negative && !body.hasPrefix("(") && !body.hasPrefix("-")
                ? "-" + body : body
        }
        guard let body = formatNumeric(value: negative ? -abs(number) : number,
                                       code: sanitized) else { return nil }
        if negative && !body.hasPrefix("-") && !body.hasPrefix("(") {
            return "-" + body
        }
        return body
    }

    // MARK: - 分段 / 清洗

    /// positive;negative;zero;text 取当前值所属段。文本值由调用方处理。
    private static func activeSection(_ code: String, value: Double) -> (String, Bool, Bool) {
        let parts = splitSections(code)
        if value < 0 {
            if parts.count >= 2 { return (parts[1], true, false) }
            return (parts[0], true, false)
        }
        if value == 0, parts.count >= 3 { return (parts[2], false, false) }
        if parts.count >= 4 { return (parts[0], false, false) }
        return (parts[0], false, false)
    }

    private static func splitSections(_ code: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inQuote = false
        var bracket = 0
        var escaped = false
        for ch in code {
            if escaped {
                current.append("\\"); current.append(ch); escaped = false; continue
            }
            if ch == "\\" { escaped = true; continue }
            if ch == "\"" { inQuote.toggle(); current.append(ch); continue }
            if !inQuote, ch == "[" { bracket += 1 }
            if !inQuote, ch == "]" { bracket = max(0, bracket - 1) }
            if !inQuote, bracket == 0, ch == ";" {
                parts.append(current); current = ""; continue
            }
            current.append(ch)
        }
        parts.append(current)
        return parts
    }

    /// 去掉颜色/条件/区域括号，保留引号内文字与转义字符。区域代码
    /// `[$¥-804]` 的符号转成字面量；`[h]` 等时间代码保留原样。
    private static func sanitize(_ section: String) -> String {
        var out = ""
        var index = section.startIndex
        var inQuote = false
        while index < section.endIndex {
            let ch = section[index]
            index = section.index(after: index)
            if inQuote {
                if ch == "\"" { inQuote = false } else { out.append(ch) }
                continue
            }
            if ch == "\"" { inQuote = true; continue }
            if ch == "\\" {
                if index < section.endIndex { out.append(section[index]); index = section.index(after: index) }
                continue
            }
            if ch == "[" {
                var content = ""
                while index < section.endIndex, section[index] != "]" {
                    content.append(section[index]); index = section.index(after: index)
                }
                if index < section.endIndex { index = section.index(after: index) }
                let lower = content.lowercased()
                if lower == "h" || lower == "hh" || lower == "m" || lower == "mm"
                    || lower == "s" || lower == "ss" {
                    out.append("[" + content + "]")
                } else if content.hasPrefix("$") {
                    let rest = String(content.dropFirst())
                    let symbol = rest.split(separator: "-", maxSplits: 1).first.map(String.init) ?? ""
                    out.append(symbol)
                }
                continue
            }
            out.append(ch)
        }
        return out
    }

    // MARK: - 数字

    private enum Segment {
        case literal(String)
        case placeholder(String)
    }

    private static func segments(_ section: String) -> [Segment] {
        var out: [Segment] = []
        var literal = ""
        var placeholder = ""
        func flushLiteral() {
            if !literal.isEmpty { out.append(.literal(literal)); literal = "" }
        }
        func flushPlaceholder() {
            if !placeholder.isEmpty { out.append(.placeholder(placeholder)); placeholder = "" }
        }
        for ch in section {
            if "0#?.,".contains(ch) {
                flushLiteral()
                placeholder.append(ch)
            } else {
                flushPlaceholder()
                literal.append(ch)
            }
        }
        flushPlaceholder()
        flushLiteral()
        return out
    }

    private static func formatNumeric(value: Double, code section: String) -> String? {
        if section.contains("?/?") || section.contains("/?") { return nil }
        let segs = segments(section)
        guard let placeholder = segs.compactMap({ segment -> String? in
            if case .placeholder(let p) = segment, p.contains(where: { "0#?".contains($0) }) {
                return p
            }
            return nil
        }).first else { return nil }
        if placeholder.contains("?") && !placeholder.contains("0") && !placeholder.contains("#") {
            return nil
        }

        let percentCount = segs.reduce(0) { count, segment in
            if case .literal(let text) = segment {
                return count + text.filter { $0 == "%" }.count
            }
            return count
        }
        let scaled = value * pow(100, Double(percentCount))
        let absolute = abs(scaled)

        let (required, optional) = decimalPlaces(placeholder)
        let totalDecimals = required + optional
        var numberText: String
        if placeholder.contains("E+") || placeholder.contains("E-")
            || placeholder.contains("e+") || placeholder.contains("e-") {
            numberText = String(format: "%.\(max(1, totalDecimals))e", locale: Locale(identifier: "en_US_POSIX"), absolute)
            numberText = numberText.replacingOccurrences(of: "e", with: "E")
            if let eIndex = numberText.firstIndex(of: "E") {
                let mantissa = String(numberText[..<eIndex])
                var exponent = String(numberText[numberText.index(after: eIndex)...])
                if !exponent.hasPrefix("-") && !exponent.hasPrefix("+") { exponent = "+" + exponent }
                if exponent.count < 3 {
                    let sign = exponent.hasPrefix("-") ? "-" : "+"
                    let digits = exponent.dropFirst()
                    exponent = sign + String(repeating: "0", count: max(0, 2 - digits.count)) + digits
                }
                numberText = mantissa + "E" + exponent
            }
        } else {
            // Excel 四舍五入（远离 0），与 printf 的银行家舍入不同。
            let power = pow(10, Double(totalDecimals))
            let rounded = (absolute * power).rounded(.toNearestOrAwayFromZero) / power
            numberText = String(format: "%.\(totalDecimals)f", locale: Locale(identifier: "en_US_POSIX"), rounded)
            if optional > 0 {
                if numberText.contains(".") {
                    while numberText.hasSuffix("0"), decimalsIn(numberText) > required {
                        numberText.removeLast()
                    }
                    if numberText.hasSuffix(".") { numberText.removeLast() }
                }
            }
            if placeholder.contains(",") {
                numberText = grouped(numberText)
            }
        }

        var result = ""
        var placed = false
        for segment in segs {
            switch segment {
            case .literal(let text):
                result += text
            case .placeholder(let pattern):
                if pattern.contains(where: { "0#?".contains($0) }), !placed {
                    result += numberText
                    placed = true
                }
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func decimalPlaces(_ placeholder: String) -> (required: Int, optional: Int) {
        guard let dot = placeholder.firstIndex(of: ".") else { return (0, 0) }
        let decimals = placeholder[placeholder.index(after: dot)...]
        var required = 0, optional = 0
        for ch in decimals {
            if ch == "0" { required += 1 }
            else if ch == "#" || ch == "?" { optional += 1 }
        }
        return (required, optional)
    }

    private static func decimalsIn(_ text: String) -> Int {
        guard let dot = text.firstIndex(of: ".") else { return 0 }
        return text.distance(from: text.index(after: dot), to: text.endIndex)
    }

    private static func grouped(_ text: String) -> String {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        var integer = String(parts.first ?? "")
        let fraction = parts.count > 1 ? "." + parts[1] : ""
        let negative = integer.hasPrefix("-")
        if negative { integer.removeFirst() }
        var out = ""
        for (index, ch) in integer.reversed().enumerated() {
            if index > 0, index % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        out = String(out.reversed())
        return (negative ? "-" : "") + out + fraction
    }

    // MARK: - 日期

    /// 只认引号/转义之外的日期 token：`#,##0.00" USD"` 里的 S 是文字，
    /// 不能把货币格式误判成日期（sanitize 之后引号已丢，必须看原文）。
    private static func isDateFormat(_ code: String) -> Bool {
        var hasY = false, hasD = false, hasH = false, hasS = false, hasM = false
        var hasDigitPlaceholder = false
        var index = code.startIndex
        while index < code.endIndex {
            let ch = code[index]
            if ch == "\"" {
                index = code.index(after: index)
                while index < code.endIndex, code[index] != "\"" {
                    index = code.index(after: index)
                }
                if index < code.endIndex { index = code.index(after: index) }
                continue
            }
            if ch == "\\" {
                index = code.index(after: index)
                if index < code.endIndex { index = code.index(after: index) }
                continue
            }
            if ch == "[" {
                var content = ""
                index = code.index(after: index)
                while index < code.endIndex, code[index] != "]" {
                    content.append(code[index]); index = code.index(after: index)
                }
                if index < code.endIndex { index = code.index(after: index) }
                let lower = content.lowercased()
                if lower.contains("h") { hasH = true }
                if lower.contains("m") { hasM = true }
                if lower.contains("s") { hasS = true }
                continue
            }
            switch Character(String(ch).lowercased()) {
            case "y": hasY = true
            case "d": hasD = true
            case "h": hasH = true
            case "s": hasS = true
            case "m": hasM = true
            case "0", "#", "?": hasDigitPlaceholder = true
            default: break
            }
            index = code.index(after: index)
        }
        return hasY || hasD || hasH || hasS || (hasM && !hasDigitPlaceholder)
    }

    private static func formatDate(serial: Double, code: String, date1904: Bool) -> String {
        let base: Date
        var isFakeLeapDay = false
        if date1904 {
            base = dateFrom(year: 1904, month: 1, day: 1)
        } else if serial == 60 {
            base = dateFrom(year: 1900, month: 2, day: 28)
            isFakeLeapDay = true
        } else if serial >= 61 {
            base = dateFrom(year: 1899, month: 12, day: 30)
        } else {
            base = dateFrom(year: 1899, month: 12, day: 31)
        }
        // 1900-02-29 是 Excel 虚构的闰日：基日取 2/28，偏移从 60 起算，
        // 显示时把 day 改成 29（不能再加 60 天，会跳成 4/29）。
        let offset = serial == 60 ? 0 : serial
        let totalSeconds = Int((offset * 86_400).rounded())
        let date = base.addingTimeInterval(TimeInterval(totalSeconds))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale.current
        var comps = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date)
        if isFakeLeapDay { comps.day = 29 }

        let hasAMPM = code.lowercased().contains("am/pm") || code.lowercased().contains("a/p")
        let hour24 = comps.hour ?? 0
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        let month = comps.month ?? 1
        let weekday = comps.weekday ?? 1

        var tokens: [(kind: String, length: Int)] = []
        var index = code.startIndex
        while index < code.endIndex {
            let ch = code[index]
            let lower = Character(String(ch).lowercased())
            if code[index...].lowercased().hasPrefix("am/pm") {
                tokens.append(("ampm", 1))
                index = code.index(index, offsetBy: 5)
                continue
            }
            if code[index...].lowercased().hasPrefix("a/p") {
                tokens.append(("ampm", 1))
                index = code.index(index, offsetBy: 3)
                continue
            }
            if "ymdhs".contains(lower) {
                var length = 1
                var cursor = code.index(after: index)
                while cursor < code.endIndex, Character(String(code[cursor]).lowercased()) == lower {
                    length += 1
                    cursor = code.index(after: cursor)
                }
                tokens.append((String(lower), length))
                index = cursor
                continue
            }
            if ch == "[" {
                var content = ""
                var cursor = code.index(after: index)
                while cursor < code.endIndex, code[cursor] != "]" {
                    content.append(code[cursor]); cursor = code.index(after: cursor)
                }
                if cursor < code.endIndex { cursor = code.index(after: cursor) }
                let lowerContent = content.lowercased()
                if ["h", "hh", "m", "mm", "s", "ss"].contains(lowerContent) {
                    tokens.append(("elapsed" + content, 1))
                } else {
                    tokens.append(("literal", 1))
                    tokens.append(("literaltext:" + content, 1))
                }
                index = cursor
                continue
            }
            tokens.append(("literal:" + String(ch), 1))
            index = code.index(after: index)
        }

        var result = ""
        for (tokenIndex, token) in tokens.enumerated() {
            switch token.kind {
            case "y":
                let year = comps.year ?? 1900
                result += token.length >= 3 ? String(format: "%04d", year)
                    : String(format: "%02d", year % 100)
            case "m":
                let minuteContext = isMinuteToken(tokens, at: tokenIndex)
                if minuteContext {
                    result += String(format: "%02d", comps.minute ?? 0)
                } else if token.length >= 4 {
                    result += calendar.monthSymbols[month - 1]
                } else if token.length == 3 {
                    result += calendar.shortMonthSymbols[month - 1]
                } else {
                    result += token.length == 2 ? String(format: "%02d", month) : "\(month)"
                }
            case "d":
                if token.length >= 4 {
                    let symbols = calendar.weekdaySymbols
                    result += symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
                } else if token.length == 3 {
                    let symbols = calendar.shortWeekdaySymbols
                    result += symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
                } else {
                    result += token.length == 2 ? String(format: "%02d", comps.day ?? 1)
                        : "\(comps.day ?? 1)"
                }
            case "h":
                let hour = hasAMPM ? hour12 : hour24
                result += token.length >= 2 ? String(format: "%02d", hour) : "\(hour)"
            case "s":
                result += token.length >= 2 ? String(format: "%02d", comps.second ?? 0)
                    : "\(comps.second ?? 0)"
            case "ampm":
                result += ampmMarker(hour24: hour24)
            case let kind where kind.hasPrefix("elapsed"):
                let elapsed = kind.dropFirst("elapsed".count).lowercased()
                if elapsed.hasPrefix("h") {
                    result += "\(Int((serial * 24).rounded(.down)))"
                } else if elapsed.hasPrefix("m") {
                    result += "\(Int((serial * 1_440).rounded(.down)))"
                } else {
                    result += "\(Int((serial * 86_400).rounded(.down)))"
                }
            case let kind where kind.hasPrefix("literaltext:"):
                result += String(kind.dropFirst("literaltext:".count))
            case "literal":
                break
            default:
                if token.kind.hasPrefix("literal:") {
                    result += String(token.kind.dropFirst("literal:".count))
                }
            }
        }
        return result
    }

    private static func isMinuteToken(_ tokens: [(kind: String, length: Int)], at index: Int) -> Bool {
        func previousSignificant(_ i: Int) -> String? {
            var cursor = i - 1
            while cursor >= 0 {
                let kind = tokens[cursor].kind
                if kind != "literal" && !kind.hasPrefix("literal:") { return kind }
                cursor -= 1
            }
            return nil
        }
        func nextSignificant(_ i: Int) -> String? {
            var cursor = i + 1
            while cursor < tokens.count {
                let kind = tokens[cursor].kind
                if kind != "literal" && !kind.hasPrefix("literal:") { return kind }
                cursor += 1
            }
            return nil
        }
        let previous = previousSignificant(index)
        return previous == "h" || previous?.hasPrefix("elapsedh") == true
            || nextSignificant(index) == "s"
    }

    private static func ampmMarker(hour24: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = "a"
        var comps = DateComponents()
        comps.hour = hour24
        comps.minute = 0
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: comps) ?? Date()
        return formatter.string(from: date)
    }

    private static func dateFrom(year: Int, month: Int, day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    // MARK: - XML

    nonisolated private final class StylesDelegate: NSObject, XMLParserDelegate {
        var styles = Styles()
        private var inCellXfs = false

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            switch elementName {
            case "numFmt":
                if let raw = attributes["numFmtId"], let id = Int(raw),
                   let code = attributes["formatCode"] {
                    styles.customFormats[id] = code
                }
            case "cellXfs":
                inCellXfs = true
            case "xf":
                if inCellXfs {
                    let id = Int(attributes["numFmtId"] ?? "") ?? 0
                    styles.cellFormats.append(id)
                }
            case "cellStyleXfs":
                inCellXfs = false
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?) {
            if elementName == "cellXfs" { inCellXfs = false }
        }
    }
}
