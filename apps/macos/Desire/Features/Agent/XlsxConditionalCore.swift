import Foundation

/// XLSX 条件格式（v0.9.22 ⑦-1）的纯逻辑：解析 `conditionalFormatting` 规则与
/// `styles.xml` 的 dxf 填充，按单元格值求背景色 / 数据条 / 图标。
///
/// 只做**只读渲染**（写回不在本版）：未知规则类型原样保留在模型里，不猜样式；
/// 主题色（`theme="…"`）没有调色板时不硬编码，返回无色。进 tests/run.sh。
nonisolated enum XlsxConditionalCore {
    struct CellRange: Equatable, Sendable {
        var firstRow: Int
        var firstCol: Int
        var lastRow: Int
        var lastCol: Int

        func contains(row: Int, col: Int) -> Bool {
            row >= firstRow && row <= lastRow && col >= firstCol && col <= lastCol
        }
    }

    struct Threshold: Equatable, Sendable {
        /// min | max | num | percent | percentile | formula
        var type: String
        var value: String?
    }

    struct Rule: Equatable, Sendable {
        var type: String
        var priority: Int
        var ranges: [CellRange]
        /// 原始 sqref（桥/调试显示）。
        var sqref: String
        var operatorName: String?
        var formulas: [String]
        var thresholds: [Threshold]
        /// RRGGBB（已去掉 alpha 与 #）。
        var colors: [String]
        /// cellIs/expression/top10 用的 dxf 填充色。
        var fill: String?
        var iconSet: String?
        var rank: Int?
        var percent: Bool
        var bottom: Bool
    }

    struct DataBar: Equatable, Sendable {
        var fraction: Double
        var color: String
    }

    struct Style: Equatable, Sendable {
        var fill: String?
        var dataBar: DataBar?
        /// SF Symbol 名（图标集）。
        var icon: String?
    }

    // MARK: - 解析

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }

    private static func attr(_ name: String, in attributes: String) -> String? {
        guard let re = regex("\(name)=\"([^\"]*)\"") else { return nil }
        let range = NSRange(location: 0, length: (attributes as NSString).length)
        guard let match = re.firstMatch(in: attributes, range: range),
              match.numberOfRanges >= 2 else { return nil }
        return (attributes as NSString).substring(with: match.range(at: 1))
    }

    private static func normalizeColor(_ raw: String?) -> String? {
        guard var hex = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              !hex.isEmpty else { return nil }
        hex = hex.replacingOccurrences(of: "#", with: "")
        if hex.count == 8 { hex = String(hex.suffix(6)) }
        guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return hex
    }

    /// `B3` / `$B$3` → (row 3, col 2)。
    static func decodeCell(_ reference: String) -> (row: Int, col: Int)? {
        let cleaned = reference.replacingOccurrences(of: "$", with: "").uppercased()
        var letters = ""
        var digits = ""
        for ch in cleaned {
            if ch.isLetter { letters.append(ch) } else { digits.append(ch) }
        }
        guard !letters.isEmpty, !digits.isEmpty, let row = Int(digits), row >= 1 else { return nil }
        var col = 0
        for ch in letters {
            guard let scalar = ch.unicodeScalars.first, scalar.value >= 65, scalar.value <= 90 else {
                return nil
            }
            col = col * 26 + Int(scalar.value - 64)
        }
        return (row, col)
    }

    /// `A1:A10 C3` → 多个矩形。
    static func decodeRanges(_ sqref: String) -> [CellRange] {
        sqref.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { token in
            let parts = token.split(separator: ":", maxSplits: 1).map(String.init)
            guard let first = decodeCell(parts[0]) else { return nil }
            let last = parts.count > 1 ? decodeCell(parts[1]) ?? first : first
            return CellRange(firstRow: min(first.row, last.row),
                             firstCol: min(first.col, last.col),
                             lastRow: max(first.row, last.row),
                             lastCol: max(first.col, last.col))
        }
    }

    /// dxfId → 填充色（`patternFill/fgColor`，退化到 `font/color`）。
    static func dxfFills(stylesXML: String) -> [Int: String] {
        guard let dxfs = regex("<dxfs\\b[^>]*>(.*?)</dxfs>").flatMap({
            $0.firstMatch(in: stylesXML, range: NSRange(location: 0, length: (stylesXML as NSString).length))
        }) else { return [:] }
        let body = (stylesXML as NSString).substring(with: dxfs.range(at: 1))
        guard let dxfRegex = regex("<dxf\\b[^>]*>(.*?)</dxf>") else { return [:] }
        var out: [Int: String] = [:]
        let matches = dxfRegex.matches(in: body, range: NSRange(location: 0, length: (body as NSString).length))
        for (index, match) in matches.enumerated() {
            let xml = (body as NSString).substring(with: match.range(at: 1))
            // 优先 patternFill 的 fgColor；其次 font 的 color。
            var color: String?
            if let fill = regex("<patternFill\\b[^>]*>(.*?)</patternFill>").flatMap({
                $0.firstMatch(in: xml, range: NSRange(location: 0, length: (xml as NSString).length))
            }) {
                let inner = (xml as NSString).substring(with: fill.range(at: 1))
                color = normalizeColor(attr("rgb", in: inner))
            }
            if color == nil, let font = regex("<font\\b[^>]*>(.*?)</font>").flatMap({
                $0.firstMatch(in: xml, range: NSRange(location: 0, length: (xml as NSString).length))
            }) {
                let inner = (xml as NSString).substring(with: font.range(at: 1))
                color = normalizeColor(attr("rgb", in: inner))
            }
            if let color { out[index] = color }
        }
        return out
    }

    /// 解析一个工作表的条件格式规则（dxf 填充已解析成颜色）。
    static func parse(sheetXML: String, stylesXML: String? = nil) -> [Rule] {
        guard let blockRegex = regex("<conditionalFormatting\\b([^>]*)>(.*?)</conditionalFormatting>"),
              let cfRuleRegex = regex("<cfRule\\b([^>]*?)(?:/>|>(.*?)</cfRule>)") else { return [] }
        let fills = stylesXML.map(dxfFills(stylesXML:)) ?? [:]
        let ns = sheetXML as NSString
        var rules: [Rule] = []
        for block in blockRegex.matches(in: sheetXML, range: NSRange(location: 0, length: ns.length)) {
            let attrs = ns.substring(with: block.range(at: 1))
            let body = ns.substring(with: block.range(at: 2))
            let sqref = attr("sqref", in: attrs) ?? ""
            let ranges = decodeRanges(sqref)
            guard !ranges.isEmpty else { continue }
            let bodyNS = body as NSString
            for match in cfRuleRegex.matches(in: body, range: NSRange(location: 0, length: bodyNS.length)) {
                let ruleAttrs = bodyNS.substring(with: match.range(at: 1))
                let ruleBody = match.range(at: 2).location != NSNotFound
                    ? bodyNS.substring(with: match.range(at: 2)) : ""
                let type = (attr("type", in: ruleAttrs) ?? "").lowercased()
                guard !type.isEmpty else { continue }
                let priority = Int(attr("priority", in: ruleAttrs) ?? "") ?? Int.max
                let dxf = Int(attr("dxfId", in: ruleAttrs) ?? "").flatMap { fills[$0] }
                var thresholds: [Threshold] = []
                var colors: [String] = []
                var formulas: [String] = []
                var iconSet: String?
                if let cfvo = regex("<cfvo\\b([^>]*)/>") {
                    for m in cfvo.matches(in: ruleBody, range: NSRange(location: 0, length: (ruleBody as NSString).length)) {
                        let attrs2 = (ruleBody as NSString).substring(with: m.range(at: 1))
                        thresholds.append(Threshold(type: (attr("type", in: attrs2) ?? "").lowercased(),
                                                    value: attr("val", in: attrs2)))
                    }
                }
                if let colorRegex = regex("<color\\b([^>]*)/>") {
                    for m in colorRegex.matches(in: ruleBody, range: NSRange(location: 0, length: (ruleBody as NSString).length)) {
                        let attrs2 = (ruleBody as NSString).substring(with: m.range(at: 1))
                        if let color = normalizeColor(attr("rgb", in: attrs2)) { colors.append(color) }
                    }
                }
                if let formulaRegex = regex("<formula>(.*?)</formula>") {
                    for m in formulaRegex.matches(in: ruleBody, range: NSRange(location: 0, length: (ruleBody as NSString).length)) {
                        formulas.append((ruleBody as NSString).substring(with: m.range(at: 1))
                            .trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
                if let iconAttrs = regex("<iconSet\\b([^>]*)>").flatMap({
                    $0.firstMatch(in: ruleBody, range: NSRange(location: 0, length: (ruleBody as NSString).length))
                }) {
                    let attrs2 = (ruleBody as NSString).substring(with: iconAttrs.range(at: 1))
                    iconSet = attr("iconSet", in: attrs2) ?? "3TrafficLights1"
                }
                rules.append(Rule(type: type, priority: priority, ranges: ranges, sqref: sqref,
                                  operatorName: attr("operator", in: ruleAttrs),
                                  formulas: formulas, thresholds: thresholds,
                                  colors: colors, fill: dxf, iconSet: iconSet,
                                  rank: Int(attr("rank", in: ruleAttrs) ?? ""),
                                  percent: (attr("percent", in: ruleAttrs) ?? "0") == "1",
                                  bottom: (attr("bottom", in: ruleAttrs) ?? "0") == "1"))
            }
        }
        return rules.sorted { $0.priority < $1.priority }
    }

    // MARK: - 求值

    /// 单元格数值（去掉千分位、货币符号与 %；失败 = nil）。
    static func number(_ raw: String) -> Double? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "￥", with: "")
        return Double(text)
    }

    /// 单元格样式：按 priority 取第一条命中规则（与 Excel 的优先级语义一致）。
    /// `values` 是整表数值（用于 min/max/百分位/前 N 项）；空 = 只用规则阈值。
    static func style(forRow row: Int, col: Int, value: String,
                      rules: [Rule], values: [Double]) -> Style? {
        guard let numeric = number(value) else { return nil }
        for rule in rules where rule.ranges.contains(where: { $0.contains(row: row, col: col) }) {
            switch rule.type {
            case "colorscale":
                guard !rule.colors.isEmpty else { continue }
                let sorted = values.sorted()
                let minValue = sorted.first ?? numeric
                let maxValue = sorted.last ?? numeric
                let span = maxValue - minValue
                let fraction = span > 0 ? min(max((numeric - minValue) / span, 0), 1) : 0
                let fill = interpolate(rule.colors, fraction: fraction)
                return Style(fill: fill)
            case "databar":
                guard let color = rule.colors.first else { continue }
                let sorted = values.sorted()
                let minValue = sorted.first ?? numeric
                let maxValue = sorted.last ?? numeric
                let span = maxValue - minValue
                let fraction = span > 0 ? min(max((numeric - minValue) / span, 0), 1) : 0
                return Style(dataBar: DataBar(fraction: fraction, color: color))
            case "iconset":
                let icon = iconName(rule.iconSet ?? "", value: numeric, rule: rule, values: values)
                return icon.map { Style(icon: $0) }
            case "cellis":
                guard compare(numeric, rule: rule) else { continue }
                if let fill = rule.fill { return Style(fill: fill) }
                continue
            case "top10":
                guard let rank = rule.rank, rank > 0, !values.isEmpty else { continue }
                let sorted = rule.bottom ? values.sorted() : values.sorted(by: >)
                let threshold = sorted[min(rank, sorted.count) - 1]
                let hit = rule.bottom ? numeric <= threshold : numeric >= threshold
                if hit, let fill = rule.fill { return Style(fill: fill) }
                continue
            default:
                continue
            }
        }
        return nil
    }

    private static func interpolate(_ colors: [String], fraction: Double) -> String {
        guard colors.count >= 2 else { return colors.first ?? "FFFFFF" }
        if colors.count == 2 {
            return blend(colors[0], colors[1], fraction: fraction)
        }
        // 三色：0–0.5 走前两色，0.5–1 走后两色。
        if fraction <= 0.5 {
            return blend(colors[0], colors[1], fraction: fraction / 0.5)
        }
        return blend(colors[1], colors[2], fraction: (fraction - 0.5) / 0.5)
    }

    private static func blend(_ a: String, _ b: String, fraction: Double) -> String {
        func components(_ hex: String) -> (Double, Double, Double)? {
            guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
            return (Double((value >> 16) & 0xFF), Double((value >> 8) & 0xFF), Double(value & 0xFF))
        }
        guard let ca = components(a), let cb = components(b) else { return a }
        let t = min(max(fraction, 0), 1)
        let r = Int((ca.0 + (cb.0 - ca.0) * t).rounded())
        let g = Int((ca.1 + (cb.1 - ca.1) * t).rounded())
        let bl = Int((ca.2 + (cb.2 - ca.2) * t).rounded())
        return String(format: "%02X%02X%02X", r, g, bl)
    }

    private static func compare(_ value: Double, rule: Rule) -> Bool {
        let operands = rule.formulas.compactMap { number($0) }
        guard let first = operands.first else { return false }
        switch (rule.operatorName ?? "").lowercased() {
        case "greaterthan": return value > first
        case "lessthan": return value < first
        case "greaterthanorequal": return value >= first
        case "lessthanorequal": return value <= first
        case "equal": return value == first
        case "notequal": return value != first
        case "between":
            guard operands.count > 1 else { return false }
            let low = min(first, operands[1]), high = max(first, operands[1])
            return value >= low && value <= high
        case "notbetween":
            guard operands.count > 1 else { return false }
            let low = min(first, operands[1]), high = max(first, operands[1])
            return value < low || value > high
        default:
            return false
        }
    }

    private static func iconName(_ set: String, value: Double, rule: Rule,
                                 values: [Double]) -> String? {
        // 阈值：cfvo 的 num/percent 直接比较；min/max 缺省用表内极值。
        let sorted = values.sorted()
        let minValue = sorted.first ?? value
        let maxValue = sorted.last ?? value
        func threshold(_ index: Int) -> Double? {
            guard rule.thresholds.indices.contains(index) else { return nil }
            let threshold = rule.thresholds[index]
            if let raw = threshold.value, let numeric = number(raw) {
                switch threshold.type {
                case "num": return numeric
                case "percent": return minValue + (maxValue - minValue) * (numeric / 100)
                default: return numeric
                }
            }
            return nil
        }
        let lower = threshold(1) ?? (minValue + (maxValue - minValue) / 3)
        let upper = threshold(2) ?? (minValue + (maxValue - minValue) * 2 / 3)
        if set.lowercased().contains("arrow") {
            if value >= upper { return "arrow.up.circle.fill" }
            if value <= lower { return "arrow.down.circle.fill" }
            return "minus.circle.fill"
        }
        if set.lowercased().contains("traffic") || set.lowercased().contains("flag") {
            if value >= upper { return "circle.fill" }
            if value <= lower { return "circle" }
            return "circle.lefthalf.filled"
        }
        return nil
    }
}
